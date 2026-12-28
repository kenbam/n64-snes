/*
    Part of n64-snes, a fork of sodium64. GNU GPL version 3 or later.

    Bits 6 and 7 of $2130 make the main screen black before the color math. When both
    are set, all of it is black, and what remains is the sub screen or the fixed color
    where they are added. The sections of a finished frame are changed to draw that.
    Black inside or outside of the color window needs a last step of the renderer,
    rsp_black.S. It cannot be loaded in a frame that needs another version for Mode 5,
    6 or 7, or that the core draws in a shorter way. There the window is ignored.
*/

#include "macros.h"

.globl black_used
.globl write_color_select
.globl black_frame

.section keep.data.black, "aw", @progbits
.set noreorder

.align 5
write_color_select: // a1: value
    // Remember that this game makes the screen black
    andi t0, a1, 0xC0
    beqz t0, 1f
    lui t1, %hi(black_used)
    li t0, 1
    sb t0, %lo(black_used)(t1)
1:
    j write_cgwsel
    nop

.align 5
black_frame: // t5: queue, keeps t0 and t1. The RSP is halted. Goes on to hires_frame
    lui t2, %hi(black_used)
    lbu t2, %lo(black_used)(t2)
    bnez t2, 1f
    lui t3, %hi(saved)
    j hires_frame
    nop
1:
    addiu t3, t3, %lo(saved)
    sw t0, 0(t3)
    sw t1, 4(t3)
    sw ra, 8(t3)
    jal submitted_height
    nop
    lw t7, sect_queues(t5)
    addiu ra, t2, -1 // End of the last section
    sb zero, windowed
    sb zero, special
next:
    lbu t0, 61(t7) // Mode
    andi t0, t0, 0xF
    addiu t0, t0, -5
    sltiu t0, t0, 3
    beqz t0, 1f
    lui t1, %hi(special)
    sb t0, %lo(special)(t1)
1:
    lbu t0, 55(t7) // CGWSEL
    andi t1, t0, 0xC0
    beqz t1, 1f
    addiu t3, t1, -0xC0
    beqz t3, 1f
    lui t2, %hi(windowed)
    sb t1, %lo(windowed)(t2)
1:
    bnez t3, skip
    lbu t1, 56(t7) // CGADSUB

    // Nothing is added to black without color math, and subtracting leaves it black
    andi t2, t0, 0x30
    beq t2, 0x30, all_black
    andi t2, t1, 0x80
    bnez t2, all_black
    lbu t3, 58(t7) // TM
    andi t3, t3, 0x1F
    ori t3, t3, 0x20 // Only the backdrop and layers on the main screen take part
    and t2, t1, t3
    beqz t2, all_black
    andi t2, t0, 0x2
    beqz t2, black_and_fixed
    lbu t2, 57(t7) // TS

    // The sub screen takes the place of the main screen, in front of the fixed color
    lbu t3, 59(t7) // TSW
    sb t2, 58(t7) // TM
    sb t3, 60(t7) // TMW
    lhu t2, 38(t7) // Fixed color
    sh t2, 40(t7) // Main color
    b clear_math
    sb zero, 57(t7)

black_and_fixed:
    // Black with the fixed color added where the color window allows it
    sb zero, 57(t7)
    sb zero, 58(t7)
    sh zero, 40(t7)
    li t2, 0x20
    b skip
    sb t2, 56(t7)

all_black:
    sb zero, 57(t7)
    sb zero, 58(t7)
    sh zero, 40(t7)
clear_math:
    sb zero, 55(t7)
    sb zero, 56(t7)
skip:
    lbu t3, 63(t7) // Last line
    bne t3, ra, next
    addiu t7, t7, SECTION_SIZE

    // Load the last step with a token behind the layers of modes 0 to 4
    lui t3, 0xA400 // DMEM
    lw t0, OVERLAY_MODE7_SRC(t3)
    la t1, rsp_mode7_text_start + 0x3A8
    la t2, black_slot
    // Another chart than the usual one here: the core draws this frame in a shorter way
    lbu t7, LAYER_CHART + 0x88(t3)
    bne t7, 0x83, without
    nop
    lbu t7, windowed
    beqz t7, without
    nop
    lbu t7, special
    bnez t7, without
    nop
    beq t0, t1, with
    nop
    bne t0, t2, set
    nop
with:
    sw t2, OVERLAY_MODE7_SRC(t3)
    li t0, 1
    sb t0, tokens
    lui t0, 0x4000
    sw t0, LAYER_CHART + 0x0C(t3)
    sw t0, LAYER_CHART + 0x28(t3)
    sw t0, LAYER_CHART + 0x38(t3)
    sw t0, LAYER_CHART + 0x48(t3)
    li t0, 0x48834000
    li t1, 0x83464000
    b charts
    nop
without:
    lbu t7, tokens
    bne t0, t2, 1f
    nop
    sw t1, OVERLAY_MODE7_SRC(t3)
1:
    beqz t7, set
    nop
    sb zero, tokens
    sw zero, LAYER_CHART + 0x0C(t3)
    sw zero, LAYER_CHART + 0x28(t3)
    sw zero, LAYER_CHART + 0x38(t3)
    sw zero, LAYER_CHART + 0x48(t3)
    li t0, 0x48830000
    li t1, 0x83460000
charts:
    sw t0, LAYER_CHART + 0x18(t3)
    lbu t0, LAYER_CHART + 0x88(t3)
    bne t0, 0x83, set
    nop
    sw t1, LAYER_CHART + 0x88(t3)
set:
    lui t3, %hi(saved)
    addiu t3, t3, %lo(saved)
    lw t0, 0(t3)
    lw t1, 4(t3)
    lw ra, 8(t3)
    j hires_frame
    nop

.set black_slot, rsp_mode7_text_start + 2936 // See the Makefile

.align 2
saved: .word 0, 0, 0
black_used: .byte 0
windowed: .byte 0 // A section has black inside or outside of the color window
special: .byte 0 // A section has mode 5, 6 or 7
tokens: .byte 0 // The layer chart has the tokens
