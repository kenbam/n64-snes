// SPDX-License-Identifier: GPL-3.0-or-later
// Called only after SP halt, before vram_copy_list updates the RSP mirror.
// A nonzero t8 certifies one map page (+1), unchanged character bytes,
// and identical geometry for every cached row. Keep the full render on
// any uncertainty. Never clear dirty flags or change the next SP copy.
.set push
.set noreorder
.globl m7_dirty_page, m7_dirty_select
m7_dirty_page:
    bne s8, t0, 5f
    subu t9, s3, t1
    lw v0, DMEM(VRAM_COPY_VALID)
    beqz v0, 5f
    addiu t9, t9, 496 // offset of the first nonempty group in the dirty list
1:
    beq s3, t1, 2f
    move t0, s5
    ld v0, 0(s3)
    ld v1, 8(s3)
    or v0, v0, v1
    beqz v0, 1b
    addiu s3, s3, 16
    b 5f
    nop
2:
    subu t2, s1, s0
    sll t2, t2, 4
    addu t2, t2, s5
    move t1, s6
3:
    ld v0, 0(t0)
    ld v1, 0(t1)
    bne v0, v1, 5f
    ld v0, 8(t0)
    ld v1, 8(t1)
    bne v0, v1, 5f
    addiu t0, t0, 16
    bne t0, t2, 3b
    addiu t1, t1, 16

    // Sixteen dirty bytes cover 1024 interleaved bytes. Even offsets
    // are CI8 character data. OR every XOR before folding the byte lanes.
    sll t9, t9, 6
    lui t0, %hi(vram)
    lui t1, %hi(VRAM_BUFFER)
    addu t0, t0, t9
    addu t1, t1, t9
    addiu t2, t0, 1024
    move t3, zero
4:
    ld v0, %lo(vram)(t0)
    ld v1, %lo(VRAM_BUFFER)(t1)
    addiu t0, t0, 8
    xor v0, v0, v1
    or t3, t3, v0
    bne t0, t2, 4b
    addiu t1, t1, 8
    dsrl32 t0, t3, 0
    or t3, t3, t0
    srl t0, t3, 16
    or t3, t3, t0
    andi t3, t3, 0xff00
    bnez t3, 5f
    srl t9, t9, 10
    addiu t8, t9, 1
5:
    j m7_row
    move s8, zero

m7_dirty_select:
    beqz t8, 6f
    addu a0, a0, t2
    srl t3, t1, 5 // 32 lines per 1 KiB map page
    sltiu a2, t3, 32
    beqz a2, 6f // preserve exterior scratch writes
    addiu t3, t3, 1
    beq t3, t8, 6f
    nop
    j m7_next
    nop
6:
    j m7_checked
    nop
.set pop
