/*
    Part of n64-snes, a fork of sodium64. GNU GPL version 3 or later.

    Modes 5 and 6. The RSP has no room for their tiles beside the normal ones, so
    frames with these modes load rsp_hires.S into the place of the Mode 7 renderer.
    A frame that also has Mode 7 keeps the simple picture: half of each tile.
*/

#include "macros.h"

.globl write_mode
.globl hires_frame

.section keep.data.hires, "aw", @progbits
.set noreorder

.align 5
write_mode: // a1: value
    // Remember that this game uses mode 5 or 6
    andi t0, a1, 0x7
    addiu t0, t0, -5
    sltiu t0, t0, 2
    beqz t0, 1f
    lui t1, %hi(hires_used)
    sb t0, %lo(hires_used)(t1)
1:
    j write_bgmode
    nop

.align 5
hires_frame: // t5: queue, keeps t0 and t1, returns the height in t2. The RSP is halted
    lui t2, %hi(hires_used)
    lbu t2, %lo(hires_used)(t2)
    bnez t2, 1f
    lui t3, %hi(saved)
    j submitted_height
    nop
1:
    addiu t3, t3, %lo(saved)
    sw t0, 0(t3)
    sw t1, 4(t3)
    sw ra, 8(t3)
    jal submitted_height
    nop

    // Look for modes 5, 6 and 7 in the frame's sections
    lw t7, sect_queues(t5)
    addiu ra, t2, -1 // End of the last section
    move t1, zero
scan:
    lbu t0, 61(t7)
    lbu t3, 63(t7)
    andi t0, t0, 0xF
    .set push
    .set noat
    li $1, 1
    sllv t0, $1, t0
    .set pop
    or t1, t1, t0
    bne t3, ra, scan
    addiu t7, t7, SECTION_SIZE

    lui t3, 0xA400 // DMEM
    andi t0, t1, 0x60
    beqz t0, simple
    andi t0, t1, 0x80
    bnez t0, simple
    nop

    // Load the version for these modes with the first token of the layer chart
    la t0, hires_slot
    sw t0, OVERLAY_MODE7_SRC(t3)
    li t0, 0x40058008
    li t1, 0x81458248
    li t7, 0x83000000
    sw t0, LAYER_CHART + 0x50(t3)
    sw t1, LAYER_CHART + 0x54(t3)
    sw t7, LAYER_CHART + 0x58(t3)
    li t0, 0x40800881
    li t1, 0x82488300
    b done
    nop

simple:
    la t1, hires_slot
    lw t0, OVERLAY_MODE7_SRC(t3)
    bne t0, t1, 1f
    nop
    la t0, rsp_mode7_text_start + 0x3A8
    sw t0, OVERLAY_MODE7_SRC(t3)
1:
    li t0, 0x05800881
    li t1, 0x45824883
    sw t0, LAYER_CHART + 0x50(t3)
    sw t1, LAYER_CHART + 0x54(t3)
    sw zero, LAYER_CHART + 0x58(t3)
    li t0, 0x80088182
    li t1, 0x48830000
done:
    sw t0, LAYER_CHART + 0x60(t3)
    sw t1, LAYER_CHART + 0x64(t3)

    lui t3, %hi(saved)
    addiu t3, t3, %lo(saved)
    lw t0, 0(t3)
    lw t1, 4(t3)
    lw ra, 8(t3)
    jr ra
    nop

.set hires_slot, rsp_mode7_text_start + 1936 // See the Makefile

.align 2
saved: .word 0, 0, 0
hires_used: .byte 0
