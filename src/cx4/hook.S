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
