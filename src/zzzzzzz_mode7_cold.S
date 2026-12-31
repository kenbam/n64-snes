// Their places in menu.S, vram_copy.S and ppu.S are taken by our code
#include "defines.h"
.section .data
.balign 32
#include "m7_dirty.inc"
.balign 32
#include "hdma_matrix.inc"
.set noreorder

// From vram_copy.S: the gap before the SNES's memory has no room for it.
// Only look ahead when the next channel is enabled. Both sources
// retain their own bank, individual byte reads and DAS wrap. A reload,
// direction change or nonconsecutive port returns to the scalar handler.
.balign 32
.globl hdma_following_word
hdma_following_word:
    bnez t0, 1f
    andi t0, s0, 1
    beqz t0, 1f
    nop
    lbu t0, %lo(hdma_mode_link + 1)(s1)
    lbu t1, %lo(hdma_port_link + 1)(s1)
    xori t0, t0, 0x42
    bnez t0, 1f
    addiu t1, t1, -0x1C
    sll t1, t1, 1
    bne t1, t6, 1f
    lbu t7, %lo(hdma_line_link + 1)(s1)
    sltiu t1, t7, 0x82
    bnez t1, 1f
    addiu t7, t7, -1

    // Commit A or C, then let B or D publish the latch and dirty bit.
    // A's transient product cannot be read with I/O disabled. B computes
    // the final product. Neither C nor D updates it.
    lbu v0, 0(s2)
    addi s5, s5, -RAM_CYCLE
    move t4, v0
    lbu v0, 1(s2)
    addi s5, s5, -RAM_CYCLE
    lui t0, %hi(m7a)
    addu t0, t0, t6
    sb t4, %lo(m7a + 1)(t0)
    sb v0, %lo(m7a)(t0)
    sb t7, %lo(hdma_line_link + 1)(s1)
    lw s2, %lo(hdma_indirect_link + 4)(t5)
    srl s0, s0, 1
    addiu t1, s2, 2
    sh t1, %lo(hdma_indirect_link + 6)(t5)
    addiu s1, s1, 1
    addiu t6, t6, 2
1:
    j hdma_matrix
    nop

// Only the first look at a busy RSP may prepare Mode 7 rows, later ones
// come back to rsp_poll_again. Both may change only t0 and t6.
.balign 32
.globl m7_try_stage
m7_try_stage:
    // One ordinary moving run. A static owner, valid history or second
    // interval takes the original path. m7_span and m7_cached are adjacent.
    lw t6, m7_affine
    beqz t6, 1f
    nop
    ld t6, m7_span
    bnez t6, 1f
    nop
    lw t6, m7_flip
    bnez t6, 1f
    nop
    xori t6, t5, 4 // Keep, m7_save stores it
    j m7_save
    li t0, -2
.globl rsp_poll_again
rsp_poll_again:
.globl hook_wait_again
hook_wait_again: // The same as hook_wait
    lw t0, 0xA4040010 // SP_STATUS
    andi t0, t0, 1 // Halt
    bnez t0, 2f
1:  xori t6, t5, 4
    j rsp_wait_retry
    nop
2:  j rsp_retired
    nop

.balign 8
.globl m7_phase, m7_released, m7_pre_io
// 0: idle. Negative: the CPU prepares rows, until the last look at the RSP.
// 2: rejected. 1 + 4*k: ready, with k rows drawn by the CPU.
m7_phase: .word 0
m7_released: .word 0
m7_pre_io: .space 16
