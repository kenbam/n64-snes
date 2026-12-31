#include "macros.h"

.set noreorder
.globl dma_pair_mapped

// Additional mode-1 paired VRAM route. Keep the existing direct WRAM fast
// path untouched. A source entirely in one normal mapped/ROM 8KiB page
// permits two ordered byte reads even at a ROM TLB refill. The refill handler
// preserves t4-t7, but may replace a0 with BadVAddr and clobber t0-t3; read
// both bytes into v0 and advance a0 after each read, retaining the first byte
// and loop state only in preserved scratch registers. No direct ROM copy.
.pushsection keep.data.dma_pair_mapped,"aw",@progbits
.balign 4
dma_pair_mapped:
    sll t0, t9, 2
    lw a0, a1tbx(t0)
    lhu t6, dastbx + 2(t0)
    sltiu t0, t6, 16
    bnez t0, dma_pair_mapped_scalar
    andi t0, t6, 1
    bnez t0, dma_pair_mapped_scalar
    andi t0, a0, 0x1FFF
    addu t0, t0, t6
    addiu t0, t0, -1
    srl t0, t0, 13
    bnez t0, dma_pair_mapped_scalar
    srl t1, a0, 13
// Entry from the fixed-source path uses the same page admission rule.
// s2 is zero only for a stationary source, one for the paired route.
.globl dma_check_mapped
dma_check_mapped:
    sll t1, t1, 2
    lw t0, memory_map(t1)
    // Raw ROM cartridge addresses use 0x1xxxxxxx. Mapped RAM or cached ROM
    // uses a valid EntryLo0 (bit 1); I/O, SRAM and unmapped cases are excluded.
    srl t1, t0, 28
    beq t1, 1, dma_pair_mapped_addr
    andi t0, t0, 2
    beqz t0, dma_pair_mapped_scalar
    nop
dma_pair_mapped_addr:
    beqz s2, dma_fixed_trans
    lui t0, %hi(vram_trans)
    lw t0, %lo(vram_trans)(t0)
    bnez t0, dma_pair_mapped_scalar
    lui t0, %hi(vram_incl)
    lbu t0, %lo(vram_incl)(t0)
    bnez t0, dma_pair_mapped_scalar
    nop
    lbu t0, vram_inch
    bne t0, 1, dma_pair_mapped_scalar
    lui t1, 0xA404
    // Same synchronous copy-completion ownership as the existing paired
    // route. No guest execution or new frame submit can interleave.
dma_pair_mapped_wait:
    lw t0, 0x001C(t1)
    bnez t0, dma_pair_mapped_wait
    nop
    sw zero, 0x001C(t1)
    lhu t5, vmadd
dma_pair_mapped_loop:
    lbu v0, (a0)
    move t4, v0
    addiu a0, a0, 1
    lbu v0, (a0)
    addiu a0, a0, 1
    sll t3, t5, 1
    sll t0, v0, 8
    or t0, t0, t4
    sh t0, vram(t3)
    srl t3, t3, 6
    li t0, 0x1F
    sb t0, vram_table(t3)
    addiu t5, t5, 1
    andi t5, t5, 0x7FFF
    addiu t6, t6, -2
    bnez t6, dma_pair_mapped_loop
    addi s5, s5, -RAM_CYCLE * 2
    sh t5, vmadd
    li t2, 0x19
    j dma_block_done
    nop
dma_pair_mapped_scalar:
    j cpu_io
    nop
.popsection
