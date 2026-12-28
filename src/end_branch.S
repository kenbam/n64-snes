/*
    Part of n64-snes, a fork of sodium64. GNU GPL version 3 or later.

    Before the first RSP program and on reset: ends a jump that an earlier program left
    behind.
*/

#include "macros.h"

.globl rsp_first_upload
.globl reset_wait

.section keep.text.end_branch, "ax", @progbits
.set noreorder

.align 5
rsp_first_upload: // a0 and a1 as for rsp_upload
    move t4, ra
    jal end_rsp_branch
    nop
    j rsp_upload
    move ra, t4

reset_wait:
    jal end_rsp_branch
    nop
1:  b 1b
    nop

end_rsp_branch:
    // If the CPU stopped the RSP between a branch and its delay slot, the next program
    // jumps to the old target when it starts. A program of nothing but break takes that
    // jump. Whatever ran before this core may have been stopped like that.
    lui t0, 0xA404
    li t1, 0x2 // Set halt
    sw t1, 0x0010(t0) // SP_STATUS
    li t2, 0x10000
1:  lw t1, 0x0018(t0) // SP_DMA_BUSY
    beqz t1, 2f
    addiu t2, t2, -1
    bnez t2, 1b
    nop
2:  li t1, 0xA4001000 // IMEM
    li t2, 0xA4002000
    li t3, 0x0000000D // break
3:  sw t3, 0(t1)
    addiu t1, t1, 4
    bne t1, t2, 3b
    nop
    lui t3, 0xA408
    sw zero, 0(t3) // SP_PC
    li t1, 0x85 // Clear halt and broke, no interrupt at break
    sw t1, 0x0010(t0)
    mfc0 t2, $9 // Count
4:  mfc0 t1, $9
    subu t1, t1, t2
    sltiu t1, t1, 1000
    bnez t1, 4b
    nop
    li t1, 0x6 // Clear broke, set halt
    sw t1, 0x0010(t0)
    jr ra
    sw zero, 0(t3)
