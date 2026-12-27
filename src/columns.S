/*
    Part of n64-snes, a fork of sodium64. GNU GPL version 3 or later.

    Modes 2 and 4 can give every column of tiles its own scroll position. BG3's map
    holds them. When a frame uses that, its layers are drawn in runs of columns with
    the same position. This file makes the lists of runs, and rsp_columns.S takes the
    place of the normal background part of the renderer. Frames with modes 5 to 7
    ignore the positions.

    A run has 16 bytes: scroll position X (2), Y + 1 (2), first pixel (2, signed),
    last pixel (1), BGXSC with bit 7 set in the last run (1), 1 for large tiles (1),
    address of the next run (3, the last one names the first), and the section's bytes
    36 to 39, because the RSP loads a run over them. In the section, the addresses of
    the layers' first runs replace
    the scroll positions.
*/

#include "macros.h"

.globl columns_mode
.globl columns_frame

.equ QUEUE_SIZE, 0x5000
.equ SLOT, 0x13A8 // Place of the background part in RSP memory

.data // Behind rsp_mode7.o, in 3096 bytes that would be empty
.align 3
start_of_file:
.set noreorder

.align 3
columns_mode: // a1: value
    // Remember that this game uses mode 2 or 4
    andi t0, a1, 0x7
    beq t0, 2, 1f
    nop
    bne t0, 4, 2f
    nop
1:
    lui t1, %hi(columns_used)
    li t0, 1
    sb t0, %lo(columns_used)(t1)
2:
    j write_mode
    nop

.align 3
columns_frame: // t5: queue, keeps t0 and t1. The RSP is halted. Goes on to black_frame
    lui t2, %hi(columns_used)
    lbu t2, %lo(columns_used)(t2)
    bnez t2, 1f
    lui t3, %hi(saved)
    j black_frame
    nop
1:
    addiu t3, t3, %lo(saved)
    sd t0, 0(t3)
    sd t1, 8(t3)
    sd ra, 16(t3)
    sd a0, 24(t3)
    sd a1, 32(t3)
    sd a2, 40(t3)
    sd a3, 48(t3)
    sd v0, 56(t3)
    sd v1, 64(t3)
    sd t4, 72(t3)
    sd t6, 80(t3)
    sd t8, 88(t3)
    sd t9, 96(t3)
    sd s0, 104(t3)
    sd s1, 112(t3)
    sd s2, 120(t3)
    sd s3, 128(t3)
    sd s4, 136(t3)
    sd s5, 144(t3)
    sd s6, 152(t3)

    // Look for the modes in the frame's sections, and for the end of the queue
    jal submitted_height
    nop
    lw a0, sect_queues(t5) // Section
    addiu t9, t2, -1 // End of the last section
    addiu a1, a0, QUEUE_SIZE - 0x100 // Limit
    move a2, a0
    move t1, zero
scan:
    lbu t0, 61(a2)
    lbu t3, 63(a2)
    andi t0, t0, 0xF
    li t2, 1
    sllv t0, t2, t0
    or t1, t1, t0
    bne t3, t9, scan
    addiu a2, a2, SECTION_SIZE // Next run
    move s3, a2
    andi t0, t1, 0xE0
    bnez t0, normal
    andi t0, t1, 0x14
    beqz t0, normal
    move t8, zero // Number of runs that start inside a layer

list_section:
    // The four layers' addresses are kept in front of the section's runs
    move a3, a2
    addiu a2, a2, 16
    move v0, zero // Layer
list_layer:
    sll t0, v0, 2
    addu t0, t0, a3
    sw a2, 0(t0)
    sltu t0, a2, a1
    beqz t0, normal // Too much for the queue
    move v1, a2 // First run

    // Start with the layer's own position
    sll t0, v0, 1
    addu t0, t0, a0
    lhu t6, 0(t0) // BGHOFS
    lhu t7, 8(t0) // BGVOFS
    andi s0, t6, 0x7
    subu t4, zero, s0 // First pixel
    move s1, t6
    move s2, t7
    b start_run
    move t2, zero

next_column:
    // Take the position of the tile at t2, where BG3 has one for this layer
    subu t0, t2, s0
    sltiu t0, t0, 256
    beqz t0, last_run
    move t6, s1
    move t7, s2
    lbu t0, 61(a0)
    andi t0, t0, 0xF
    lhu t1, 12(a0) // BG3VOFS
    beq t0, 4, one_word
    li t3, 0x2000
    jal position
    sllv t3, t3, v0
    and t1, t0, t3
    beqz t1, 1f
    andi t0, t0, 0x3F8
    or t6, t0, s0
1:
    lhu t1, 12(a0)
    jal position
    addiu t1, t1, 8
    and t1, t0, t3
    bnez t1, compare
    andi t7, t0, 0x3FF
    b compare
    move t7, s2

one_word:
    // Mode 4 has one word, whose highest bit says which position it is
    jal position
    sllv t3, t3, v0
    and t1, t0, t3
    beqz t1, compare
    andi t1, t0, 0x8000
    bnez t1, compare
    andi t7, t0, 0x3FF
    move t7, s2
    andi t0, t0, 0x3F8
    or t6, t0, s0

compare:
    // The run goes on if the tile has the same position
    lhu t0, 0(a2)
    lhu t1, 2(a2)
    addiu t3, t7, 1
    bne t0, t6, end_run
    subu t4, t2, s0
    beq t1, t3, start_next
    nop
end_run:
    addiu t0, t4, -1
    sb t0, 6(a2)
    addiu t0, a2, 16
    sw t0, 8(a2)
    lbu t0, 7(a2)
    srl t1, t0, 7
    sb t1, 8(a2)
    andi t0, t0, 0x7F
    sb t0, 7(a2)
    addiu a2, a2, 16
    sltu t0, a2, a1
    beqz t0, normal
    addiu t8, t8, 1
start_run:
    sh t6, 0(a2)
    addiu t0, t7, 1
    sh t0, 2(a2)
    sh t4, 4(a2)
    lbu t0, 61(a0)
    addiu t1, v0, 4
    srlv t0, t0, t1
    andi t1, t0, 0x1
    sll t1, t1, 7 // Large tiles, until the run is finished
    addu t0, a0, v0
    lbu t0, 42(t0) // BGXSC
    andi t0, t0, 0x7F
    or t0, t0, t1
    sb t0, 7(a2)
    lw t0, 36(a0) // WBGSEL and SUB_COLOR
    sw t0, 12(a2)
start_next:
    // Only the first two layers in modes 2 and 4 have positions
    lbu t0, 61(a0)
    andi t0, t0, 0xF
    beq t0, 2, 1f
    sltiu t1, v0, 2
    bne t0, 4, last_run
    nop
1:
    bnez t1, next_column
    addiu t2, t2, 8

last_run:
    li t0, 255
    sb t0, 6(a2)
    sw v1, 8(a2)
    lbu t0, 7(a2)
    srl t1, t0, 7
    sb t1, 8(a2)
    ori t0, t0, 0x80
    sb t0, 7(a2)
    addiu a2, a2, 16
    addiu v0, v0, 1
    bne v0, 4, list_layer
    nop
    lbu t0, 63(a0)
    bne t0, t9, list_section
    addiu a0, a0, SECTION_SIZE

    // Put the addresses into the sections if at least one position is different
    beqz t8, normal
    nop
    lw a0, sect_queues(t5)
put:
    lw t0, 0(s3)
    lw t1, 4(s3)
    lw t2, 8(s3)
    lw t3, 12(s3)
    sw t0, 0(a0)
    sw t1, 4(a0)
    sw t2, 8(a0)
    sw t3, 12(a0)
    addiu s3, t3, 16
    lbu t0, 63(a0)
    bne t0, t9, put
    addiu a0, a0, SECTION_SIZE
    la t1, columns_slot
    b choose
    nop

normal:
    la t1, rsp_main_text_start + 0x3A8
choose:
    // Load the version of the background part that this frame needs
    lui t3, 0xA400 // DMEM
    lw t0, OVERLAY_MAIN_SRC(t3)
.globl hook_columns
hook_columns:
    beq t0, t1, restore
    sw t1, OVERLAY_MAIN_SRC(t3)
    lw t0, AFFINE_COUNT(t3)
    bnez t0, restore // The slot holds rsp_zrows.S for this frame. It loads the version when it is done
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
    ld t0, 0(t3)
    ld t1, 8(t3)
    ld ra, 16(t3)
    ld a0, 24(t3)
    ld a1, 32(t3)
    ld a2, 40(t3)
    ld a3, 48(t3)
    ld v0, 56(t3)
    ld v1, 64(t3)
    ld t4, 72(t3)
    ld t6, 80(t3)
    ld t8, 88(t3)
    ld t9, 96(t3)
    ld s0, 104(t3)
    ld s1, 112(t3)
    ld s2, 120(t3)
    ld s3, 128(t3)
    ld s4, 136(t3)
    ld s5, 144(t3)
    ld s6, 152(t3)
    j black_frame
    nop

.align 3
position: // t1: line, t2: column * 8. Returns an entry of BG3's map in t0. Changes t1 and s4 to s6
    lhu t0, 4(a0) // BG3HOFS
    lbu s4, 44(a0) // BG3's BGXSC
    andi t0, t0, 0x3F8
    addu t0, t0, t2
    addiu t0, t0, -8
    lbu s6, 61(a0)
    srl s6, s6, 6
    andi s6, s6, 0x1 // BG3 has large tiles
    srlv t0, t0, s6
    srlv t1, t1, s6
    sll s5, s4, 11
    sll s6, t0, 3
    and s5, s5, s6
    andi s5, s5, 0x800 // Second screen across
    andi t0, t0, 0xF8
    srl t0, t0, 2
    addu s5, s5, t0
    andi t0, t1, 0x100
    beqz t0, 1f
    andi t0, t1, 0xF8
    andi s6, s4, 0x3
    sltiu t1, s6, 2
    bnez t1, 1f // One screen high
    addiu s6, s6, -1
    sll s6, s6, 11
    addu s5, s5, s6
1:
    sll t0, t0, 3
    addu s5, s5, t0
    andi s4, s4, 0x7C
    sll s4, s4, 9
    addu s5, s5, s4
    andi s5, s5, 0xFFFF
    lui t0, %hi(vram)
    addu t0, t0, s5
    jr ra
    lhu t0, %lo(vram)(t0)

columns_used: .byte 0

.set columns_slot, rsp_mode7_data_start // See the Makefile

.align 3
saved: .space 160
    .space 3096 - (. - start_of_file)
