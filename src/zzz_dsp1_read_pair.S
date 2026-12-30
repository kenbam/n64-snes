#include "macros.h"
.set noreorder
.globl dsp1_read_pair_dispatch
.pushsection keep.data.dsp1_read_pair,"aw",@progbits
.balign 4
// Reuse the first TLB exception for two bytes only at compile-time certified
// generic MEM_READ16 handlers, whose first load is lbu v0,0(s0), followed by
// addi s5,-16; move a2,v0; lbu v0,1(s0), then the ordinary word merge.
// All other CPU operations (and non-DSP1 I/O) remain on the scalar route.
// First map=0/io_disable=0 and port selection are already checked by tlbl_unk.
dsp1_read_pair_dispatch:
    la k1, cpu_lda16 + 4
    beq ra, k1, dsp1_pair_certified
    lui k1, %hi(cpu_bit16m + 4)
    addiu k1, k1, %lo(cpu_bit16m + 4)
    bne ra, k1, dsp1_pair_scalar
    nop
dsp1_pair_certified:
    mfc0 k1, $13 // Cause.BD must be clear
    bltz k1, dsp1_pair_scalar
    andi t0, a0, 0xFFF
    xori t0, t0, 0xFFF
    beqz t0, dsp1_pair_scalar // same 4KiB subpage: same 8KiB map, same port, no bank wrap
    mfc0 t0, $8 // BadVAddr must equal the exact certified effective address
    bne t0, s0, dsp1_pair_scalar
    nop
    la k1, read_dsp1dr
    beq k0, k1, dsp1_pair_data_select
    lui k0, %hi(dsp1_pair_status)
    j tlbl_ret
    addiu k0, k0, %lo(dsp1_pair_status)
    .space 8
dsp1_pair_data_select:
    lui k0, %hi(dsp1_pair_data)
    j tlbl_ret
    addiu k0, k0, %lo(dsp1_pair_data)
    .space 4
dsp1_pair_scalar:
    j tlbl_ret
    nop
// First tlbl_ret already adjusts +RAM_CYCLE-IO_CYCLE. The two original CPU
// reads have no guest event scheduler call in between. The high data read
// must still feed the original DSP command state machine exactly once.
.globl dsp1_pair_data
dsp1_pair_data:
    lhu a0, dsp1_sr
    andi t0, a0, 0x1400 // only ordinary DRC=0/DRS=0 low phase is collapsible
    bnez t0, dsp1_pair_data_scalar
    nop
    .set push
    .set noat
    lui $1, %hi(dsp1_dr)
    lbu a2, %lo(dsp1_dr + 1)($1)
    ori a0, a0, 0x1000
    sh a0, %lo(dsp1_sr)($1)
    addiu s5, s5, -RAM_CYCLE - IO_CYCLE
    lbu v0, %lo(dsp1_dr)($1)
    .set pop
    j dsp1_execute
    addiu ra, ra, 12 // second load continuation; original word merge follows
    .space 12
dsp1_pair_data_scalar:
    j read_dsp1dr
    nop
// Preserve both status toggles, both ordered reads and the actual byte order
// even if the first status toggle is 1. No DSP data/command state advanced.
dsp1_pair_status:
    .set push
    .set noat
    lui $1, %hi(sr_toggle)
    lbu t0, %lo(sr_toggle)($1)
    xori t0, t0, 1
    sb t0, %lo(sr_toggle)($1)
    addu a2, $1, t0
    lbu a2, %lo(dsp1_sr)(a2)
    addiu s5, s5, -RAM_CYCLE - IO_CYCLE
    xori t0, t0, 1
    sb t0, %lo(sr_toggle)($1)
    addu v0, $1, t0
    lbu v0, %lo(dsp1_sr)(v0)
    .set pop
    addiu a0, a0, 1
    addiu ra, ra, 12
    jr ra
    nop
    .space 16
.popsection
