// SPDX-License-Identifier: GPL-3.0-or-later
#include "defines.h"
// Only a2=0 proves a wholly exterior Y row. Scratch: M7_TMP in defines.h.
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
    j m7_exterior_setup
    lui a3, M7_TMP >> 16
.globl m7_exterior_output
m7_exterior_output:
    move t6, s7
    sd t1, 64(a3)
    addiu t7, t6, 256
    sll t5, t5, 3
    // Every lane sum is in [96,158]. Its top bit selects the next texel.
    // a2 is zero on entry to this path and restored before returning.
    lui a2, 0x8080
    ori a2, a2, 0x8080
    dsll32 t1, a2, 0
    dsrl32 a2, t1, 0
    or a2, a2, t1
3:
    srl t1, t0, 5
    andi t1, t1, 56
    addu t1, t1, a3
    srl t3, t0, 3
    andi t3, t3, 31
    ld t2, 0(t1)
    ld v1, 8(t1)
    dsll t1, t3, 8
    or t3, t3, t1
    dsll t1, t3, 16
    or t3, t3, t1
    dsll32 t1, t3, 0
    or t3, t3, t1
    daddu t3, t3, v0
    and t3, t3, a2
    dsrl t3, t3, 7
    dsll t1, t3, 8
    dsubu t3, t1, t3
    xor v1, v1, t2
    and v1, v1, t3
    xor v1, v1, t2
    sd v1, 0(t6)
    addiu t6, t6, 8
    bne t6, t7, 3b
    addu t0, t0, t5
    move a2, zero
    j m7_next
    sra t5, t5, 3

.popsection
