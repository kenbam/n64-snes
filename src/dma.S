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

.globl reload_hdma
.globl hdma_port_link, hdma_line_link, hdma_mode_link, hdma_indirect_link, hdma_direct_link
.set hdma_port_link,bbadx
.set hdma_line_link,ntrlx
.set hdma_mode_link,dmapx
.set hdma_indirect_link,dastbx
.set hdma_direct_link,a2abx
.globl trigger_hdma
.globl write_mdmaen
.globl hdmaen
.globl hdma_mask
.globl a1tbx, dastbx, bbadx, dma_block_done, cpu_io, dma_oam
.globl read_dmapx
.globl read_bbadx
.globl read_a1txl
.globl read_a1txh
.globl read_a1bx
.globl read_dasxl
.globl read_dasxh
.globl read_dasbx
.globl read_a2axl
.globl read_a2axh
.globl read_ntrlx
.globl read_unusedx
.globl write_hdmaen
.globl write_dmapx
.globl write_bbadx
.globl write_a1txl
.globl write_a1txh
.globl write_a1bx
.globl write_dasxl
.globl write_dasxh
.globl write_dasbx
.globl write_a2axl
.globl write_a2axh
.globl write_ntrlx
.globl write_unusedx

// The remote bench keeps zero-initialized channel state after the aligned
// RAM pages, before the first CGRAM queue. The loader clears this BSS too.
#ifdef SODIUM64_REMOTE
.section .bss.dma, "aw", @nobits
#else
.data
#endif

.align 4
dma_stack: .hword 0
hdma_mask: .byte 0
end_mask: .byte 0
hdmaen: .byte 0

.align 4
a1tbx: .word 0:8
dastbx: .word 0:8
a2abx: .word 0:8
dmapx: .byte 0:8
bbadx: .byte 0:8
ntrlx: .byte 0:8
unusedx: .byte 0:8

.data
.align 4
transfer_modes: // I/O address offsets, repeated every 4 bytes
    .byte 0, 0, 0, 0
    .byte 0, 1, 0, 1
    .byte 0, 0, 0, 0
    .byte 0, 0, 1, 1
    .byte 0, 1, 2, 3
    .byte 0, 1, 0, 1
    .byte 0, 0, 0, 0
    .byte 0, 0, 1, 1

.align 4
unit_lengths: .byte 1, 2, 2, 4, 4, 4, 2, 4 // Transfer mode unit lengths
address_steps: .byte 1, 0, -1, 0 // CPU address steps

.text
.set noreorder

.align 5
reload_hdma:
    // Reload the HDMA channel masks
    lbu t0, hdmaen
    li t1, 0
    sb t0, hdma_mask
    sb zero, end_mask

reload_start:
    // Check if the current HDMA channel is enabled
    andi t2, t0, 0x1
    beqz t2, reload_end

    // Reload the channel's table address and line counter
    sll t2, t1, 2
    lw t3, a1tbx(t2)
    li t4, 1
    sw t3, a2abx(t2)
    sb t4, ntrlx(t1)

reload_end:
    // Move to the next channel until no more are enabled
    srl t0, t0, 1
    bnez t0, reload_start
    addi t1, t1, 1
    jr ra
    nop

// The high table of a full OAM upload is linear. Use the space before
// the next aligned handler for this tail of dma_oam_pair.
dma_oam_byte:
    lbu v0, (a0)
    addiu t0, t0, 1
    sb v0, -1(t0)
    bne t0, t1, dma_oam_byte
    addiu a0, a0, 1
    b dma_block_done
    addi s5, s5, -RAM_CYCLE * 32

.align 5
trigger_hdma:
    // Set initial HDMA values and check if any channels are enabled
    lbu s0, hdma_mask // Mask
    move s1, zero // Index
    bnez s0, hdma_start
    move gp, ra
    jr gp

hdma_start:
    // Disable TLB-mapped I/O registers during HDMA
    li t0, 0x1
    lui s1, %hi(dmapx)
    sb t0, io_disable

hdma_next:
    andi t0, s0, 1
    beqz t0, hdma_end
    srl s0, s0, 1

    // s1 carries the common signed-high bank plus the channel index.
    // Only decremented counters 1..127 have neither a table reload
    // nor a transfer. A starting zero becomes -1 (repeat), and both
    // 0 and 128 after decrement must reload, even if bit 7 is clear.
    lbu v1, %lo(ntrlx)(s1)
    sll t5, s1, 2
    addiu v1, v1, -1
    addiu t1, v1, -1
    sltiu t1, t1, 127
    bnez t1, hdma_end
    sb v1, %lo(ntrlx)(s1)

    // Strip the bank from the scaled index before adding it once.
    // TLB refills may clobber a0/t0-t3, so keep t5 live.
    andi t5, t5, 0x1C
    lui t4, %hi(dmapx)
    lbu t7, %lo(dmapx)(s1)
    andi t1, v1, 0x7F
    beqz t1, hdma_new_entry
    addu t5, t4, t5
    andi t0, t7, 0xC3

    // A continuing indirect transfer to M7A-D in modes 2 and 6 has
    // a known length and a live DAS. Do not bypass a table reload.
    bne t0, 0x42, hdma_active
    andi t8, t7, 7
    lbu t6, %lo(bbadx)(s1)
    lw s2, %lo(dastbx)(t5)
    addiu t6, t6, -0x1B
    sltiu t0, t6, 4
    // Other ports use the regular indirect path before changing DAS.
    beqz t0, hdma_active
    sll t6, t6, 1
    addiu t1, s2, 2
    // Only A and C can begin a pair. B and D remain scalar.
    andi t0, t6, 2
    j hdma_following_word
    sh t1, %lo(dastbx + 2)(t5)

hdma_matrix:
    // Two consecutive writes replace one complete M7A-D word. I/O is
    // disabled on the source bus during HDMA, so the first latch and
    // intermediate product cannot be observed. Keep the two reads
    // in order, in v0 and outside delay slots for the TLB handlers.
    MEM_READ8 0(s2)
    move t4, v0
    MEM_READ8 1(s2)
    // Linker-checked signed high half for the paired PPU stores.
    lui t0, %hi(m7a)
    addu t1, t0, t6
    sb t4, %lo(m7a + 1)(t1)
    sb v0, %lo(m7a)(t1)
    sb v0, %lo(m7_old)(t0)
    li t2, 1
    sb t2, %lo(sect_status)(t0)
    sltiu t2, t6, 4
    beqz t2, hdma_end
    addiu s2, s2, 2

    // Only A and B refresh the signed 16 by 8 product.
    lh t1, %lo(m7a)(t0)
    lb t2, %lo(m7a + 2)(t0)
    mult t1, t2
    mflo t1
    b hdma_end
    sw t1, %lo(mpy)(t0)

hdma_new_entry:
    // Only a table reload needs the current direct pointer here.
    // dma_time.S counts the time of reading the counter.
    lw s2, %lo(a2abx)(t5)
#if INTERNAL_CYCLE
    lbu v0, 0(s2)
    nop
#else
    MEM_READ8 0(s2)
#endif
    sb v0, %lo(ntrlx)(s1)
    addiu s2, s2, 1
    sw s2, %lo(a2abx)(t5)
    beqz v0, hdma_disable
    andi t8, t7, 7 // Reloaded counters have zero low bits in v1.
hdma_active:
    lbu t9, unit_lengths(t8)
    andi t0, t7, 0x40
    bnez t0, hdma_indir
    andi t1, v1, 0x7F
    lw s2, %lo(a2abx)(t5)
    addu t0, s2, t9
    b hdma_ready
    sh t0, %lo(a2abx + 2)(t5)

hdma_indir:
    bnez t1, indir_increment
    lw s2, %lo(dastbx)(t5)
    lw s2, %lo(a2abx)(t5)
    MEM_READ16 0(s2)
    addiu t0, s2, 2
    sh t0, %lo(a2abx + 2)(t5)
    lbu t2, %lo(dastbx + 1)(t5)
    sll t2, t2, 16
    or s2, t2, v0
indir_increment:
    addu t1, s2, t9
    // DAS is a 16-bit address; DASB remains the fixed bank across wrap.
    sh t1, %lo(dastbx + 2)(t5)

hdma_ready:
    // Keep the direction bit so reverse HDMA always fails this test.
    andi t0, t7, 0x83
    lbu t6, %lo(bbadx)(s1)
    addiu t0, t0, -2
    sltiu t1, t0, 2
    beqz t1, hdma_generic_ready
    addiu t6, t6, -0x1B
    j hdma_matrix_select
    sltiu t1, t6, 4

.globl hdma_matrix, hdma_generic_ready
hdma_generic_ready:
    andi t3, t7, 0x80
    // Only the generic byte routes consume the mode offset table.
    // The paired affine matrix path already knows its exact two-byte port.
    sll t2, t8, 2
    la t8, transfer_modes
    bnez t3, hio_cpu
    addu t8, t8, t2

hcpu_io:
    // Copy a value from memory to an I/O register
    MEM_READ8 0(s2)
    lbu a0, %lo(bbadx)(s1)
    lbu t0, (t8)
    add a0, a0, t0
    sll t0, a0, 2
    lw t0, write_iomap(t0)
    jalr t0
    move a1, v0

    // Move to the next byte until a unit has been transferred
    addi s2, s2, 1
    addi t9, t9, -1
    bnez t9, hcpu_io
    addi t8, t8, 1
    b hdma_end
    nop

hio_cpu:
    // Copy a value from an I/O register to memory
    lbu a0, %lo(bbadx)(s1)
    lbu t0, (t8)
    add a0, a0, t0
    sll t0, a0, 2
    lw t0, read_iomap(t0)
    jalr t0
    nop
    move a1, v0
    MEM_WRITE8 0(s2)

    // Move to the next byte until a unit has been transferred
    addi s2, s2, 1
    addi t9, t9, -1
    bnez t9, hio_cpu
    addi t8, t8, 1
    b hdma_end
    nop

hdma_disable:
    // Disable an HDMA channel for the rest of the frame
    // The two masks share a 16-byte aligned DMA state record.
    lui t3, %hi(hdma_mask)
    lbu t0, %lo(hdma_mask)(t3)
    lbu t1, %lo(end_mask)(t3)
    li t2, 1
    sll t2, t2, s1 // Variable shifts use only the low five bits.
    or t1, t1, t2
    sb t1, %lo(end_mask)(t3)
    xori t1, t1, 0xFF
    and t0, t0, t1
    sb t0, %lo(hdma_mask)(t3)

hdma_end:
    // Move to the next channel until no more are enabled
    bnez s0, hdma_next
    addiu s1, s1, 1
    andi s1, s1, 0xF
    lui t0, %hi(io_disable)
    jr gp
    sb zero, %lo(io_disable)(t0)


.align 5
write_mdmaen: // a1: value
    // Backup registers and set initial DMA values
    move gp, ra
    sh a1, dma_stack
    andi t8, a1, 0xFF // Mask
    move t9, zero // Index

    // Disable TLB-mapped I/O registers during DMA
    li t0, 0x1
    sb t0, io_disable

dma_next:
    // Check if the current DMA channel is enabled
    andi t0, t8, 0x1
    beqz t0, dma_end
    nop
    lbu t0, dmapx(t9)

    // Get the channel's CPU address step (s2)
    srl t1, t0, 3
    andi t1, t1, 0x3
    lb s2, address_steps(t1)

    // Get the channel's I/O transfer mode (sp)
    andi t1, t0, 0x7
    sll t1, t1, 2
    la sp, transfer_modes
    add sp, sp, t1

    // Select direction and transfer form once per channel.
    b dma_route
    andi t0, t0, 0x9F

cpu_io:
    // Read a value from the CPU address and adjust
    sll t0, t9, 2
    lw a0, a1tbx(t0)
    MEM_READ8 0(a0)
    add a0, a0, s2
    sll t0, t9, 2
    sh a0, a1tbx + 2(t0)

    // Write the value to the I/O address
    lbu a0, bbadx(t9)
    lbu t0, (sp)
    add a0, a0, t0
    sll t0, a0, 2
    lw t0, write_iomap(t0)
    jalr t0
    move a1, v0

    // Move to the next I/O offset in the transfer mode
    andi t0, sp, 0x3
    sub sp, sp, t0
    addi t0, t0, 1
    andi t0, t0, 0x3
    add sp, sp, t0

    // Decrement byte counter and continue until it hits zero
    sll t0, t9, 2
    lui t1, %hi(dastbx+2)
    addu t0, t0, t1
    lhu t1, %lo(dastbx+2)(t0)
    addi t1, t1, -1
    bnez t1, cpu_io
    sh t1, %lo(dastbx+2)(t0)
    b dma_end
    nop

io_cpu:
    // Read a value from the I/O address
    lbu a0, bbadx(t9)
    lbu t0, (sp)
    add a0, a0, t0
    sll t0, a0, 2
    lw t0, read_iomap(t0)
    jalr t0
    nop

    // Move to the next I/O offset in the transfer mode
    andi t0, sp, 0x3
    sub sp, sp, t0
    addi t0, t0, 1
    andi t0, t0, 0x3
    add sp, sp, t0

    // Write the value to the CPU address and adjust
    sll t0, t9, 2
    lw a0, a1tbx(t0)
    move a1, v0
    MEM_WRITE8 0(a0)
    add a0, a0, s2
    sll t0, t9, 2
    sh a0, a1tbx + 2(t0)

    // Decrement byte counter and continue until it hits zero
    sll t0, t9, 2
    lhu t1, dastbx + 2(t0)
    addi t1, t1, -1
    sh t1, dastbx + 2(t0)
    bnez t1, io_cpu
    nop

dma_end:
    // Move to the next channel until no more are enabled
    srl t8, t8, 1
    bnez t8, dma_next
    addi t9, t9, 1
    lhu a1, dma_stack
    sb zero, io_disable
    jr gp
    nop

// Restrict batching to normal WRAM reads and complete four-byte transfer
// cycles. Any other channel keeps the per-byte dispatch and side effects.
.pushsection keep.text.dma_vram, "ax", @progbits
.align 4
dma_route:
    andi t1, t0, 0x80
    bnez t1, io_cpu
    addiu t1, t0, -1
    bnez t1, dma_fixed_entry
    andi t1, t0, 0x1D // OAM: incrementing source, fixed port (modes 0 and 2)
dma_vram:
    lbu t0, bbadx(t9)
    bne t0, 0x18, cpu_io
    sll t0, t9, 2
    lw a0, a1tbx(t0)
    lhu t2, dastbx + 2(t0)
    srl t0, a0, 17
    bne t0, 0x3F, dma_pair_alt_entry // banks 7E and 7F only
    andi t0, a0, 1
    bnez t0, dma_pair_alt_entry // both bytes must share a TLB page
    andi t0, t2, 3
    bnez t0, dma_pair_alt_entry
    sltiu t0, t2, 16 // includes zero (65536 bytes)
    bnez t0, dma_pair_alt_entry
    andi t0, a0, 0xFFFF
    addu t0, t0, t2
    addiu t0, t0, -1
    srl t0, t0, 16
    bnez t0, dma_pair_alt_entry // would read across a source bank boundary
    nop
    lw t0, vram_trans
    bnez t0, dma_pair_alt_entry
    nop
    lbu t0, vram_incl
    bnez t0, dma_pair_alt_entry
    nop
    lbu t0, vram_inch
    bne t0, 1, dma_pair_alt_entry
    lui t1, 0xA404

    // No new RSP copy can be launched during a synchronous DMA channel.
dma_vram_wait:
    lw t0, 0x001C(t1)
    bnez t0, dma_vram_wait
    nop
    sw zero, 0x001C(t1)
    lhu t1, vmadd
dma_vram_pair:
    lbu a1, (a0)
    lbu v0, 1(a0)
    sll t3, t1, 1
    sll t0, v0, 8
    or t0, t0, a1
    sh t0, vram(t3)
    srl t3, t3, 6
    li t0, 0x1F
    sb t0, vram_table(t3)
    addiu t1, t1, 1
    andi t1, t1, 0x7FFF
    addiu a0, a0, 2
    addiu t2, t2, -2
    bnez t2, dma_vram_pair
    addi s5, s5, -RAM_CYCLE * 2

    sh t1, vmadd
    li t2, 0x19
dma_block_done:
    sll t0, t9, 2
    sh a0, a1tbx + 2(t0)
    sh zero, dastbx + 2(t0)
    b dma_end
    move a0, t2
dma_fixed_entry:
    j dma_fixed_route
    andi t1, t0, 0x17 // Allow mode 0 with incrementing or fixed source.
.popsection

write_hdmaen: // a1: value
    // Write to the HDMAEN register. A cleared bit stops its channel at once.
    // The three bytes share a single aligned 16-byte header.
.set push
.set noat
    lui $1, %hi(hdmaen)
    sb a1, %lo(hdmaen)($1)
    lbu t1, %lo(end_mask)($1)
    xori t1, t1, 0xFF
    and t0, a1, t1
    jr ra
    sb t0, %lo(hdma_mask)($1)
    .space 8 // Keep the code that follows at its address
.set pop

// Batch whole low-table pairs, optionally followed by the 32-byte high
// table. Channels that wrap or split a pair stay on the scalar path.
dma_oam:
    .equ port_offset, bbadx - a1tbx
    .equ count_offset, dastbx + 2 - a1tbx
    bnez t1, cpu_io
    lui t3, %hi(a1tbx)
    addiu t3, t3, %lo(a1tbx)
    addu t1, t3, t9
    lbu t1, %lo(port_offset)(t1)
    sll t0, t9, 2
    bne t1, 4, cpu_io
    addu t3, t3, t0
    lhu t2, %lo(count_offset)(t3)
    lw a0, (t3)
    lhu v0, oam_addr
    beqz t2, cpu_io
    andi t0, v0, 0xFE01 // even offset in the low table
    bnez t0, cpu_io
    addu a1, v0, t2 // end, exclusive
    andi t0, t2, 1
    bnez t0, cpu_io
    sltiu t0, a1, 0x201
    bnez t0, 2f
    move t3, a1 // end of paired writes
    bne a1, 0x220, cpu_io
    li t3, 0x200
2:
    srl t0, a0, 17
    // Only WRAM in banks 7E-7F or the 8 KiB system bank mirrors.
    // A channel crossing the end of either region stays scalar.
    andi t1, a0, 0xFFFF
    addu t1, t1, t2
    addiu t1, t1, -1
    beq t0, 0x3F, 3f
    srl t2, t1, 16
    andi t0, t0, 0x20
    bnez t0, cpu_io
    srl t2, t1, 13
3:
    bnez t2, cpu_io
    lui t0, %hi(stat_flags)
    sh a1, oam_addr
    lbu t1, %lo(stat_flags)(t0)
    ori t1, t1, 0x40
    sb t1, %lo(stat_flags)(t0)

    // Keep a0 on the byte being read even at a TLB refill. The low
    // table uses swapped pairs and the high table stores single bytes.
    la t0, oam
    addu t1, t0, t3
    addu t0, t0, v0
    move t2, a1
dma_oam_pair:
    lbu a1, (a0)
    addiu a0, a0, 1
    lbu v0, (a0)
    addiu t0, t0, 2
    sb a1, -1(t0)
    sb v0, -2(t0)
    addiu a0, a0, 1
    bne t0, t1, dma_oam_pair
    addi s5, s5, -RAM_CYCLE * 2
    sb a1, oam_lsb
    bne t2, 0x220, dma_block_done
    li t2, 4
    b dma_oam_byte
    addiu t1, t1, 32

// Pack the byte accessors to keep the DMA code within the USB build's
// memory budget. A1B writes also update the current HDMA address bank.
.macro DMA_REG name, field, shift, mask
.set push
.set noat
read_\name:
    srl t0, a0, \shift
    andi t0, t0, \mask
    lui $1, %hi(\field)
    addu $1, $1, t0
    jr ra
    lbu v0, %lo(\field)($1)
write_\name:
    srl t0, a0, \shift
    andi t0, t0, \mask
.ifc \name,a1bx
    lui $1, %hi(a2abx+1)
    addu $1, $1, t0
    sb a1, %lo(a2abx+1)($1)
.endif
    lui $1, %hi(\field)
    addu $1, $1, t0
    jr ra
    sb a1, %lo(\field)($1)
.set pop
.endm

DMA_REG dmapx,   dmapx,    4, 7
DMA_REG bbadx,   bbadx,    4, 7
DMA_REG a1txl,   a1tbx+3,  2, 0x1C
DMA_REG a1txh,   a1tbx+2,  2, 0x1C
DMA_REG a1bx,    a1tbx+1,  2, 0x1C
DMA_REG dasxl,   dastbx+3, 2, 0x1C
DMA_REG dasxh,   dastbx+2, 2, 0x1C
DMA_REG dasbx,   dastbx+1, 2, 0x1C
DMA_REG a2axl,   a2abx+3,  2, 0x1C
DMA_REG a2axh,   a2abx+2,  2, 0x1C
DMA_REG ntrlx,   ntrlx,    4, 7
DMA_REG unusedx, unusedx,  4, 7

// A synchronous mode-0 transfer to one VRAM port cannot interleave with
// another guest operation. Advancing sources must stay within WRAM. A
// stationary source may also use an ordinary mapped page. Preserve all TLB
// reads (including page refill behavior), guest cycles, per-byte dirty tags,
// the selected port increment, and 15-bit VMADD wrap. One semaphore acquire
// per channel is already used for normal paired VRAM DMA above.
.pushsection keep.data.dma_fixed_vram,"aw",@progbits
.balign 4
dma_fixed_route:
    bnez t1, dma_fixed_fallback
    nop
    lbu t6, bbadx(t9)
    addiu t7, t6, -0x18
    sltiu t6, t7, 2
    beqz t6, dma_fixed_fallback
    sll t1, t9, 2
    lw a0, a1tbx(t1)
    lhu t6, dastbx + 2(t1)
    sltiu t0, t6, 16
    bnez t0, dma_fixed_scalar // includes zero (65536 bytes)
    srl t1, a0, 13
    beqz s2, dma_check_mapped // fixed A-bus address, one page for all reads
    andi t0, a0, 0xFFFF
    addu t1, t0, t6
    addiu t1, t1, -1
    srl t0, a0, 17
    beq t0, 0x3F, dma_fixed_bank_end
    srl t0, t1, 16
    srl t0, a0, 17
    andi t0, t0, 0x20
    bnez t0, dma_fixed_scalar
    srl t0, t1, 13 // normal 8KiB system WRAM mirrors only
dma_fixed_bank_end:
    bnez t0, dma_fixed_scalar
    nop
.globl dma_fixed_trans
dma_fixed_trans:
    lw t0, vram_trans
    bnez t0, dma_fixed_scalar
    nop
    // t7=0 low / 1 high. The increment and byte offset are fixed for this
    // entire synchronous channel. A ROM refill can overwrite t0..t3.
    // a2 may hold the second byte of a CPU MEM_WRITE16 to $420B/$420C.
    // a1 is restored from dma_stack on return. Keep the current
    // VMADD in a1 and remaining length in t6 across the actual byte reads.
    la t1, vram_incl
    addu t1, t1, t7
    lbu t4, (t1)
    xori t5, t7, 1
    lui t1, 0xA404
dma_fixed_wait:
    lw t0, 0x001C(t1)
    bnez t0, dma_fixed_wait
    nop
    sw zero, 0x001C(t1)
    lhu a1, vmadd
dma_fixed_byte:
    lbu v0, (a0)
    sll t3, a1, 1
    addu t0, t3, t5
    sb v0, vram(t0)
    srl t3, t3, 6
    li t0, 0x1F
    sb t0, vram_table(t3)
    addu a1, a1, t4
    andi a1, a1, 0x7FFF
    addu a0, a0, s2
    addiu t6, t6, -1
    bnez t6, dma_fixed_byte
    addi s5, s5, -RAM_CYCLE
    sh a1, vmadd
    addiu t2, t7, 0x18
    j dma_block_done
    nop
dma_fixed_scalar:
    j cpu_io
    nop
dma_fixed_fallback:
    j dma_cgram_route
    andi t1, t0, 0x1D

.popsection
