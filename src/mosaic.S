/*
    Part of n64-snes, a fork of sodium64. GNU GPL version 3 or later.

    Mosaic, register $2106: a layer is drawn in squares of 2 to 16 pixels, each in the
    color of its upper left pixel. Frames that use it load rsp_mosaic.S as the part
    of the renderer that draws backgrounds. Modes 5 and 6, and frames with their own
    scroll position per column, are drawn without mosaic. Mode 7: src/mosaic/mode7.c.

    The register has no place of its own in a section. The size lies in bits 2 to 5 of
    M7SEL and the layers in bits 4 to 7 of WOBJLOG, which the SNES doesn't use. In a
    frame that needs it, each section gets a word per layer in the place of M7HOFS to
    M7Y: what to add to a draw command to get the opposite corner of a square. Bit 30
    is set without mosaic, when the squares are the tiles, and bit 31 for large tiles.
    The upper bits of the scroll positions, 3 across and 5 down, get the number of
    pixels of the first square that lie outside. The vertical ones are one line higher.

    When $2106 changes within the picture, the SNES finishes a row of squares before the
    next one gets the new height. Here the rows begin at the right lines too, but the
    rest of the old row already has the new size.
*/

#include "macros.h"

.globl write_mosaic
.globl mosaic_m7sel
.globl mosaic_wobjlog
.globl mosaic_frame
.globl hook_mosaic

.equ SLOT, 0x13A8 // Place of the background part in RSP memory
.equ TILES, 0x62020020
.equ PIXEL, 0x4004 // One pixel in both directions

.section keep.data.mosaic, "aw", @progbits
.set noreorder

.align 5
write_mosaic: // a1: value
    // Squares of one pixel are no mosaic, whatever the layers are
    andi t0, a1, 0xF0
    beqz t0, 1f
    andi t1, a1, 0xF
    beqz t1, 1f
    move t0, zero
    srl t0, a1, 2
    andi t0, t0, 0x3C
    // From the first mosaic on, frames go through mosaic_frame. Before, they don't pay for it
    lw t3, mosaic_call
    la t2, hook_frame
    sw t3, 0(t2)
    cache 0x19, 0(t2)
    cache 0x10, 0(t2)
    b 2f
    sll t1, t1, 4
1:
    move t1, zero
2:
    lbu t2, m7sel
    lbu t3, wobjlog
    andi t4, t2, 0xC3
    or t0, t0, t4
    andi t4, t3, 0xF
    or t1, t1, t4
    bne t0, t2, 3f
    nop
    beq t1, t3, 4f
3:
    lui t4, %hi(m7sel)
    sb t0, %lo(m7sel)(t4)
    lui t4, %hi(wobjlog)
    j update_frame
    sb t1, %lo(wobjlog)(t4)
4:
    jr ra
    nop

.align 5
mosaic_m7sel: // a1: value
    // Keep the bits of $2106
    lbu t0, m7sel
    andi a1, a1, 0xC3
    andi t0, t0, 0x3C
    j write_m7sel
    or a1, a1, t0

.align 5
mosaic_wobjlog: // a1: value
    lbu t0, wobjlog
    andi a1, a1, 0xF
    andi t0, t0, 0xF0
    j write_wobjlog
    or a1, a1, t0

mosaic_call: jal mosaic_frame

.align 3
saved: .space 104

// In the room between the code and the data, see docs/builds.md
.section .code_end, "ax", @progbits
.set noreorder

.align 5
mosaic_frame: // t5: queue, keeps t0 and t1, returns the height in t2. The RSP is halted
    lui t3, %hi(saved)
    addiu t3, t3, %lo(saved)
    sd ra, 0(t3)
    jal columns_frame
    nop
    lui t3, %hi(saved)
    addiu t3, t3, %lo(saved)
    sd t0, 8(t3)
    sd t1, 16(t3)
    sd t2, 24(t3)
    sd t4, 32(t3)
    sd t6, 40(t3)
    sd t8, 48(t3)
    sd t9, 56(t3)
    sd s0, 64(t3)
    sd s1, 72(t3)
    sd s2, 80(t3)
    sd s3, 88(t3)
    sd s4, 96(t3)

    addiu t9, t2, -1 // End of the last section
hook_mosaic:
    nop // With 8 MB of memory: jal mosaic_upper, for Mode 7
    nop

    // Look for sections with mosaic
    move t8, zero
    lw t7, sect_queues(t5)
look:
    lbu t0, 51(t7) // M7SEL
    lbu t1, 61(t7) // Mode
    andi t1, t1, 0xF
    addiu t1, t1, -5
    sltiu t1, t1, 3
    beqz t1, 1f // Not modes 5 to 7
    andi t0, t0, 0x3C
    move t0, zero
1:
    or t8, t8, t0
    lbu t0, 63(t7) // Last line
    bne t0, t9, look
    addiu t7, t7, SECTION_SIZE

    lui t3, 0xA400 // DMEM
    lw t6, OVERLAY_MAIN_SRC(t3)
    la t2, slot
    la t4, rsp_main_text_start + 0x3A8
    beq t6, t2, 1f
    nop
    bne t6, t4, restore // The one for columns stays
    nop
    beqz t8, restore
    nop
1:
    beqz t8, choose // Without mosaic it is the normal one again
    move t1, t4

    // Write the squares of all layers into the sections
    lw t7, sect_queues(t5)
    move s3, zero // First line of the next row of squares
section:
    lbu t0, 51(t7)
    srl t0, t0, 2
    andi t0, t0, 0xF
    addiu s2, t0, 1 // Size
    div zero, s3, s2
    lbu s1, 61(t7)
    andi t1, s1, 0xF
    addiu t1, t1, -5
    sltiu t1, t1, 3
    bnez t1, next // Modes 5 to 7
    srl s1, s1, 4 // Layers with large tiles
    mfhi s4
    beqz s4, 1f
    move t0, s2
    subu s4, s2, s4 // Lines of the first row in front of the picture
1:
    sll t1, t0, 14
    sll t0, t0, 2
    or t0, t0, t1
    lui t1, 0x2200
    or t8, t0, t1 // The square with mosaic
    lbu t4, 54(t7) // WOBJLOG
    move s0, zero // Layer * 2
layer:
    addu t3, t7, s0
    lhu t0, 0(t3) // BGHOFS
    lhu t1, 8(t3) // BGVOFS
    addiu t1, t1, 1
    andi t2, t4, 0x10
    bnez t2, 1f
    move ra, s4
    sll ra, t0, 13
    or t0, t0, ra
    andi ra, t1, 0x7
1:
    sll ra, ra, 11
    or t1, t1, ra
    bnez t2, 1f
    move t2, t8
    li t2, TILES
1:
    sh t0, 0(t3)
    sh t1, 8(t3)
    sll ra, s1, 31
    or t2, t2, ra
    addu t3, t3, s0
    sw t2, 20(t3)
    srl s1, s1, 1
    addiu s0, s0, 2
    bne s0, 8, layer
    srl t4, t4, 1
next:
    lbu t0, 63(t7) // First line after the section, counted within the picture
1:
    slt t1, s3, t0
    bnez t1, 1b
    addu s3, s3, s2
    subu s3, s3, s2
    bne t0, t9, section
    addiu t7, t7, SECTION_SIZE
    lui t3, 0xA400
    la t1, slot

choose:
    // Load the version of the background part that this frame needs, see columns.S
    beq t6, t1, restore
    sw t1, OVERLAY_MAIN_SRC(t3)
    lw t0, AFFINE_COUNT(t3)
    bnez t0, restore
    lui t3, 0xA404
1:
    lw t0, 0x0018(t3) // SP_DMA_BUSY
    bnez t0, 1b
    li t0, SLOT
    sw t0, 0x0000(t3) // SP_MEM_ADDR
    sw t1, 0x0004(t3) // SP_DRAM_ADDR
    li t0, 0x3E7
    sw t0, 0x0008(t3) // SP_RD_LEN
1:
    lw t0, 0x0018(t3)
    bnez t0, 1b
    nop

restore:
    lui t3, %hi(saved)
    addiu t3, t3, %lo(saved)
    ld ra, 0(t3)
    ld t0, 8(t3)
    ld t1, 16(t3)
    ld t2, 24(t3)
    ld t4, 32(t3)
    ld t6, 40(t3)
    ld t8, 48(t3)
    ld s0, 64(t3)
    ld s1, 72(t3)
    ld s2, 80(t3)
    ld s3, 88(t3)
    ld s4, 96(t3)
    jr ra
    ld t9, 56(t3)

.set slot, rsp_main_data_start + TILE_TABLE // See the Makefile
