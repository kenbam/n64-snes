#include <rsp.inc>
#include "defines.h"

// Loaded into 13a8..178f while halted. Resident routines above 1790
// stay in IMEM. The two renderer entry points retain their load stubs.
// Build the next eight map indices and pixel offsets in parallel with
// the scalar loads for the current eight. Carry steps stay in lane order.
.macro affine_op stage
    .if \stage == 0
        vmudl $v05, $v01, $v15, 8
    .elseif \stage == 1
        vmudn $v06, $v03, $v15, 9
    .elseif \stage == 2
        vmudn $v07, $v01, $v15, 10
    .elseif \stage == 3
        vor   $v08, $v01, $v03, 0
    .elseif \stage == 4
        vand  $v05, $v05, $v15, 11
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
// Shift the keys in A50 by one pixel using the preceding group's last
// key in A4E. Save all eight offsets in A30 for the slow path.
.macro compare_lanes
    sqv $v05, 0, 16, s7
    vor $v17, $v05, $v15, 15
    lqv $v12, 0, 0, s5
    lrv $v12, 0, 16, s5
    ssv $v05, 14, 0, s5
    veq $v12, $v05, $v12, 0
    vmrg $v13, $v07, $v17, 0
.endm

.data
.word 0,0
.text
slot:
    .word 0x080007e5 // j overlay_load_main
    move v0, t0
project:
    lw s2, HCOMP_CGRAM_EVENT_CURSOR
    move s1, t4
    lw s4, VRAM_ADDRS
    addiu s2, s2, 0x6000
    addiu s3, s2, 0x2000
    // Borrow the non-persistent tile workspace and spill dirty flags,
    // OAM and decode scratch while the map and character caches are live.
    ori s8, zero, 0xf000
    addu s8, s8, s3
    li a0, VRAM_TABLE
    move a1, s8
    .word 0x0c0007c3 // jal dma_write
    li a2, MODE7_BOUNDS - VRAM_TABLE - 1
    li t0, -1
    li t1, 0x900
    li t2, 0xa10
clear_tags:
    sw t0, 0(t1)
    sw t0, 4(t1)
    sw t0, 8(t1)
    addiu t1, t1, 16
    bne t1, t2, clear_tags
    sw t0, -4(t1)
    li s7, 0xa40
    li s5, 0xa4e
    li a3, -1
    // Read length minus one for map blocks and full characters.
    li t8, 7
    li t9, 127
    li s0, 0xa20
    li t0, 0x20000010
    li t1, 0x0002007f
    li t2, 0x3f80000e
    li t3, 0x00708000
    sw t0, 0xa40
    sw t1, 0xa44
    sw t2, 0xa48
    sw t3, 0xa4c
    li t0, 0x00000100
    li t1, 0x02000300
    li t2, 0x04000500
    li t3, 0x06000700
    sw t0, 0xa50
    sw t1, 0xa54
    sw t2, 0xa58
    sw t3, 0xa5c
    li t0, 0x08000800
    sw t0, 0xa60
    sw t0, 0xa64
    sw t0, 0xa68
    sw t0, 0xa6c
    lqv $v15, 0, 32, s0
    lqv $v18, 0, 48, s0
    lqv $v19, 0, 64, s0
    // Preserve the gather register in the slot just consumed by v19.
    sqv $v20, 0, 64, s0
    vxor $v14, $v14, $v14, 0
    // Consume the alignment gap just once, before the first row.
    .org 0x108
line:
    li a0, 0xa10
    move a1, s2
    .word 0x0c0007d1 // jal dma_read
    li a2, 15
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
    sh a2, 0(s5) // 15 is no map offset, so the line's first pixel asks for its entry
    compare_lanes
    sqv $v13, 0, 0, s0
    sqv $v07, 0, 16, s0
    lh t2, 0xa20
    lh t4, 0xa22
    // Pin the eight return addresses used by character. Keep the padding
    // out of the per-group loop. Overlay byte 0 goes to IMEM 0x13a8.
    .org 0x1c8
group:
    // t2 and t4 are the even and odd descriptors. The next use of each
    // follows its load by two lanes, keeping the branch clear of load stalls.
    affine_op 0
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
    sqv $v05, 0, 16, s7
    lqv $v12, 0, 0, s5
    lrv $v12, 0, 16, s5
    lbv $v20, 6, 0, t3
    addiu gp, gp, 8

    bltzal t4, fetch
    addu t3, s6, t4
lane7:
    veq $v12, $v05, $v12, 0
    lbv $v20, 7, 0, t3
    vmrg $v13, $v07, $v17, 0
    ssv $v05, 14, 0, s5
    sqv $v07, 0, 16, s0
    sqv $v13, 0, 0, s0
    sdv $v20, 0, 248, gp
    lh t2, 0xa20
    bnez gp, group
    lh t4, 0xa22

    move a0, zero
    move a1, s3
    .word 0x0c0007c3 // jal dma_write
    li a2, 255
    addiu s1, s1, -1
    bnez s1, line
    addiu s3, s3, 256
    // Preserve the final scalar result and the incoming vector file.
    lbu t4, 255(zero)
    lqv $v20, 0, 64, s0
    li a0, VRAM_TABLE
    move a1, s8
    .word 0x0c0007d1 // jal dma_read
    li a2, MODE7_BOUNDS - VRAM_TABLE - 1
    li a0, TILE_TABLE
    .word 0x0800041d // j resume_dirty
    li a2, 1023

fetch:
    // Undo the delay-slot addition to recover the signed map key.
    subu t1, t3, s6
    andi t6, t1, 1
    bnez t6, exterior
    srl t6, t1, 5
    // Each pair of tag bytes covers eight cached map bytes.
    xor t6, t6, t1
    andi t6, t6, 0x3f8
    srl t5, t6, 2
    lhu t0, 0x900(t5)
    andi t7, t1, 0x7ff8
    andi t3, t1, 6
    beq t0, t7, map_hit
    addu t3, t3, t6
    addiu a0, t6, 0x500
    mtc0 a0, COP0_DMA_SPADDR
    addu a1, s4, t7
    mtc0 a1, COP0_DMA_RAMADDR
    mtc0 t8, COP0_DMA_READ
    sh t7, 0x900(t5)
1:
    mfc0 t0, COP0_DMA_BUSY
    bnez t0, 1b
    nop
map_hit:
    lbu t7, 0x501(t3)
character:
    // Links 157c 1598 15b4 15d0 15ec 1608 1624 1640 select offsets
    // A30..A3E. The linked row test checks every branch and its delay slot.
    andi a2, ra, 0xfe0
    srl a2, a2, 4
    lhu a2, (0xa30 - 0x56)(a2)
    // Neighboring map entries often reference the same character. Only
    // this path can replace a character, so s6 still addresses the last one.
    beq t7, a3, return_texel
    move a3, t7
    srl t6, t7, 2
    xor t6, t6, t7
    andi t6, t6, 7
    sll t6, t6, 1
    lhu t0, 0xa00(t6)
    sll s6, t6, 6
    addiu s6, s6, 0x100
    beq t0, t7, return_texel
    sll a1, t7, 7
    mtc0 s6, COP0_DMA_SPADDR
    addu a1, s4, a1
    mtc0 a1, COP0_DMA_RAMADDR
    mtc0 t9, COP0_DMA_READ
    sh t7, 0xa00(t6)
1:
    mfc0 t0, COP0_DMA_BUSY
    bnez t0, 1b
    nop
return_texel:
    jr ra
    addu t3, s6, a2
exterior:
    b character
    move t7, zero

.org 0x3e0
    .word 0x080007df // j overlay_load_mode7
    nop
