// SPDX-License-Identifier: GPL-3.0-or-later
#include "defines.h"
// This helper is entered only after the existing positive-A, B=C=0,
// tile-zero exterior scale path has derived a constant vertical sample.
// a2==0 proves y outside the map for the entire row. Character zero still
// uses the original low three x/y bits, even for signed/outside x.
// Keep the old map path byte-identical and preserve its register contract.
.pushsection keep.data.zzzz_m7_exterior,"aw",@progbits
.align 3
.set noreorder
.globl m7_row_select,m7_exterior_pixels
m7_row_select:
    move t6, s7
    beqz a2, m7_exterior_pixels
    addiu t7, t6, 256
    j m7_pixels
    nop
m7_exterior_pixels:
    li t2, 2
m7_exterior_half:
    .rept 4
    srl t1, t0, 7
    andi t1, t1, 14
    addu t1, t1, a1
    lbu t3, 0(t1)
    addu t0, t0, t5
    dsll v1, v1, 8
    or v1, v1, t3
    .endr
    addiu t2, t2, -1
    bnez t2, m7_exterior_half
    nop
    sd v1, 0(t6)
    addiu t6, t6, 8
    bne t6, t7, m7_exterior_pixels
    nop
    j m7_next
    nop
.popsection
