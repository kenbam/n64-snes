/*
    Part of n64-snes, a fork of sodium64. GNU GPL version 3 or later.

    ENVX, the current volume of a voice. A sound program reads it to see whether the
    voice still plays. OUTX and ENDX still return what was written last.
*/

#include "macros.h"

.globl read_voice_state

.section keep.data.voice_state, "aw", @progbits
.set noreorder

.align 5
read_voice_state: // t0: DSP register - v0: value. Changes nothing but $1, t0 and v0
    andi v0, t0, 0xF
    xori v0, v0, 0x8 // VxENVX
    beqz v0, read_envelope
    srl v0, t0, 4 // Voice
    lbu v0, dsp_regs(t0)
    jr ra
    nop

read_envelope:
    // The envelope of a voice that ended is not cleared
.set noat
    lui $1, %hi(enabled)
    lbu $1, %lo(enabled)($1)
    srlv v0, $1, v0
.set at
    andi v0, v0, 1
    beqz v0, silent
    andi t0, t0, 0x70
    lhu v0, envelopes(t0)
    srl v0, v0, 4 // 11 bits to 7
silent:
    jr ra
    nop
