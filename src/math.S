/*
    Part of n64-snes, a fork of sodium64. GNU GPL version 3 or later.

    Connects src/math/color_math.c. Frames with color math on layers leave out the
    core's own steps for single cases of it. These changes are only made with 8 MB of
    memory, see src/upper.S. OLD_MATH=1 builds without this.
*/

#include "defines.h"
#ifndef OLD_MATH
#include "upper/bridge.inc"

.section upper.math, "awx", @progbits
.set noreorder
.set noat

    CHANGE half_finish, 2 // After the core has tried its own steps
    j math_first
    nop
    CHANGE close_last, 1
    jal math_last_mode
    CHANGE half_install, 2
    j math_half_install
    nop
    CHANGE write_cgadsub, 2
    j math_cgadsub
    nop
    CHANGE black_frame, 2
    j math_black_frame
    nop

.macro SKIP_IF_NOT target // Changes $1
    lui $1, %hi(math_frame)
    lw $1, %lo(math_frame)($1)
    beqz $1, \target
    nop
.endm

.align 5
math_first: // t5: queue, v1: 0 if the core has no step of its own
    lui t0, %hi(math_frame)
    bnez v1, 1f
    sw zero, %lo(math_frame)(t0)
    // Most frames are done here. If the last section has mode 5 to 7, nothing is needed
    lui t0, %hi(last_mode)
    lw t0, %lo(last_mode)(t0)
    andi t0, t0, 0xF
    addiu t0, t0, -5
    sltiu t0, t0, 3
    bnez t0, 1f
    lui t0, %hi(math_seen)
    lw t0, %lo(math_seen)(t0)
    bnez t0, 3f
    addu t0, t6, t5 // Colors changed within the picture need it too. 1: there were none, see prepare_palette
    lw t0, %lo(pal_epoch_flags)(t0)
    addiu t0, t0, -1
    beqz t0, 1f
    nop
3:
    lui $1, %hi(return)
    sw ra, %lo(return)($1)
    jal submitted_height
    nop
    move t0, t5
    jal 2f
    addiu t1, t2, -1 // End of the last section
    lui $1, %hi(return)
    lw ra, %lo(return)($1)
1:
    j palette_lease_finish // As half_finish does, t6 is still from palette_ready
    addu t2, t6, t5
2:
    CALL math_look

.align 5
math_last_mode: // a0: line. $2105 may have changed since the last section began, so its own mode counts
    lui t0, %hi(section_ptr)
    lw t0, %lo(section_ptr)(t0)
    lbu t0, 61 - SECTION_SIZE(t0)
    lui t1, %hi(last_mode)
    j make_section
    sw t0, %lo(last_mode)(t1)

.align 5
math_cgadsub: // a1: value. Color math counts as used from the first layer that is chosen for it
    andi t0, a1, 0x3F
    beqz t0, 1f
    lui t1, %hi(math_seen)
    sw t0, %lo(math_seen)(t1)
1:
    lui t1, %hi(cgadsub)
    j write_cgadsub + 8
    addiu t1, t1, %lo(cgadsub)

.align 5
math_half_install:
    SKIP_IF_NOT 1f
    lui t3, 0xA400
    sw zero, LAYER_CHART+140(t3) // As half_install does
    li t0, 0x800
    lui t1, 0xA430
    jal clip_submit // Puts the layer chart back
    sw t0, 0(t1)
    j update_menu
    nop
1:
    lui t3, 0xA400
    j half_install + 8
    lw t0, LAYER_CHART+140(t3)

.align 5
math_black_frame:
    SKIP_IF_NOT 1f
    j hires_frame
    nop
1:
    lui t2, %hi(black_used)
    j black_frame + 8
    lbu t2, %lo(black_used)(t2)

.align 2
return: .word 0
math_seen: .word 0
last_mode: .word 0
#endif
