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
    CALL math_prepare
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
    CALL jobs_start

.align 5
upper_interrupt: // From vi_interrupt, before it looks at the VI
    lui k0, 0xA430
    lw k0, 0x0008(k0) // MI_INTR
    andi k0, k0, 0x1 // SP
    bnez k0, 1f
    lui k0, %hi(SAVED_INTERRUPT)
    // The two instructions of vi_interrupt that led here
    lui k0, 0xA440
    j vi_interrupt + 8
    sw zero, 0x0010(k0) // VI_CURRENT
1:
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

.align 2
return: .word 0
#endif
