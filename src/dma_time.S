/*
    Part of n64-snes, a fork of sodium64. GNU GPL version 3 or later.

    The time of DMA and HDMA besides the bytes: one cycle of 8 and two waits for the
    clock that take about 4 each on average, and 8 for each channel. dma.S starts here.
*/

#include "macros.h"

.globl hdma_frame
.globl hdma_line
.globl start_dma

.section keep.data.dma_time, "aw", @progbits
.set noreorder

#if INTERNAL_CYCLE

.align 5
hdma_frame:
    // Start of the picture: the channels read their first table entry
    lui t1, %hi(hdmaen)
    lbu t0, %lo(hdmaen)(t1)
    beqz t0, 2f
    nop
    addi s5, s5, -DMA_START
1:
    andi t2, t0, 1
    beqz t2, 3f
    srl t0, t0, 1
    addi s5, s5, -DMA_CHANNEL
3:
    bnez t0, 1b
    nop
2:
    j reload_hdma
    nop

.align 5
hdma_line:
    // The first part is due as long as $420C is not 0, even when all channels are done
    lui t1, %hi(hdmaen)
    lbu t0, %lo(hdmaen)(t1)
    beqz t0, 2f
    lui t1, %hi(hdma_mask)
    lbu t0, %lo(hdma_mask)(t1)
    addi s5, s5, -DMA_START
1:
    andi t2, t0, 1
    beqz t2, 3f
    srl t0, t0, 1
    addi s5, s5, -DMA_CHANNEL // The next table byte is read in every line
3:
    bnez t0, 1b
    nop
2:
    j trigger_hdma
    nop

.align 5
start_dma: // a1: channels
    andi t0, a1, 0xFF
    beqz t0, 2f
    nop
    addi s5, s5, -DMA_START
1:
    andi t2, t0, 1
    beqz t2, 3f
    srl t0, t0, 1
    addi s5, s5, -DMA_CHANNEL
3:
    bnez t0, 1b
    nop
2:
    j write_mdmaen
    nop

#else

hdma_frame:
    j reload_hdma
    nop
hdma_line:
    j trigger_hdma
    nop
start_dma:
    j write_mdmaen
    nop

#endif
