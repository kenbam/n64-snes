/*
    Part of n64-snes, a fork of sodium64. GNU GPL version 3 or later.

    The upper 4 MB hold code for which the image has no room. This connects it to the core:
    it copies the code there, changes places in the core, calls C code, and gives the RSP
    its jobs behind the graphics, see src/upper/jobs.c. The core keeps values in all
    registers and has no stack, so a call saves everything C may change.

    With 4 MB upper_setup is never called, and the core stays as it was built.
*/

#include "defines.h"
#ifndef NO_UPPER
#include "upper/bridge.inc"

.globl call
.globl call_function
.globl call_result

.equ SAVED, 0x80748000      // Registers during a call
.equ SAVED_INTERRUPT, 0x80748200
.equ STACK, 0x8074BA40           // Its data cache lines are little used
.equ STACK_INTERRUPT, 0x8074FFE0
.equ FRAME_INDEX, 0xA4001038 // li sp, 0 in rsp_main.S

.equ LOADED, 0xA0240000     // Where the loader puts this section, see the Makefile

.section upper.setup, "awx", @progbits // Comes first
.set noreorder
.set noat

upper_setup: // Runs where it was loaded, from uncached memory. Changes t0 to t6
    // Copy the section to where it belongs
    li t0, LOADED
    lui t1, %hi(upper_setup)
    addiu t1, t1, %lo(upper_setup)
    lui t2, %hi(__upper_end)
    addiu t2, t2, %lo(__upper_end)
    lui t4, 0x2000 // Uncached
1:  ld t3, 0(t0)
    cache 0x11, 0(t1)
    cache 0x10, 0(t1)
    or t5, t1, t4
    sd t3, 0(t5)
    addiu t1, t1, 8
    bne t1, t2, 1b
    addiu t0, t0, 8

    // Change the core
    lui t0, %hi(changes)
    addiu t0, t0, %lo(changes)
    or t0, t0, t4
2:  lw t1, 0(t0) // Place
    lw t2, 4(t0) // Instructions
    lw t3, 8(t0) // Number
    beqz t1, 4f
    or t2, t2, t4
3:  lw t5, 0(t2)
    cache 0x15, 0(t1)
    or t6, t1, t4
    sw t5, 0(t6)
    cache 0x10, 0(t1)
    addiu t1, t1, 4
    addiu t3, t3, -1
    bnez t3, 3b
    addiu t2, t2, 4
    b 2b
    addiu t0, t0, 12
4:  jr ra
    nop

.pushsection upper.changes, "aw", @progbits
.align 2
changes:
.popsection

    CHANGE hook_columns, 1
    nop // Another RSP job may have put the normal version back
    CHANGE hook_wait, 3 // Wait for all jobs
    lui t0, %hi(job_phase)
    lw t0, %lo(job_phase)(t0)
    sltiu t0, t0, 1
    CHANGE hook_wait_again, 3
    lui t0, %hi(job_phase)
    lw t0, %lo(job_phase)(t0)
    sltiu t0, t0, 1
#ifdef SODIUM64_LAB
    CHANGE hook_lab_wait, 3
    lui t1, %hi(job_phase)
    lw t1, %lo(job_phase)(t1)
    sltiu t1, t1, 1
#endif
    CHANGE hook_render, 2
    j upper_render
    nop
    CHANGE vi_interrupt, 2
    j upper_interrupt // Comes back if it is not the RSP
    nop
    CHANGE hook_start, 1
    j upper_boot

.section upper.bridge, "awx", @progbits // Upper memory, see src/upper/memory.ld
.set noreorder
.set noat

.align 4
call_function: .word 0
call_result: .word 0

.macro SAVE at, base // All but $1, k0 and k1, which are the caller's business
    sd $2, %lo(\at) + 0x8(\base)
    sd $3, %lo(\at) + 0x10(\base)
    sd $4, %lo(\at) + 0x18(\base)
    sd $5, %lo(\at) + 0x20(\base)
    sd $6, %lo(\at) + 0x28(\base)
    sd $7, %lo(\at) + 0x30(\base)
    sd $8, %lo(\at) + 0x38(\base)
    sd $9, %lo(\at) + 0x40(\base)
    sd $10, %lo(\at) + 0x48(\base)
    sd $11, %lo(\at) + 0x50(\base)
    sd $12, %lo(\at) + 0x58(\base)
    sd $13, %lo(\at) + 0x60(\base)
    sd $14, %lo(\at) + 0x68(\base)
    sd $15, %lo(\at) + 0x70(\base)
    sd $24, %lo(\at) + 0x78(\base)
    sd $25, %lo(\at) + 0x80(\base)
    sd $28, %lo(\at) + 0x88(\base)
    sd $29, %lo(\at) + 0x90(\base)
    sd $31, %lo(\at) + 0x98(\base)
    mfhi $2
    mflo $3
    sd $2, %lo(\at) + 0xA0(\base)
    sd $3, %lo(\at) + 0xA8(\base)
.endm

.macro RESTORE at, base
    ld $2, %lo(\at) + 0xA0(\base)
    ld $3, %lo(\at) + 0xA8(\base)
    mthi $2
    mtlo $3
    ld $2, %lo(\at) + 0x8(\base)
    ld $3, %lo(\at) + 0x10(\base)
    ld $4, %lo(\at) + 0x18(\base)
    ld $5, %lo(\at) + 0x20(\base)
    ld $6, %lo(\at) + 0x28(\base)
    ld $7, %lo(\at) + 0x30(\base)
    ld $8, %lo(\at) + 0x38(\base)
    ld $9, %lo(\at) + 0x40(\base)
    ld $10, %lo(\at) + 0x48(\base)
    ld $11, %lo(\at) + 0x50(\base)
    ld $12, %lo(\at) + 0x58(\base)
    ld $13, %lo(\at) + 0x60(\base)
    ld $14, %lo(\at) + 0x68(\base)
    ld $15, %lo(\at) + 0x70(\base)
    ld $24, %lo(\at) + 0x78(\base)
    ld $25, %lo(\at) + 0x80(\base)
    ld $28, %lo(\at) + 0x88(\base)
    ld $29, %lo(\at) + 0x90(\base)
    ld $31, %lo(\at) + 0x98(\base)
.endm

.align 5
call:
    lui $1, %hi(SAVED)
    SAVE SAVED, $1
    move a0, t0
    move a1, t1
    lui $1, %hi(call_function)
    lw t9, %lo(call_function)($1)
    lui sp, %hi(STACK)
    jalr t9
    addiu sp, sp, %lo(STACK)
    lui $1, %hi(call_result)
    sw v0, %lo(call_result)($1)
    lui $1, %hi(SAVED)
    RESTORE SAVED, $1
    jr ra
    nop

// Read in every frame, so they share few lines of the data cache. One lui reaches all of them
.globl skip_idle, math_frame, math_marks, job_plain, last_mode, math_seen, job_kept, skip_asked
.globl skip_pending, skip_due, skip_vis, skip_extra
.align 6
skip_idle: .word 0
math_frame: .word 0
math_marks: .word 0
job_plain: .word 0
last_mode: .word 0
math_seen: .word 0
job_kept: .word 0
skip_asked: .word 0
skip_pending: .word 0
skip_due: .word 0
skip_vis: .word 0
skip_extra: .word 0

.align 5
upper_render: // t4: return address, t5: queue. Starts the RSP on a frame
#ifndef OLD_MATH
    move t0, t5
    lui $1, %hi(return)
    sw ra, %lo(return)($1)
    jal 2f
    move t1, zero
    lui $1, %hi(return)
    lw ra, %lo(return)($1)
    b 3f
    nop
2:
#ifndef ALL_PICTURES
    lui t1, %hi(job_plain)
    sw zero, %lo(job_plain)(t1)
    // Nothing to do without color math, unless its version of the renderer has to go
    lw t2, %lo(skip_idle)(t1)
    beqz t2, 1f
    lw t2, %lo(math_frame)(t1)
    bnez t2, 1f
    lw t2, %lo(math_marks)(t1)
    bnez t2, 1f
#ifdef OLD_SOUND
    lw t2, %lo(job_kept)(t1)
    sltiu t2, t2, 1
    jr ra
    sw t2, %lo(job_plain)(t1)
#else
    nop
    jr ra
    nop
#endif
    nop
1:
    move t1, zero
#endif
#ifdef ALL_PICTURES
    CALL math_prepare
#else
    CALL skip_render
#endif
3:
#endif
    li t0, 1 // GRAPHICS
    lui t1, %hi(job_phase)
    sw t0, %lo(job_phase)(t1)
    lui t1, %hi(job_restored)
    lw t0, %lo(job_restored)(t1)
    beqz t0, 1f
    sw zero, %lo(job_restored)(t1)
    // The program starts from the top and has to know which frame it is
    lui t0, 0x241D // addiu sp, zero, queue
    or t0, t0, t5
    lui t1, %hi(FRAME_INDEX)
    sw t0, %lo(FRAME_INDEX)(t1)
1:
    li t0, 0x1 // Clear halt
    lui t1, 0xA404
    sw t0, 0x0010(t1) // SP_STATUS
#ifdef SODIUM64_LAB
    // It reads the graphics program's data memory, so it has to run before the next job can start
    move t6, t4
    la t4, 1f
    j lab_handed
    nop
1:
    move t4, t6
#endif
#ifdef OLD_SOUND
    jr t4
#else
    j sound_rendered
#endif
    nop

.align 5
upper_boot: // Last step of main. Interrupts are on
#ifndef OLD_SOUND
    jal 1f
    nop
#endif
    jal 2f
    nop
#ifdef SODIUM64_LAB
    j lab_start
#else
    j cpu_execute
#endif
    nop
#ifndef OLD_SOUND
1:
    CALL sound_start
#endif
2:
    lui $1, %hi(return)
    sw ra, %lo(return)($1)
    jal 3f
    nop
    lui $1, %hi(return)
    lw ra, %lo(return)($1)
    CALL jobs_start
3:
    CALL cx4_setup

.align 5
upper_interrupt: // From vi_interrupt, before it looks at the VI
    lui k0, 0xA430
    lw k0, 0x0008(k0) // MI_INTR
    andi k0, k0, 0x1 // SP
    bnez k0, 1f
    lui k0, %hi(SAVED_INTERRUPT)
#ifdef SODIUM64_LAB
    lui k0, %hi(beat_fields)
    lw k1, %lo(beat_fields)(k0)
    addiu k1, k1, 1
    sw k1, %lo(beat_fields)(k0)
    andi k1, k1, 31
    beqz k1, beat
    nop
beat_end:
#endif
    // The two instructions of vi_interrupt that led here
    lui k0, 0xA440
    j vi_interrupt + 8
    sw zero, 0x0010(k0) // VI_CURRENT
1:
    // The end of a picture that no job follows
    lui k1, %hi(job_plain)
    lw k1, %lo(job_plain)(k1)
    beqz k1, 1f
    lui k0, 0xA404
    li k1, 0x8 // Clear interrupt
    sw k1, 0x0010(k0) // SP_STATUS
    lui k1, %hi(job_phase)
    sw zero, %lo(job_phase)(k1)
    lw k1, 0x0010(k0) // So that the interrupt is gone before eret
    eret
    nop
1:
    lui k0, %hi(SAVED_INTERRUPT)
    sd $1, %lo(SAVED_INTERRUPT)(k0)
    SAVE SAVED_INTERRUPT, k0
    lui sp, %hi(STACK_INTERRUPT)
    jal jobs_interrupt
    addiu sp, sp, %lo(STACK_INTERRUPT)
    lui k0, %hi(SAVED_INTERRUPT)
    RESTORE SAVED_INTERRUPT, k0
    ld $1, %lo(SAVED_INTERRUPT)(k0)
    eret
    nop

#ifdef SODIUM64_LAB
// Twice per second the state goes to cartridge memory, where the PC can read it without the core: n64.py beat. Lab jobs
// have made that memory writable. The first eight words are those of the menu's heartbeat
.equ BEAT, 0xB33FF000

.macro BEAT_WORD at // k1: value, k0: BEAT. Changes t0 and t1
    sw k1, \at(k0)
    lui t0, 0xA460
9:  lw t1, 0x0010(t0) // PI_STATUS
    andi t1, t1, 0x3
    bnez t1, 9b
    nop
.endm
.macro BEAT_REGISTER at, high, low
    lui k1, \high
    lw k1, \low(k1)
    BEAT_WORD \at
.endm
.macro BEAT_VALUE at, symbol
    lui k1, %hi(\symbol)
    lw k1, %lo(\symbol)(k1)
    BEAT_WORD \at
.endm
.macro BEAT_BLOCK at, offset
    lui k1, %hi(lab_base)
    lw k1, %lo(lab_base)(k1)
    lw k1, \offset(k1)
    BEAT_WORD \at
.endm

.align 5
beat:
    lui k1, 0xA460
    lw k1, 0x0010(k1) // PI_STATUS
    andi k1, k1, 0x3
    bnez k1, beat_end // Busy. Leave this one out
    lui k0, %hi(beat_saved)
    sd t0, %lo(beat_saved)(k0)
    sd t1, %lo(beat_saved) + 8(k0)
    sd ra, %lo(beat_saved) + 16(k0)
    lui k0, BEAT >> 16
    ori k0, k0, BEAT & 0xFFFF
    BEAT_VALUE 0x08, beat_fields
    BEAT_BLOCK 0x0C, 0x30               // The game's frame
    BEAT_VALUE 0x10, job_phase
    BEAT_BLOCK 0x14, 0x3C               // Times without sound
    BEAT_REGISTER 0x18, 0xA404, 0x0010  // SP_STATUS
    BEAT_REGISTER 0x1C, 0xA410, 0x000C  // DP_STATUS
    mfc0 k1, $14                        // EPC: where the CPU was
    BEAT_WORD 0x20
    BEAT_REGISTER 0x24, 0xA408, 0x0000  // SP_PC, only sure while the RSP is halted
    BEAT_REGISTER 0x28, 0xA410, 0x0008  // DP_CURRENT
    BEAT_REGISTER 0x2C, 0xA430, 0x0008  // MI_INTR
    mfc0 k1, $13                        // Cause. Bits 2 to 6 are 0 unless the CPU made an error
    BEAT_WORD 0x30
    move k1, ra
    BEAT_WORD 0x34
    BEAT_VALUE 0x38, math_frame
    BEAT_BLOCK 0x3C, 0x38               // Pictures shown
    lui k1, 0x4245
    ori k1, k1, 0x4154
    BEAT_WORD 0x00
    lui k1, %hi(beat_fields)
    lw k1, %lo(beat_fields)(k1)
    srl k1, k1, 5
    BEAT_WORD 0x04                      // Last

    // The first time, remove the mark of an earlier run
    lui k1, %hi(beat_fields)
    lw k1, %lo(beat_fields)(k1)
    li t0, 32
    bne k1, t0, 1f
    nop
    li k1, 0
    BEAT_WORD 0x40
1:
    // Eight times the same frame with a job running: it hangs. Stop the RSP once and save what it was doing
    lui k1, %hi(lab_base)
    lw k1, %lo(lab_base)(k1)
    lw k1, 0x30(k1)
    lui t0, %hi(beat_frame)
    lw t1, %lo(beat_frame)(t0)
    sw k1, %lo(beat_frame)(t0)
    bne k1, t1, 1f
    li k1, 0
    lui t1, %hi(job_phase)
    lw t1, %lo(job_phase)(t1)
    beqz t1, 1f
    nop
    lw k1, %lo(beat_same)(t0)
    addiu k1, k1, 1
1:
    sw k1, %lo(beat_same)(t0)
    li t1, 8
    bne k1, t1, 5f
    nop
    BEAT_REGISTER 0x58, 0xA410, 0x0000  // DP_START, before anything is touched
    BEAT_REGISTER 0x5C, 0xA410, 0x0004  // DP_END
    li k1, 0x2 // Set halt
    lui t0, 0xA404
    sw k1, 0x0010(t0)
2:
    lw k1, 0x0010(t0) // SP_STATUS
    andi k1, k1, 0x1
    beqz k1, 2b
    nop
    BEAT_REGISTER 0x48, 0xA404, 0x0000  // SP_MEM_ADDR
    BEAT_REGISTER 0x4C, 0xA404, 0x0004  // SP_DRAM_ADDR
    BEAT_REGISTER 0x50, 0xA404, 0x0010  // SP_STATUS
    BEAT_REGISTER 0x54, 0xA408, 0x0000  // SP_PC, now for certain
    BEAT_VALUE 0x60, math_records
    BEAT_VALUE 0x64, math_screen
    BEAT_BLOCK 0x68, 0x400              // Color math jobs that ended (COUNT 112)
    BEAT_REGISTER 0x6C, 0xA410, 0x0008  // DP_CURRENT and DP_STATUS with the RSP halted
    BEAT_REGISTER 0x70, 0xA410, 0x000C
    lui k0, 0xB280                      // DMEM, IMEM, then the job's list
    lui t0, 0xA400
    jal beat_copy
    li t1, 0x2000
    lui t0, %hi(math_list)
    addiu t0, t0, %lo(math_list)
    lui t1, 0x2000
    or t0, t0, t1
    jal beat_copy
    li t1, 0x2D40
    lui k0, BEAT >> 16
    ori k0, k0, BEAT & 0xFFFF
    lui k1, 0x4455
    ori k1, k1, 0x4D50
    BEAT_WORD 0x40                      // DUMP: all of it is there
5:
    lui k0, %hi(beat_saved)
    ld t0, %lo(beat_saved)(k0)
    ld ra, %lo(beat_saved) + 16(k0)
    j beat_end
    ld t1, %lo(beat_saved) + 8(k0)

beat_copy: // t0: from, t1: bytes, k0: to in cartridge memory. Moves k0 on
    addu t1, t0, t1
    lui k1, %hi(beat_until)
    sw t1, %lo(beat_until)(k1)
1:
    lw k1, 0(t0)
    sw k1, 0(k0)
    lui k1, 0xA460
2:
    lw t1, 0x0010(k1) // PI_STATUS
    andi t1, t1, 0x3
    bnez t1, 2b
    nop
    lui k1, %hi(beat_until)
    lw t1, %lo(beat_until)(k1)
    addiu t0, t0, 4
    bne t0, t1, 1b
    addiu k0, k0, 4
    jr ra
    nop

.align 3
beat_saved: .dword 0, 0, 0
beat_fields: .word 0
beat_frame: .word -1
beat_same: .word 0
beat_until: .word 0
#endif

.align 2
return: .word 0
#endif
