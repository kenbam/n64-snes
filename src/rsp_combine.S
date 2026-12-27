/*
    Part of n64-snes, a fork of sodium64. GNU GPL version 3 or later.

    Color math on a finished picture, with the five bits per color that the SNES has.
    src/math/color_math.c writes a list of records. Each one is a run of lines that are
    calculated the same way, in up to seven parts from left to right:

        0  address of the first line in memory    8  parts of 4 bytes: first pixel,
        4  lines                                     last pixel, operation, 0
        6  parts                                 36  fixed color, red on top, 15 bits
        7  1: uses the second screen             38  the same as the N64 has it
                                                 40  address of the first line of the
                                                     next record, or 0
                                                 44  1: that one uses the second screen

    The lowest bit of a pixel says if it takes part. It is set in every pixel afterwards.
    On the second screen it is 0 where no layer is: there the fixed color is, and nothing is
    halved.
*/

#include <rsp.inc>

// Two buffers of 0x200 bytes each, see main
#define LINE 0x000 // One line of 256 pixels
#define DONE 0x400 // The finished line, if it has several parts
#define SCREEN 0xA00 // The line of the second screen
#define PART 0x800 // Only one: the line with one operation
#define RECORD 0xE00 // Two of 0x40 bytes
#define RECORD_SIZE 48
#define TABLES 0xE80 // See below
#define RIGHT_OF 0x20 // Behind TABLES

.data
    .space TABLES
    .set noreorder
constants:
    .hword 0x7C00, 0x03E0, 0x001F, 0x8000, 0x0001, 0x3DEF, 0x7BDE, 0x0002
ones:
    .hword 1, 1, 1, 1, 1, 1, 1, 1
right_of: // Pixels from this one on
    .hword -1, -1, -1, -1, -1, -1, -1, -1
    .hword 0, -1, -1, -1, -1, -1, -1, -1
    .hword 0, 0, -1, -1, -1, -1, -1, -1
    .hword 0, 0, 0, -1, -1, -1, -1, -1
    .hword 0, 0, 0, 0, -1, -1, -1, -1
    .hword 0, 0, 0, 0, 0, -1, -1, -1
    .hword 0, 0, 0, 0, 0, 0, -1, -1
    .hword 0, 0, 0, 0, 0, 0, 0, -1
    .hword 0, 0, 0, 0, 0, 0, 0, 0
sync:
    .dword 0x2900000000000000 // Sync Full
operations:
    .word add, add_half, subtract, subtract_half, replace, black
    .word add_screen, add_screen_half, subtract_screen, subtract_screen_half, replace_screen, black
list: .word 0 // Set by the CPU
screen: .word 0 // From a line to the same line of the second screen

// Four registers for 32 pixels
#define PIXELS $v00, $v01, $v02, $v03
#define FLAGS $v04, $v05, $v06, $v07
#define RED $v10, $v11, $v12, $v13
#define GREEN $v14, $v15, $v16, $v17
#define BLUE $v20, $v21, $v22, $v23
#define RGB $v24, $v25, $v26, $v27 // 15 bits
#define CONSTANTS $v08, $v08, $v08, $v08
#define FIXED $v09, $v09, $v09, $v09 // Red, green, blue, all 15 bits, and as the N64 has it
#define ZERO $v31, $v31, $v31, $v31

.macro QUAD op, d0, d1, d2, d3, s0, s1, s2, s3, t0, t1, t2, t3, e=0
    \op \d0, \s0, \t0, \e
    \op \d1, \s1, \t1, \e
    \op \d2, \s2, \t2, \e
    \op \d3, \s3, \t3, \e
.endm

.macro LOAD
    lqv $v00, 0, 0x00, a0
    lqv $v01, 0, 0x10, a0
    lqv $v02, 0, 0x20, a0
    lqv $v03, 0, 0x30, a0
    addiu a0, a0, 0x40
    QUAD vand, FLAGS, PIXELS, CONSTANTS, 12
.endm

.macro SPLIT_COLORS
    QUAD vmudl, RGB, PIXELS, CONSTANTS, 11
    QUAD vand, RED, RGB, CONSTANTS, 8
    QUAD vand, GREEN, RGB, CONSTANTS, 9
    QUAD vand, BLUE, RGB, CONSTANTS, 10
.endm

.macro JOIN_COLORS
    QUAD vor, RED, RED, GREEN
    QUAD vor, RED, RED, BLUE
.endm

.macro STORE again // Only where the flag is set
    QUAD vmudn, RED, RED, CONSTANTS, 15
    QUAD vor, RED, RED, CONSTANTS, 12
    QUAD vor, PIXELS, PIXELS, CONSTANTS, 12
    vne $v30, $v04, $v31, 0
    vmrg $v10, $v10, $v00, 0
    vne $v30, $v05, $v31, 0
    vmrg $v11, $v11, $v01, 0
    vne $v30, $v06, $v31, 0
    vmrg $v12, $v12, $v02, 0
    vne $v30, $v07, $v31, 0
    vmrg $v13, $v13, $v03, 0
    sqv $v10, 0, 0x00, a1
    sqv $v11, 0, 0x10, a1
    sqv $v12, 0, 0x20, a1
    sqv $v13, 0, 0x30, a1
    bne a0, a2, \again
    addiu a1, a1, 0x40
    jr ra
    nop
.endm

.text
main:
    vxor $v31, $v31, $v31, 0
    vadd $v30, $v31, $v31, 0 // Clears the carry
    li gp, TABLES
    lqv $v08, 0, 0x00, gp
    lqv $v19, 0, 0x10, gp

    // The RDP has to finish the picture first
    li t0, %lo(sync)
    mtc0 t0, COP0_DP_START
    addiu t0, t0, 8
    mtc0 t0, COP0_DP_END
drain:
    mfc0 t0, COP0_DP_STATUS
    andi t0, t0, 0x770
    bnez t0, drain
    nop

    // Transfers run while the line before is calculated: there are two of each buffer. gp + s8:
    // of this line, and s8 is 0 or 0x200. s4: record, s2: line in main memory, s3: lines left
    li s8, 0
    li s7, 0 // Finished line to store, or 0
    li s4, RECORD
    lw s0, %lo(list)
    move a1, s0
    move a0, s4
    jal dma_read
    li a2, RECORD_SIZE - 1
    jal dma_wait
    li s3, 0 // Tells that the record is new
    lw s2, 0(s4)
    lbu t8, 7(s4)
    jal read_line
    move a1, s2

next_line:
    jal dma_wait
    nop
    bnez s3, 1f
    lhu t0, 36(s4)
    // The parts of the fixed color where the constants have their masks
    lhu t1, 38(s4)
    mtc2 t0, $v28, 0
    vand $v09, $v08, $v28, 8
    mtc2 t0, $v09, 6
    mtc2 t1, $v09, 8
    lhu s3, 4(s4)
1:
    // Store the line before
    beqz s7, 1f
    addiu a0, s7, -8 // Not 0 for the buffer at 0
    move a1, k1
    jal dma_write
    li a2, 511
1:
    // Load the one behind
    move k1, s2
    move s1, s4
    addiu s3, s3, -1
    lbu t8, 7(s4)
    bnez s3, 1f
    addiu s2, s2, 560
    lw s2, 40(s4)
    beqz s2, 2f
    lbu t8, 44(s4)
    xori s4, s4, 0x40
    addiu s0, s0, RECORD_SIZE
    move a0, s4
    move a1, s0
    jal dma_read
    li a2, RECORD_SIZE - 1
1:
    xori s8, s8, 0x200
    jal read_line
    move a1, s2
    xori s8, s8, 0x200
2:
    addiu s5, s1, 8
    lbu s6, 6(s1)

    // One part of 256 pixels stays in its place
    lw t0, 0(s5)
    srl t0, t0, 16
    li t1, 0x00FF
    move a0, s8
    beq t0, t1, whole
    addiu s7, s8, 8

    // Several parts, or some pixels stay as they are
    addiu k0, s8, DONE
    addiu s7, k0, 8
    move a1, k0
    addiu t0, s8, 0x200
copy:
    lqv $v00, 0, 0x00, a0
    lqv $v01, 0, 0x10, a0
    addiu a0, a0, 0x20
    addiu a1, a1, 0x20
    vor $v00, $v00, $v19, 0
    vor $v01, $v01, $v19, 0
    sqv $v00, 0, -0x20, a1
    bne a0, t0, copy
    sqv $v01, 0, -0x10, a1

next_part:
    lbu t8, 0(s5) // First pixel
    lbu t9, 1(s5) // Last pixel
    andi a0, t8, 0xE0
    sll a0, a0, 1
    addiu a1, a0, PART
    add a0, a0, s8
    ori a2, t9, 0x1F
    addiu a2, a2, 1
    sll a2, a2, 1
    jal operate
    add a2, a2, s8

    // Take the pixels of this part, eight at a time
    andi t0, t8, 0x7
    sll t0, t0, 4
    add t0, t0, gp
    lqv $v04, 0, RIGHT_OF, t0
    andi t0, t9, 0x7
    sll t0, t0, 4
    add t0, t0, gp
    lqv $v05, 0, RIGHT_OF + 0x10, t0
    vsub $v06, $v31, $v19, 0 // All
    andi t2, t8, 0xF8
    sll t2, t2, 1
    add t0, t2, k0
    addiu t2, t2, PART
    andi t1, t9, 0xF8
    sll t1, t1, 1
    add t1, t1, k0
take:
    lqv $v00, 0, 0, t2
    lqv $v01, 0, 0, t0
    bne t0, t1, 1f
    vand $v07, $v06, $v04, 0
    vxor $v05, $v05, $v06, 0 // Up to the last pixel
    vand $v07, $v07, $v05, 0
1:
    vxor $v00, $v00, $v01, 0
    vor $v04, $v06, $v06, 0
    vand $v00, $v00, $v07, 0
    addiu t2, t2, 0x10
    vxor $v00, $v00, $v01, 0
    sqv $v00, 0, 0, t0
    bne t0, t1, take
    addiu t0, t0, 0x10

    addiu s6, s6, -1
    bnez s6, next_part
    addiu s5, s5, 4
    b line_done
    nop

whole:
    move a1, a0
    jal operate
    addiu a2, a0, 0x200

line_done:
    bnez s2, next_line
    xori s8, s8, 0x200

    jal dma_wait
    addiu a0, s7, -8
    move a1, k1
    jal dma_write
    li a2, 511
    jal dma_wait
    nop
finished: // Not directly in front of a branch, see halt_frame in rsp_main.S
    break
    nop
    nop
    nop
    nop
    b finished
    nop

read_line: // a1: from, t8: 1 with the second screen. To the buffers of s8
    move v0, ra
    move a0, s8
    jal dma_read
    li a2, 511
    beqz t8, 1f
    lw t0, %lo(screen)
    add a1, a1, t0
    jal dma_read
    addiu a0, s8, SCREEN
1:
    jr v0
    nop

operate: // a0: from, a1: to, a2: end of from. The part at s5 says what to do
    lbu t0, 2(s5)
    sll t0, t0, 2
    lw t0, %lo(operations)(t0)
    jr t0
    addiu a3, a0, SCREEN

add:
    LOAD
    SPLIT_COLORS
    QUAD vadd, RED, RED, FIXED, 8
    QUAD vadd, GREEN, GREEN, FIXED, 9
    QUAD vadd, BLUE, BLUE, FIXED, 10
    QUAD vlt, RED, RED, CONSTANTS, 8
    QUAD vlt, GREEN, GREEN, CONSTANTS, 9
    QUAD vlt, BLUE, BLUE, CONSTANTS, 10
    JOIN_COLORS
    STORE add

add_half: // The common bits and half of the others
    LOAD
    QUAD vmudl, RGB, PIXELS, CONSTANTS, 11
    QUAD vand, RED, RGB, FIXED, 11
    QUAD vxor, GREEN, RGB, FIXED, 11
    QUAD vand, GREEN, GREEN, CONSTANTS, 14
    QUAD vmudl, GREEN, GREEN, CONSTANTS, 11
    QUAD vadd, RED, RED, GREEN
    STORE add_half

.macro SUBTRACT
    LOAD
    SPLIT_COLORS
    QUAD vsub, RED, RED, FIXED, 8
    QUAD vsub, GREEN, GREEN, FIXED, 9
    QUAD vsub, BLUE, BLUE, FIXED, 10
    QUAD vge, RED, RED, ZERO
    QUAD vge, GREEN, GREEN, ZERO
    QUAD vge, BLUE, BLUE, ZERO
    JOIN_COLORS
.endm

subtract:
    SUBTRACT
    STORE subtract

subtract_half:
    SUBTRACT
    QUAD vmudl, RED, RED, CONSTANTS, 11
    QUAD vand, RED, RED, CONSTANTS, 13
    STORE subtract_half

replace: // The fixed color where the flag is set, and black elsewhere
    LOAD
    veq $v30, $v04, $v31, 0
    vmrg $v10, $v19, $v09, 12
    veq $v30, $v05, $v31, 0
    vmrg $v11, $v19, $v09, 12
    veq $v30, $v06, $v31, 0
    vmrg $v12, $v19, $v09, 12
    veq $v30, $v07, $v31, 0
    vmrg $v13, $v19, $v09, 12
    sqv $v10, 0, 0x00, a1
    sqv $v11, 0, 0x10, a1
    sqv $v12, 0, 0x20, a1
    sqv $v13, 0, 0x30, a1
    bne a0, a2, replace
    addiu a1, a1, 0x40
    jr ra
    nop

// With the second screen
#define OTHER $v20, $v21, $v22, $v23 // Its pixels, 15 bits
#define PIECE $v14, $v15, $v16, $v17
#define PIECE2 $v18, $v28, $v29, $v30
#define RESULT $v10, $v11, $v12, $v13

.macro LOAD_SCREEN
    lqv $v20, 0, 0x00, a3
    lqv $v21, 0, 0x10, a3
    lqv $v22, 0, 0x20, a3
    lqv $v23, 0, 0x30, a3
    addiu a3, a3, 0x40
    LOAD
    QUAD vmudl, RGB, PIXELS, CONSTANTS, 11
    QUAD vmudl, OTHER, OTHER, CONSTANTS, 11
.endm

.macro ADD_SCREEN
    LOAD_SCREEN
    QUAD vand, PIECE, RGB, CONSTANTS, 8
    QUAD vand, PIECE2, OTHER, CONSTANTS, 8
    QUAD vadd, PIECE, PIECE, PIECE2
    QUAD vlt, RESULT, PIECE, CONSTANTS, 8
    QUAD vand, PIECE, RGB, CONSTANTS, 9
    QUAD vand, PIECE2, OTHER, CONSTANTS, 9
    QUAD vadd, PIECE, PIECE, PIECE2
    QUAD vlt, PIECE, PIECE, CONSTANTS, 9
    QUAD vor, RESULT, RESULT, PIECE
    QUAD vand, PIECE, RGB, CONSTANTS, 10
    QUAD vand, PIECE2, OTHER, CONSTANTS, 10
    QUAD vadd, PIECE, PIECE, PIECE2
    QUAD vlt, PIECE, PIECE, CONSTANTS, 10
    QUAD vor, RESULT, RESULT, PIECE
.endm

.macro SUBTRACT_SCREEN
    LOAD_SCREEN
    QUAD vand, PIECE, RGB, CONSTANTS, 8
    QUAD vand, PIECE2, OTHER, CONSTANTS, 8
    QUAD vsub, PIECE, PIECE, PIECE2
    QUAD vge, RESULT, PIECE, ZERO
    QUAD vand, PIECE, RGB, CONSTANTS, 9
    QUAD vand, PIECE2, OTHER, CONSTANTS, 9
    QUAD vsub, PIECE, PIECE, PIECE2
    QUAD vge, PIECE, PIECE, ZERO
    QUAD vor, RESULT, RESULT, PIECE
    QUAD vand, PIECE, RGB, CONSTANTS, 10
    QUAD vand, PIECE2, OTHER, CONSTANTS, 10
    QUAD vsub, PIECE, PIECE, PIECE2
    QUAD vge, PIECE, PIECE, ZERO
    QUAD vor, RESULT, RESULT, PIECE
.endm

.macro TAKE_HALF // PIECE where the second screen has a layer
    lqv $v18, 0, -0x40, a3
    lqv $v28, 0, -0x30, a3
    lqv $v29, 0, -0x20, a3
    lqv $v30, 0, -0x10, a3
    QUAD vand, PIECE2, PIECE2, CONSTANTS, 12
    vne $v20, $v18, $v31, 0
    vmrg $v10, $v14, $v10, 0
    vne $v20, $v28, $v31, 0
    vmrg $v11, $v15, $v11, 0
    vne $v20, $v29, $v31, 0
    vmrg $v12, $v16, $v12, 0
    vne $v20, $v30, $v31, 0
    vmrg $v13, $v17, $v13, 0
.endm

add_screen:
    ADD_SCREEN
    j store_screen
    addiu t7, zero, %lo(add_screen)

add_screen_half:
    ADD_SCREEN
    QUAD vxor, PIECE, RGB, OTHER
    QUAD vand, PIECE2, RGB, OTHER
    QUAD vand, PIECE, PIECE, CONSTANTS, 14
    QUAD vmudl, PIECE, PIECE, CONSTANTS, 11
    QUAD vadd, PIECE, PIECE, PIECE2
    TAKE_HALF
    j store_screen
    addiu t7, zero, %lo(add_screen_half)

subtract_screen:
    SUBTRACT_SCREEN
    j store_screen
    addiu t7, zero, %lo(subtract_screen)

subtract_screen_half:
    SUBTRACT_SCREEN
    QUAD vmudl, PIECE, RESULT, CONSTANTS, 11
    QUAD vand, PIECE, PIECE, CONSTANTS, 13
    TAKE_HALF
    j store_screen
    addiu t7, zero, %lo(subtract_screen_half)

replace_screen: // Black was there before, so only the second screen is left
    LOAD_SCREEN
    QUAD vand, RESULT, OTHER, OTHER
    QUAD vxor, PIXELS, PIXELS, PIXELS // Black where the flag is not set
    j store_screen
    addiu t7, zero, %lo(replace_screen)

store_screen: // Shared to save room. t7: for the next pixels
    STORE store_next
store_next:
    jr t7
    nop

black:
    addiu a0, a0, 0x10
    sqv $v19, 0, 0x00, a1
    bne a0, a2, black
    addiu a1, a1, 0x10
    jr ra
    nop

dma_write: // a0: here, a1: main memory, a2: bytes - 1. Waits until the transfer can be queued
    mfc0 t0, COP0_DMA_FULL
    bnez t0, dma_write
    nop
    mtc0 a0, COP0_DMA_SPADDR
    mtc0 a1, COP0_DMA_RAMADDR
    jr ra
    mtc0 a2, COP0_DMA_WRITE
dma_read:
    mfc0 t0, COP0_DMA_FULL
    bnez t0, dma_read
    nop
    mtc0 a0, COP0_DMA_SPADDR
    mtc0 a1, COP0_DMA_RAMADDR
    jr ra
    mtc0 a2, COP0_DMA_READ
dma_wait: // For all
    mfc0 t0, COP0_DMA_BUSY
    bnez t0, dma_wait
    nop
    jr ra
    nop
