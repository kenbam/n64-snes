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

#include <rsp.inc>
#include "defines.h"

.data

// Empty values that are defined as macros
.byte 0:VRAM_ADDRS

// Frame values that aren't empty by default
vram_addrs: .word VRAM_BUFFER, 0 // Set by CPU
palette_ptr: .word PALETTE_QUEUE1, PALETTE_QUEUE2
oam_ptr: .word OAM_QUEUE1, OAM_QUEUE2
dirty_ptr: .word DIRTY_QUEUE1, DIRTY_QUEUE2
section_ptr: .word SECTION_QUEUE1, SECTION_QUEUE2
framebuffer: .word FRAMEBUFFER1, FRAMEBUFFER2

rdp_init:
    // RDP commands that only need to run once
    .dword 0x2F0088FF00040001 // Set Other Modes
    .dword 0x39000000FFFFFFFF // Set Blend Color
    .dword 0x3510810000000000 // Set Tile (palette)
    .dword 0x3550000001054150 // Set Tile (block)
    .dword 0x3548020002054150 // Set Tile (regular)
    .dword 0x320000000201F01F // Set Tile Size (regular)
    .dword 0x3548080003054150 // Set Tile (mode 7)
    .dword 0x320000000307F07F // Set Tile Size (mode 7)

rdp_frame:
    // RDP commands that run at the start of a frame
    .dword 0x3F10011700000000 // Set Color Image
    .dword 0x3D10000000000000 // Set Texture Image (palette)
    .dword 0x33000000003FF000 // Load Block (palette)

rdp_fill:
    // RDP commands that run when filling the backdrop
    .dword 0x2800000000000000 // Sync Tile
    .dword 0x2D030020004303A0 // Set Scissor
    .dword 0x3A00000000000000 // Set Primitive Color
    .dword 0x3C080E10001D86C3 // Set Combine (primitive)
    .dword 0x3642F3A000030020 // Fill Rectangle
    .dword 0x2700000000000000 // Sync Pipe
    .dword 0x3C080E10001C8241 // Set Combine (texture)

rdp_window:
    // RDP commands that run when changing window segments
    .dword 0x2800000000000000 // Sync Tile
    .dword 0x2D030020004303A0 // Set Scissor

rdp_tile:
    // RDP commands that run when a regular tile is drawn
    .dword 0x3D50000300000000 // Set Texture Image (texture)
    .dword 0x2800000000000000 // Sync Tile
    .dword 0x330000000101F800 // Load Block (texture)
    .dword 0x2400000002000000 // Texture Rectangle 1
    .dword 0x0000000004000400 // Texture Rectangle 2

rdp_tile7:
    // RDP commands that run when a mode 7 tile is drawn
    .dword 0x3D50000300000000 // Set Texture Image (texture)
    .dword 0x2800000000000000 // Sync Tile
    .dword 0x330000000107F200 // Load Block (one Mode 7 source tile row)
    .dword 0x0A83000000000000 // Texture Triangle 1
    .dword 0x0100000000000000 // Texture Triangle 2
    .dword 0x0000000000000000 // Texture Triangle 3
    .dword 0x0000000000000000 // Texture Triangle 4
    .dword 0x0010000040000000 // Texture Triangle 5
    .dword 0x0020000000000000 // Texture Triangle 6
    .dword 0x0000000000000000 // Texture Triangle 7
    .dword 0x0000000000000000 // Texture Triangle 8
    .dword 0x0200000000000000 // Texture Triangle 9
    .dword 0x0000000000000000 // Texture Triangle 10
    .dword 0x0000000000000000 // Texture Triangle 11
    .dword 0x0000000000000000 // Texture Triangle 12

tile_params:
    // S/T coordinates and gradients along X/Y
    .dword 0x0000000004000400 // No mirror
    .dword 0x00E00000FC000400 // X-mirror
    .dword 0x000000E00400FC00 // Y-mirror
    .dword 0x00E000E0FC00FC00 // XY-mirror

layer_chart:
    // Bit 7: object, bit 6: BG priority, bits 3-2: BG type, bits 1-0: index
    // BG type: 0 = rotscale, 1 = 4-color, 2 = 16-color, 3 = 256-color
    // Offset-per-tile, hi-res, and EXTBG are unimplemented
    .byte 0x07, 0x06, 0x80, 0x47, 0x46, 0x81, 0x05, 0x04, 0x82, 0x45, 0x44, 0x83, 0, 0, 0, 0 // Mode 0
    .byte 0x06, 0x80, 0x46, 0x81, 0x09, 0x08, 0x82, 0x49, 0x48, 0x83, 0x00, 0x00, 0, 0, 0, 0 // Mode 1 (BG3 normal)
    .byte 0x09, 0x80, 0x08, 0x81, 0x49, 0x82, 0x48, 0x83, 0x00, 0x00, 0x00, 0x00, 0, 0, 0, 0 // Mode 2
    .byte 0x09, 0x80, 0x0C, 0x81, 0x49, 0x82, 0x4C, 0x83, 0x00, 0x00, 0x00, 0x00, 0, 0, 0, 0 // Mode 3
    .byte 0x05, 0x80, 0x0C, 0x81, 0x45, 0x82, 0x4C, 0x83, 0x00, 0x00, 0x00, 0x00, 0, 0, 0, 0 // Mode 4
    .byte 0x05, 0x80, 0x08, 0x81, 0x45, 0x82, 0x48, 0x83, 0x00, 0x00, 0x00, 0x00, 0, 0, 0, 0 // Mode 5
    .byte 0x80, 0x08, 0x81, 0x82, 0x48, 0x83, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0, 0, 0, 0 // Mode 6
    .byte 0x80, 0x40, 0x81, 0x82, 0x83, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0, 0, 0, 0 // Mode 7
    .byte 0x06, 0x80, 0x81, 0x09, 0x08, 0x82, 0x49, 0x48, 0x83, 0x46, 0x00, 0x00, 0, 0, 0, 0 // Mode 1 (BG3 high)

obj_sizes:
    // Possible object sizes; bytes are small X, small Y, large X, large Y
    .word 0x08081010, 0x08082020, 0x08084040, 0x10102020
    .word 0x10104040, 0x20204040, 0x10202040, 0x10202020

fill_jumps: .word fill_backdrop, fill_win, fill_notwin, fill_main // Backdrop fill functions
tile_jumps: .word decode_tile4, decode_tile16, decode_tile256 // Tile decoding functions
shared_jumps: .word shared_decode4, shared_decode16, shared_decode256 // Shared decoding functions
cache_rets: .word get_offsets, start_objects // Return addresses after clearing cache
cache_ptrs: .word TILE_CACHE_BG, TILE_CACHE_OBJ, TILE_STATS_BG, TILE_STATS_OBJ, OBJECT_CACHE // RDRAM cache pointers
scrn_ofsv: .hword 0x0000, 0x0000, 0x0800, 0x1000 // Vertical screen address offsets
shift_table: .byte 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40, 0x80 // Lookup table for (1 << i)

// 32-bit constants
texrec_ofs: .word 0x22020020
fillrec_mask: .word 0xFF000FFF
ldblk_bits: .word 0x01000200
mode7_mask: .word 0x0003FFFF

// Reserve renderer overlay source pointers without moving vector data.
.byte 0:(OVERLAY_MAIN_SRC - PRIO_CHECKS)
overlay_main_src: .word 0
overlay_mode7_src: .word 0
// Two immutable batches after the CGRAM write scratch at EB0..EB7.
.byte 0:(0xEB8 - (OVERLAY_MODE7_SRC + 4))
half_begin:
    .dword 0x2700000000000000
    .dword 0x3800000000000080
    .dword 0x2F0088FF04404041
half_end:
    .dword 0x2700000000000000
    .dword 0x3800000000000000
    .dword 0x2F0088FF00040001
// BG3/4 cache storage is dead until the auxiliary screen has been consumed.
    .dword 0x2700000000000000
    .word 0x3F100117, TILE_CACHE_BG + 0x20000 - 280*16
    .dword 0x2D030040004303C0
    .dword 0x3A000000000000FF
    .dword 0x3C080E10001D86C3
    .dword 0x364303C000030040
    .dword 0x2700000000000000
    .dword 0x3C080E10001C8241
    .dword 0x2800000000000000
    .hword 0xF83E,0x07C0,0x0040,0x0800,0xF800,0,0,1
    .word 0
    .word 0
    .dword 0x2700000000000000
    .word 0x3F100117,0
    .dword 0x2900000000000000
.byte 0:(VEC_DATA - 0xF60)

vec_data:
    // Constants that are always kept in vector registers
    .hword 0x0002, 0x0000, 0x0002, 0x0000, 0x0000, 0x0000, 0x0000, 0x0000 // Tile increment
    .hword 0x8000, 0x4000, 0x2000, 0x1000, 0x0800, 0x0400, 0x0200, 0x0100 // Mask
    .hword 0x0100, 0x0100, 0x0100, 0x0100, 0x0100, 0x0100, 0x0100, 0x0100 // Shift byte
    .hword 0x0002, 0x0004, 0x0008, 0x0010, 0x0020, 0x0040, 0x0080, 0x0100 // Shift 1
    .hword 0x0004, 0x0008, 0x0010, 0x0020, 0x0040, 0x0080, 0x0100, 0x0200 // Shift 2
    .hword 0x0008, 0x0010, 0x0020, 0x0040, 0x0080, 0x0100, 0x0200, 0x0400 // Shift 3
    .hword 0x0010, 0x0020, 0x0040, 0x0080, 0x0100, 0x0200, 0x0400, 0x0800 // Shift 4
    .hword 0x0010, 0x0010, 0x0010, 0x0010, 0x0010, 0x0010, 0x0010, 0x0010 // Shift 5
    .hword 0x0000, 0x0000, 0x0000, 0x0000, 0x0000, 0x0000, 0x0000, 0x0000 // Zero

.text

main:
    // Load the constants for vector math
    lqv $v23, 0, -0x90, zero
    lqv $v24, 0, -0x80, zero
    lqv $v25, 0, -0x70, zero
    lqv $v26, 0, -0x60, zero
    lqv $v27, 0, -0x50, zero
    lqv $v28, 0, -0x40, zero
    lqv $v29, 0, -0x30, zero
    lqv $v30, 0, -0x20, zero
    lqv $v31, 0, -0x10, zero

    // Run the RDP initialization commands
    li t0, 0x2 // Use DMEM
    mtc0 t0, COP0_DP_STATUS
    li a0, RDP_INIT
    jal rdp_send
    li a1, RDP_FRAME
    li sp, 0 // Frame index

draw_frame:
    // The producer fills records backwards from VRAM_COPY_LAST while SP is halted.
    // t1 is a signed displacement. The final descriptor is outside OAM.
    li a0, TILE_TABLE
    lw t1, VRAM_COPY_HEAD
vram_loop:
    lw a2, VRAM_COPY_LAST(t1)
    jal dma_read
    lw a1, VRAM_COPY_LAST + 4(t1)
    jal dma_write
    lw a1, VRAM_COPY_LAST + 8(t1)
    bnez t1, vram_loop
    addiu t1, t1, VRAM_COPY_STEP
    li a2, 0x3FF
    lw t4, AFFINE_COUNT
    bnez t4, draw_bg + 8
    mtc0 zero, COP0_SEMAPHORE

    // The VRAM copy above leaves a0 at TILE_TABLE.
resume_dirty:
    jal dma_read
    lw a1, DIRTY_PTR(sp)

    // Combine new dirty bits with the previous table
    li t1, VRAM_TABLE
    addi t2, t1, 0x400
table_loop:
    lqv $v00, 0, 0, t1
    lqv $v01, 0, 0, a0
    addi a0, a0, 16
    vor $v00, $v00, $v01, 0
    sqv $v00, 0, 0, t1
    bne t1, t2, table_loop
    addi t1, t1, 16

    // Update the RDP framebuffer and palette addresses
    lw t0, FRAMEBUFFER(sp)
    lw t1, PALETTE_PTR(sp)
    addi t0, t0, 280 * -16 // Underflow offset
    sw t0, RDP_FRAME + 4
    sw t1, RDP_FRAME + 12

    // Run the RDP to start the frame
    li a0, RDP_FRAME
    jal rdp_send
    li a1, RDP_FILL
    li k1, 0 // Section bound

next_section:
    // Finish the frame after the last section is done
    lw t0, FRAME_END(sp)
    beq k1, t0, next_frame

    // Load values for the next section
    li a0, BGHOFS
    lw a1, SECTION_PTR(sp)
    jal dma_read
    li a2, SECTION_SIZE - 1
    addi a1, a1, SECTION_SIZE
    sw a1, SECTION_PTR(sp)

    // Set the section bounds, then replay this section's typed CGRAM epoch.
    // Direct branch keeps the fixed pre-overlay instruction count unchanged.
    b hcomp_cgram_consume
    move k0, k1
hcomp_cgram_return:

    // Check if this section has an OAM update
    lbu t0, STAT_FLAGS
    andi t0, t0, 0x40
    beqz t0, oam_skip

    // Update OAM for the following sections
    li a0, OAM
    lw a1, OAM_PTR(sp)
    addi t0, a1, 0x220
    sw t0, OAM_PTR(sp)
    jal dma_read
    li a2, 0x21F

    // Get the index of the last object in rotation
    lhu t1, OAMADD
    andi v1, t1, 0x8000
    beqz v1, init_cache
    lw t0, FB_OFFSET(sp)
    andi v1, t1, 0xFE
    sll v1, v1, 1

init_cache:
    // Initialize values for building the object cache
    // FB_OFFSET is 8 or 16, so this is 255 minus twice the offset.
    sll t0, t0, 1
    xori t8, t0, 255 // Y-bound
    li t7, 0x3000 // Priority

next_priority:
    // Reset indices for the next object priority
    li t6, TILE_TABLE + 0x200 // Cache index
    move t9, v1 // OAM index
start_cache:
    addi t9, t9, -4
    andi t9, t9, 0x1FC

cache_object:
    // Read object data and skip if it doesn't match the current priority
    lw t1, OAM(t9)
    andi t0, t1, 0x3000
    bne t0, t7, cache_next

    // Read the 2 additional object bits
    srl t2, t9, 4
    lbu t2, OAM + 0x200(t2)
    srl t3, t9, 1
    andi t3, t3, 0x6
    srl t2, t2, t3

    // Get the object's size based on the large bit
    lbu t4, OBSEL
    andi t3, t2, 0x2 // Large
    andi t4, t4, 0xE0
    srl t4, t4, 3
    or v0, t3, t4
    lbu s0, OBJ_SIZES + 0(v0) // X-size
    lbu s1, OBJ_SIZES + 1(v0) // Y-size

    // Get the object's Y-coordinate, wrapped past screen bounds
    srl t3, t1, 24
    slt t4, t8, t3
    sll t4, t4, 8
    subu s8, t3, t4

    // Skip the object if it doesn't occupy any visible scanlines
    add t4, s8, s1
    blez t4, cache_next

    // Get the object's X-coordinate, wrapped past pixel 256
    lbu t5, OAM + 1(t9)
    sll t0, t2, 31 // Upper X
    sra t0, t0, 23
    or s2, t5, t0

    // Skip the object if it doesn't occupy any visible pixels
    add t0, s2, s0
    and t0, t0, s2
    sra t0, t0, 8
    bnez t0, cache_next

    // Build and write a 32-bit cache value for the object
    sll t0, s8, 7 // Y-coordinate
    srl t3, t9, 2
    or t0, t0, t3 // OAM index
    sh t0, 0(t6)
    sll t0, s2, 7 // X-coordinate
    or t0, t0, v0 // Size index
    sh t0, 2(t6)
    addi t6, t6, 4

cache_next:
    // Move to the next object until finished
    bne t9, v1, start_cache
    addi t0, zero, -1

finish_cache:
    // The exact list end is known before the full priority DMA.
    // Store one only if no object advanced the initial cursor.
    sw t0, (t6)
    srl t5, t7, 12
    sltiu t0, t6, TILE_TABLE + 0x201
    sb t0, OBJ_EMPTY_FLAGS(t5)

    // DMA the current priority's cache list to RDRAM
    li a0, TILE_TABLE + 0x200
    lw a1, CACHE_PTRS + 16
    srl t0, t7, 3
    add a1, a1, t0
    jal dma_write
    li a2, 0x1FF

    // Move to the next priority until finished
    bnez t7, next_priority
    addi t7, t7, -0x1000

oam_skip:
    // Update the RDP scissor and fill bounds for the section
    lw t0, FB_OFFSET(sp)
    add t1, t0, k0
    sll t1, t1, 2
    sh t1, RDP_FILL + 38
    // Fill only this section. The layer scissor and tile traversal include
    // the preceding deferred rows, whose backdrops were filled in order.
    lb t4, STAT_FLAGS
    andi t3, t4, 31
    sub k0, k0, t3
    sll t3, t3, 2
    sub t1, t1, t3
    sh t1, RDP_FILL + 10
    add t2, t0, k1
    sll t2, t2, 2
    sh t2, RDP_FILL + 14
    sh t2, RDP_FILL + 34

    // Set some values for filling the backdrop
    lw t0, FILLREC_MASK
    lw t5, RDP_FILL + 36
    lw t6, RDP_FILL + 32
    and t5, t5, t0
    and t6, t6, t0
    li t7, 0 // Left bound
    li t8, 255 // Right bound
    li t9, 0 // Segment ordinal; zero means first segment

    // Clear the backdrop if force blank is enabled
    bgez t4, not_blank
    lhu s0, SUB_COLOR
    b fill_backdrop
    li s0, 0

fill_main:
    // No backdrop math: use Main across the whole section.
    b fill_backdrop
    lhu s0, MAIN_COLOR

hcomp_cgram_consume:
fill_win:
    // Reclaim the legacy 8-instruction padding without moving the fixed
    // renderer slot. EA0 is the CPU-published logical 4-byte record cursor.
    lw t6, HCOMP_CGRAM_EVENT_CURSOR
    andi t7, t6, 0x4
fill_notwin:
    bnez t7, hcomp_cgram_pair_ready
use_window:
    li a0, HCOMP_CGRAM_PAIR_SCRATCH
    move a1, t6
    jal dma_read
    li a2, 0x7
    b hcomp_cgram_pair_ready

not_blank:
    // Only bit 5 of CGADSUB reaches the sign bit.
    lbu t0, CGADSUB
    beqz s0, fill_main
    sll t0, t0, 26 // Move CGADSUB backdrop bit 5 into the sign bit
    bltzal t0, calc_color_window_segments
    lhu s0, MAIN_COLOR

fill_backdrop:
    // Update the RDP fill bounds for a window segment
    sltu t0, zero, t9
    addi t1, t7, 12
    add t1, t1, t0
    sll t1, t1, 14
    or t0, t5, t1
    sw t0, RDP_FILL + 36
    addi t1, t8, 13
    sll t1, t1, 14
    or t0, t6, t1
    sw t0, RDP_FILL + 32

    // Update the RDP primitive color for the segment
    andi t0, s0, 0x3E // B
    sll t0, t0, 10
    andi t1, s0, 0x7C0 // G
    sll t1, t1, 13
    or t0, t0, t1
    andi t1, s0, 0xF800 // R
    sll t1, t1, 16
    or t0, t0, t1
    ori t0, t0, 0xFF
    sw t0, RDP_FILL + 20

    // Run the RDP to fill the segment
    li a0, RDP_FILL
    jal rdp_send
    li a1, RDP_WINDOW

    // Swap the main and sub colors
    move t0, s0
    move s0, s1
    move s1, t0

    // Move to the next segment until the section is done
    addi t9, t9, 1
    move t7, t8
    bne t7, 255, fill_backdrop
    lbu t8, WIN_BOUNDS(t9)

    // Skip layers for force blank, or set the initial lookup offset
    lbu s3, BG_MODE
    andi t4, t4, 0xA0 // forced blank or deferred layers
    bnez t4, next_section
    andi s3, s3, 0xF
    sll s3, s3, 4

    // Reset the background priority status
    sw zero, PRIO_CHECKS + 0
    // The CPU only sets this seed after proving that every visible
    // BG3-low tile is transparent. Skip its empty pass and still visit
    // BG3-high. The ordinary chart leaves both priority flags clear.
    lw t0, LAYER_CHART + 140
    sll t0, t0, 16
    sw t0, PRIO_CHECKS + 4

    // Create a layer mask based on main and sub masks, with shared layers on top
    // The menu can swap the order of the screens. Only the low half of s7 is live.
    lw t0, MASK_SEL(sp)
    lbu s7, TS(t0)
    xori t0, t0, 0x1
    lbu t0, TS(t0)
    and t1, t0, s7 // Shared
    sub s7, s7, t1
    sll t0, t0, 8
    or s7, s7, t0

next_layer:
    // Look up the next layer and check if it's BG or OBJ
    // Layers are drawn in an order that mimics priority without slow depth testing
    // This isn't fully accurate; OBJ priority effects like SMB3 pipes won't work
    lb t0, LAYER_CHART(s3)
    addi s3, s3, 1
    bltz t0, draw_obj
    li t1, 0x40
    beq t0, t1, draw_mode7_entry
    andi t1, s7, 0x1 // Enable
    bnez t0, draw_bg
    andi t3, t0, 0x3 // Index

    // Move to the next screen's layers until the section is finished
    // Drain a short pending Mode 7 packet before leaving this screen.
    // The shift drops the low mask and leaves bit 23 outside both masks.
    bltzal s7, rows_drain
    srl s7, s7, 8
    beqz s7, next_section
    andi s3, s3, 0xF0
    b next_layer
    nop

    // Fixed renderer overlay begins on a 64-bit DMA boundary.
    .align 3
draw_bg:
get_offsets:
decode_tile4:
decode_tile16:
decode_tile256:
    // Fault stub: regular BG state has live t0. Preserve it across resident
    // dma_read in v0, then the loader restores it before re-entering draw_bg.
    b overlay_load_main
    move v0, t0


draw_mode7_impl:
    // Skip the layer if the BG is disabled
    // TODO: implement windows for mode 7
    beqz t1, next_layer
    lh t0, M7HOFS
    // BG1 offsets are ten-bit. A negative word identifies a prepared span.
    lw a1, BGHOFS
    bltz a1, mode7_rows
    move a0, zero
    lh t1, M7VOFS
    lh t2, M7X
    lh t3, M7Y
    lh s2, M7A
    lh s4, M7B
    lh s5, M7C
    lh s6, M7D
    sub t0, t0, t2
    sub t1, t1, t3

    // Clip each difference to its sign and ten low bits.
    srl a0, t0, 3
    andi a0, a0, 1024
    andi t0, t0, 1023
    sub t0, t0, a0
    srl a0, t1, 3
    andi a0, a0, 1024
    andi t1, t1, 1023
    sub t1, t1, a0

    sll t3, t3, 8
    // Clear the position keys for every new section and check whether
    // the independent axes fit four source tiles (floor(24*256/7)).
    jal mode7_setup
    addi t4, s1, 1
    bnez t5, mode7_origin
    li t6, -1

    // Drop the six low bits of each scroll product separately. The
    // remaining vertical term can advance at full precision because
    // the other terms in that coordinate are multiples of 64.
    move a0, t1
    jal multiply
    move a1, s6
    li t6, -64
    and v0, v0, t6
    add t3, t3, v0
    move t1, zero
mode7_origin:
    add t1, t1, t4
    sll t2, t2, 8
    // Group products by the preserved multiplicand; each term retains its
    // original independently masked or full precision contribution.
    move a0, t0
    jal multiply
    move a1, s2
    and v0, v0, t6
    add t2, t2, v0
    jal multiply
    move a1, s5
    add t3, t3, v0
    move a0, t1
    jal multiply
    move a1, s4
    add t8, t2, v0
    jal multiply
    move a1, s6
    add t9, t3, v0

    // [B D A C] from signed 8.8 to 16.16 in units of 1/32 texel.
    mtc2 s4, $v00, 0
    mtc2 s6, $v00, 2
    mtc2 s2, $v00, 4
    mtc2 s5, $v00, 6
    vmudm $v02, $v00, $v24, 10
    vsar $v03, COP2_ACC_LO
    li t0, RDP_TILE7
    slv $v02, 4, 64, t0
    slv $v03, 4, 80, t0
    slv $v02, 0, 88, t0
    // Edge fraction for scaling. Preserve stepping for rotation and oversized spans.
    bnez t5, mode7_width
    sw zero, 104(t0)
    slv $v03, 0, 104, t0

mode7_width:
    // Draw 8-pixel or 16-pixel mode 7 tiles based on horizontal scaling
    addi t0, s2, 0x100
    addi t1, s5, 0x100
    or t0, t0, t1
    sltiu t0, t0, 0x200

    // Determine mode 7 tile height from the lower section bound
    sub a0, k1, t4 // t4 = first line + 1
    bltu a0, 7, calc_bounds
    addi t7, t0, 3 // Width shift
    li a0, 7

calc_bounds:
    // Calculate the min and max X-offsets within a mode 7 tile
    jal multiply
    move a1, s4
    jal min_max
    move a1, s2
    sw v0, MODE7_BOUNDS + 0
    sw v1, MODE7_BOUNDS + 4

    // Calculate the min and max Y-offsets within a mode 7 tile
    jal multiply
    move a1, s6
    jal min_max
    move a1, s5
    sw v0, MODE7_BOUNDS + 8
    b bounds_skip
    sw v1, MODE7_BOUNDS + 12

draw_row7:
    // Recalculate bounds if the tile height can be reduced
    sub a0, k1, s1
    addi a0, a0, -1
    bltu a0, 7, calc_bounds

bounds_skip:
    // X in framebuffer coordinates, including the left border
    li s0, 12

    // Update the RDP draw command with the tile's Y-coordinate
    lw t0, FB_OFFSET(sp)
    add t0, t0, s1
    sll t0, t0, 2
    addi t1, t0, 8 << 2
    sh t1, RDP_TILE7 + 26 // y3
    sh t0, RDP_TILE7 + 28 // y2
    sh t0, RDP_TILE7 + 30 // y1

next_tile7:
    // Update the RDP draw command with the tile's X-coordinate
    lbu t0, SHIFT_TABLE(t7)
    sh s0, RDP_TILE7 + 40 // x3
    sh s0, RDP_TILE7 + 48 // x2
    add s0, s0, t0
    sh s0, RDP_TILE7 + 32 // x1

    // First source tile along S, in signed tile coordinates
    lw t0, MODE7_BOUNDS + 0
    add t2, t0, t8
    sra s8, t2, 11

    // Calculate how many tiles wide the texture should be
    lw t0, MODE7_BOUNDS + 4
    add t3, t0, t8
    sra t0, t3, 11
    sub v0, t0, s8
    // Keep zero-based last indices, also used by the strided DMA.
    blt v0, 4, calc_tofs
    lw t0, MODE7_BOUNDS + 8
    li v0, 3
calc_tofs:
    add t4, t0, t9
    sra gp, t4, 11 // Offset T

    // Calculate how many tiles high the texture should be
    lw t0, MODE7_BOUNDS + 12
    add t5, t0, t9
    sra t0, t5, 11
    sub v1, t0, gp
    blt v1, 4, check_wrap
    lbu t0, M7SEL
    li v1, 3
check_wrap:
    li t1, 0x80 // Empty
    andi t6, t0, 0xC0
    bne t6, t1, set_texels
    lw t1, MODE7_MASK

    // Skip the tile if it's out of bounds and empty
    or t2, t2, t4
    sltu t2, t1, t2
    or t3, t3, t5
    sltu t3, t1, t3
    and t0, t2, t3
    bnez t0, finish_tile7

set_texels:
    // Update the amount of texels the RDP should load to TMEM
    // 128 texels per tile row. The low four bits of the final
    // texel index stay at 0xf, so only the upper halfword changes.
    sll t1, v1, 3
    addiu t1, t1, 0x107
    sh t1, RDP_TILE7 + 20

    // Update the RDP texture parameters with current coordinates
    sll t0, s8, 11
    sub t4, t8, t0
    srl t4, t4, 3
    sh t4, RDP_TILE7 + 56 // S-coordinate (int)
    sll t0, gp, 11
    sub t4, t9, t0
    srl t4, t4, 3
    sh t4, RDP_TILE7 + 58 // T-coordinate (int)
    sll t4, t8, 13
    sh t4, RDP_TILE7 + 72 // S-coordinate (frac)
    sll t4, t9, 13
    sh t4, RDP_TILE7 + 74 // T-coordinate (frac)

    // Set some values for loading BG entries
    li a0, SCRN_DATA
    lw t1, VRAM_ADDRS
    move t5, v1
    sll t2, gp, 8

    // Each line needs at most four entries. The aligned read can start
    // three entries earlier. Inside the map a 16-byte line covers both
    // halves. Require even the fourth row to be inside the map.
    sltiu a3, s8, 124
    sltiu t0, gp, 125
    and a3, a3, t0
    beqz a3, entry_row
    li a2, 7
    // RD_LEN = (256 - 16) << 20 | (height - 1) << 12 | (16 - 1).
    lui a2, 0x0F00
    ori a2, a2, 15
    sll t0, v1, 12
    addu a2, a2, t0

entry_row:
    // Rebuild X on each row. The second half advances it by eight,
    // which leaves the low three offset bits below unchanged.
    sll t3, s8, 1
    // Always fetch the first half; preserve the original row stride.
    jal mode7_read
    sra t4, t2, 15
    bnez a3, map_ready
    addi a0, a0, 0x8
    jal mode7_read
    addi t3, t3, 0x8
    // Move to the next row and loop until complete.
    addi t2, t2, 0x100
    addi t5, t5, -1
    bgez t5, entry_row
    addi a0, a0, 0x8

map_ready:
    // Set some values for building the texture
    andi a3, t3, 0x6 // DMA offset
    move t5, v0 // Row width
    sll t3, v1, 8 // Texture size

next_subrow:
next_subtile:
    // Get the BG entry for the current tile
    sll t0, v0, 1
    sll t2, v1, 4
    add t0, t0, t2
    add t2, t0, a3
    lbu t6, SCRN_DATA + 1(t2)

    // Same output cell and character since its last store. The VRAM
    // snapshot is immutable and nothing else writes the output cells
    // inside one layer. Keep the full texture DMA and RDP list below.
    lhu t2, SCRN_DATA + 64(t0)
    beq t2, t6, subtile_done
    sh t6, SCRN_DATA + 64(t0)

    // Within one texture the VRAM base is fixed and only a miss
    // replaces v00..v07. On entry a0 points past the map rows in
    // DMEM (>255), so even character zero must be fetched first.
    li a2, 0x7F
    beq t6, a0, store_subtile
    sll t0, t6, 7
    add a1, t1, t0
    jal dma_read
    li a0, CHAR_DATA

    // Copy the character data into vector registers
    lqv $v00, 0, 0x00, a0
    lqv $v01, 0, 0x10, a0
    lqv $v02, 0, 0x20, a0
    lqv $v03, 0, 0x30, a0
    lqv $v04, 0, 0x40, a0
    lqv $v05, 0, 0x50, a0
    lqv $v06, 0, 0x60, a0
    lqv $v07, 0, 0x70, a0
    move a0, t6

store_subtile:
    // Get the tile's texture offset
    sll t0, v0, 3
    sll t2, v1, 8
    add t0, t0, t2

    // Copy bytes containing pixels into the texture
    spv $v00, 0, 0x00, t0
    spv $v01, 0, 0x20, t0
    spv $v02, 0, 0x40, t0
    spv $v03, 0, 0x60, t0
    spv $v04, 0, 0x80, t0
    spv $v05, 0, 0xA0, t0
    spv $v06, 0, 0xC0, t0

    spv $v07, 0, 0xE0, t0
subtile_done:
    addi v0, v0, -1
    bgez v0, next_subtile
    nop
    addi v1, v1, -1
    bgez v1, next_subrow
    move v0, t5

    // DMA the texture to alternating RDRAM locations
    li a0, TEXTURE
    addiu a1, t1, -0x2000 // MODE7_TEXTURE = VRAM_BUFFER - 0x2000
    andi t0, s0, 0x18
    sll t0, t0, 8
    add a1, a1, t0
    sw a1, RDP_TILE7 + 4
    jal dma_write
    addi a2, t3, 255

    // Run the RDP to draw a tile
    li a0, RDP_TILE7
    jal rdp_send
    li a1, TILE_PARAMS

finish_tile7:
    // Move to the next tile, adjusting the VRAM coordinates
    sll t1, s2, t7
    add t8, t8, t1
    sll t0, s5, t7
    blt s0, 268, next_tile7
    add t9, t9, t0

    // Move to the next row only when the section still has scanlines.
    // Check the section bound before mutating dead next-row coordinates so the
    // exit path never needs a branch immediately before draw_mode7_entry.
    addi s1, s1, 8
    bge s1, k1, next_layer
    sll t0, s2, 8
    sub t8, t8, t0
    sll t0, s5, 8
    sub t9, t9, t0
    sll t0, s4, 3
    add t8, t8, t0
    sll t0, s6, 3
    b draw_row7
    add t9, t9, t0

    // Keep the externally visible Mode 7 entry fixed at the far edge of the
    // renderer slot; branch back into the variant-local implementation.
    .org 0x788
draw_mode7_entry:
    b draw_mode7_impl
    move s1, k0 // Tile Y-coordinate


draw_obj:
    slti t1, t0, -124
    beqz t1, send_half_mode
    // Skip the layer if objects are disabled
    andi t1, s7, 0x10
    beqz t1, next_layer
    andi a3, t0, 0x3 // Priority

    // Check if the object character base or gap changed
    lbu t1, OBSEL
    lhu t2, CACHE_BASES + 8
    andi t0, t1, 0x3 // Base
    sll t0, t0, 14
    andi t3, t1, 0x18 // Gap
    or t0, t0, t3
    li v1, 0 // Cache status: 0 = not loaded, 1 = loaded, -1 = changed
    beq t0, t2, start_objects
    sh t0, CACHE_BASES + 8

    // Reset the tile cache if something changed
    li v1, -1
    j clear_cache
    lw ra, CACHE_RETS + 4

start_objects:
    // Recreate the empty list's terminator locally. A zero flag
    // always takes the full read, including all 128-object lists.
    // The unwindowed path keeps t8 negative through the DMA helper.
    // Priority three also refreshes the scratch tail for the next
    // OAM rebuild, even if its logical list is empty.
    sb zero, OBJ_EMPTY_FLAGS + 3
    lbu t0, OBJ_EMPTY_FLAGS(a3)
    li a0, TILE_TABLE + 0x200
    li t8, -1
    bnez t0, obj_list_ready
    sw t8, 0(a0)
    lw a1, CACHE_PTRS + 16
    sll t0, a3, 9
    add a1, a1, t0
    jal dma_read
    li a2, 0x1FF

obj_list_ready:
    // Preserve the current combined Main/Sub screen-enable contract, but use
    // exact W1/W2 selection and OBJ OR/AND/XOR/XNOR logic when enabled.
    lhu t0, TSW // And TMW
    andi t0, t0, 0x1010
    beqz t0, obj_no_windows
    lbu a0, WOBJSEL
    andi a0, a0, 0xF
    lbu a1, WOBJLOG
    andi a1, a1, 0x3
    jal calc_window_spans
    li a2, 0 // Return !selected = layer-visible pixels

    lbu t2, WIN_COUNT
    beqz t2, obj_windows_done
    li t8, 0
obj_window_segment:
    // Restrict RDP drawing to the current visible OBJ span while preserving
    // this section's Y bounds. RDP scissoring clips boundary-crossing tiles
    // without introducing a per-pixel RSP mask.
    lw t0, FILLREC_MASK
    lw t6, RDP_FILL + 8
    lw t7, RDP_FILL + 12
    and t6, t6, t0
    and t7, t7, t0
    lbu t2, WIN_BOUNDS + 0(t8)
    lbu t3, WIN_BOUNDS + 1(t8)

    // Explicit OBJ spans are already inclusive pixel coordinates. RDP scissor
    // uses an inclusive upper-left and exclusive lower-right, so only the
    // fixed framebuffer border offsets are needed here.
    addi t2, t2, 12
    sll t2, t2, 14
    or t0, t6, t2
    sw t0, RDP_WINDOW + 8
    addi t3, t3, 13
    sll t3, t3, 14
    or t0, t7, t3
    sw t0, RDP_WINDOW + 12

    li a0, RDP_WINDOW
    jal rdp_send
    li a1, RDP_TILE

obj_no_windows:
obj_restart_objects:
    b next_object
    li a3, TILE_TABLE + 0x200 // Cache index

check_object:
    // A lower starting line is enough to rule out intersection.
    // Keep both original inclusive comparisons, including wrapped Y.
    sra s8, t0, 7 // Y-coordinate
    sgt t6, s8, k1
    bnez t6, next_object
    andi t3, t1, 0x1E
    lbu s1, OBJ_SIZES + 1(t3) // Y-size
    sra s2, t1, 7 // X-coordinate
    add t4, s8, s1
    slt t5, t4, k0
    bnez t5, next_object
    lbu s0, OBJ_SIZES + 0(t3) // X-size

    // Get the OAM index and read object data
    sll t9, t0, 2
    andi t9, t9, 0x1FC

    // The first object in this section needs the cache status
    bnez v1, 1f
    li a0, TILE_TABLE
    // The first visible sprite needs the low tile cache at 040..23F.
    // All earlier list reads and the terminator use 240..43F.
    bltzal s7, rows_drain
    lw a1, CACHE_PTRS + 12
    jal dma_read
    li a2, 0x1FF
    li v1, 1
1:
    lw t1, OAM(t9)

    // Update mirroring using the shared function
    jal shared_mirror
    move t6, t1

    // Set initial values for drawing the object
    sll t3, t1, 3
    andi t3, t3, 0x7000
    addi t3, t3, 0x8000
    mtc2 t3, $v05, 0 // Palette offset
    move s4, s0 // X-size reload
    andi s5, t1, 0x1FF // Character number

    // Set initial values based on horizontal mirroring
    andi t7, t1, 0x4000 // X-mirror
    li s6, 8
    beqz t7, object_ymir
    move v0, s0
    add s2, s2, s0
    addi s2, s2, -8
    addi s6, zero, -8
    sub v0, zero, s0

object_ymir:
    // Set initial values based on vertical mirroring
    andi t7, t1, 0x8000 // Y-mirror
    beqz t7, next_objy
    li gp, 8
    add s8, s8, s1
    addi s8, s8, -8
    addi gp, zero, -8

next_objy:
    // Build a base value for the draw command with the row's Y-coordinate
    lw t7, FB_OFFSET(sp)
    lui t6, 0x0200 // Tile index
    add t7, t7, s8
    andi t7, t7, 0x1FF
    sll t7, t7, 2
    or t6, t6, t7 // Upper Y

next_objx:
    // Update the RDP draw command with the tile's coordinates
    addi t7, s2, 12
    andi t7, t7, 0x1FF
    sll t7, t7, 14
    or t0, t6, t7 // Upper X
    lw t7, TEXREC_OFS
    sw t0, RDP_TILE + 28
    add t0, t0, t7 // Lower X/Y
    sw t0, RDP_TILE + 24

    // Check if the tile's VRAM is dirty for objects
    lhu t0, CACHE_BASES + 8
    blt s5, 0x100, no_gap
    sll t4, s5, 5
    sll t2, t0, 10
    add t0, t0, t2
no_gap:
    add t5, t0, t4
    andi t5, t5, 0xFFE0
    srl t0, t5, 6
    lbu t2, VRAM_TABLE(t0)
    andi t4, t2, 0x10
    beqz t4, check_objcache

    // Clear the VRAM dirty bit and reset affected cache entries
    andi t2, t2, 0xF
    sb t2, VRAM_TABLE(t0)
    andi t1, s5, 0x1FE
    sh zero, TILE_TABLE(t1)

check_objcache:
    // Skip decoding if the tile is already cached with the same palette
    lbu t2, TILE_TABLE(s5)
    // The signed palette is -32768 + (index << 12).
    sra t4, t3, 7
    addiu t0, t4, 257 // (index << 5) | cache bit
    beq t0, t2, skip_objdecode
    sb t0, TILE_TABLE(s5)
    li v1, -1

    // Load the tile's character data from VRAM
    li a0, CHAR_DATA
    lw a1, VRAM_ADDRS
    add a1, a1, t5
    jal dma_read
    li a2, 0x1F

    // Decode a tile using the shared 16-color path
    jal shared_decode
    lw t4, SHARED_JUMPS + 4

    // DMA the texture to the tile cache in RDRAM
    li a0, TEXTURE
    lw a1, CACHE_PTRS + 4
    sll t0, s5, 6
    add a1, a1, t0
    jal dma_write
    li a2, 0x3F

draw_objtile:
    // Update texture address and run the RDP to draw an object tile
    sw a1, RDP_TILE + 4
    li a0, RDP_TILE
    jal rdp_send
    li a1, RDP_TILE7

    // Loop through object tiles in the X-direction
    addi s0, s0, -8
    add s2, s2, s6
    addi s5, s5, 1
    bnez s0, next_objx
    andi s5, s5, 0x1FF

    // Loop through object tiles in the Y-direction
    move s0, s4
    sub s2, s2, v0
    srl t7, s0, 3
    sub s5, s5, t7
    addi s5, s5, 16
    andi s5, s5, 0x1FF
    addi s1, s1, -8
    bnez s1, next_objy
    add s8, s8, gp

next_object:
    // Move to the next object until the end of the list
    lh t0, 0(a3)
    lh t1, 2(a3)
    addi t2, zero, -1
    bne t1, t2, check_object
    addi a3, a3, 4

    // The unwindowed path is still a single object-list traversal.
    bltz t8, obj_finish_objects
    lbu t2, WIN_COUNT

    // Advance by explicit span count, never by an in-band coordinate sentinel.
    // This keeps x=255 available as an ordinary legal lower/upper endpoint.
    addi t8, t8, 2
    sll t2, t2, 1
    bne t8, t2, obj_window_segment
obj_windows_done:
    // Restore this section's full scissor bounds before later layers render.
    li a0, RDP_FILL
    jal rdp_send
    li a1, RDP_FILL + 16

obj_finish_objects:
    // Update the object tile cache status if it changed
    bgez v1, next_layer
    li a0, TILE_TABLE
    lw a1, CACHE_PTRS + 12
    jal dma_write
    li a2, 0x1FF
    b next_layer

skip_objdecode:
    // Update the RDP texture address and draw a cached tile
    lw a1, CACHE_PTRS + 4
    sll t0, s5, 6
    b draw_objtile
    add a1, a1, t0


next_frame:
    // Halt until the next frame can be drawn
    // The RSP must not stop between a branch and its delay slot: it would still jump
    // after the CPU has loaded another program and set the address to 0.
    li t0, 0x12 // Set halt and the interrupt, which only src/upper.S switches on
    mtc0 t0, COP0_SP_STATUS
    nop
    nop
    nop
    nop
    b draw_frame
    xori sp, sp, 4


clear_cache:
    // Clear the tile cache
    li t0, TILE_TABLE
    li t2, VRAM_TABLE
cache_loop:
    sqv $v31, 0, 0x00, t0
    addi t0, t0, 0x20
    bne t0, t2, cache_loop
    sqv $v31, 0, -0x10, t0
    jr ra


shared_mirror: // t6: parameter
    // Update the RDP texture parameters based on mirroring
    srl t2, t6, 11
    andi t2, t2, 0x18
    lw t3, TILE_PARAMS + 0(t2)
    lw t4, TILE_PARAMS + 4(t2)
    sw t3, RDP_TILE + 32 // S/T coordinates
    jr ra
    sw t4, RDP_TILE + 36 // Gradients along X/Y


shared_decode: // t4: decode jump
    // Set initial values for decoding a tile
    li t7, 0x40 // Texture offset
    li t1, CHAR_DATA + 0xE // Character offset
    vand $v10, $v10, $v31, 0 // Empty check
shared_decode_next: // Clears the indices of the line before
    jr t4
    vand $v20, $v20, $v31, 0

shared_decode256:
    // Decode the upper 4 bits of a 256-color tile line
    lpv $v08, 0, 0x20, t1 // Upper/lower byte 3 to lane 0/1, bits 8-15
    lpv $v18, 0, 0x30, t1 // Upper/lower byte 4 to lane 0/1, bits 8-15
    vand $v01, $v24, $v08, 9 // Mask out other lower bits
    vand $v02, $v24, $v08, 8 // Mask out other upper bis
    vmudl $v03, $v26, $v01, 0 // Shift lower bits to bit 0
    vmudl $v04, $v27, $v02, 0 // Shift upper bits to bit 1
    vor $v02, $v03, $v04, 0 // Combine bits to form partial indices
    vand $v11, $v24, $v18, 9 // Mask out other lower bits
    vand $v12, $v24, $v18, 8 // Mask out other upper bits
    vmudl $v13, $v28, $v11, 0 // Shift lower bits to bit 2
    vmudl $v14, $v29, $v12, 0 // Shift upper bits to bit 3
    vor $v12, $v13, $v14, 0 // Combine bits to form partial indices
    vor $v07, $v12, $v02, 0 // Combine partial indices
    vmudn $v20, $v07, $v30, 0 // Shift upper indices left

shared_decode16:
    // Decode the upper 2 bits of a 16-color tile line
    lpv $v13, 0, 0x10, t1 // Upper/lower byte 2 to lane 0/1, bits 8-15
    vand $v11, $v24, $v13, 9 // Mask out other lower bits
    vand $v12, $v24, $v13, 8 // Mask out other upper bits
    vmudl $v13, $v28, $v11, 0 // Shift lower bits to bit 2
    vmudl $v14, $v29, $v12, 0 // Shift upper bits to bit 3
    vor $v12, $v13, $v14, 0 // Combine bits to form partial indices
    vor $v20, $v20, $v12, 0 // Combine partial indices

shared_decode4:
    // Decode the lower 2 bits of a 4-color tile line
    lpv $v03, 0, 0x00, t1 // Upper/lower byte 1 to lane 0/1, bits 8-15
    vand $v01, $v24, $v03, 9 // Mask out other lower bits
    vand $v02, $v24, $v03, 8 // Mask out other upper bis
    vmudl $v03, $v26, $v01, 0 // Shift lower bits to bit 0
    vmudl $v04, $v27, $v02, 0 // Shift upper bits to bit 1
    vor $v02, $v03, $v04, 0 // Combine bits to form partial indices
    vor $v20, $v20, $v02, 0 // Combine partial indices
    vmudn $v01, $v20, $v25, 0 // Shift to upper byte

    // Add palette offset to non-zero indices and move to the next line
    veq $v00, $v01, $v31, 0
    addi t7, t7, -0x8
    vmrg $v00, $v01, $v05, 8
    addi t1, t1, -0x2
    vadd $v02, $v01, $v00, 0

    // Write the line to the texture buffer and loop until complete
    vor $v10, $v10, $v02, 0
    beqz t7, ret_jump
    spv $v02, 0, 0, t7
    jr t4
    vand $v20, $v20, $v31, 0 // Preserve the caller's live OBJ cursor/BG state in a3 on every row.

calc_color_window_segments:
    // Convert exact color-window truth into the legacy backdrop fill loop's
    // alternating inclusive segment-end list at WIN_BOUNDS+0..+6.
    // Preserve the live RDP fill word in t6 and the nested-call return in t9.
    move a3, t6
    move t9, ra

    lbu t0, CGWSEL
    srl t1, t0, 4
    andi t1, t1, 0x3
    beqz t1, color_window_all
    li t2, 3
    beq t1, t2, color_window_none
    lbu t0, WOBJSEL

    // Modes 1/2 are selected/complement of the OBJ color-window selector.
    srl a0, t0, 4
    lbu t0, WOBJLOG
    srl t0, t0, 2
    andi a1, t0, 0x3
    sltiu a2, t1, 2 // mode1=selected, mode2=complement
    jal calc_window_spans
    nop

    lbu t8, WIN_COUNT
    beqz t8, color_window_none
    lbu t0, WIN_BOUNDS + 0 // L1

    // Snapshot all possible span endpoints before overwriting E85 onward.
    lbu t1, WIN_BOUNDS + 1 // U1
    lbu t2, WIN_BOUNDS + 2 // L2
    lbu t3, WIN_BOUNDS + 3 // U2
    lbu t4, WIN_BOUNDS + 4 // L3
    lbu t7, WIN_BOUNDS + 5 // U3

    // The first segment uses Sub where math is enabled, Main otherwise.
    lhu s0, MAIN_COLOR
    lhu s1, SUB_COLOR
    bnez t0, color_window_initial_ready
    move a1, s0
    move s0, s1
    move s1, a1

color_window_initial_ready:
    li a0, WIN_BOUNDS

    // Every true span contributes its upper end; a nonzero lower bound first
    // contributes the preceding false segment end.
    beqz t0, color_window_first_upper
    addi a1, t0, -1
    sb a1, 0(a0)
    addi a0, a0, 1
color_window_first_upper:
    sb t1, 0(a0)
    addi a0, a0, 1
    li a1, 1
    beq t8, a1, color_window_tail
    addi a1, t2, -1
    sb a1, 0(a0)
    sb t3, 1(a0)
    addi a0, a0, 2
    move t1, t3
    li a1, 2
    beq t8, a1, color_window_tail
    addi a1, t4, -1
    sb a1, 0(a0)
    sb t7, 1(a0)
    addi a0, a0, 2
    b color_window_tail
    move t1, t7

send_half_mode:
    // 24-byte immutable batches or the final saturated sum token.
    addiu a0, t0, 0xF28
    addiu ra, zero, %lo(next_layer)
    slti t1, t0, -1
    bnez t1, rdp_send
    addiu a1, a0, 24
    lw a1, 0xF40
    li a0, 0x13A8
    jal dma_read
    li a2, 0x3E7
    b draw_bg
    addiu t9, zero, %lo(overlay_load_main)

color_window_tail:
color_window_tail_ready:
    li a1, 255
    beq t1, a1, color_window_finish
    nop
    b color_window_finish
    sb a1, 0(a0)

color_window_all:
    lhu s0, SUB_COLOR
    lhu s1, MAIN_COLOR
    li t0, 255
    b color_window_finish
    sb t0, WIN_BOUNDS + 0

color_window_none:
    lhu s0, MAIN_COLOR
    lhu s1, SUB_COLOR
    li t0, 255
    sb t0, WIN_BOUNDS + 0

color_window_finish:
    // not_blank guarantees t4==0; restore the fill loop's live scalar state.
    move t6, a3
    li t4, 0
    li t7, 0
    lbu t8, WIN_BOUNDS + 0
    move ra, t9
    jr ra
    li t9, 0


calc_bg_window_spans:
    // Regular-BG wrapper kept in both RSP variants so resident suffix layout
    // remains byte-for-byte symmetric across overlay swaps.
    lhu t0, WBGSEL
    sll t1, s2, 1
    srl t0, t0, t1
    andi a0, t0, 0xF
    lbu t0, WBGLOG
    srl t0, t0, s2
    andi a1, t0, 0x3
    li a2, 0


calc_window_spans: // a0: selector, a1: logic, a2: 0=!selected / 1=selected
    // Emit up to three exact inclusive true spans in WIN_BOUNDS and their
    // out-of-band count in WIN_COUNT. Truth can only change at W1/W2 edges,
    // so scan those at most four transition coordinates rather than pixels.
    // Preserve s*, v0/v1, a3, t5, t9, gp, k0/k1 and ra for renderer callers. Changes a1.
    // W1 only, either inverted and complemented or selected directly.
    // Return the original inclusive bounds. A reversed W1 has no spans.
    xor t1, a0, a2
    xori t1, t1, 3
    bnez t1, window_general
    lbu t2, WHX + 0
    lbu t3, WHX + 1
    sltu t4, t3, t2
    bnez t4, window_spans_done
    li t7, 0
    sb t2, WIN_BOUNDS
    sb t3, WIN_BOUNDS + 1
    b window_spans_done
    li t7, 1

window_general:
    // One window alone does not depend on the logic, which is then OR.
    andi t1, a0, 0xA
    xori t1, t1, 0xA
    beqz t1, 1f
    li t0, 0 // Current segment start
    li a1, 0
1:
    li t6, WIN_BOUNDS // Next output byte
    li t7, 0 // Span count

window_span_loop:
    // Count the windows that hold at this segment's start: W2, then W1.
    li t1, 0
    li t2, 2
window_test:
    srlv t3, a0, t2 // Bit 0: inverted, bit 1: enabled
    andi t4, t3, 0x2
    beqz t4, window_off
    lbu t8, WHX + 0(t2)
    sltu t4, t0, t8 // x < left
    lbu t8, WHX + 1(t2)
    sltu t8, t8, t0 // right < x
    or t4, t4, t8
    xor t4, t4, t3
    xori t4, t4, 1
    andi t4, t4, 1
    add t1, t1, t4
window_off:
    bgtz t2, window_test
    addi t2, t2, -2

    // Results for 0, 1 and 2 windows: OR 011, AND 001, XOR 010, XNOR 101.
    // a2 chooses the selected set (1) or its complement (0).
    sll t8, a1, 2
    add t1, t1, t8
    li t4, 0x5246
    srlv t4, t4, t1
    xor t4, t4, a2
    xori t4, t4, 1
    andi t4, t4, 1

    // Next transition after t0. Left edges start at L, right edges
    // finish at R+1. A reversed or coincident edge cannot push t1 back.
    li t1, 256
    li t2, 3
window_edge:
    lbu t8, WHX(t2)
    andi t3, t2, 1
    addu t8, t8, t3
    sltu t3, t0, t8
    beqz t3, window_step
    sltu t3, t8, t1
    beqz t3, window_step
    nop
    move t1, t8
window_step:
    bgtz t2, window_edge
    addiu t2, t2, -1

window_emit:
    beqz t4, window_advance
    addi t8, t1, -1 // Inclusive upper bound

    // Merge adjacent true segments split by irrelevant/reversed endpoints.
    beqz t7, window_new_span
    lbu t2, -1(t6)
    addi t3, t2, 1
    beq t3, t0, window_extend
    nop

window_new_span:
    sb t0, 0(t6)
    addi t6, t6, 2
    addi t7, t7, 1
window_extend:
    sb t8, -1(t6)

window_advance:
    li t8, 256
    bne t1, t8, window_span_loop
    move t0, t1

window_spans_done:
    jr ra
    sb t7, WIN_COUNT


mosaic_entries: // load_entries for rsp_mosaic_slot.inc, which has no room for it. Goes to the next 64 bytes first
    addi a0, a0, 0x40
    lw a1, VRAM_ADDRS
    andi t6, t6, 0xFFFF
    add a1, a1, t6
    b dma_read
    li a2, 0x3F

// Share the resident setup across Mode 7 renderer loads. The second
// half of the 128-byte map scratch is private to this tile pass. Keys
// are indexed by output position, independent of the map alignment.
// v25 contains 0x100 in every lane, outside all byte-sized tile IDs.
mode7_setup:
    li t5, SCRN_DATA + 64
    sqv $v25, 0, 0x00, t5
    sqv $v25, 0, 0x10, t5
    sqv $v25, 0, 0x20, t5
    sqv $v25, 0, 0x30, t5
    addi t5, s2, 877
    sltiu t5, t5, 1755
    addi t6, s6, 877
    sltiu t6, t6, 1755
    and t5, t5, t6
    addi t5, t5, -1
    or t5, t5, s4
    jr ra
    or t5, t5, s5

multiply: // a0: multiplicand, a1: multiplier - v0: product
    // Multiply 2 16-bit values to get a 32-bit value
    mtc2 a0, $v00, 0
    mtc2 a1, $v01, 0
    vmudh $v00, $v00, $v01, 0
    vsar $v00, COP2_ACC_MD
    vsar $v01, COP2_ACC_HI
    mfc2 v0, $v00, 0
    mfc2 v1, $v01, 0
    andi v0, v0, 0xFFFF
    sll v1, v1, 16
    jr ra
    or v0, v0, v1


min_max: // v0 = vertical delta, a1 = horizontal step, t7 = log2(width)
    // Each axis reaches its minimum by taking both negative contributions.
    // The maximum takes the complementary contributions, including zero.
    sll t0, a1, t7
    subu a1, t0, a1
    addu v1, v0, a1
    sra t0, v0, 31
    sra a2, a1, 31
    and v0, v0, t0
    and a1, a1, a2
    addu v0, v0, a1
    jr ra
    subu v1, v1, v0

mode7_rows:
    // A bounded CI8 rectangle list replaces the tile scratch for this pass.
    jal dma_read
    lhu a2, BGHOFS + 4
    jal rdp_send
    addiu a1, a2, 1
    // Mode 7 visits priority 0 before BG1, then only OBJ 1..3.
    // The first OBJ already handled any OBSEL change for this screen.
    // While DP uses 000..23F, scan the disjoint priority lists above.
    // Windowed sections and longer packets retain the immediate drain.
    lhu t0, TSW
    sltiu t1, a2, 0x240
    sltu t0, t0, t1
    sll t0, t0, 31
    bnez t0, next_layer
    or s7, s7, t0
    addiu ra, zero, %lo(next_layer)
rows_drain:
    mfc0 t0, COP0_DP_STATUS
    andi t0, t0, 0x740
    bnez t0, rows_drain
    nop
    jr ra
    andi s7, s7, 0xffff


dma_write: // a0: RSP address, a1: DRAM address, a2: size
    // Transfer data from the RSP via DMA
    mtc0 a0, COP0_DMA_SPADDR
    mtc0 a1, COP0_DMA_RAMADDR
    b dma_wait
    mtc0 a2, COP0_DMA_WRITE

mode7_out:
    // Fill outside of bounds with tile 0, or wrap around if enabled
    andi t0, t6, 0x80
    beqz t0, dma_read
    sdv $v31, 0, 0, a0
    jr ra

mode7_read: // t1: base, t2: Y-offset, t3: X-offset, t4: Y-out, t6: wrap
    // Check bounds and build a DRAM address for mode 7 BG entries
    andi t0, t2, 0x7F00
    add a1, t1, t0
    andi t0, t3, 0xFF
    bne t0, t3, mode7_out
    add a1, a1, t0
    bnez t4, mode7_out

dma_read: // a0: RSP address, a1: DRAM address, a2: size
    // Transfer data to the RSP via DMA
    mtc0 a0, COP0_DMA_SPADDR
    mtc0 a1, COP0_DMA_RAMADDR
    mtc0 a2, COP0_DMA_READ

dma_wait:
    // Wait for the DMA to complete
    mfc0 t0, COP0_DMA_BUSY
    bnez t0, dma_wait
    nop
    jr ra


rdp_send: // a0: start address, a1: end address
    // Wait for the RDP to be ready and then send commands
    mfc0 t0, COP0_DP_STATUS
    andi t0, t0, 0x40 // Command busy
    bnez t0, rdp_send
    mtc0 a0, COP0_DP_START
    mtc0 a1, COP0_DP_END
ret_jump:
    jr ra
    nop

// Demand-load the missing renderer slot from resident suffix code.
overlay_load_mode7:
    lw a1, OVERLAY_MODE7_SRC
    li a0, 0x13A8
    jal dma_read
    li a2, 0x3E7
    b draw_mode7_entry
    addiu t9, zero, %lo(overlay_load_main) // W1 returns here. Mode 7 defines t9 before use.

overlay_load_main:
    lw a1, OVERLAY_MAIN_SRC
    li a0, 0x13A8
    jal dma_read
    li a2, 0x3E7
    b draw_bg
    move t0, v0


hcomp_cgram_pair_ready:
    // Select word0/word1 from the cached aligned pair and advance logical cursor.
    add t0, a0, t7
    lw t8, 0(t0)
    addi t6, t6, 4
    sw t6, HCOMP_CGRAM_EVENT_CURSOR

    // Marker bit15 ends this section. Its raw RGBA5551 payload remains in t7
    // for the future H-COMP continuation, which is deliberately still frozen.
    andi t0, t8, 0x8000
    bnez t0, hcomp_cgram_marker
    srl t7, t8, 16

    // Color event: duplicate the raw RGBA5551 payload into one aligned 8-byte
    // palette entry and write it to the handed slot's owned raw shadow.
    sll t0, t7, 16
    or t7, t7, t0
    sw t7, HCOMP_CGRAM_WRITE_SCRATCH
    sw t7, HCOMP_CGRAM_WRITE_SCRATCH + 4
    andi t0, t8, 0x7F8
    lw a1, HCOMP_RAW_PALETTE_PTRS(sp)
    add a1, a1, t0
    li a0, HCOMP_CGRAM_WRITE_SCRATCH
    jal dma_write
    li a2, 0x7
    b hcomp_cgram_consume
    nop

hcomp_cgram_marker:
    b hcomp_cgram_return
    lbu k1, SPLIT_LINE
