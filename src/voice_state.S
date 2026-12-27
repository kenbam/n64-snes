/*
    Part of n64-snes, a fork of sodium64. GNU GPL version 3 or later.

    What a sound program reads about the voices: ENVX is the current volume, OUTX the
    last sample, and ENDX has a bit for each voice that reached the end of its sound.
    ENVX and OUTX are only calculated for a read. OUTX has no interpolation, like the
    mixer. A voice that is silent stops, so it sets no more bits in ENDX.
*/

#include "macros.h"

.globl read_voice_state
.globl voice_at_end
.globl start_voices
.globl clear_endx
.globl attack_step
.globl write_gain

.equ NON, 0x3D
.equ ENDX, 0x7C

.section keep.data.voice_state, "aw", @progbits
.set noreorder

.align 5
read_voice_state: // t0: DSP register - v0: value. Changes nothing but $1, t0, v0, HI and LO
    andi v0, t0, 0xE
    xori v0, v0, 0x8 // VxENVX and VxOUTX
    beqz v0, read_voice
    srl v0, t0, 4 // Voice
    lbu v0, dsp_regs(t0)
    jr ra
    nop

read_voice:
    // The envelope of a voice that ended is not cleared
.set noat
    lui $1, %hi(enabled)
    lbu $1, %lo(enabled)($1)
    srlv $1, $1, v0
    andi $1, $1, 1
    beqz $1, silent
    andi $1, t0, 1
    bnez $1, read_sample
.set at
    andi t0, t0, 0x70
    lhu v0, envelopes(t0)
    jr ra
    srl v0, v0, 4 // 11 bits to 7
silent:
    jr ra
    move v0, zero

read_sample: // v0: voice, t0: offset
    // Find the sample that the mixer used last
    sd t1, saved_t1
    lbu t1, dsp_regs + NON
    srlv t1, t1, v0
    andi t1, t1, 1
    bnez t1, read_noise
    nop
    lhu t1, counters(t0)
    srl t1, t1, 11
    andi t1, t1, 6
    subu t1, t0, t1
    lh t1, cur_samples + 6(t1)
multiply:
    // 15 bits times 11 bits, the upper 8 of 26
    lhu v0, envelopes(t0)
    mult t1, v0
    ld t1, saved_t1
    mflo v0
    sra v0, v0, 18
    jr ra
    andi v0, v0, 0xFF
read_noise:
    lh t1, noise_sample
    sll t1, t1, 17
    b multiply
    sra t1, t1, 17

.align 3
saved_t1: .dword 0

.align 5
voice_at_end: // t3: loop flag, t6: voice. From decode_chunk
    li t0, 1
    sllv t0, t0, t6
    lbu t1, dsp_regs + ENDX
    or t0, t0, t1
    sb t0, dsp_regs + ENDX
    beqz t3, 1f
    nop
    j voice_loops
    nop
1:
    j end_voice
    nop

.align 5
start_voices: // a1: value written to KON
    lbu t0, dsp_regs + ENDX
    nor t1, a1, zero
    and t0, t0, t1
    sb t0, dsp_regs + ENDX
    j write_kon
    nop

clear_endx: // Any value clears all bits
    sb zero, dsp_regs + ENDX
    jr ra
    nop

.align 5
attack_step: // t8: offset - t0: envelope. From attack_mode
    lbu t1, dsp_regs + 0x5(t8) // VxADSR1
    andi t1, t1, 0xF
    xori t1, t1, 0xF
    bnez t1, 1f
    li t2, 32
    li t2, 1024
1:
    lhu t0, envelopes(t8)
    addu t0, t0, t2
    sh t0, envelopes(t8)
    j attack_added
    nop

.align 5
write_gain: // t0: address. A voice that plays with GAIN takes the new value at once
    lbu t1, dsp_regs - 2(t0) // VxADSR1
    andi t1, t1, 0x80
    bnez t1, 1f
    andi t4, t0, 0xF0
    lw t1, mode_funcs(t4)
    la t2, release_mode
    beq t1, t2, 1f
    srl t6, t0, 4
    j use_gain
    nop
1:
    jr ra
    nop
