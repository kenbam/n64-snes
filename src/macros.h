/*
    Copyright 2021-2025 Hydr8gon

    This file is part of sodium64.

    sodium64 is free software: you can redistribute it and/or modify
    it under the terms of the GNU General Public License as published
    by the Free Software Foundation, either version 3 of the License,
    or (at your option) any later version.

    sodium64 is distributed in the hope that it will be useful, but
    WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the GNU
    General Public License for more details.

    You should have received a copy of the GNU General Public License
    along with sodium64. If not, see <https://www.gnu.org/licenses/>.
*/

#include "defines.h"

.macro MEM_READ8 addr=0(s0), lb=lbu, internal=0 // v0: value
    // Read a byte from memory and decrease the cycle count
    \lb v0, \addr
    addi s5, s5, -RAM_CYCLE - \internal * INTERNAL_CYCLE
.endm

.macro MEM_READ16 addr=0(s0), internal=0 // v0: value
    // Read 2 bytes from memory and form a 16-bit value
    lbu v0, 0 + \addr
    addi s5, s5, -RAM_CYCLE * 2 - \internal * INTERNAL_CYCLE
    move a2, v0
    lbu v0, 1 + \addr
    sll v0, v0, 8
    or v0, v0, a2
.endm

.macro MEM_WRITE8 addr=0(s0), internal=0 // a1: value
    // Write a byte to memory and decrease the cycle count
    sb a1, \addr
    addi s5, s5, -RAM_CYCLE - \internal * INTERNAL_CYCLE
.endm

.macro MEM_WRITE16 addr=0(s0), internal=0 // a1: value
    // Write a 16-bit value to memory as 2 bytes
    move a2, a1
    sb a1, 0 + \addr
    addi s5, s5, -RAM_CYCLE * 2 - \internal * INTERNAL_CYCLE
    srl a1, a2, 8
    sb a1, 1 + \addr
    move a1, a2
.endm

.macro FAST_ROM change
    // Remember that the next instruction needs this change to its constant while code runs from fast ROM
#if INTERNAL_CYCLE
    .pushsection fast_sites, "aw", @progbits
    .word 9f, \change
    .popsection
9:
#endif
.endm

.macro FETCH8 addr=0(s7), lb=lbu, internal=0 // v0: value
    // Read a byte of the instruction
    \lb v0, \addr
    FAST_ROM 2
    addi s5, s5, -RAM_CYCLE - \internal * INTERNAL_CYCLE
.endm

.macro FETCH16 addr=0(s7), internal=0 // v0: value
    // Read 2 bytes of the instruction
    lbu v0, 0 + \addr
    FAST_ROM 4
    addi s5, s5, -RAM_CYCLE * 2 - \internal * INTERNAL_CYCLE
    move a2, v0
    lbu v0, 1 + \addr
    sll v0, v0, 8
    or v0, v0, a2
.endm

.macro CHECK_CODE_SPEED // may use the instruction that follows as its delay slot
#if INTERNAL_CYCLE
    jal code_speed
#endif
.endm

.macro INTERNAL count
    // Spend CPU cycles without a memory access
#if INTERNAL_CYCLE
    addi s5, s5, -(\count) * INTERNAL_CYCLE
#endif
.endm

.macro SET_DIRECT // a0: value
    // Set the direct offset, with the cycles that an unaligned one costs per access in the upper half
#if INTERNAL_CYCLE
    andi t0, a0, 0xFF
    sltu t0, zero, t0
    sll t1, t0, 1
    sll t0, t0, 2
    addu t0, t0, t1
    sll t0, t0, 16
    or s8, a0, t0
#else
    move s8, a0
#endif
.endm

.macro EMIT_OP opcode
    // Emit a static JIT opcode, optimized for delay slots
    lui t0, (\opcode) >> 16
    jal emit_op
    ori t0, t0, (\opcode) & 0xFFFF
.endm
