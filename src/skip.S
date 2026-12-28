/*
    Part of n64-snes, a fork of sodium64. GNU GPL version 3 or later.

    Connects src/math/skip.c, see there.
*/

#include "defines.h"
#if !defined(OLD_MATH) && !defined(ALL_PICTURES)
#include "upper/bridge.inc"

.section upper.skip, "awx", @progbits
.set noreorder
.set noat

    CHANGE hook_skip, 2
    j skip_decide
    nop
    CHANGE hook_rate, 2 // For the menu's frame rate
    lui t2, %hi(skip_extra)
    lbu t2, %lo(skip_extra + 3)(t2)
    CHANGE frame_wait, 2
    j skip_ready
    nop
    CHANGE check_frame, 2
    j skip_show
    nop

.align 5
skip_decide:
    jal 1f
    nop
    lui t0, %hi(call_result)
    j skip_reset
    lw t0, %lo(call_result)(t0)
1:
    CALL skip_submit

.align 5
skip_ready: // t5: queue. Goes back with t0: 2 while the frame has to wait
    lui t0, %hi(skip_asked)
    lw t1, %lo(skip_asked)(t0)
    bnez t1, 1f
    li t1, 1
    sw t1, %lo(skip_asked)(t0)
    jal 2f
    move t0, t5
1:
    lui t0, %hi(skip_pending)
    lw t0, %lo(skip_pending)(t0)
    lui t1, %hi(frame_count)
    lbu t1, %lo(frame_count)(t1)
    addu t0, t0, t1
    sltiu t1, t0, 3
    bnez t1, 3f
    nop
    li t0, 2
3:  j frame_wait + 8
    nop
2:
    CALL skip_look

.align 5
skip_show: // In the VI interrupt. May change k0 and k1 only
    lui k1, %hi(skipped_set)
    lbu k0, %lo(skipped_set)(k1)
    bnez k0, 1f
    lui k0, %hi(framebuffer)
    lw k0, %lo(framebuffer)(k0)
    srl k0, k0, 15
    andi k0, k0, 0xC
    lui k1, %hi(skip_times)
    addu k1, k1, k0
    lw k0, %lo(skip_times)(k1)
    addiu k0, k0, -1
    bgtz k0, 2f
    sw k0, %lo(skip_times)(k1)
    j next_picture
    nop
2:
    j input_update
    nop
1:
    j check_frame + 8
    addiu k1, k1, %lo(skipped_set)
#endif
