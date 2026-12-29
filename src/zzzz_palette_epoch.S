#include "macros.h"
.set noreorder
.globl hcomp_epoch_sparse, palette_epoch_return, palette_lease_finish
.pushsection keep.data.zzzz_palette_epoch,"aw",@progbits
.balign 4
// Slot witness means both legacy entries1..255 and raw entries0..255 match
// the canonical base. Compare live words conservatively, and prepare raw
// at the original begin boundary. Legacy writes are deferred to submit.
hcomp_epoch_sparse:
    move v0, ra
    move v1, zero
    li a0, 1
    addiu a1, t0, 512
1:
    ld t6, 0(t0)
    ld t7, 0(t1)
    beq t6, t7, 2f
    nop
    jal hcomp_cgram_base_loop
    li t4, 8
    b 3f
    or v1, v1, a0
2:
    addiu t0, t0, 8
    addiu t1, t1, 8
    addiu t5, t5, 32
3:
    bne t0, a1, 1b
    dsll a0, a0, 1
    // Warm raw is pending even for mask0: accepted fixed math may replace
    // legacy without visiting the normal completion hook.
    // Exactly one CPU producer can be pending. Store mask0 too, never a stale
    // global mask. Fixed accepted or skip retains flag3, forcing cold begin.
    sd v1, pal_epoch_mask
    lbu t0, queue_id
    li t1, 3
    sw t1, pal_epoch_flags(t0)
4:
    jr v0
    nop

// Reuse only full-bright frames with no active mutation or event overflow.
palette_epoch_return:
    lui t2, %hi(pal_epoch_flags)
    lw t7, %lo(pal_epoch_owner)(t2)
    addu t2, t2, t5
    beq t7, t2, 10f
    lw t1, %lo(pal_epoch_flags)(t2)
    // A duplicate boundary with no begin must take scalar and stay unknown.
    jr ra
    sw zero, %lo(pal_epoch_flags)(t2)
10:
    xori t3, t0, 16
    sltiu t3, t3, 1
    addiu t6, t1, -3
    sltiu t6, t6, 2 // Only warm3 or cold-prepared4.
    and t3, t3, t6
    lbu t6, hcomp_cgram_event_overflow
    sltiu t6, t6, 1
    and t3, t3, t6
    sw t3, %lo(pal_epoch_flags)(t2)
    beqz t3, 5f
    xori t7, t1, 3
    beqz t7, palette_epoch_publish
    nop
5:
    jr ra
    nop

// Original legacy TLUT publication boundary and ownership; group0 never
// writes entry0. All pending groups belong to this same completed producer.
palette_epoch_publish:
    ld t1, pal_epoch_mask
    beqz t1, 9f
    nop
    lw t2, hcomp_raw_pal_queues(t5)
    addiu a0, v1, -0x7f8
    move a1, a0
6:
    andi t3, t1, 1
    beqz t3, 8f
    dsrl t1, t1, 1
    beq a1, a0, 7f
    ld t6, 0(t2)
    sd t6, 0(a1)
7:
    ld t6, 8(t2)
    sd t6, 8(a1)
    ld t6, 16(t2)
    sd t6, 16(a1)
    ld t6, 24(t2)
    sd t6, 24(a1)
8:
    addiu t2, t2, 32
    bnez t1, 6b
    addiu a1, a1, 32
9:
    j palette_ready
    nop
// All successful submissions, including original fixed branch, consume the
// lease. On mismatch the old slot may still carry a valid1 from an earlier
// frame; explicitly discard it before RSP raw shadow can be mutated.
palette_lease_finish:
    lw t1, %lo(pal_epoch_owner)(t6)
    beq t1, t2, 11f
    sw zero, %lo(pal_epoch_owner)(t6)
    sw zero, %lo(pal_epoch_flags)(t2)
    sw zero, %lo(suffix_submit_end)(t6) // No valid submitted producer extent.
11:
    lui t0, %hi(vram)
    jr ra
    addiu t0, t0, %lo(vram)
// Keep the prior exact 344-byte append and mask/observer placement.
.org hcomp_epoch_sparse + 336
.balign 8
pal_epoch_mask: .dword 0
.popsection
