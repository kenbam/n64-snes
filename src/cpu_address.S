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

#include "macros.h"

.globl cpu_im8
.globl cpu_i16
.globl cpu_dir
.globl cpu_drx
.globl cpu_dry
.globl cpu_drs
.globl cpu_abs
.globl cpu_abx
.globl cpu_aby
.globl cpu_lng
.globl cpu_lnx
.globl cpu_ind
.globl cpu_idx
.globl cpu_idy
.globl cpu_isy
.globl cpu_idl
.globl cpu_ily
#if INTERNAL_CYCLE
.globl cpu_abx8
.globl cpu_aby8
.globl cpu_idy8
#endif

.text
.set noreorder

// Only form the register base *after* the final guest access. The
// high-byte load and the data bank/index loads all have independent
// work before use. Keep both guest addresses, cycle debits and v0.
// The index and data bank are in one aligned 16-byte CPU register block.
.macro READ_BANKED addr, index=0, internal=0
    lbu v0, 0 + \addr
    FAST_ROM 4
    addi s5, s5, -RAM_CYCLE * 2 - \internal * INTERNAL_CYCLE
    move a2, v0
    lbu v0, 1 + \addr
    lui s0, %hi(data_bank)
    sll v0, v0, 8
    .ifc \index,0
    lw s0, %lo(data_bank)(s0)
    or v0, v0, a2
    add s0, s0, v0
    .else
    lhu t0, %lo(\index)(s0)
    or v0, v0, a2
    lw s0, %lo(data_bank)(s0)
    add t0, t0, v0
    add s0, s0, t0
    .endif
    jr gp
    addi s7, s7, 3
.endm

.align 5
cpu_im8: // #nn
    // Get the address of the 8-bit immediate value
#if INTERNAL_CYCLE
    FAST_ROM 2
    addi s5, s5, 0
#endif
    addi s0, s7, 1
    jr gp
    addi s7, s7, 2

cpu_i16: // #nnnn
    // Get the address of the 16-bit immediate value
#if INTERNAL_CYCLE
    FAST_ROM 4
    addi s5, s5, 0
#endif
    addi s0, s7, 1
    jr gp
    addi s7, s7, 3

.align 5
cpu_dir: // nn
    // Get the 8-bit immediate value added to the direct offset as an address
    FETCH8 1(s7)
#if INTERNAL_CYCLE
    srl t1, s8, 16 // Penalty for an unaligned direct page
    subu s5, s5, t1
#endif
    add s0, s8, v0
    andi s0, s0, 0xFFFF
    jr gp
    addi s7, s7, 2

.align 5
cpu_drx: // nn,X
    // Get the 8-bit immediate value plus register X added to the direct offset as an address
    FETCH8 1(s7), internal=1
#if INTERNAL_CYCLE
    srl t1, s8, 16 // Penalty for an unaligned direct page
    subu s5, s5, t1
#endif
    lhu t0, register_x
    addi s7, s7, 2
    add t0, t0, v0
    add s0, s8, t0
    jr gp
    andi s0, s0, 0xFFFF

.align 5
cpu_dry: // nn,Y
    // Get the 8-bit immediate value plus register Y added to the direct offset as an address
    FETCH8 1(s7), internal=1
#if INTERNAL_CYCLE
    srl t1, s8, 16 // Penalty for an unaligned direct page
    subu s5, s5, t1
#endif
    lhu t0, register_y
    addi s7, s7, 2
    add t0, t0, v0
    add s0, s8, t0
    jr gp
    andi s0, s0, 0xFFFF

.align 5
cpu_drs: // nn,S
    // Get the 8-bit immediate value added to the stack pointer as an address
    FETCH8 1(s7), internal=1
    lhu s0, stack_ptr
    add s0, s0, v0
    jr gp
    addi s7, s7, 2

.align 5
cpu_abs: // nnnn
    // Get the 16-bit immediate value added to the data bank as an address
    READ_BANKED 1(s7)

.align 5
cpu_abx: // nnnn,X
    // Get the 16-bit immediate value plus register X added to the data bank as an address
    READ_BANKED 1(s7), register_x, internal=1

.align 5
cpu_idl: // [nn]
    // Get the 8-bit immediate value added to the direct offset as an address
    FETCH8 1(s7)
#if INTERNAL_CYCLE
    srl t1, s8, 16 // Penalty for an unaligned direct page
    subu s5, s5, t1
#endif
    add s0, s8, v0
    andi s0, s0, 0xFFFF

    // Read a 24-bit value from memory as an address
    MEM_READ8 2(s0)
    sll s1, v0, 16
    MEM_READ16
    or s0, s1, v0
    jr gp
    addi s7, s7, 2

.align 5
cpu_lng: // nnnnnn
    // Get the 24-bit immediate value as an address
    FETCH8 3(s7)
    sll s0, v0, 16
    FETCH16 1(s7)
    or s0, s0, v0
    jr gp
    addi s7, s7, 4

.align 5
cpu_lnx: // nnnnnn,X
    // Get the 24-bit immediate value plus register X as an address
    FETCH8 3(s7)
    sll s0, v0, 16
    FETCH16 1(s7)
    lhu t0, register_x
    add t0, t0, v0
    add s0, s0, t0
    jr gp
    addi s7, s7, 4

.align 5
cpu_ind: // (nn)
    // Get the 8-bit immediate value added to the direct offset as an address
    FETCH8 1(s7)
#if INTERNAL_CYCLE
    srl t1, s8, 16 // Penalty for an unaligned direct page
    subu s5, s5, t1
#endif
    add s0, s8, v0
    andi s0, s0, 0xFFFF

    // Get a 16-bit value from memory added to the data bank as an address
    MEM_READ16
    lw s0, data_bank
    add s0, s0, v0
    jr gp
    addi s7, s7, 2

.align 5
cpu_idx: // (nn,X)
    // Get the 8-bit immediate value plus register X added to the direct offset as an address
    FETCH8 1(s7)
#if INTERNAL_CYCLE
    srl t1, s8, 16 // Penalty for an unaligned direct page
    subu s5, s5, t1
#endif
    lhu t0, register_x
    add t0, t0, v0
    add s0, s8, t0
    andi s0, s0, 0xFFFF

    // Get a 16-bit value from memory added to the data bank as an address
    MEM_READ16 internal=1
    lw s0, data_bank
    add s0, s0, v0
    jr gp
    addi s7, s7, 2

.align 5
cpu_ily: // [nn],Y
    // Get the 8-bit immediate value added to the direct offset as an address
    FETCH8 1(s7)
#if INTERNAL_CYCLE
    srl t1, s8, 16 // Penalty for an unaligned direct page
    subu s5, s5, t1
#endif
    add s0, s8, v0
    andi s0, s0, 0xFFFF

    // Read a 24-bit value from memory plus register Y as an address
    MEM_READ8 2(s0)
    sll s1, v0, 16
    MEM_READ16
    lhu t0, register_y
    add t0, t0, v0
    add s0, s1, t0
    jr gp
    addi s7, s7, 2

.align 5
cpu_isy: // (nn,S),Y
    // Get the 8-bit immediate value added to the stack pointer as an address
    FETCH8 1(s7)
    lhu s0, stack_ptr
    add s0, s0, v0

    // Get a 16-bit value from memory plus register Y added to the data bank as an address
    MEM_READ16 internal=2
    lw s0, data_bank
    lhu t0, register_y
    add s0, s0, v0
    add s0, s0, t0
    jr gp
    addi s7, s7, 2

.align 5
cpu_aby: // nnnn,Y
    // Get the 16-bit immediate value plus register Y added to the data bank as an address
    READ_BANKED 1(s7), register_y, internal=1

.align 5
cpu_idy: // (nn),Y
    // Get the 8-bit immediate value added to the direct offset as an address
    FETCH8 1(s7)
#if INTERNAL_CYCLE
    srl t1, s8, 16 // Penalty for an unaligned direct page
    subu s5, s5, t1
#endif
    add s0, s8, v0
    andi s0, s0, 0xFFFF

    // Get a 16-bit value from memory plus register Y added to the data bank as an address
    MEM_READ16 internal=1
    lw s0, data_bank
    lhu t0, register_y
    add s0, s0, v0
    add s0, s0, t0
    jr gp
    addi s7, s7, 2

#if INTERNAL_CYCLE
.macro PAGE_CROSS // t0: indexed value, v0: value without the index
    // Add the data bank, and spend a cycle when an 8-bit index changes the page
    lw s0, data_bank
    xor t1, t0, v0
    andi t1, t1, 0x100
    beqz t1, 1f
    add s0, s0, t0
    INTERNAL 1
1:
.endm

.align 5
cpu_abx8: // nnnn,X (read with an 8-bit index)
    // Get the 16-bit immediate value plus register X added to the data bank as an address
    FETCH16 1(s7)
    lhu t0, register_x
    add t0, t0, v0
    PAGE_CROSS
    jr gp
    addi s7, s7, 3

.align 5
cpu_aby8: // nnnn,Y (read with an 8-bit index)
    // Get the 16-bit immediate value plus register Y added to the data bank as an address
    FETCH16 1(s7)
    lhu t0, register_y
    add t0, t0, v0
    PAGE_CROSS
    jr gp
    addi s7, s7, 3

.align 5
cpu_idy8: // (nn),Y (read with an 8-bit index)
    // Get the 8-bit immediate value added to the direct offset as an address
    FETCH8 1(s7)
    srl t1, s8, 16 // Penalty for an unaligned direct page
    subu s5, s5, t1
    add s0, s8, v0
    andi s0, s0, 0xFFFF

    // Get a 16-bit value from memory plus register Y added to the data bank as an address
    MEM_READ16
    lhu t0, register_y
    add t0, t0, v0
    PAGE_CROSS
    jr gp
    addi s7, s7, 2
#endif
