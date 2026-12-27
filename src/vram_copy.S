#include "defines.h"

// Build the next VRAM transfer list after the previous frame halts.
// The RSP shadow retains unchanged bytes between submissions. A full
// initial copy establishes the baseline. Each DMA record contains the
// length register, DRAM source, then DRAM destination. The first section
// must refresh OAM before the list may borrow it.
// Keep a1/a2 live for the low-byte I/O continuation through write_inidisp.
// Only t0..t3, v0, v1 and a0 are scratch. t0 returns the live VRAM address.
.data
.set noreorder
.balign 32
.globl vram_copy_list
vram_copy_list:
    la t0, UNCACHED(vram)
    lui t3, 0xA400
    lw t1, VRAM_COPY_VALID(t3)
    lw t2, sect_queues(t5)
    beqz t1, vram_copy_cold
    lbu t1, (STAT_FLAGS - BGHOFS)(t2)
    andi t1, t1, 0x40
    beqz t1, vram_copy_no_oam
    addiu t3, t3, VRAM_COPY_LAST + VRAM_COPY_STEP
    // Each byte marks a 64-byte block. Examine 16 per 1 KiB page.
    lw t1, dirty_queues(t5)
    move t2, zero
vram_copy_page:
    ld v0, 0(t1)
    ld v1, 8(t1)
    or v0, v0, v1
    beqz v0, vram_copy_next
    dsrl32 v1, v0, 0
    or v0, v0, v1
    dsll32 v0, v0, 0
    dsra32 v0, v0, 0
    // Low word is the OR of four rows. A single nonzero byte permits
    // four 64-byte reads and writes separated by 192 bytes in RDRAM.
    li a0, (192 << 20) | (3 << 12) | 63
    srl v1, v0, 8
    beqz v1, vram_copy_emit
    addiu v1, t2, 192
    sll v1, v0, 8
    beqz v1, vram_copy_emit
    move v1, t2
    andi v1, v0, 0xFF
    bnez v1, vram_copy_mixed
    srl v1, v0, 24
    bnez v1, vram_copy_mixed
    andi v1, v0, 0xFF00
    beqz v1, vram_copy_emit
    addiu v1, t2, 64
    srl v1, v0, 16
    beqz v1, vram_copy_emit
    addiu v1, t2, 128
vram_copy_mixed:
    li a0, 0x3FF
    move v1, t2
vram_copy_emit:
    addiu t3, t3, -VRAM_COPY_STEP
    sw a0, 0(t3)
    addu a0, t0, v1
    sw a0, 4(t3)
    li a0, VRAM_BUFFER
    addu a0, a0, v1
    sw a0, 8(t3)
vram_copy_next:
    addiu t2, t2, 1024
    andi v1, t2, 0xFFFF
    bnez v1, vram_copy_page
    addiu t1, t1, 16
    andi t2, t3, 0xFFF
    addiu t2, t2, -VRAM_COPY_LAST
    bgtz t2, vram_copy_empty
    lui t3, 0xA400
vram_copy_publish:
    sync
    jr ra
    sw t2, VRAM_COPY_HEAD(t3)
vram_copy_empty:
    b vram_copy_last
    li t1, 63 // Keep the semaphore protocol on an unchanged frame.
vram_copy_cold:
    li t1, 1
    sw t1, VRAM_COPY_VALID(t3)
vram_copy_no_oam:
    // Cold start or missing OAM update. Preserve the entire old OAM.
    // Leave page zero to SP and use only CHAR_DATA for its descriptor.
    li t1, VRAM_BUFFER + 1024
    addiu t2, t0, 1024
    li a0, VRAM_BUFFER + 65536
vram_copy_tail:
    ld v0, 0(t2)
    addiu t2, t2, 8
    sd v0, 0(t1)
    addiu t1, t1, 8
    bne t1, a0, vram_copy_tail
    nop
    lui t3, 0xA400
    li t1, 1023
vram_copy_last:
    sw t1, VRAM_COPY_LAST(t3)
    sw t0, VRAM_COPY_LAST + 4(t3)
    li v1, VRAM_BUFFER
    sw v1, VRAM_COPY_LAST + 8(t3)
    b vram_copy_publish
    move t2, zero
.globl vram_copy_list_end
vram_copy_list_end:
