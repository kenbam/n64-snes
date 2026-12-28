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
    lui t0, %hi(skip_idle)
    lw t0, %lo(skip_idle)(t0)
    beqz t0, 2f
    lui t0, %hi(skipped_set)
    lbu t0, %lo(skipped_set)(t0)
    bnez t0, 2f
    nop
    j skip_reset
    move t0, zero
2:
    jal 1f
    nop
    lui t0, %hi(call_result)
    j skip_reset
    lw t0, %lo(call_result)(t0)
1:
    CALL skip_submit

.align 5
skip_ready: // t5: queue. Goes back with t0: 2 while the frame has to wait
    lui t0, %hi(skip_idle)
    lw t0, %lo(skip_idle)(t0)
    bnez t0, 1f
    lui t0, %hi(skip_asked)
    lw t1, %lo(skip_asked)(t0)
    bnez t1, 1f
    li t1, 1
    sw t1, %lo(skip_asked)(t0)
    jal 2f
    move t0, t5
1:
#ifdef SODIUM64_LAB
    mfc0 t2, $9
#endif
    // While pictures are skipped, the finished one goes to the screen first. But a game that is behind doesn't wait for it
3:  lui t0, %hi(frame_count)
    lbu t0, %lo(frame_count)(t0)
    lui t1, %hi(skip_pending)
    lw t1, %lo(skip_pending)(t1)
    beqz t1, 4f
    lui t1, %hi(skip_due)
    beqz t0, 4f
    lw t1, %lo(skip_due)(t1)
    lui t3, %hi(skip_vis)
    lw t3, %lo(skip_vis)(t3)
    subu t1, t3, t1
    bltz t1, 3b
    nop
4:
#ifdef SODIUM64_LAB
    j lab_waited
    nop
#else
    j frame_wait + 8
    nop
#endif
2:
    CALL skip_look

.align 5
skip_show: // In the VI interrupt. May change k0 and k1 only
    lui k1, %hi(skip_vis)
    lw k0, %lo(skip_vis)(k1)
    addiu k0, k0, 1
    sw k0, %lo(skip_vis)(k1)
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
