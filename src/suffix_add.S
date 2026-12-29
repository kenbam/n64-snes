#include "defines.h"
// Full-add suffix: main BG3 + sub BG1/2/OBJ on one final
// suffix, preceded only by main BG3 without math. All rejects are read-only.
// Must be called after halted SP, preserving t4/t5/t6 and a0 for UI.
.pushsection keep.data.suffix_add,"aw",@progbits
.align 3
.set noreorder
.globl suffix_add_install,suffix_add_commit,suffix_add_reject
suffix_add_install:
    lbu t0,frame_done
    bnez t0,suffix_add_reject
    nop
    lbu t0,layer_set
    bnez t0,suffix_add_reject
    nop
    lbu t0,vblank_line
    bne t0,225,suffix_add_reject
    nop
    lbu t0,fb_border
    bne t0,8,suffix_add_reject
    nop
    lbu t0,brightness
    bne t0,16,suffix_add_reject
    nop
    lbu t0,hcomp_cgram_event_overflow
    bnez t0,suffix_add_reject
    nop
    lhu a1,hcomp_cgram_event_count
    addiu t0,a1,-4
    sltiu t0,t0,223 // 4..226: row0, distinct closed visible lines, extra open.
    beqz t0,suffix_add_reject
    nop
    j suffix_add_extent
    nop
    // Leave the existing scan, commit and later performance-sensitive
    // helpers at their original linked addresses.
    .org suffix_add_install + 0xa0
.globl suffix_add_first
suffix_add_first:
    lbu t0,63(t1)
    bnez t0,suffix_add_reject
    lbu t0,62(t1)
    bne t0,0x40,suffix_add_reject
    move t2,t1
    move t7,zero
suffix_add_scan:
    lw t0,36(t2) // No windows/fixed color.
    bnez t0,suffix_add_reject
    lhu t0,40(t2) // Main backdrop black.
    bnez t0,suffix_add_reject
    lhu t0,60(t2) // No TMW; priority-high Mode1, all 8x8 tile sizes.
    bne t0,8,suffix_add_reject
    lw t0,52(t2) // No object/color window configuration (CGWSEL in low byte).
    lw v0,56(t2) // CGADSUB / TS / TM / TSW.
    beq t2,a2,suffix_add_last
    nop
    bnez t0,suffix_add_reject
    nop
    li v1,0x00130400
    bne v0,v1,suffix_add_reject
    lbu t0,62(t2)
    andi t0,t0,0x80
    bnez t0,suffix_add_reject
    lbu t0,63(t2)
    beq t2,t1,suffix_add_advance
    sltu v1,t7,t0
    beqz v1,suffix_add_reject
    sltiu v1,t0,224
    beqz v1,suffix_add_reject
    nop
suffix_add_advance:
    move t7,t0
    b suffix_add_scan
    addiu t2,t2,SECTION_SIZE
suffix_add_last:
    bne t0,2,suffix_add_reject
    nop
    li v1,0x24130400
    bne v0,v1,suffix_add_reject
    lhu t0,62(t2)
    bne t0,224,suffix_add_reject // No OAM change/defer; last end224.
    lbu t0,-2(t2)
    andi t0,t0,0x20
    bnez t0,suffix_add_reject // Previous rows must have retired their deferred layers.
    nop
    beqz t7,suffix_add_reject // Require nonempty first part and suffix.
    nop
suffix_add_commit:
    // No state changes before every predicate above passed.
    // Top only main BG3: priority mode1 normal is equivalent with no other layers.
    li t0,1
suffix_add_edit_top:
    sb zero,57(t1)
    sb t0,61(t1)
    addiu t1,t1,SECTION_SIZE
    bne t1,a2,suffix_add_edit_top
    nop
    // Last section: two main BG3 passes before auxiliary target/clear, then sub stack.
    li t0,0x17
    sb t0,57(t1)
    sb zero,58(t1)
    lui t3,0xa400
    la t7,rsp_clip_text_start
    sw t7,0xF40(t3)
    li t0,0x0646C0D8
    sw t0,LAYER_CHART+128(t3)
    li t0,0xF0808109
    sw t0,LAYER_CHART+132(t3)
    li t0,0x08824948
    sw t0,LAYER_CHART+136(t3)
    li t0,0x83FF0000
    sw t0,LAYER_CHART+140(t3)
    j update_menu
    nop
suffix_add_reject:
    j clip_frame
    nop

.popsection
