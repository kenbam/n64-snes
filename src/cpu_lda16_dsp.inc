// SPDX-License-Identifier: GPL-3.0-or-later
// Absolute 16-bit LDA only. A pair of aligned bytes at $6000..6FFE or
// $8000..8FFE is entirely on one 4 KiB subpage. Both intervals select
// read_dsp1dr in IO_ROUTE. Test the actual map and I/O inhibit first.
// Never special-case a cartridge, bank number, or command.
.globl cpu_lda16_dsp_port
cpu_lda16_dsp_port:
    addiu t0, s0, -0x6000
    andi t0, t0, 0xd001
    bnez t0, cpu_lda16
    srl t1, s0, 13
    sll t1, t1, 2
    lw t1, memory_map(t1)
    lbu t0, io_disable
    or t1, t1, t0
    bnez t1, cpu_lda16
    andi a0, s0, 0xffff
    // Recreate the data-port selector and the first byte's continuation.
    // The existing pair helper performs the DRS/DRC test, including its
    // scalar fallback, both clock charges and the original DSP-1 update.
    srl t1, a0, 13
    andi t1, t1, 2
    la ra, cpu_lda16 + 4
    j dsp1_pair_data
    addiu s5, s5, RAM_CYCLE - IO_CYCLE
