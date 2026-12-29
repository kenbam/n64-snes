// SPDX-License-Identifier: GPL-3.0-or-later
#include "defines.h"
// Only a2=0 proves a wholly exterior Y row. Scratch: M7_TMP in defines.h.
.pushsection keep.data.zzzzzz_m7_gather,"aw",@progbits
.align 3
.set noreorder
.globl m7_exterior_setup
m7_exterior_setup:
    // Gather two copies of the eight arbitrary CI8 texels.
    ori a3, a3, M7_TMP & 65535
    move t1, a1
    addiu t2, a1, 16
    move t3, a3
1:
    lbu v1, 0(t1)
    addiu t1, t1, 2
    sb v1, 80(t3)
    sb v1, 88(t3)
    bne t1, t2, 1b
    addiu t3, t3, 1
    // x = 256*n + 8*q + r. For lane j the integer index before wrapping is
    // n + floor((r+j*A)/256) + (q + ((r+j*A)>>3 & 31) >= 32).
    // r remains constant across every 8-pixel group.
    move t6, a3
    andi t1, t0, 7
    addiu t7, a3, 8
    move v0, zero
2:
    srl t2, t1, 8
    andi t2, t2, 7
    addu t2, t2, a3
    srl t3, t1, 3
    andi t3, t3, 31
    ori t3, t3, 96
    dsll v0, v0, 8
    or v0, v0, t3
    .irp k,0,2,4,6
    lbu v1, 80+\k(t2)
    lbu t3, 81+\k(t2)
    sb v1, (8*\k)(t6)
    sb t3, (8*\k+8)(t6)
    .endr
    addiu t6, t6, 1
    bne t6, t7, 2b
    addu t1, t1, t5
    j m7_exterior_output
    ld t1, 0(a3)
.popsection
