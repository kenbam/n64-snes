/*
    Copyright 2021-2025 Hydr8gon

    This file is part of sodium64.

    sodium64 is free software: you can redistribute it and/or modify
    it under the terms of the GNU General Public License as published
    by the Free Software Foundation, either version 3 of the License,
    or (at your option) any later version.

    sodium64 is distributed in the hope that it will be useful, but
    WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the GNU
    General Public License for more details.

    You should have received a copy of the GNU General Public License
    along with sodium64. If not, see <https://www.gnu.org/licenses/>.
*/

#include "macros.h"

.globl dma_cgram_route
.pushsection keep.data.dma_cgram,"aw",@progbits
.balign 4
.set noreorder

// A synchronous forward DMA to the single CGDATA port may combine a
// complete low/high pair only while VBlank owns the CPU staging palette.
// Preserve actual guest bus reads, cycle debit, raw color bits and latches.
// The active-frame typed palette event path always remains byte-at-a-time.
dma_cgram_route:
    andi t1, t0, 0x99 // Direction, source step, odd transfer modes.
    bnez t1, dma_cgram_other
    nop
    beq t0, 4, dma_cgram_other // Mode 4 writes several different ports.
    nop
    lbu t6, bbadx(t9)
    bne t6, 0x22, dma_cgram_other
    sll t3, t9, 2
    lbu t0, hvbjoy
    andi t0, t0, 0x80
    beqz t0, dma_cgram_scalar
    nop
    lw a0, a1tbx(t3)
    lhu t2, dastbx + 2(t3)
    beqz t2, dma_cgram_scalar
    andi t0, a0, 1
    bnez t0, dma_cgram_scalar // Aligned pair cannot fault on its second byte.
    andi t0, t2, 1
    bnez t0, dma_cgram_scalar
    sltiu t0, t2, 513
    beqz t0, dma_cgram_scalar
    andi t1, a0, 0xFFFF
    // Exactly the existing DMA WRAM proof: no source bank wrap or ROM/I/O.
    addu t1, t1, t2
    addiu t1, t1, -1
    srl t0, a0, 17
    beq t0, 0x3F, dma_cgram_bank_end
    srl t0, t1, 16
    srl t0, a0, 17
    andi t0, t0, 0x20
    bnez t0, dma_cgram_scalar
    srl t0, t1, 13
dma_cgram_bank_end:
    bnez t0, dma_cgram_scalar
    nop
    lhu t1, cgadd
    andi t0, t1, 1
    bnez t0, dma_cgram_scalar
    andi t5, t1, 0x1FE
    // A 512-byte-or-smaller transfer can touch color zero at most once.
    // Reproduce its backdrop update after the synchronous copy.
    addu t0, t5, t2
    sltiu t0, t0, 513
    sltiu t5, t5, 1
    xori t0, t0, 1
    or t5, t5, t0
    la t4, cgram
dma_cgram_pair:
    lbu a1, (a0)
    lbu v0, 1(a0)
    sll t0, v0, 8
    or t0, t0, a1
    andi t3, t1, 0x1FE
    addu t3, t3, t4
    sh t0, 0(t3)
    addiu t1, t1, 2
    addiu a0, a0, 2
    addiu t2, t2, -2
    bnez t2, dma_cgram_pair
    addi s5, s5, -RAM_CYCLE * 2
    sb a1, cg_lsb // Last low byte remains in the CGRAM latch.
    sh t1, cgadd  // Full 16-bit address wraps exactly as the scalar path.
    beqz t5, dma_cgram_done
    nop
    jal update_fill
    nop
dma_cgram_done:
    j dma_block_done
    li t2, 0x22
dma_cgram_scalar:
    j cpu_io
    nop
dma_cgram_other:
    j dma_oam
    andi t1, t0, 0x1D
.popsection
