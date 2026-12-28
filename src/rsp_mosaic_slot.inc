// Draws a layer in squares. Without mosaic they are the tiles, 8 pixels wide, and begin
// where the scroll position says. With mosaic they have the size of $2106, begin at the
// corner of the screen, and show only one pixel of the layer: their upper left one.
#define RECT 0xEB0 // What mosaic.S has written for the layer, see there
// t9: width of a square

draw_bg:
    // Skip the layer if the BG is disabled
    lbu a3, SHIFT_TABLE(t3) // Mask
    and t1, s7, a3
    beqz t1, next_layer

    // Skip the priority pass if no tiles had high priority
    andi gp, t0, 0x40 // Priority
    sll gp, gp, 7
    sll s2, t3, 1
    lhu t1, PRIO_CHECKS(s2)
    xor t1, t1, gp
    bnez t1, next_layer

    // The same tags as in rsp_main.S, because the cache is the same
    andi t1, t0, 0xC // BG type
    srl s4, t1, 2
    addi s4, s4, 3 // Character shift
    lhu t0, BGNBA
    sll t1, s2, 1
    srl t0, t0, t1
    andi t0, t0, 0x7
    sll t0, t0, 13
    sltiu t2, s3, 16
    subu t2, s4, t2
    or t0, t0, t2

    // Get what mosaic.S has written
    lw t2, M7HOFS(t1)
    sw t2, RECT
    srl t5, t2, 31 // Large tiles
    andi t9, t2, 0x7F
    lhu t1, CACHE_BASES(s2)
    beq t0, t1, load_cache
    srl t9, t9, 2
    sh t0, CACHE_BASES(s2)

    // Reset the tile cache if something changed
    j clear_cache
    addiu ra, zero, %lo(get_offsets)

load_cache:
    // Load the previous cache status if it's still valid
    li a0, TILE_TABLE
    lw a1, CACHE_PTRS + 8
    sll t0, s2, 9
    add a1, a1, t0
    jal dma_read
    li a2, 0x3FF

get_offsets:
    // Get the offsets within the BG. mosaic.S has added 1 to the vertical one, and put
    // the number of pixels that the first square begins outside in the upper bits
    lhu s5, BGVOFS(s2)
    lhu s6, BGHOFS(s2)

    // Start on the row of squares with the first line
    srl t1, s5, 11
    sub t1, zero, t1
first_row:
    move s1, t1
    add t1, t1, t9
    ble t1, k0, first_row
    li v1, 0xFFFF

draw_row:
    // Get the base screen address for the BG
    srl t3, s2, 1
    lbu t2, BGXSC(t3)
    li a0, SCRN_DATA - 0x40
    andi t6, t2, 0x7C
    sll t6, t6, 9

    // Apply the vertical base offset if past the bounds of the first screen
    add t1, s5, s1
    srl t1, t1, t5 // A screen of 16x16 tiles is 512 pixels high
    andi t0, t1, 0x100
    beqz t0, load_screen
    andi t0, t2, 0x3
    sll t0, t0, 1
    lhu t0, SCRN_OFSV(t0)
    add t6, t6, t0

load_screen:
    // Load a row of BG entries from both horizontal screens
    andi t0, t1, 0xF8
    sll t0, t0, 3
    jal mosaic_entries
    add t6, t6, t0
    andi t0, t2, 0x1
    sll t0, t0, 11
    jal mosaic_entries
    add t6, t6, t0

    // Check if windows are enabled for the layer
    lbu t0, TMW
    lbu t1, TSW
    or t0, t0, t1
    and t0, t0, a3
    sb zero, WIN_COUNT
    beqz t0, start_row
    li t8, 0
    jal calc_bg_window_spans
    nop
    lbu t0, WIN_COUNT
    beqz t0, finish_row
    li t8, 0

    // Every span goes through the whole row, and the scissor cuts it
    lbu t2, WIN_BOUNDS + 0(t8)
next_segment:
    lw t0, FILLREC_MASK
    lw t6, RDP_FILL + 8
    lw t7, RDP_FILL + 12
    and t6, t6, t0
    and t7, t7, t0
    lbu t3, WIN_BOUNDS + 1(t8)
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

start_row:
    // Set the first X-coordinate and the draw command that goes with it
    srl t0, s6, 13
    sub s0, zero, t0
    lw t0, FB_OFFSET(sp)
    lui v0, 0x0203 // Tile index, and 12 pixels in front of the picture
    add t0, t0, s1
    sll t0, t0, 2
    add v0, v0, t0 // Upper Y
    sll t0, s0, 14
    add v0, v0, t0 // Upper X

next_tile:
    // Update the draw command for the next square in the row
    lw t0, RECT
    sw v0, RDP_TILE + 28
    add t0, t0, v0
    sw t0, RDP_TILE + 24

    // Get the BG entry
    add t4, s6, s0
    beqz t5, not_large
    andi t6, t4, 0x1F8
    srl t6, t4, 3
    andi t4, t6, 0x1
    andi t6, t6, 0x7E
    lhu t6, SCRN_DATA(t6)

    // Find the 8x8 tile in a 16x16 one
    andi t0, t6, 0x4000 // X-flip
    srl t0, t0, 14
    xor t4, t4, t0
    add t1, s5, s1
    sll t1, t1, 12
    xor t1, t1, t6 // Y-flip
    srl t1, t1, 11
    andi t1, t1, 0x10
    or t1, t1, t4
    add t0, t6, t1
    xor t0, t0, t6
    andi t0, t0, 0x3FF // Tile numbers wrap at 1024
    b skip_small
    xor t6, t6, t0

not_large:
    srl t6, t6, 2
    lhu t6, SCRN_DATA(t6)

skip_small:
    // Skip the tile if its priority doesn't match the layer
    andi t0, t6, 0x2000
    xor t0, t0, gp
    bnez t0, skip_priority

    // The flips give the corner and the direction. Add the pixel's place in the tile,
    // and with mosaic go in no direction at all
    andi s8, t6, 0x3FF // Character number
    jal shared_mirror
    add t0, s6, s0
    andi t0, t0, 0x7
    sll t0, t0, 21
    xor t3, t3, t0
    add t0, s5, s1
    andi t0, t0, 0x7
    sll t0, t0, 5
    xor t3, t3, t0
    sw t3, RDP_TILE + 32
    lw t0, RECT
    sll t0, t0, 1
    sra t0, t0, 31 // 0 with mosaic
    and t4, t4, t0
    sw t4, RDP_TILE + 36

    // Check if the tile's VRAM is dirty for the current BG
    lhu t0, CACHE_BASES(s2)
    sll t1, s8, s4
    add t3, t0, t1
    andi t3, t3, 0xFFFF // Tile data wraps at the end of VRAM
    srl t0, t3, 6
    lbu t2, VRAM_TABLE(t0)
    and t4, t2, a3
    beqz t4, check_cache

    // Clear the VRAM dirty bit and reset affected cache entries
    xori t1, a3, 0x1F
    and t2, t2, t1
    sb t2, VRAM_TABLE(t0)
    andi t1, s8, 0x3FC
    sw zero, TILE_TABLE(t1)

check_cache:
    // Skip drawing if the tile was marked as empty
    lbu t1, TILE_TABLE(s8)
    beq t1, 0xFF, finish_tile

    // Skip uploading if the last tile's number and palette were the same
    andi t0, t6, 0x1FFF
    beq t0, v1, send_tile
    li a0, RDP_TILE + 24
    move v1, t0

    // Skip decoding if the tile is already cached with the same palette
    srl t2, t6, 5
    andi t2, t2, 0xE0 // Palette column (bits 5-7)
    ori t0, t2, 0x1
    beq t0, t1, skip_decode
    sb t0, TILE_TABLE(s8)

    // Load the tile's character data from VRAM
    li a0, CHAR_DATA
    lw a1, VRAM_ADDRS
    add a1, a1, t3
    jal dma_read
    li a2, 0x3F

    // Set the palette offset: 0, column * 16, or column * 4 and the BG's bank in mode 0
    sll t1, s4, 2
    lw t4, SHARED_JUMPS - 16(t1)
    addi t1, t1, -20
    bgtz t1, decode_tile
    li t0, 0
    beqz t1, decode_tile
    sll t0, t2, 7
    sltiu t1, s3, 16
    beqz t1, decode_tile
    sll t0, t2, 5
    sll t1, s2, 12
    or t0, t0, t1
decode_tile:
decode_tile4: // Only named in the data, which is not loaded
decode_tile16:
decode_tile256:
    // Decode a tile and mark it as empty if it has no visible pixels
    jal shared_decode
    mtc2 t0, $v05, 0
    li t0, 0xC
    sqv $v10, 0, -0x10, zero
empty_loop:
    lw t1, -0x10(t0)
    bnez t1, not_empty
    li t2, 0xFF
    bnez t0, empty_loop
    addi t0, t0, -4
    b finish_tile
    sb t2, TILE_TABLE(s8)

not_empty:
    // See rsp_main.S about the RDP still reading the texture before this one
    move t1, zero
    lw t3, RDP_TILE + 4
skip_decode:
    lw a1, CACHE_PTRS + 0
    sll t0, s2, 15
    add a1, a1, t0
    sll t0, s8, 6
    bnez t1, draw_tile
    add a1, a1, t0
    bne a1, t3, bg_store
    li a0, TEXTURE
    li a1, BG_RECOLOR
    sb zero, TILE_TABLE(s8)
bg_store:
    jal dma_write
    li a2, 0x3F

draw_tile:
    // Update texture address and run the RDP to draw a tile
    sw a1, RDP_TILE + 4
    li a0, RDP_TILE
send_tile:
    jal rdp_send
    li a1, RDP_TILE7

finish_tile:
    // Move to the next square until the end of the row
    add s0, s0, t9
    slti t1, s0, 256
    sll t0, t9, 14
    bnez t1, next_tile
    add v0, v0, t0

    // Move to the next span of the window
    addi t8, t8, 2
    lbu t2, WIN_COUNT
    sll t2, t2, 1
    blt t8, t2, next_segment
    lbu t2, WIN_BOUNDS + 0(t8)

finish_row:
    // Move to the next row of the BG until finished
    add s1, s1, t9
    blt s1, k1, draw_row
    li a0, RDP_FILL

    // Run the RDP to restore scissor bounds for other layers
    jal rdp_send
    li a1, RDP_FILL + 16

    // Update the BG's tile cache status when finished
    li a0, TILE_TABLE
    lw a1, CACHE_PTRS + 8
    sll t0, s2, 9
    add a1, a1, t0
    addiu ra, zero, %lo(next_layer)
    b dma_write
    li a2, 0x3FF

skip_priority:
    // Track that a tile was skipped due to priority
    b finish_tile
    sh t0, PRIO_CHECKS(s2)

    .org draw_bg - main + 0x3E0
draw_mode7_entry:
    b overlay_load_mode7
    nop
