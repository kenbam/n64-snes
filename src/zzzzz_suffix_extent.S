#include "defines.h"
.set noreorder
.pushsection keep.data.zzzzz_suffix_extent,"ax",@progbits
.balign 4
.globl suffix_add_extent,suffix_add_markers
suffix_add_extent:
    // a1 is the bounded event count. The actual producer-end pointer was
    // captured before prepare_palette reused a0 and invalidated on a lost lease.
    beqz t5,1f
    nop
    bne t5,4,suffix_add_reject
    nop
1:
    lbu t0,queue_id
    xori t0,t0,4
    bne t0,t5,suffix_add_reject
    nop
    lw t1,sect_queues(t5)
    lw a2,suffix_submit_end
    subu t0,a2,t1
    sll v0,a1,6
    bne t0,v0,suffix_add_reject // Exact aligned extent, not a stale count.
    nop
    lw t3,hcomp_cgram_event_queues(t5)
    sll t0,a1,2
    addu t0,t3,t0
    lw v0,hcomp_cgram_event_ptr
    bne t0,v0,suffix_add_reject
    addiu a2,a2,-2*SECTION_SIZE // Final closed descriptor, not open.
    // Cheap terminal precheck before a possibly long marker-only scan.
    lhu t0,62(a2)
    bne t0,224,suffix_add_reject
    nop
    lbu t0,127(a2)
    bnez t0,suffix_add_reject
    nop
    lhu t0,62(t1)
    bne t0,0x4000,suffix_add_reject
    nop
    lw t0,36(t1)
    bnez t0,suffix_add_reject
    nop
    lw t0,52(t1)
    bnez t0,suffix_add_reject
    nop
    lw t0,56(t1)
    bne t0,0x00130400,suffix_add_reject
    nop
    // All records, including the extra open descriptor, are markers.
    // No writes or cache aliases, no untrusted read past the owned stream.
    ori v1,zero,0x8000
suffix_add_markers:
    lhu t0,2(t3)
    bne t0,v1,suffix_add_reject
    addiu t3,t3,4
    bne t3,v0,suffix_add_markers
    nop
    j suffix_add_first
    nop
.popsection
