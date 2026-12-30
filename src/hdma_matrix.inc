// SPDX-License-Identifier: GPL-3.0-or-later
// Entry from hdma_ready. t0=0 for 2/6 or 1 for 3/7, t6=BBAD-$1b.
// t1 certifies M7A..D. Do not fold B+C (the product would be lost)
// or D+X. Every other four-byte transfer stays byte-at-a-time.
.set push
.set noreorder
.globl hdma_matrix_select
hdma_matrix_select:
    beqz t1, 2f
    andi t1, t6, 1
    beqz t0, 1f
    sll t6, t6, 1
    bnez t1, 2f
    lui t5, %hi(m7a)

    // First word A or C. Both reads keep v0, order and byte billing.
    // I/O is disabled on this bus throughout HDMA. No intermediate
    // latch/product is observable, even if a source incurs a TLB refill.
    lbu v0, 0(s2)
    addi s5, s5, -RAM_CYCLE
    move t4, v0
    lbu v0, 1(s2)
    addi s5, s5, -RAM_CYCLE
    addu t5, t5, t6
    sb t4, %lo(m7a + 1)(t5)
    sb v0, %lo(m7a)(t5)
    addiu s2, s2, 2
    addiu t6, t6, 2
1:
    // Complete B or D. B updates MPY with the final A and B.
    // The standard two-byte path also commits M7OLD and section dirtiness.
    j hdma_matrix
    nop
2:
    j hdma_generic_ready
    nop
.set pop
