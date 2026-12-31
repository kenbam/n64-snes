/*
    Part of n64-snes, a fork of sodium64. GNU GPL version 3 or later.

    Lab builds only (make LAB=1 timed, LAB=2 checking). Fills the block that
    lab-block.md in n64-emulab describes. Each hook replaces instructions of
    the core by the same number, so the core's code keeps its addresses.
*/

#ifdef SODIUM64_LAB
#include "defines.h"
.include "src/lab_block.inc"

.globl lab_base
.globl lab_init
.globl lab_start
.globl lab_frame
.globl lab_nmi
.globl lab_joyxl
.globl lab_joyxh
.globl lab_joywr
.globl lab_rsp_wait
.globl lab_frame_wait
.globl lab_waited
.globl lab_handed
.globl lab_shown
.globl lab_pi_wait
.globl lab_picture

// The core's own part of the block, behind the header
.equ MEMORIES, 0x100
.equ CPU, 0x200         // Form 4 of docs/state-map.md
.equ ROM_LOADS, 0x230   // Pages loaded from the cartridge since the start
.equ END, 0x280         // The job ends at this frame
.equ WAITED, 0x284      // Ticks spent waiting for the RSP or the VI
.equ CARTRIDGE, 0x288   // Ticks spent waiting for the cartridge
.equ LAST_TIME, 0x28C
.equ POLL_TIME, 0x290
.equ FRESH, 0x294       // The game has not read this automatic poll yet
.equ STROBE, 0x298
.equ DRAWING, 0x29C     // Frame that the RSP is drawing
.equ DRAWN, 0x2A0       // Frame in each framebuffer, by bits 17 and 18 of its address
.equ RDP_TIME, 0x2B0
.equ FRAME_MASK, 0x2B4
.equ PICTURE_MASK, 0x2B8
.equ PICTURES, 0x2BC    // Address of the picture ring
.equ SYNC, 0x2C0
.equ SAVED, 0x2D0
.equ SAVED_INTERRUPT, 0x300
.equ INPUTS, 0x1000
.equ FRAMES, 0x2000

// Behind all other data, so that nothing else moves
.section keep.data.zlab, "aw", @progbits
.align 4
lab_base: .word 0
lab_ra: .word 0

// Runs once, before the Mode 7 arrays are used. It may lie where they begin, so
// it comes behind all data and init_end clears it.
.pushsection .lab_once, "aw", @progbits
.align 5
.globl lab_once
lab_once:
lab_commit: .byte LAB_COMMIT
.align 4
lab_memories: // id and form, address, size
    .word 0x01000000, UNCACHED(wram), 0x20000, 0
    .word 0x02010000, UNCACHED(vram), 0x10000, 0
    .word 0x03010000, UNCACHED(cgram), 0x200, 0
    .word 0x04020000, UNCACHED(oam), 0x220, 0
    .word 0x05030000, UNCACHED(bghofs), 0x40, 0
    .word 0x06000000, UNCACHED(apu_ram), 0x10000, 0
    .word 0x07000000, UNCACHED(dsp_regs), 0x80, 0
    .word 0x08040000, CPU, 0x30, 0
    .word 0x0A000000, UNCACHED(sram), 0, 0
    .word 0x0B000000, 0xB0200000, 0, 0
lab_memories_end:
lab_fills: // address, size, bytes swapped in pairs, start of a new pattern
    .word UNCACHED(wram), 0x20000, 0, 1
    .word UNCACHED(vram), 0x10000, 1, 1
    .word UNCACHED(oam), 0x200, 1, 1
    .word UNCACHED(oam) + 0x200, 0x20, 0, 0
    .word UNCACHED(apu_ram), 0x10000, 0, 1
lab_fill_sram:
    .word UNCACHED(sram), 0x8000, 0, 1
lab_fills_end:

.set noreorder

.align 5
lab_init: // In place of section_init. t8: address of the game in the cartridge
    sw ra, lab_ra

    // Memory written below must not be overwritten by old lines
    li t0, 0x80000000
    li t1, 0x80002000
1:  cache 0x01, 0(t0)
    addiu t0, t0, 16
    bne t0, t1, 1b
    nop

    li v0, UNCACHED(LAB_ADDRESS_4MB)
    li v1, LAB_SIZE_4MB
    li t2, 512 - 1
    li t3, 1024 - 1
    li t4, FRAMES + 512 * LAB_RING_ENTRY
    lw t5, 0xA4000000 // Memory size, left in DMEM by the boot code
    li t6, 0x800000
    bne t5, t6, 1f
    nop
    li v0, UNCACHED(LAB_ADDRESS_8MB)
    li v1, LAB_SIZE_8MB
    li t2, 4096 - 1
    li t3, 4096 - 1
    li t4, FRAMES + 4096 * LAB_RING_ENTRY
1:  sw v0, lab_base
    move t0, v0
    addu t1, v0, v1
2:  sd zero, 0(t0)
    addiu t0, t0, 8
    bne t0, t1, 2b
    nop

    sw v1, LAB_OFFSET_SIZE(v0)
    sw t5, LAB_OFFSET_MEMORY(v0)
    sw t2, FRAME_MASK(v0)
    sw t3, PICTURE_MASK(v0)
    addu t0, v0, t4
    sw t0, PICTURES(v0)
    li t0, -1
    sw t0, DRAWING(v0)
    sw t0, DRAWN + 0(v0)
    sw t0, DRAWN + 4(v0)
    sw t0, DRAWN + 12(v0)
    li t0, FRAMES
    sw t0, LAB_OFFSET_FRAME_RING(v0)
    addiu t2, t2, 1
    sw t2, LAB_OFFSET_FRAME_RING + 4(v0)
    sw t4, LAB_OFFSET_PICTURE_RING(v0)
    addiu t3, t3, 1
    sw t3, LAB_OFFSET_PICTURE_RING + 4(v0)
    li t0, LAB_VERSION
    sw t0, LAB_OFFSET_VERSION(v0)
    li t0, (LAB_SYSTEM_SNES << 24) | (SODIUM64_LAB << 16)
    sw t0, LAB_OFFSET_SYSTEM(v0)
    li t0, LAB_DIRTY
    sw t0, LAB_OFFSET_FLAGS(v0)
    li t0, (256 << 16) | 224
    sw t0, LAB_OFFSET_PICTURE_WIDTH(v0)
    la t0, lab_commit
    addiu t1, v0, LAB_OFFSET_COMMIT
    li t2, 20
1:  lw t3, 0(t0)
    sw t3, 0(t1)
    addiu t0, t0, 4
    addiu t2, t2, -4
    bnez t2, 1b
    addiu t1, t1, 4

    // Memory table
    li t0, MEMORIES
    sw t0, LAB_OFFSET_MEMORIES(v0)
    li t0, (lab_memories_end - lab_memories) / 16
    sw t0, LAB_OFFSET_MEMORIES + 4(v0)
    la t0, lab_memories
    la t1, lab_memories_end
    addiu t2, v0, MEMORIES
1:  lw t3, 0(t0)
    sw t3, 0(t2)
    addiu t0, t0, 4
    bne t0, t1, 1b
    addiu t2, t2, 4
    addiu t0, v0, CPU
    sw t0, MEMORIES + 7 * 16 + 4(v0)
    lw t0, memory_map + 0x8000 / 0x800 // Bank 0 at 8000: where the game is
    lui t1, 0xA000
    lui t2, 0xB020
    lw t3, 0x7FD4(t2) // LoROM header: type, speed, chips, ROM size
    lw t4, 0x7FD8(t2) // Save size
    lui t5, 0x1020
    beq t0, t5, 1f
    li t5, ((ROM_BUFFER & 0x1FFFFFFF) >> 6) | 0x1B
    beq t0, t5, 1f // The same page in memory
    nop
    lui t2, 0xB021
    lw t3, 0xFFD4 - 0x10000(t2)
    lw t4, 0xFFD8 - 0x10000(t2)
1:  andi t3, t3, 0xF
    li t0, 0x400
    sllv t0, t0, t3
    sw t0, MEMORIES + 9 * 16 + 8(v0)
    srl t4, t4, 24
    beqz t4, 1f
    li t0, 0
    li t0, 0x400
    sllv t0, t0, t4
1:  sw t0, MEMORIES + 8 * 16 + 8(v0)

    // The job
    li t0, INPUTS
    sw t0, LAB_OFFSET_INPUTS(v0)
    li t0, -1
    sw t0, END(v0)
    li t9, 0xB0000000 + LAB_JOB_ROM
    lw t0, 0(t9)
    li t1, LAB_JOB_MAGIC
    bne t0, t1, to_init_end
    nop
    lw t0, LAB_JOB_END(t9)
    sw t0, END(v0)
    li t0, 1
    sw t0, LAB_OFFSET_INPUT_SOURCE(v0)
    lw t0, LAB_JOB_INPUTS(t9)
    sltiu t1, t0, LAB_JOB_INPUT_LIMIT + 1
    bnez t1, 1f
    nop
    li t0, 0
1:  sw t0, LAB_OFFSET_INPUTS + 4(v0)
    beqz t0, 2f
    sll t0, t0, 4
    addiu t1, v0, INPUTS
    addiu t2, t9, LAB_JOB_ENTRIES
1:  lw t3, 0(t2)
    sw t3, 0(t1)
    addiu t2, t2, 4
    addiu t0, t0, -4
    bnez t0, 1b
    addiu t1, t1, 4

2:  // Let the core write to cartridge memory. This is the only command that a lab
    // build sends to the SC64. It is not kept, and touches no card and no flash.
    lui t2, 0xA460
    lui t3, 0xBFFF // SC64 registers
    la t4, card_writes
1:  lw t0, 0x10(t2) // PI_STATUS
    andi t0, t0, 3
    bnez t0, 1b
    lw t0, 0(t4)
    bltz t0, 1f
    addu t0, t0, t3
    lw t1, 4(t4)
    sw t1, 0(t0)
    b 1b
    addiu t4, t4, 8
1:  lw t0, 0x10(t2)
    andi t0, t0, 3
    bnez t0, 1b
    nop
    lw t0, 0(t3)
    bltz t0, 1b // The command is running
    nop

    // Old results must not be taken for new ones
    li t0, 0xB0000000 + LAB_RESULT_END_ROM
    sw zero, 0(t0)
1:  lw t0, 0xA4600010
    andi t0, t0, 3
    bnez t0, 1b
    nop

    // Memory as the job wants it at power-on
    lbu t4, LAB_JOB_FILL_KIND(t9)
    lw t5, LAB_JOB_FILL_VALUE(t9)
    lw t6, LAB_JOB_SAVE(t9)
    la t7, lab_fills
    bnez t4, fill_next
    andi t6, t6, 1
    la t7, lab_fill_sram // Everything else is zero already
fill_next:
    la t0, lab_fills_end
    beq t7, t0, to_init_end
    nop
    la t0, lab_fill_sram
    bne t7, t0, 1f
    nop
    bnez t6, to_init_end
    nop
1:  lw t0, 0(t7)
    lw t1, 4(t7)
    lw t2, 8(t7)
    lw t3, 12(t7)
    addiu t7, t7, 16
    beqz t3, fill_loop
    addu t1, t1, t0
    ori a0, t5, 1
fill_loop:
    sltiu t3, t4, 2
    bnez t3, 1f
    nop
    sll t3, a0, 13
    xor a0, a0, t3
    srl t3, a0, 17
    xor a0, a0, t3
    sll t3, a0, 5
    b 2f
    xor a0, a0, t3
1:  andi a0, t5, 0xFF
    sll t3, a0, 8
    or a0, a0, t3
    sll t3, a0, 16
    or a0, a0, t3
    bnez t4, 2f
    nop
    li a0, 0
2:  beqz t2, 3f
    move t3, a0
    li a1, 0x00FF00FF
    and t3, a0, a1
    sll t3, t3, 8
    srl a2, a0, 8
    and a2, a2, a1
    or t3, t3, a2
3:  sw t3, 0(t0)
    addiu t0, t0, 4
    bne t0, t1, fill_loop
    nop
    b fill_next
    nop
to_init_end:
    j init_end
    nop

.align 5
lab_once_end:
.popsection

.align 5
init_end:
    la t0, lab_once
    la t1, lab_once_end
1:  sd zero, 0(t0)
    sd zero, 8(t0)
    cache 0x15, 0(t0) // To memory and out of the cache
    addiu t0, t0, 16
    bne t0, t1, 1b
    nop
    lw ra, lab_ra
    j section_init
    nop

.align 5
lab_start: // In place of the first jump to cpu_execute
    lw t0, lab_base
    li t1, LAB_MAGIC
    sw t1, LAB_OFFSET_MAGIC(t0)
    li t1, LAB_STATE_RUNNING
    sb t1, LAB_OFFSET_STATE(t0)
    mfc0 t1, $9
    sw t1, LAST_TIME(t0)
    li t1, LAB_EVENT_START
    j cpu_execute
    sw t1, LAB_OFFSET_EVENT(t0)

// The Mode 7 arrays begin right behind the data. These two fit in front of it.
.pushsection .lab_low, "ax", @progbits
.align 5
lab_registers: // t0: block. Changes t1
    sll t1, s7, 8
    srl t1, t1, 8
    sw t1, CPU + 0x00(t0)
    lhu t1, accumulator
    sw t1, CPU + 0x04(t0)
    lhu t1, register_x
    sw t1, CPU + 0x08(t0)
    lhu t1, register_y
    sw t1, CPU + 0x0C(t0)
    lhu t1, stack_ptr
    sw t1, CPU + 0x10(t0)
    andi t1, s8, 0xFFFF
    sw t1, CPU + 0x14(t0)
    lbu t1, data_bank + 1
    sw t1, CPU + 0x18(t0)
    andi t1, s4, 0xFF
    sw t1, CPU + 0x1C(t0)
    srl t1, s4, 8
    andi t1, t1, 1
    sw t1, CPU + 0x20(t0)
    srl t1, s4, 9
    andi t1, t1, 1
    sw t1, CPU + 0x24(t0)
    lhu t1, cur_line
    sw t1, CPU + 0x28(t0)
    jr ra
    sw s5, CPU + 0x2C(t0)

.align 5
lab_frame: // In place of input_flush, at the start of vertical blank
    move t7, ra
    lw t0, lab_base
    jal lab_registers
    nop

    // Entry of the frame that ends here
    lw t2, LAB_OFFSET_FRAME(t0)
    lw t3, FRAME_MASK(t0)
    and t3, t3, t2
    sll t3, t3, 5
    addu t3, t3, t0
    sw t2, FRAMES + LAB_RING_FRAME(t3)
    mfc0 t1, $9
    sw t1, FRAMES + LAB_RING_TIME(t3)
    lw t4, LAST_TIME(t0)
    sw t1, LAST_TIME(t0)
    subu t1, t1, t4
    lw t4, WAITED(t0)
    sw zero, WAITED(t0)
    subu t1, t1, t4
    sw t1, FRAMES + LAB_RING_WORK(t3)
    lw t1, POLL_TIME(t0)
    sw t1, FRAMES + LAB_RING_POLL_TIME(t3)
    lw t1, CARTRIDGE(t0)
    sw zero, CARTRIDGE(t0)
    sw t1, FRAMES + LAB_RING_CARTRIDGE(t3)
    lw t1, 0xA4100018 // DP_PIPE_BUSY, 24 bits
    lw t4, RDP_TIME(t0)
    sw t1, RDP_TIME(t0)
    subu t1, t1, t4
    sll t1, t1, 8
    srl t1, t1, 8
    sw t1, FRAMES + LAB_RING_RDP(t3)
    li t1, 0x90 // Work and cartridge are measured. Without Sync Full the RDP never counts as done
    sw t1, FRAMES + LAB_RING_SAMPLES(t3)

    addiu t2, t2, 1
    sw t2, LAB_OFFSET_FRAME(t0)
    sw t2, LAB_OFFSET_VALUE0(t0)
    li t1, LAB_EVENT_FRAME
    sw t1, LAB_OFFSET_EVENT(t0)
    lw t1, END(t0)
    sltu t1, t2, t1
    bnez t1, 3f
    nop
    j lab_done
    nop
3:  lbu t1, nmitimen
    andi t1, t1, 1
    sw t1, FRESH(t0)
    lw t2, LAB_OFFSET_INPUT_SOURCE(t0)
    beqz t2, 1f
    move ra, t7

    // Input of the job: leave out the real controllers
    beqz t1, 2f
    li t1, 0x1010
    sh t1, joy_shifts
2:  jr ra
    nop
1:  j input_flush
    nop
.popsection

.align 2
lab_done:
    mtc0 zero, $12 // Status
    li t1, LAB_STATE_DONE
    sb t1, LAB_OFFSET_STATE(t0)
    lui t2, 0xA460
1:  lw t1, 0x10(t2) // PI_STATUS
    andi t1, t1, 3
    bnez t1, 1b
    nop
    sll t1, t0, 8
    srl t1, t1, 8
    sw t1, 0x00(t2) // PI_DRAM_ADDR
    li t1, 0x10000000 + LAB_RESULT_ROM
    sw t1, 0x04(t2) // PI_CART_ADDR
    lw t3, LAB_OFFSET_SIZE(t0)
    addiu t1, t3, -1
    sw t1, 0x08(t2) // PI_RD_LEN
1:  lw t1, 0x10(t2)
    andi t1, t1, 3
    bnez t1, 1b
    nop
    li t4, 0xB0000000 + LAB_RESULT_END_ROM
    sw t3, 4(t4)
1:  lw t1, 0x10(t2)
    andi t1, t1, 3
    bnez t1, 1b
    nop
    li t1, LAB_RESULT_MAGIC
    sw t1, 0(t4)
1:  lw t1, 0x10(t2)
    andi t1, t1, 3
    bnez t1, 1b
    li t1, LAB_EVENT_DONE // Last, a test program may stop here
    sw t1, LAB_OFFSET_EVENT(t0)
1:  b 1b
    nop

.align 2
card_writes: // Offset and value: unlock, setting 1 (writes to cartridge memory) on, command C
    .word 0x10, 0, 0x10, 0x5F554E4C, 0x10, 0x4F434B5F, 0x4, 1, 0x8, 1, 0x0, 0x43, -1

.align 5
lab_nmi: // The vertical blank interrupt was entered. Goes on to vcount_check
    lw t0, lab_base
    jal lab_registers
    nop
    lw t1, LAB_OFFSET_FRAME(t0)
    sw t1, LAB_OFFSET_VALUE0(t0)
    li t1, LAB_EVENT_VBLANK
    j vcount_check
    sw t1, LAB_OFFSET_EVENT(t0)

.align 5
lab_joyxl:
    lw t0, lab_base
    lw t1, FRESH(t0)
    la t2, read_joyxl
    beqz t1, to_handler
    nop
    b lab_poll
    sw zero, FRESH(t0)
lab_joyxh:
    lw t0, lab_base
    lw t1, FRESH(t0)
    la t2, read_joyxh
    beqz t1, to_handler
    nop
    b lab_poll
    sw zero, FRESH(t0)
lab_joywr: // a1: value
    lw t0, lab_base
    lw t1, STROBE(t0)
    andi t2, a1, 1
    sw t2, STROBE(t0)
    xori t2, t2, 1
    and t1, t1, t2 // From 1 to 0
    la t2, write_joywr
    bnez t1, lab_poll
    nop
to_handler:
    jr t2
    nop

lab_poll: // t0: block, t2: handler of the register. Keeps all but t0 to t2
    sw t2, SAVED + 0x00(t0)
    sw t3, SAVED + 0x04(t0)
    sw t4, SAVED + 0x08(t0)
    sw t5, SAVED + 0x0C(t0)
    sw t6, SAVED + 0x10(t0)
    sw t7, SAVED + 0x14(t0)
    sw ra, SAVED + 0x18(t0)
    jal lab_registers
    nop
    mfc0 t1, $9
    sw t1, POLL_TIME(t0)
    lw t2, LAB_OFFSET_POLLS(t0)
    addiu t1, t2, 1
    sw t1, LAB_OFFSET_POLLS(t0)
    sw t2, LAB_OFFSET_VALUE0(t0)
    li t1, LAB_EVENT_POLL
    sw t1, LAB_OFFSET_EVENT(t0)
    lw t1, LAB_OFFSET_INPUT_SOURCE(t0)
    beqz t1, poll_end
    addiu t1, t1, -1
    bnez t1, poll_set
    nop

    // Collect the entries of this poll or frame
    sd zero, LAB_OFFSET_INPUT(t0)
    lw t3, LAB_OFFSET_INPUTS + 4(t0)
    beqz t3, poll_set
    addiu t4, t0, INPUTS
poll_entry:
    lbu t5, LAB_INPUT_KIND(t4)
    bnez t5, 1f
    move t6, t2
    lw t6, LAB_OFFSET_FRAME(t0)
1:  lw t5, LAB_INPUT_START(t4)
    lw t7, LAB_INPUT_LENGTH(t4)
    subu t5, t6, t5 // Wraps to a large number before the start
    sltu t5, t5, t7
    beqz t5, 2f
    lbu t5, LAB_INPUT_PLAYER(t4)
    andi t5, t5, 3
    sll t5, t5, 1
    addu t5, t5, t0
    lhu t6, LAB_INPUT_BUTTONS(t4)
    lhu t7, LAB_OFFSET_INPUT(t5)
    or t6, t6, t7
    sh t6, LAB_OFFSET_INPUT(t5)
2:  addiu t3, t3, -1
    bnez t3, poll_entry
    addiu t4, t4, LAB_INPUT_ENTRY
poll_set:
    lw t1, LAB_OFFSET_INPUT(t0)
    lw t2, LAB_OFFSET_INPUT + 4(t0)
    la t3, joyxlh
    sw t1, 0(t3)
    sw t2, 4(t3)
poll_end:
    lw t2, SAVED + 0x00(t0)
    lw t3, SAVED + 0x04(t0)
    lw t4, SAVED + 0x08(t0)
    lw t5, SAVED + 0x0C(t0)
    lw t6, SAVED + 0x10(t0)
    lw t7, SAVED + 0x14(t0)
    jr t2
    lw ra, SAVED + 0x18(t0)

.align 5
lab_rsp_wait: // The RSP is still drawing. Goes back to rsp_poll_again
    lw t0, lab_base
    sw t1, SAVED + 0x1C(t0)
    sw t2, SAVED + 0x20(t0)
    sw t3, SAVED + 0x24(t0)
    mfc0 t2, $9
1:  li t1, 64
2:  bnez t1, 2b
    addiu t1, t1, -1
.globl hook_lab_wait
hook_lab_wait:
    lw t1, 0xA4040010 // SP_STATUS
    andi t1, t1, 1
    beqz t1, 1b
    mfc0 t3, $9
    subu t3, t3, t2
    lw t1, WAITED(t0)
    addu t1, t1, t3
    sw t1, WAITED(t0)
    lw t1, SAVED + 0x1C(t0)
    lw t2, SAVED + 0x20(t0)
    j rsp_poll_again
    lw t3, SAVED + 0x24(t0)

.align 5
lab_frame_wait: // Both other framebuffers wait for the VI. Goes back to frame_wait
    mfc0 t2, $9
1:  lbu t0, frame_count
    li t1, 2
    beq t0, t1, 1b
    mfc0 t3, $9
    subu t3, t3, t2
    lw t0, lab_base
    lw t1, WAITED(t0)
    addu t1, t1, t3
    j frame_wait
    sw t1, WAITED(t0)

.align 5
lab_waited: // t2: when a wait of src/skip.S began, t0: frame_count. Goes back to frame_wait
    mfc0 t3, $9
    subu t3, t3, t2
    lw t2, lab_base
    lw t1, WAITED(t2)
    addu t1, t1, t3
    j frame_wait + 8
    sw t1, WAITED(t2)

.align 5
lab_handed: // t4: return address, t5: queue. The RSP has started on a frame
    lw t0, lab_base
    lw t1, LAB_OFFSET_FRAME(t0)
    lbu t2, hvbjoy
    srl t2, t2, 7
    subu t1, t1, t2 // Its last line was before this vertical blank
    sw t1, DRAWING(t0)
    lw t2, DMEM(FRAMEBUFFER)(t5)
    srl t2, t2, 15
    andi t2, t2, 0xC
    addu t2, t2, t0
    jr t4
    sw t1, DRAWN(t2)

.align 5
lab_shown: // In the VI interrupt, a new framebuffer is set. Goes on to input_update
    lw k0, lab_base
    sd t0, SAVED_INTERRUPT(k0) // All 64 bits, scale_rows.inc needs them
    lw t0, framebuffer
    srl t0, t0, 15
    andi t0, t0, 0xC
    addu t0, t0, k0
    lw k1, DRAWN(t0)
    lw t0, LAB_OFFSET_SHOWN(k0)
    sd t1, SAVED_INTERRUPT + 8(k0)
    addiu t1, t0, 1
    sw t1, LAB_OFFSET_SHOWN(k0)
    lw t1, PICTURE_MASK(k0)
    and t0, t0, t1
    sll t0, t0, 3
    lw t1, PICTURES(k0)
    addu t0, t0, t1
    sw k1, 4(t0)
    mfc0 k1, $9
    sw k1, 0(t0)
    ld t0, SAVED_INTERRUPT(k0)
    j input_update
    ld t1, SAVED_INTERRUPT + 8(k0)

.align 5
lab_pi_wait: // A ROM page is on its way from the cartridge. May change t0 to t3 and k0
    lw t0, lab_base
    mfc0 t1, $9
1:  lw k0, 0xA4600010 // PI_STATUS
    andi k0, k0, 1
    bnez k0, 1b
    nop
    mfc0 t2, $9
    subu t2, t2, t1
    lw t1, CARTRIDGE(t0)
    addu t1, t1, t2
    sw t1, CARTRIDGE(t0)
    lw t1, ROM_LOADS(t0)
    addiu t1, t1, 1
    sw t1, ROM_LOADS(t0)

    // The last 32 KB of the cache hold the block on a 4 MB console
    lbu t1, rom_pointer
    sltiu t1, t1, 256 - LAB_SIZE_4MB / 0x2000
    bnez t1, 1f
    nop
    sb zero, rom_pointer
1:  j tlbl_set
    nop

#if SODIUM64_LAB == 2
.pushsection keep.data.zlab_picture, "aw", @progbits // Between the code and the data is no room left
.align 5
lab_picture: // a0: framebuffer. Goes on to half_install, keeps t4 to t6
    lw t0, lab_base
    lw t1, DRAWING(t0)
    bltz t1, picture_end
    lui t2, 0xA410

    // Let the RDP finish. The renderer ends without SYNC_FULL.
1:  lw t3, 0xC(t2) // DP_STATUS
    andi t1, t3, 0x740
    bnez t1, 1b
    andi t1, t3, 0x170
    beqz t1, picture_ready
    lui t1, 0x2900 // SYNC_FULL
    sw t1, SYNC(t0)
    sw zero, SYNC + 4(t0)
    li t1, 1 // Commands from RDRAM
    sw t1, 0xC(t2)
    sll t1, t0, 8
    srl t1, t1, 8
    addiu t1, t1, SYNC
    sw t1, 0(t2) // DP_START
    addiu t1, t1, 8
    sw t1, 4(t2) // DP_END
1:  lw t1, 0xC(t2)
    andi t1, t1, 0x770
    bnez t1, 1b
    andi t3, t3, 1
    beqz t3, 2f
    li t1, 2 // Commands from DMEM again
    sw t1, 0xC(t2)
2:  li t1, 0x800 // Clear the RDP interrupt
    sw t1, 0xA4300000

picture_ready:
    lw t1, DRAWING(t0)
    sw t1, LAB_OFFSET_VALUE0(t0)
    lbu t1, fb_border
    li t2, 280 * 2
    sw t2, LAB_OFFSET_VALUE2(t0)
    mult t1, t2
    mflo t2
    addu t2, t2, a0
    addiu t2, t2, 12 * 2
    sw t2, LAB_OFFSET_VALUE1(t0)
    li t2, 239
    beqz t1, 1f
    nop
    li t2, 224
1:  sh t2, LAB_OFFSET_PICTURE_HEIGHT(t0)
    li t1, LAB_EVENT_PICTURE
    sw t1, LAB_OFFSET_EVENT(t0)
picture_end:
    j half_install
    nop
.popsection
#endif
#endif
