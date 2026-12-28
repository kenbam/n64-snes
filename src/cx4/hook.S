/*
    Part of n64-snes, a fork of sodium64. GNU GPL version 3 or later.

    Connects the Cx4 to the core, in games that have one. The SNES sees 8 KB of memory at
    $6000 to $7FFF, in which it can read at full speed. Writes raise an exception, as they
    do for the cartridge: the byte is stored, and at two addresses the chip then works.
*/

#include "../defines.h"
#include "../upper/bridge.inc"
#include "memory.h"

.globl cx4_place
.globl cx4_jump

.equ COPY, 0x1F47
.equ START, 0x1F4F

.section upper.cx4, "awx", @progbits
.set noreorder
.set noat

.align 2
cx4_place: .word tlbm_exception
cx4_jump: // Put there by cx4_setup
    j cx4_store
    mfc0 a0, $8 // BadVAddr

.align 5
cx4_store: // a1: value. In the exception handler
    lui k0, 0x40
    ori k0, k0, 0xE000
    and k0, k0, a0
    li k1, 0x6000
    bne k0, k1, 1f // Not banks 0x00 to 0x3F or 0x80 to 0xBF at 0x6000 to 0x7FFF
    andi t0, a0, 0x1FFF
    srl k1, t0, 10
    li k0, 3
    beq k0, k1, 1f // The chip has no memory at 0x6C00 to 0x6FFF
    lui k1, %hi(CX4_RAM)
    addu k1, k1, t0
    sb a1, %lo(CX4_RAM)(k1)
    li k1, COPY
    beq t0, k1, 2f
    li k1, START
    beq t0, k1, 2f
    nop
1:
    mfc0 k0, $14 // EPC
    addiu k0, k0, 4
    mtc0 k0, $14
    nop
    nop
    eret
2:
    // Let the chip work outside of the exception, so that interrupts go on
    mfc0 k0, $14
    addiu ra, k0, 4
    lui k0, %hi(cx4_work)
    addiu k0, k0, %lo(cx4_work)
    mtc0 k0, $14
    nop
    nop
    eret

.align 5
cx4_work: // Returns to the game's next instruction
    move t1, a1
    CALL cx4_written

.globl cx4_enter
.globl cx4_leave
.equ FLAGS, 256 * 4 // In struct cx4: nz, then carry
.equ POINTER, 0x1C * 4

.align 5
cx4_enter: // a0: chip, a1: code from translate.c. Returns how many loops were left
    addiu sp, sp, -72
    sd s0, 0(sp)
    sd s1, 8(sp)
    sd s2, 16(sp)
    sd s3, 24(sp)
    sd s4, 32(sp)
    sd s5, 40(sp)
    sd s6, 48(sp)
    sd s7, 56(sp)
    sd ra, 64(sp)
    move s3, a0
    lw s0, 0(s3)
    lw s1, FLAGS(s3)
    lw s2, FLAGS + 4(s3)
    lui s4, %hi(CX4_RAM)
    addiu s4, s4, %lo(CX4_RAM)
    lw s5, POINTER(s3)
    lui s6, 0xFF
    ori s6, s6, 0xFFFF
    lui s7, 0x4 // Times that it may go back, return or change the page. The longest run in the games takes about 200,000 instructions
    jr a1
    addiu sp, sp, -32 // C code that is called may use this
cx4_leave:
    addiu sp, sp, 32
    sw s0, 0(s3)
    sw s1, FLAGS(s3)
    sw s2, FLAGS + 4(s3)
    sw s5, POINTER(s3)
    move v0, s7
    ld s0, 0(sp)
    ld s1, 8(sp)
    ld s2, 16(sp)
    ld s3, 24(sp)
    ld s4, 32(sp)
    ld s5, 40(sp)
    ld s6, 48(sp)
    ld s7, 56(sp)
    ld ra, 64(sp)
    jr ra
    addiu sp, sp, 72
