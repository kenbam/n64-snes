/*
    Part of n64-snes, a fork of sodium64. GNU GPL version 3 or later.

    Hides the sub screen where the SNES doesn't show it. The renderer always draws its layers
    behind those of the main screen. That is right for a sub screen that is added to a black
    backdrop. When the fixed color is chosen, or no part of the main screen takes part, the
    sections get a $212D of 0. Modes 5 and 6 and $2133 bit 3 show both screens side by side,
    so there it stays. Games that never write layers to $212D pay nothing for this. Only with
    8 MB of memory, see src/upper.S. This file comes last, so that the other code stays in place.
*/

#include "defines.h"
#ifndef OLD_MATH
#include "upper/bridge.inc"

.section upper.sub_screen, "awx", @progbits
.set noreorder
.set noat

    CHANGE write_ts, 2
    j sub_ts
    nop
    CHANGE write_setini, 2
    j sub_setini
    nop

// Replaces the first two instructions of a register's handler once the sub screen is used. The first one of the
// upper memory's own handler for $2131 is replaced the same way
.macro LATER place, handler
    .word \place
    j \handler
    nop
.endm

.align 2
later:
    LATER write_cgwsel, sub_cgwsel
    LATER write_tm, sub_tm
    LATER write_bgmode, sub_bgmode
    LATER hook_cgadsub, sub_cgadsub
later_end:

.align 5
sub_ts: // a1: value
    lui t1, %hi(sub_layers)
    lbu t0, %lo(sub_layers)(t1)
    beq t0, a1, 2f
    sb a1, %lo(sub_layers)(t1)
    lw t0, %lo(sub_used)(t1)
    bnez t0, sub_screen
    andi t0, a1, 0x1F
    beqz t0, 2f // $212D is still 0 for the sections
    sw t0, %lo(sub_used)(t1)
    la t0, later
    la t1, later_end
1:
    lw t2, 0(t0)
    lw t3, 4(t0)
    sw t3, 0(t2)
    sw zero, 4(t2)
    cache 0x19, 0(t2)
    cache 0x10, 0(t2)
    cache 0x19, 4(t2)
    cache 0x10, 4(t2)
    addiu t0, t0, 12
    bne t0, t1, 1b
    nop
    b sub_screen
    nop
2:
    jr ra
    nop

// The core does nothing when the value stays the same
.macro HANDLER name, value, handler
\name:
    lui t1, %hi(\value)
    lbu t0, %lo(\value)(t1)
    beq t0, a1, 1f
    move t4, ra
    jal \handler + 8
    addiu t1, t1, %lo(\value)
    b sub_screen
    move ra, t4
1:
    jr ra
    nop
.endm

    HANDLER sub_cgwsel, cgwsel, write_cgwsel
    HANDLER sub_tm, tm, write_tm
    HANDLER sub_cgadsub, cgadsub, write_cgadsub

sub_bgmode:
    move t4, ra
    lui t1, %hi(bg_mode)
    jal write_bgmode + 8
    lbu t1, %lo(bg_mode)(t1)
    b sub_screen
    move ra, t4

.globl sub_screen
sub_screen: // Changes t0 to t2
    lui t1, %hi(bg_mode)
    lbu t0, %lo(bg_mode)(t1)
    andi t0, t0, 0x7
    addiu t0, t0, -5
    sltiu t0, t0, 2
    bnez t0, 1f
    lui t2, %hi(sub_both)
    lbu t0, %lo(sub_both)(t2)
    bnez t0, 1f
    lui t1, %hi(cgwsel)
    lbu t0, %lo(cgwsel)(t1)
    andi t2, t0, 0x2 // Else the fixed color is used
    beqz t2, 2f
    andi t0, t0, 0x30
    li t2, 0x30 // No math anywhere
    beq t0, t2, 2f
    lui t1, %hi(tm)
    lbu t0, %lo(tm)(t1)
    lui t1, %hi(cgadsub)
    lbu t2, %lo(cgadsub)(t1)
    andi t0, t0, 0x1F
    ori t0, t0, 0x20 // The backdrop
    and t0, t0, t2
    beqz t0, 2f
    nop
1:
    lui t2, %hi(sub_layers)
    b 3f
    lbu t2, %lo(sub_layers)(t2)
2:
    move t2, zero
3:
    lui t1, %hi(ts)
    lbu t0, %lo(ts)(t1)
    beq t0, t2, 4f
    li t0, 0x100
    sb t2, %lo(ts)(t1)
    lui t1, %hi(sect_status) // As update_window_frame does
    sh t0, %lo(sect_status)(t1)
4:
    jr ra
    nop

sub_setini: // a1: value
    andi t0, a1, 0x8
    lui t1, %hi(sub_both)
    sb t0, %lo(sub_both)(t1)
    lui t1, %hi(sub_used)
    lw t0, %lo(sub_used)(t1)
    beqz t0, 1f
    move t4, ra
    jal sub_screen
    nop
    move ra, t4
1:
    andi t0, a1, 0x4
    j write_setini + 8
    sll t0, t0, 1

.align 4 // One lui reaches all of them. Words, because the symbol tool wants labels at multiples of 4
sub_used: .word 0
sub_layers: .word 0 // First byte: $212D as the game wrote it
sub_both: .word 0 // First byte
#endif
