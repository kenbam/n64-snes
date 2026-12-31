/*
    Copyright 2021-2025 Hydr8gon

    This file is part of sodium64.

    sodium64 is free software: you can redistribute it and/or modify
    it under the terms of the GNU General Public License as published
    by the Free Software Foundation, either version 3 of the License,
    or (at your option) any later version.

    sodium64 is distributed in the hope that it will be useful, but
    WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the GNU
    General Public License for more details.

    You should have received a copy of the GNU General Public License
    along with sodium64. If not, see <https://www.gnu.org/licenses/>.
*/

#include "defines.h"
#ifdef SODIUM64_LAB
.globl dsp_regs
#endif
#ifdef SODIUM64_REMOTE
.globl dsp_buffer, dsp_regs, dsp_pointer, enabled
#endif

.globl dsp_regs, enabled, envelopes, counters, cur_samples, noise_sample // For voice_state.S
.globl voice_loops, end_voice, write_kon, attack_added, mode_funcs, release_mode, use_gain
.globl dsp_sample
.globl read_dspaddr
.globl read_dspdata
.globl write_dspaddr
.globl write_dspdata

.data

.align 4
dsp_buffer: .word 0:0x800

// Keep hot DSP state away from low WRAM in the direct-mapped data cache.
.subsection 1
.align 4
dsp_regs: .byte 0:0x80

.align 4
noise_sample: .hword 0x4000
noise_step: .hword 0x8000
dsp_timer: .hword 0
dsp_pointer: .hword 0
dsp_addr: .byte 0
enabled: .byte 0

.align 4
mode_funcs: .word 0
cached_vols: .word 0
counters: .hword 0
envelopes: .hword 0
next_steps: .hword 0
cur_addrs: .hword 0

.align 4
voice_dups: .dword 0:14
// One cache line per voice. The pitch pair is kept in host byte order.
// The upper eight bytes hold the four decoded samples in reverse order.
dsp_pitches: .dword 0
cur_samples: .dword 0
    .dword 0:14

.align 4
filter_jumps: .word filter_end, filter_1, filter_2, filter_3
gain_jumps: .word linear_dec, expon_dec, linear_inc, bent_inc

.subsection 0
.align 4
write_iomap:
    .word write_vol, write_vol, write_pitch, write_pitch_high // 0x00-0x03
    .word write_reg, write_adsr, write_reg, write_gain // 0x04-0x07
    .word write_reg:(0x0F - 0x07) // 0x08-0x0F
    .word write_vol, write_vol, write_pitch, write_pitch_high // 0x10-0x13
    .word write_reg, write_adsr, write_reg, write_gain // 0x14-0x17
    .word write_reg:(0x1F - 0x17) // 0x18-0x1F
    .word write_vol, write_vol, write_pitch, write_pitch_high // 0x20-0x23
    .word write_reg, write_adsr, write_reg, write_gain // 0x24-0x27
    .word write_reg:(0x2F - 0x27) // 0x28-0x2F
    .word write_vol, write_vol, write_pitch, write_pitch_high // 0x30-0x33
    .word write_reg, write_adsr, write_reg, write_gain // 0x34-0x37
    .word write_reg:(0x3F - 0x37) // 0x38-0x3F
    .word write_vol, write_vol, write_pitch, write_pitch_high // 0x40-0x43
    .word write_reg, write_adsr, write_reg, write_gain // 0x44-0x47
    .word write_reg:(0x4B - 0x47) // 0x48-0x4B
    .word start_voices, write_reg, write_reg, write_reg // 0x4C-0x4F
    .word write_vol, write_vol, write_pitch, write_pitch_high // 0x50-0x53
    .word write_reg, write_adsr, write_reg, write_gain // 0x54-0x57
    .word write_reg:(0x5B - 0x57) // 0x58-0x5B
    .word write_koff, write_reg, write_reg, write_reg // 0x5C-0x5F
    .word write_vol, write_vol, write_pitch, write_pitch_high // 0x60-0x63
    .word write_reg, write_adsr, write_reg, write_gain // 0x64-0x67
    .word write_reg:(0x6B - 0x67) // 0x68-0x6B
    .word time_noise, write_reg, write_reg, write_reg // 0x6C-0x6F
    .word write_vol, write_vol, write_pitch, write_pitch_high // 0x70-0x73
    .word write_reg, write_adsr, write_reg, write_gain // 0x74-0x77
    .word write_reg:4, clear_endx, write_reg:3 // 0x78-0x7F

.align 4
timer_rates: // Lookup table for timer rates and offsets
    .hword -1, 0x8000,  2048, 0,  1536, 1040
    .hword 1280, 536,  1024, 0,  768, 1040
    .hword 640, 536,  512, 0,  384, 1040
    .hword 320, 536,  256, 0,  192, 1040
    .hword 160, 536,  128, 0,  96, 1040
    .hword 80, 536,  64, 0,  48, 1040
    .hword 40, 536,  32, 0,  24, 1040
    .hword 20, 536,  16, 0,  12, 1040
    .hword 10, 536,  8, 0,  6, 1040
    .hword 5, 536,  4, 0,  3, 1040
    .hword 2, 0,  1, 0

.text
.set noreorder

.align 5
dsp_sample:
    // Check if audio is enabled and schedule the next sample
    lbu t0, audio_set
    beqz t0, apu_execute
    addi a3, a3, -DSP_SAMPLE

    // A single cached base addresses the timer, noise and voice fields.
    // The noise callback uses the same scratch registers. Rebuild the
    // base only on that cold path, retaining its original return address.
    la t1, mode_funcs
    lhu t0, %lo(dsp_timer - mode_funcs)(t1)
    bnez t0, not_zero
    addi gp, t0, -1
    addi gp, gp, 0x7800
not_zero:
    sh gp, %lo(dsp_timer - mode_funcs)(t1)
    lhu t0, %lo(noise_step - mode_funcs)(t1)
    move t4, zero
    bne t0, gp, skip_noise
    move t5, zero
    jal make_noise
    nop
    la t1, mode_funcs

.equ VOICE_STEP, next_steps - mode_funcs
.equ VOICE_PHASE, counters - mode_funcs
.equ VOICE_PITCH, dsp_pitches - mode_funcs
.equ VOICE_LAST, cur_samples + 6 - mode_funcs
.equ VOICE_LEFT, cached_vols - mode_funcs
.equ VOICE_RIGHT, cached_vols + 2 - mode_funcs
.equ VOICE_BRR_ADDR, cur_addrs - mode_funcs
.equ VOICE_SAMPLE_BUFFER, cur_samples - mode_funcs
.equ VOICE_SRCN, dsp_regs + 4 - mode_funcs

skip_noise:
    lbu sp, %lo(enabled - mode_funcs)(t1)
    move t6, zero
    beqz sp, write_sample
    lbu a0, %lo(dsp_regs + 0x3D - mode_funcs)(t1)
    move v0, t1
    move t9, sp
    b voice_test
    andi t1, t9, 1

next_voice:
    addiu t6, t6, 1
    srl t9, sp, t6
    addiu v0, v0, 16
    andi t1, t9, 1
voice_test:
    // Inactive lanes ignore the step load. The terminal lane is still
    // inside pitch and sample storage, twelve bytes into voice zero.
    beqz t1, voice_gap
    lhu t1, %lo(VOICE_STEP)(v0)
    lhu t0, %lo(VOICE_PITCH)(v0)
.Lvoice_step_ready:
    bne t1, gp, mask_pitch
    lhu t9, %lo(VOICE_PHASE)(v0)
    // No envelope callbacks on ordinary samples. Only a due callback
    // needs the function pointer and absolute lane offset.
    lw t0, 0(v0)
    sll t8, t6, 4
    nop
    nop
    jalr t0
    nop
    lbu a0, dsp_regs + 0x3D

get_pitch:
    lhu t0, %lo(VOICE_PITCH)(v0)
    lhu t9, %lo(VOICE_PHASE)(v0)
mask_pitch:
    andi t0, t0, 0x3FFF
get_pitch_counter:
    addu t2, t9, t0
    xor t9, t9, t2
    srl t9, t9, 14
    bnez t9, decode_chunk
    sh t2, %lo(VOICE_PHASE)(v0)

mix_sample:
    bnez a0, check_noise
    srl t3, t2, 11
load_sample:
    andi t3, t3, 6
    subu t1, v0, t3
    lh t0, %lo(VOICE_LAST)(t1)
    lh t2, %lo(VOICE_LEFT)(v0)
    beqz t0, next_voice
    lh t3, %lo(VOICE_RIGHT)(v0)
    // Advance once per active voice, after all its state has been read.
    // Scheduled envelopes may have changed the active mask in sp.
skip_sample:
    // Issue the first product before advancing the lane. Neither branch
    // reads its result until four independent instructions have issued.
    mult t0, t2
    addiu t6, t6, 1
    srl t9, sp, t6
    addiu v0, v0, 16
    beq t2, t3, same_volume
    mflo t1
    sra t1, t1, 14
    addu t5, t5, t1
    // Use the second product's latency for exactly the next lane test.
    // Read the step for every lane, including the terminal one. Only
    // active lanes can load the pitch. Both sums precede any callback.
    mult t0, t3
    andi t1, t9, 1
    beqz t1, .Lright_gap
    lhu t1, %lo(VOICE_STEP)(v0)
    lhu t0, %lo(VOICE_PITCH)(v0)
    mflo t2
    sra t2, t2, 14
    b .Lvoice_step_ready
    addu t4, t4, t2
same_volume:
    sra t1, t1, 14
    addu t5, t5, t1
    addu t4, t4, t1
    b voice_test
    andi t1, t9, 1
.Lright_gap:
    mflo t2
    sra t2, t2, 14
    b voice_gap
    addu t4, t4, t2

voice_gap:
    bnez t9, next_voice
    sll t8, t6, 4

.align 5
write_sample: // t4: left, t5: right
    // Write a sample to the buffer
    andi t4, t4, 0xFFFF
    sll t5, t5, 16
    or t0, t4, t5
    // Keep the cursor base until its update. a0 is replaced by the
    // advanced pointer immediately after the store.
    .set push
    .set noat
    lui $1, %hi(dsp_pointer)
    lhu t1, %lo(dsp_pointer)($1)
    lui a0, %hi(UNCACHED(dsp_buffer))
    addu a0, a0, t1
    sw t0, %lo(UNCACHED(dsp_buffer))(a0)

    // Increment the sample pointer
    addi a0, t1, 4
    andi t0, a0, 0x1FFF
    sh t0, %lo(dsp_pointer)($1)
    .set pop

    // Submit a buffer to the AI when one is ready
    andi t0, a0, 0xFFF
    bnez t0, apu_execute
    lui t0, 0xA450 // AI register upper address
    la t1, dsp_buffer - 0x1000
    add t1, t1, a0 // Buffer address
    sw t1, 0x0000(t0) // AI_DRAM_ADDR
    li t1, 0x00001000 // Buffer length
    j apu_execute
    sw t1, 0x0004(t0) // AI_LENGTH

.align 5
decode_chunk: // t2: counter, t6: voice, t8: offset
    // Stay in the same BRR block until the counter overflows
    // v0 already points at the current voice for every decode entry.
    srl t3, t2, 16
    beqz t3, decode_samples
    lhu t0, %lo(VOICE_BRR_ADDR)(v0)

    // Move to the next 9-byte BRR block based on current flags
    lbu t9, apu_ram(t0) // Header
    andi t3, t9, 0x1 // End
    addi t0, t0, 9
    beqz t3, decode_samples
dsp_brr_advance_wrap:
    andi t0, t0, 0xFFFF
    j voice_at_end // Goes on to voice_loops or end_voice
    andi t3, t9, 0x2 // Loop
    nop // The rest keeps its address
voice_loops:

    // Get the address of the voice's sample table entry
    lbu t0, dsp_regs + 0x5D // DIR
    lbu t3, %lo(VOICE_SRCN)(v0) // VxSRCN
    sll t0, t0, 8
    sll t3, t3, 2
    add t0, t0, t3
dsp_loop_dir_wrap:
    andi t0, t0, 0xFFFF // The four-byte directory entry wraps in ARAM.

    // Load the loop address and start decoding from there
    lhu t0, apu_ram + 0x2(t0)
    sll t3, t0, 8
    srl t0, t0, 8
    or t0, t0, t3
    andi t0, t0, 0xFFFF
    b decode_samples
    nop
    // Cold range 13-15 normalization uses the existing unreachable space.
    // t3 contains the four sign bits, mapping each nibble to 0 or -8.
brr_range_invalid:
    move s0, t3
    b brr_range_ready
    li t1, 8

decode_samples:
    // Start at the first write. History is at offsets -6 and -4.
    addiu v1, v0, %lo(VOICE_LAST)

    // Configure things based on the BRR block header. Reuse ARAM high part.
    sh t0, %lo(VOICE_BRR_ADDR)(v0)
    lui t7, %hi(apu_ram)
    addu t9, t7, t0
    lbu t9, %lo(apu_ram)(t9) // Header
    srl t1, t9, 4 // Shift
    andi t9, t9, 0xC // Filter
    lw t9, filter_jumps(t9)

    // Load 4 4-bit BRR samples at once to be decoded
    srl t3, t2, 13
    andi t3, t3, 0x6
    add t0, t0, t3
    addiu t0, t0, 1
dsp_brr_first_wrap:
    andi t0, t0, 0xFFFF
    addu t3, t7, t0
    lbu t3, %lo(apu_ram)(t3)
    addiu t0, t0, 1
dsp_brr_second_wrap:
    andi t0, t0, 0xFFFF
    addu s0, t7, t0
    lbu s0, %lo(apu_ram)(s0)
    sll t3, t3, 8
    or s0, s0, t3
    // Valid ranges 1-12 use Shift-1 directly because the final divide
    // is exact. Range 0 divides all four signed nibbles by two with
    // arithmetic floor once, using the preserved sign bits per nibble.
    // Ranges 13-15 still decode to 0/-2048 via the cold sign-mask helper.
    addiu t1, t1, -1
    sltiu t3, t1, 12
    // Keep the last destination as the loop limit for all four samples.
    .set push
    .set noat
    beqz t3, brr_range_slow
    addiu $1, v1, -6
    .set pop
brr_range_ready:
brr_group_dispatch:
    // The same two packed bytes are already sampled. Dispatch once for the
    // existing four-sample chunk, retaining its exact guest read phase.
    // Common valid ranges do not fetch the previously unused cache line.
    jr t9
    sll s0, s0, 16
brr_range_slow:
    bgez t1, brr_range_invalid
    andi t3, s0, 0x8888
    srl s0, s0, 1
    andi s0, s0, 0x7777
    or s0, s0, t3
    b brr_range_ready
    move t1, zero

    // s1/t9 retain half-scaled history or its filter term. s0 owns the packed
    // nibbles. These are already decoder scratch. t2, t4/t5, t6/t8, HI/LO,
    // voice pointer and all scheduler registers keep their existing ABI.
.macro BRR_GROUP kind
.if \kind >= 1
    lh s1, -6(v1)
.endif
.if \kind >= 2
    lh t9, -4(v1)
.endif
.if \kind == 2
    // Carry the older history term exactly: floor(q/16)-q.
    sra t3, t9, 4
    subu t9, t3, t9
.elseif \kind == 3
    // Seed the older history term floor(-13*q/16) = floor(3*q/16) - q.
    sll t3, t9, 1
    addu t3, t3, t9
    sra t3, t3, 4
    subu t9, t3, t9
.endif
    // Descend through offsets 6/4/2/0 and restore the original base.
.Lbrr_group_next\@:
    sra t0, s0, 28
.if \kind < 2
    sll s0, s0, 4
.endif
    sll t0, t0, t1
.if \kind == 1
    addu t0, t0, s1
    subu t7, zero, s1
    sra t7, t7, 4
    addu t0, t0, t7
.elseif \kind == 2
    sll t3, s1, 1
    addu t0, t0, t3
    addu t3, t3, s1
    subu t3, zero, t3
    sra t3, t3, 5
    addu t0, t0, t3
    addu t0, t0, t9
    sra t3, s1, 4
    subu t9, t3, s1
.elseif \kind == 3
    // Add 2*p and the older term. Compute -13*p once as 3*p - 16*p.
    // Round the current and next terms independently, before adding.
    sll t3, s1, 1
    addu t0, t0, t3
    addu t3, t3, s1
    sll t7, s1, 4
    subu t3, t3, t7
    addu t0, t0, t9
    sra t9, t3, 4
    sra t3, t3, 6
    addu t0, t0, t3
.endif
.if \kind == 0
    // Raw BRR (including normalized ranges 13-15) is already signed 15-bit.
    // Its exact interval is [-16384,14336], so no saturation or wrap needed.
.elseif \kind == 1
    // Signed 15-bit history plus raw BRR is inside signed 16-bit:
    // [-16384-15360,14336+15359]. Only signed 15-bit wrap is needed.
    sll t7, t0, 17
    sra s1, t7, 17
.else
    // A signed 15-bit result also fits signed 16 bits. Only check the
    // wider limit when wrapping changes the value. Shift the packed BRR
    // nibbles exactly once on both paths, before committing this sample.
    sll t7, t0, 17
    sra s1, t7, 17
    bne t0, s1, .Lbrr_check_wide\@
    sll s0, s0, 4
.Lbrr_store\@:
.endif
.if \kind >= 1
    // Store the wrapped sample directly to the register that owns the
    // next sample's history. t0 is replaced at loop entry / mix_sample.
    sh s1, 0(v1)
.else
    sh t0, 0(v1)
.endif
    .set push
    .set noat
    bne v1, $1, .Lbrr_group_next\@
    addiu v1, v1, -2
    .set pop
    b mix_sample
    addiu v1, v1, 2
.if \kind >= 2
.Lbrr_check_wide\@:
    // A signed 16-bit result needs only the wrap already computed in s1.
    // Otherwise saturate to -32768 or 32767, which wrap to 0 or -1.
    sll t3, t0, 16
    sra t3, t3, 16
    beq t0, t3, .Lbrr_store\@
    nop
    sra t7, t0, 31
    nor t7, t7, zero
    b .Lbrr_store\@
    move s1, t7
.else
    .space 8
    // Keep filter and following PCs fixed.
.if \kind == 0
    // Cold noise path in the old padding. All BRR filter PCs stay fixed.
check_noise:
    srl t0, a0, t6
    andi t0, t0, 1
    beqz t0, load_sample
    lui t0, %hi(noise_sample)
    lh t0, %lo(noise_sample)(t0)
    lh t2, %lo(VOICE_LEFT)(v0)
    b skip_sample
    lh t3, %lo(VOICE_RIGHT)(v0)
.elseif \kind == 1
    .space 28
.endif
.endif
.endm

filter_end:
    BRR_GROUP 0
filter_1:
    BRR_GROUP 1
filter_2:
    BRR_GROUP 2
filter_3:
    BRR_GROUP 3
brr_group_done:
    j mix_sample

end_voice:
    // Disable the voice if it ends without loop
    li t0, 1
    sll t0, t0, t6
    xori t0, t0, 0xFF
    and sp, sp, t0
    sb sp, enabled
    j next_voice
    nop

// Separate envelope updates from CPU mode changes in the instruction cache.
.subsection 1
.align 5
make_noise:
    // Generate a new noise sample based on the old one
    lh t0, noise_sample
    sll t1, t0, 14
    sll t2, t0, 13
    xor t1, t1, t2
    andi t1, t1, 0x4000
    srl t0, t0, 1
    or t0, t0, t1
    sh t0, noise_sample
    j time_noise
    nop

.align 5
time_noise:
    // Schedule the next step using the noise rate
    lbu t0, dsp_regs + 0x6C // FLG
    andi a0, t0, 0x1F
    sll a0, a0, 2
    j update_step
    li t6, 8 // Noise

.align 5
write_adsr: // t0: address
    // ADSR writes cannot leave latched release. KON explicitly restarts it.
    andi t4, t0, 0xF0
    lw t1, mode_funcs(t4)
    la t2, release_mode
    bne t1, t2, adsr_not_releasing
    nop
    jr ra
    nop
adsr_not_releasing:
    // Switch a voice's envelope to gain if selected
    lbu t1, dsp_regs(t0) // VxADSR1
    andi t4, t0, 0xF0
    srl t6, t0, 4
    andi t0, t1, 0x80
    beqz t0, use_gain
    nop
    jr ra
    nop

.align 5
attack_time: // t6: voice
    // Schedule the next step using the attack rate
    sll t1, t6, 4
    lbu t0, dsp_regs + 0x5(t1) // VxADSR1
    andi a0, t0, 0xF
    sll a0, a0, 3
    j update_step
    addi a0, a0, 4

.align 5
decay_mode: // t6: voice, t8: offset
    // Decrease the envelope by an exponential amount
    lhu t0, envelopes(t8)
    addi t2, t0, -1
    srl t2, t2, 8
    addi t2, t2, 1
    sub t0, t0, t2
    sh t0, envelopes(t8)

    // Calculate the sustain level boundary
    lbu t1, dsp_regs + 0x6(t8) // VxADSR2
    andi t1, t1, 0xE0
    sll t1, t1, 3
    addi t1, t1, 0x100

    // Switch to sustain mode at the boundary and clip to zero
    bgt t0, t1, decay_time
    nop
    la t3, sustain_mode
    sw t3, mode_funcs(t8)
    bgtz t0, sustain_time
    nop
    sh zero, envelopes(t8)
    j sustain_time
    nop

.align 5
decay_time: // t6: voice
    // Schedule the next step using the decay rate
    sll t1, t6, 4
    lbu t0, dsp_regs + 0x5(t1) // VxADSR1
    andi a0, t0, 0x70
    srl a0, a0, 1
    j update_step
    addi a0, a0, 64

.align 5
sustain_mode: // t6: voice, t8: offset
    // Decrease the envelope by an exponential amount
    lhu t0, envelopes(t8)
    addi t2, t0, -1
    srl t2, t2, 8
    addi t2, t2, 1
    sub t0, t0, t2
    sh t0, envelopes(t8)

    // Disable the voice if its envelope decreases to zero
    bgtz t0, sustain_time
    li t0, 1
    sll t0, t0, t6
    xori t0, t0, 0xFF
    and sp, sp, t0
    sb sp, enabled
    jr ra
    nop

.align 5
sustain_time: // t6: voice
    // Schedule the next step using the sustain rate
    sll t1, t6, 4
    lbu t0, dsp_regs + 0x6(t1) // VxADSR2
    andi a0, t0, 0x1F
    j update_step
    sll a0, a0, 2

.align 5
gain_mode: // t6: voice, t8: offset
    // Jump to the handler for the current gain mode
    lbu t0, dsp_regs + 0x7(t8) // VxGAIN
    andi t1, t0, 0x60
    srl t1, t1, 3
    lw t0, gain_jumps(t1)
    jr t0
    nop

linear_dec:
    // Decrease the envelope by a fixed amount and clip to zero
    lhu t0, envelopes(t8)
    addi t0, t0, -32
    sh t0, envelopes(t8)
    bgtz t0, gain_time
    nop
    sh zero, envelopes(t8)
    j gain_time
    nop

expon_dec:
    // Decrease the envelope by an exponential amount and clip to zero
    lhu t0, envelopes(t8)
    addi t2, t0, -1
    srl t2, t2, 8
    addi t2, t2, 1
    sub t0, t0, t2
    sh t0, envelopes(t8)
    bgtz t0, gain_time
    nop
    sh zero, envelopes(t8)
    j gain_time
    nop

linear_inc:
    // Increase the envelope by a fixed amount and clip to 0x7FF
    lhu t0, envelopes(t8)
    addi t0, t0, 32
    sh t0, envelopes(t8)
    li t1, 0x7FF
    blt t0, t1, gain_time
    nop
    sh t1, envelopes(t8)
    j gain_time
    nop

bent_inc:
    // Increase the envelope by an amount bent at 0x600 and clip to 0x7FF
    lhu t0, envelopes(t8)
    slti t1, t0, 0x600
    sll t1, t1, 1
    li t2, 8
    sll t1, t2, t1
    add t0, t0, t1
    sh t0, envelopes(t8)
    li t1, 0x7FF
    blt t0, t1, gain_time
    nop
    sh t1, envelopes(t8)
    j gain_time
    nop

.align 5
gain_time: // t6: voice
    // Check whether direct or custom gain is selected
    // t4/t5 carry the running stereo mix across scheduled envelope calls.
    // The same scratch contract also applies to the legacy cached mixer.
    sll t1, t6, 4
    lbu t0, dsp_regs + 0x7(t1) // VxGAIN
    andi t2, t0, 0x80
    beqz t2, direct_gain

    // Schedule the next step using the custom gain rate
    andi a0, t0, 0x1F
    sll a0, a0, 2
    j update_step

direct_gain:
    // Set a fixed volume for direct gain
    sll t0, t0, 4
    sh t0, envelopes(t1)
    li t0, 0xFFFF
    sh t0, next_steps(t1)
    j update_vols
    nop

.subsection 0
.align 5
update_step: // a0: rate, t6: voice
    // Get values for updating a step timer
    lhu t2, dsp_timer
    lw t0, timer_rates(a0)
    addi t2, t2, -1 // Base
    srl t1, t0, 16 // Rate
    bgez t2, calc_step
    andi t0, t0, 0xFFFF // Offset
    addi t2, t2, 0x7800

calc_step:
    // Calculate the timer value of the next step
    add t0, t0, t2
    div t0, t1
    mfhi t3
    sub t2, t2, t3
    bgez t2, set_step
    nop
    addi t2, t2, 0x7800

set_step:
    // Update a voice's step timer and cached volume
    bge t6, 8, set_noise
    sll t1, t6, 4
    sh t2, next_steps(t1)
    j update_vols
    nop

set_noise:
    // Update the noise step timer
    sh t2, noise_step
    jr ra
    nop

.align 5
update_vols: // t6: voice
    // One base for the envelope, both signed volumes and the left result.
    // Keep signed products, the two halfword stores and final HI/LO intact.
    .set push
    .set noat
    sll t1, t6, 4
    la $1, mode_funcs
    addu $1, $1, t1
    lhu t0, %lo(envelopes - mode_funcs)($1)
    lb t2, %lo(dsp_regs - mode_funcs)($1)
    srl t0, t0, 4
    mult t2, t0
    lb t3, %lo(dsp_regs + 1 - mode_funcs)($1)
    mflo t2
    sh t2, %lo(VOICE_LEFT)($1)
    lui $1, %hi(cached_vols + 2)
    mult t3, t0
    addu $1, $1, t1
    mflo t3
    jr ra
    sh t3, %lo(cached_vols + 2)($1)
    .set pop
    .space 12 // Keep the release entry and later callback addresses fixed.

.globl release_mode
.align 5
release_mode: // t6: voice, t8: stride, gp: current DSP timer
    // Release decreases by 8 every sample. Keep the new envelope in t0
    // through both products instead of reloading it via update_vols.
    la t1, mode_funcs
    addu t1, t1, t8
    lhu t0, %lo(envelopes - mode_funcs)(t1)
    addiu t0, t0, -8
    bgtz t0, release_store
    li t2, 1
    sll t2, t2, t6
    xori t2, t2, 0xFF
    and sp, sp, t2
    sb sp, enabled
    move t0, zero
release_store:
    .set push
    .set noat
    sh t0, %lo(envelopes - mode_funcs)(t1)
    addiu $1, gp, -1
    lb t2, %lo(dsp_regs - mode_funcs)(t1)
    srl t0, t0, 4
    bgez $1, release_timer_ready
    mult t2, t0
    addiu $1, $1, 0x7800
release_timer_ready:
    sh $1, %lo(VOICE_STEP)(t1)
    lb t3, %lo(dsp_regs + 1 - mode_funcs)(t1)
    mflo t2
    sh t2, %lo(VOICE_LEFT)(t1)
    lui $1, %hi(cached_vols + 2)
    mult t3, t0
    move t1, t8
    addu $1, $1, t1
    mflo t3
    jr ra
    sh t3, %lo(cached_vols + 2)($1)
    .set pop

.align 5
read_dspaddr: // v0: value
    // Read the DSP register address
    lbu v0, dsp_addr
    jr ra
    nop

.align 5
read_dspdata: // v0: value
    // Read a value from a DSP register
    lbu t0, dsp_addr
    j read_voice_state
    andi t0, t0, 0x7F // Mirror

.align 5
write_dspaddr: // a1: value
    // Write the DSP register address
    sb a1, dsp_addr
    jr ra
    nop

.set push
.set noat
write_pitch_high: // t0: high pitch register index, a1: the byte already stored
    // This occupies only the old padding following read_dspdata.
    lui $1, %hi(dsp_pitches - 3)
    addu $1, $1, t0
    jr ra
    sb a1, %lo(dsp_pitches - 3)($1)
.set pop

.align 5
write_dspdata: // a1: value
    // Write a value to a DSP register if within bounds
    lbu t0, dsp_addr
    andi t1, t0, 0x80
    bnez t1, write_reg
    sll t1, t0, 2
    sb a1, dsp_regs(t0)

    // Jump to the register's handler function
    lw t1, write_iomap(t1)
    jr t1
    nop

write_reg:
    // Do nothing extra for regular register writes
    jr ra
    nop

.align 5
write_vol: // t0: address
    // Update a voice's cached volumes when changed
    j update_vols
    srl t6, t0, 4

.set push
.set noat
write_pitch: // t0: low pitch register index, a1: the byte already stored
    // The existing dispatch selects the byte lane. Complete the byte store
    // in the return delay slot while preserving the old alignment padding.
    lui $1, %hi(dsp_pitches - 1)
    addu $1, $1, t0
    jr ra
    sb a1, %lo(dsp_pitches - 1)($1)
.set pop

.align 5
attack_mode: // t6: voice, t8: offset
    // Increase the envelope by 32, or by 1024 at the fastest rate
    j attack_step
    nop
    .word 0:5 // The rest keeps its address
attack_added:

    // Switch to decay mode at level 0x7E0 and clip to 0x7FF
    blt t0, 0x7E0, attack_time
    nop
    la t3, decay_mode
    sw t3, mode_funcs(t8)
    li t1, 0x7FF
    blt t0, t1, decay_time
    nop
    sh t1, envelopes(t8)
    j decay_time
    nop

.align 5
write_kon: // a1: value
    // Set voices to enabled
    lbu t0, enabled
    move t5, ra
    or t0, t0, a1
    sb t0, enabled
    li t6, -1

next_on:
    // Check if a voice was just enabled
    addi t6, t6, 1
    srl t0, a1, t6
    beqz t0, kon_end
    andi t0, t0, 0x1
    beqz t0, next_on
    nop

    // Get the address of the voice's sample table entry
    lbu t0, dsp_regs + 0x5D // DIR
    sll t4, t6, 4
    lbu t1, dsp_regs + 0x04(t4) // VxSRCN
    sll t0, t0, 8
    sll t1, t1, 2
    add t0, t0, t1
dsp_kon_dir_wrap:
    andi t0, t0, 0xFFFF // DIR + SRCN may cross the 64 KiB boundary.

    // Load the start address and reset the voice
    lhu t0, apu_ram(t0)
    sll t1, t0, 8
    srl t0, t0, 8
    or t0, t0, t1
    sh t0, cur_addrs(t4)
    sh zero, counters(t4)
    sh zero, envelopes(t4)
    sd zero, cur_samples(t4)

    // Check whether the voice uses ADSR or gain
    lbu t1, dsp_regs + 0x5(t4) // VxADSR1
    la ra, next_on
    andi t1, t1, 0x80
    beqz t1, use_gain
    nop

    // Set the voice to attack mode and schedule the first step
    la t0, attack_mode
    sw t0, mode_funcs(t4)
    j attack_time
    nop

use_gain:
    // Set the voice to gain mode and schedule the first step
    la t0, gain_mode
    sw t0, mode_funcs(t4)
    j gain_time
    nop

kon_end:
    // Return from the function
    jr t5
    nop

.align 5
write_koff: // a1: value
    // Latch release without changing the current envelope or enabled mask.
    la t2, release_mode
    lhu t3, dsp_timer
    addiu t3, t3, -1
    bgez t3, koff_timer_ready
    nop
    addiu t3, t3, 0x7800
koff_timer_ready:
    // The SPC700 JIT keeps its accumulator in t7 across DSP port writes.
    andi t0, a1, 0xFF
    move t6, zero
koff_next_voice:
    beqz t0, koff_return
    andi t1, t0, 1
    beqz t1, koff_advance_voice
    srl t0, t0, 1
    sw t2, mode_funcs(t6)
    sh t3, next_steps(t6)
koff_advance_voice:
    b koff_next_voice
    addiu t6, t6, 16
koff_return:
    jr ra
    nop
