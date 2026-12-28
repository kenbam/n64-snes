/*
    Part of n64-snes, a fork of sodium64. GNU GPL version 3 or later.

    Before the first RSP program and on reset: ends a jump that an earlier program left
    behind. After RESET is pressed, saves the cartridge RAM first.
*/

#include "macros.h"

.globl rsp_first_upload
.globl reset_seen

.section keep.text.end_branch, "ax", @progbits
.set noreorder

.align 5
rsp_first_upload: // a0 and a1 as for rsp_upload
    move t4, ra
    jal end_rsp_branch
    nop
    j rsp_upload
    move ra, t4

// The console resets half a second after the button is pressed. The game may be in the
// middle of a save, and half of a new one must not replace a whole old one. So it goes on
// until it has not written for RESET_QUIET pictures, at most for RESET_LONGEST in all.
.equ RESET_QUIET, 8
.equ RESET_LONGEST, 18 // 300 ms at 60 Hz, 360 ms at 50 Hz

.align 4
reset_state: .word 0 // To be saved, pictures without a write, pictures in all
.equ QUIET, 1
.equ ALL, 2

.align 5
reset_seen: // In every interrupt after the button. May change k0 and k1 only
    mfc0 k0, $13 // Cause
    andi k0, k0, 0x400
    beqz k0, reset_return // Not the VI
    nop
    la k0, sram_dirty
    lbu k1, (k0)
    beqz k1, 1f
    nop
    sb zero, (k0)
    la k0, reset_state
    li k1, 1
    sb k1, (k0)
    b 2f
    sb zero, QUIET(k0)
1:  la k0, reset_state
    lbu k1, QUIET(k0)
    addiu k1, k1, 1
    sb k1, QUIET(k0)
    sltiu k1, k1, RESET_QUIET
    beqz k1, reset_save
    nop
2:  lbu k1, ALL(k0)
    addiu k1, k1, 1
    sb k1, ALL(k0)
    sltiu k1, k1, RESET_LONGEST
    beqz k1, reset_save
    nop
    j vi_interrupt
    nop
reset_return:
    eret
    nop

reset_save: // Does not go back to the game
    lbu t0, (k0)
    beqz t0, 3f
    lui t1, 0xA460 // PI register upper address
1:  lw t2, 0x0010(t1) // PI_STATUS
    andi t2, t2, 0x3
    bnez t2, 1b
    nop
    la t2, sram
    sw t2, 0x0000(t1) // PI_DRAM_ADDR
    li t2, 0x08000000 // Cart SRAM
    sw t2, 0x0004(t1) // PI_CART_ADDR
    li t2, 0x00007FFF // 32KB size
    sw t2, 0x0008(t1) // PI_RD_LEN
2:  lw t2, 0x0010(t1)
    andi t2, t2, 0x1 // DMA busy
    bnez t2, 2b
    nop

3:  // Stop the RSP and prepare the RDP for reset
    li t0, 0x00000002 // Set halt
    sw t0, 0xA4040010 // SP_STATUS
    li t0, 0x00000001 // Use RDRAM
    sw t0, 0xA410000C // DP_STATUS
    jal end_rsp_branch
    nop
4:  b 4b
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
