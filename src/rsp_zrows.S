#include <rsp.inc>
#include "defines.h"

// Loaded into 13a8..178f while halted. Resident routines above 1790
// stay in IMEM. The two renderer entry points retain their load stubs.
// Build the next eight map indices and pixel offsets in parallel with
// the scalar loads for the current eight. Carry steps stay in lane order.
.macro affine_op stage
    .if \stage == 0
        // v10 holds X until step 4. Step 7 reuses it for the Y offset.
        vmudl $v10, $v01, $v15, 8
    .elseif \stage == 1
        vmudn $v06, $v03, $v15, 9
    .elseif \stage == 2
        vmudn $v07, $v01, $v15, 10
    .elseif \stage == 3
        vor   $v08, $v01, $v03, 0
    .elseif \stage == 4
        vand  $v05, $v10, $v15, 11
    .elseif \stage == 5
        vand  $v09, $v06, $v15, 12
    .elseif \stage == 6
        vand  $v07, $v07, $v15, 13
    .elseif \stage == 7
        vand  $v10, $v06, $v15, 14
    .elseif \stage == 8
        vand  $v08, $v08, $v16, 14
    .elseif \stage == 9
        vor   $v05, $v05, $v09, 0
    .elseif \stage == 10
        vor   $v07, $v07, $v10, 0
    .elseif \stage == 11
        vaddc $v00, $v00, $v04, 12
    .elseif \stage == 12
        vadd  $v01, $v01, $v11, 12
    .elseif \stage == 13
        veq   $v08, $v08, $v14, 0
    .elseif \stage == 14
        vaddc $v02, $v02, $v04, 13
    .elseif \stage == 15
        vadd  $v03, $v03, $v11, 13
    .endif
.endm

// A nonnegative halfword selects a pixel from the current character.
// Negative halfwords carry the map key. Only a change needs a second
// load from the parallel array of character offsets.
// Seed the first group's comparison with the sentinel from A4E.
// Later groups carry lane seven in v12 and replace just lanes 1..7
// with the first seven keys from A50. A30 holds the pixel offsets.
.macro compare_lanes
    sqv $v05, 0, 48, s0
    vor $v17, $v05, $v15, 15
    lqv $v12, 0, 0, s5
    lrv $v12, 0, 16, s5
    veq $v12, $v05, $v12, 0
    vmrg $v13, $v07, $v17, 0
    vor $v12, $v14, $v05, 15
.endm

.data
.word 0,0
.text
slot:
    .word 0x080007e5 // j overlay_load_main
    move v0, t0
project:
    lw s2, HCOMP_CGRAM_EVENT_CURSOR
    andi s1, t4, 255
    lw s4, VRAM_ADDRS
    addiu s2, s2, 0x6000
    addiu s3, s2, 0x2000
    // The extra six slots overlap command storage. Wait for the prior
    // RDP list to drain before borrowing it. The CPU publishes after HALT.
wait_prior_list:
    mfc0 t0, COP0_DP_STATUS
    andi t0, t0, 0x740
    bnez t0, wait_prior_list
    ori s8, zero, 0xf000
    addu s8, s8, s3
    // The overlay and its DMA helpers run above 13A8. Preserve the
    // extra 800 bytes in the inactive prefix, including nonzero data.
    li a0, 0x1000
    addiu a1, s8, 0x720
    .word 0x0c0007d1 // jal dma_read
    li a2, 0x31f
    li a0, VRAM_TABLE
    move a1, s8
    .word 0x0c0007c3 // jal dma_write
    li a2, 0xe80 - VRAM_TABLE - 1
    // The 128 map tags fit in AE0..B5F. A valid tag is a negative
    // signed byte. The character tags in A70..AA5 are unsigned IDs
    // in halfwords and use FFFF for empty. Neither reaches MODE7_BOUNDS.
    vxor $v14, $v14, $v14, 0
    // Walk toward the descriptor scratch base, seeding s0 for the rows.
    li t1, 0x9a0
    li s0, 0xa20
    vnor $v13, $v14, $v14, 0
clear_tags:
    sqv $v13, 0, 192, t1
    addiu t1, t1, 16
    bne t1, s0, clear_tags
    sqv $v14, 0, 304, t1
    li s7, -32641 // Sign-extended exterior descriptor 807F
    li s5, 0xa4e
    li a3, -1
    // Track the two halves relative to the first unrendered row.
    li t8, 16
    li t0, 0x20000010
    li t1, 0x0002007f
    li t2, 0x3f80000e
    li t3, 0x00708000
    sw t0, 0xa40
    sw t1, 0xa44
    sw t2, 0xa48
    sw t3, 0xa4c
    // CPU seeds the eight lane numbers before launch. CGRAM consumes
    // this scratch only after resume_dirty and always fills it first.
    lqv $v15, 0, 32, s0
    lpv $v18, 0, (HCOMP_CGRAM_PAIR_SCRATCH - 0x1000), zero
    // Count is in bits 0..7. The first header's byte offset begins
    // at bit 8. Keep s8 anchored to the original 240-row extent.
    srl t0, t4, 8
    addu s2, s2, t0
    sll t0, t0, 4
    addu s3, s3, t0
    // The resident mask's lane 4 is 0x0800, the eight-pixel stride.
    vor $v19, $v14, $v24, 12
    // Preserve the gather register. The row descriptors replace A50.
    sqv $v20, 0, 64, s0
    // Sixteen entries point at 100..5FF and B80..E7F. Each byte
    // is a halfword tag offset and six bits below the data address.
    // Fold character bit 6 into slot bit 2 to separate tiles 64
    // apart without adding work at lookup. A88..A97 lies in the gap
    // between tags A70..A83 and A9A..AA5. AC8..AD7 ends before AE0.
    vxor $v13, $v18, $v18, 12
    spv $v18, 8, 104, s0
    li t0, 0x10122a2c
    sw t0, 0xa90
    sw t0, 0xad4
    spv $v13, 8, 168, s0
    li t0, 0x2e303234
    sw t0, 0xa94
    sw t0, 0xad0
    // Each handed header arena starts on a 16-byte boundary.
    // Cache adjacent 16-byte headers in A00..A1F: the second row
    // reuses the upper half. A final odd row may read one extra
    // unused header within the reserved 8 KiB producer arena.
    .org 0xfc
line:
    xori t8, t8, 16
    bnez t8, header_ready
    ori a0, t8, 0xa00
    move a1, s2
    .word 0x0c0007d1 // jal dma_read
    li a2, 31
header_ready:
    lqv $v16, 0, 0, a0
    addiu s2, s2, 16
    li gp, -256
    // Each lane starts at origin + (lane * step). The low and middle
    // halves of the signed product are the fractional and integer parts.
    vmudn $v00, $v18, $v16, 12
    vsar  $v01, COP2_ACC_MD
    vmudn $v02, $v18, $v16, 13
    vsar  $v03, COP2_ACC_MD
    vmudn $v04, $v19, $v16, 0
    vsar  $v11, COP2_ACC_MD
    vaddc $v00, $v00, $v16, 9
    vadd  $v01, $v01, $v16, 8
    vaddc $v02, $v02, $v16, 11
    vadd  $v03, $v03, $v16, 10
    // Interleaved map byte offset, or an odd number outside of the map.
    .irp n,0,1,2,3,4,5,6,7
    affine_op (2*\n)
    .if \n == 6
    vmudn $v05, $v05, $v15, 10
    .endif
    affine_op (2*\n+1)
    .endr
    vmrg $v05, $v05, $v15, 11
    // A4E still holds 8000 from the constants. Before the sign bit
    // is added, map offsets are 0000..7FFE and the exterior is 007F.
    compare_lanes
    sqv $v13, 0, 0, s0
    sqv $v07, 0, 16, s0
    lh t2, 0xa20
    lh t4, 0xa22
    // Drain the last row before the first lookup or gather. If this
    // row needed a header DMA, dma_read already drained both requests.
wait_row:
    mfc0 t0, COP0_DMA_BUSY
    bnez t0, wait_row
    li t9, 127
    // Pin the eight return addresses used by character. Keep the padding
    // out of the per-group loop. Overlay byte 0 goes to IMEM 0x13a8.
    .org 0x1c8
    // t2 and t4 are the even and odd descriptors. The next use of each
    // follows its load by two lanes, keeping the branch clear of load stalls.
    // Prime the first lookahead. Later groups arrive with v10 ready.
    affine_op 0
group:
    bltzal t2, fetch
    addu t3, s6, t2
lane0:
    affine_op 1
    lh t2, 0xa24
    affine_op 2
    lbv $v20, 0, 0, t3

    affine_op 3
    bltzal t4, fetch
    addu t3, s6, t4
lane1:
    affine_op 4
    lh t4, 0xa26
    affine_op 5
    lbv $v20, 1, 0, t3

    affine_op 6
    bltzal t2, fetch
    addu t3, s6, t2
lane2:
    affine_op 7
    lh t2, 0xa28
    affine_op 8
    lbv $v20, 2, 0, t3

    affine_op 9
    bltzal t4, fetch
    addu t3, s6, t4
lane3:
    affine_op 10
    lh t4, 0xa2a
    affine_op 13
    lbv $v20, 3, 0, t3

    vmudn $v05, $v05, $v15, 10
    bltzal t2, fetch
    addu t3, s6, t2
lane4:
    affine_op 11
    lh t2, 0xa2c
    affine_op 12
    lbv $v20, 4, 0, t3

    vmrg $v05, $v05, $v15, 11
    bltzal t4, fetch
    addu t3, s6, t4
lane5:
    affine_op 14
    lh t4, 0xa2e
    affine_op 15
    lbv $v20, 5, 0, t3

    vor $v17, $v05, $v15, 15
    bltzal t2, fetch
    addu t3, s6, t2
lane6:
    sqv $v05, 0, 48, s0
    lrv $v12, 0, 16, s5
    lbv $v20, 6, 0, t3
    addiu gp, gp, 8
    // v01 has advanced and step 10 consumed the last Y offset.
    // Start the next group here, retaining the lane-seven link.
    affine_op 0

    bltzal t4, fetch
    addu t3, s6, t4
lane7:
    veq $v12, $v05, $v12, 0
    lbv $v20, 7, 0, t3
    vmrg $v13, $v07, $v17, 0
    sqv $v07, 0, 16, s0
    vor $v12, $v14, $v05, 15
    sdv $v20, 0, 248, gp
    sqv $v13, 0, 0, s0
    lh t2, 0xa20
    bnez gp, group
    lh t4, 0xa22

    // Only the completed 000..0FF row is live. Prepare the next
    // descriptors in A00..A5F while it drains. At most one header
    // or final restore read can queue behind this write.
    mtc0 zero, COP0_DMA_SPADDR
    mtc0 s3, COP0_DMA_RAMADDR
    li a2, 255
    mtc0 a2, COP0_DMA_WRITE
    addiu s1, s1, -1
    bnez s1, line
    addiu s3, s3, 256
    // Preserve the final scalar result and the incoming vector file.
    lbu t4, 255(zero)
    lqv $v20, 0, 64, s0
    li a0, VRAM_TABLE
    move a1, s8
    .word 0x0c0007d1 // jal dma_read
    li a2, 0xe80 - VRAM_TABLE - 1
    // Restore the queue tail first, then the shared 1000..131F
    // code from the main image before returning to the common prefix.
    li a0, 0x1000
    addiu a1, s8, 0x720
    .word 0x0c0007c3 // jal dma_write
    li a2, 0x31f
    lw a1, OVERLAY_MAIN_SRC
    .word 0x0c0007d1 // jal dma_read
    addiu a1, a1, -0x3a8
    li a0, TILE_TABLE
    .word 0x0800041c // j resume_dirty
    li a2, 1023

fetch:
    // Undo the delay-slot addition to recover the signed map key.
    subu t1, t3, s6
    beq t1, s7, exterior
    andi a2, ra, 0xfe0
    sra t6, t1, 8
    // The low seven bits of the signed tag are the row number.
    // Add it to the line index modulo 128, preserving the byte offset.
    sll t3, t6, 3
    addu t3, t3, t1
    andi t3, t3, 0x3ff
    srl t5, t3, 3
    lb t0, 0xae0(t5)
    // Nothing is in flight. On a hit, use this byte immediately.
    // A miss reloads the byte after DMA while keeping the lane offset.
    lbu t7, 0x601(t3)
    srl a2, a2, 4
    bne t0, t6, fetch_map
character_offset:
    lhu a2, (0xa30 - 0x56)(a2)
character:
    // Return directly when the previous character is still selected.
    bne t7, a3, select_character
    andi t6, t7, 0x4f
    jr ra
    addu t3, s6, a2
select_character:
    lbu t6, 0xa88(t6)
    sll a1, t7, 7
    addu a1, s4, a1
    lhu t0, 0xa70(t6)
    sll s6, t6, 6
    addiu s6, s6, 0x100
    beq t0, t7, return_texel
    move a3, t7
    mtc0 s6, COP0_DMA_SPADDR
    mtc0 a1, COP0_DMA_RAMADDR
    mtc0 t9, COP0_DMA_READ
    sh t7, 0xa70(t6)
1:
    mfc0 t0, COP0_DMA_BUSY
    bnez t0, 1b
    nop
return_texel:
    jr ra
    addu t3, s6, a2
fetch_map:
    addiu a0, t3, 0x600
    andi a1, t1, 0x7ff8
    mtc0 a0, COP0_DMA_SPADDR
    addu a1, s4, a1
    mtc0 a1, COP0_DMA_RAMADDR
    mtc0 zero, COP0_DMA_READ // Length 0..7 encodes one eight-byte line.
    sb t6, 0xae0(t5)
1:
    mfc0 t0, COP0_DMA_BUSY
    bnez t0, 1b
    nop
    b character
    lbu t7, 0x601(t3)
exterior:
    srl a2, a2, 4
    b character_offset
    move t7, zero

.org 0x3e0
    .word 0x080007df // j overlay_load_mode7
    nop
