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

.globl apu_ora
.globl apu_orm
.globl apu_anda
.globl apu_andm
.globl apu_eora
.globl apu_eorm
.globl apu_cmpa
.globl apu_cmpx
.globl apu_cmpy
.globl apu_cmpm
.globl apu_adca
.globl apu_adcm
.globl apu_sbca
.globl apu_sbcm
.globl apu_asla
.globl apu_aslm
.globl apu_lsra
.globl apu_lsrm
.globl apu_rola
.globl apu_rolm
.globl apu_rora
.globl apu_rorm
.globl apu_deca
.globl apu_decx
.globl apu_decy
.globl apu_decm
.globl apu_inca
.globl apu_incx
.globl apu_incy
.globl apu_incm
.globl apu_addw
.globl apu_subw
.globl apu_cmpw
.globl apu_decw
.globl apu_incw
.globl apu_div
.globl apu_mul
.globl apu_clr1
.globl apu_set1
.globl apu_not1
.globl apu_mov1a
.globl apu_mov1b
.globl apu_or1a
.globl apu_or1b
.globl apu_and1a
.globl apu_and1b
.globl apu_eor1
.globl apu_clrc
.globl apu_setc
.globl apu_notc
.globl apu_clrv
.globl apu_xcn
.globl apu_daa
.globl apu_das
.globl apu_tclr1
.globl apu_tset1

.text
.set noreorder

.align 5
apu_ora: // OR A,op
    // Update the JIT register state
    jal load_accum
    ori s1, s1, FLAG_SA

    // Emit code to bitwise or a value with the accumulator and set flags
    EMIT_OP OR(T7, T7, V0)
    la ra, finish_opcode
    j queue_nz
    li t1, T7

.align 5
apu_orm: // OR op
    // Emit code to bitwise or a value with another memory value and set flags
    la t0, apu_read8
    jal emit_jal
    nop
    EMIT_OP OR(S0, ZERO, V0)
    la t0, apu_write8_jit
    jal emit_jal
    nop
    EMIT_OP OR(A1, S0, V0)
    la ra, finish_opcode
    j queue_nz
    li t1, A1

.align 5
apu_anda: // AND A,op
    // Update the JIT register state
    jal load_accum
    ori s1, s1, FLAG_SA

    // Emit code to bitwise and a value with the accumulator and set flags
    EMIT_OP AND(T7, T7, V0)
    la ra, finish_opcode
    j queue_nz
    li t1, T7

.align 5
apu_andm: // AND op
    // Emit code to bitwise and a value with another memory value and set flags
    la t0, apu_read8
    jal emit_jal
    nop
    EMIT_OP OR(S0, ZERO, V0)
    la t0, apu_write8_jit
    jal emit_jal
    nop
    EMIT_OP AND(A1, S0, V0)
    la ra, finish_opcode
    j queue_nz
    li t1, A1

.align 5
apu_eora: // EOR A,op
    // Update the JIT register state
    jal load_accum
    ori s1, s1, FLAG_SA

    // Emit code to bitwise exclusive or a value with the accumulator and set flags
    EMIT_OP XOR(T7, T7, V0)
    la ra, finish_opcode
    j queue_nz
    li t1, T7

.align 5
apu_eorm: // EOR op
    // Emit code to bitwise exclusive or a value with another memory value and set flags
    la t0, apu_read8
    jal emit_jal
    nop
    EMIT_OP OR(S0, ZERO, V0)
    la t0, apu_write8_jit
    jal emit_jal
    nop
    EMIT_OP XOR(A1, S0, V0)
    la ra, finish_opcode
    j queue_nz
    li t1, A1

.align 5
apu_cmpa: // CMP A,op
    // Update the JIT register state
    jal load_accum
    nop
    jal load_flags
    nop

    // The shared body still queues the result byte in A2.
    addiu a2, a2, -(7 - 2) * 4
    bgeu a1, a2, reset_buffer
    nop
    la t0, jit_compare_a
    jal emit_jal
    nop
    EMIT_OP ANDI(T7, T7, 0xFF)
    j finish_opcode
    ori s1, s1, FLAG_NZ

    .space 32 // Preserve subsequent instruction addresses.

.align 5
apu_cmpx: // CMP X,op
    // Update the JIT register state
    jal load_reg_x
    nop
    jal load_flags
    nop

    // Emit code to compare a value with register X and set flags
    EMIT_OP ANDI(T9, T9, 0xFF)
    EMIT_OP SUB(T0, T9, V0)
    EMIT_OP ANDI(S1, S1, 0xFE)
    EMIT_OP ADDI(T1, T9, 1)
    EMIT_OP SLTU(T1, T0, T1) // C
    EMIT_OP OR(S1, S1, T1)
    la ra, finish_opcode
    j queue_nz
    li t1, T0

.align 5
apu_cmpy: // CMP Y,op
    // Update the JIT register state
    jal load_reg_y
    nop
    jal load_flags
    nop

    // Emit code to compare a value with register Y and set flags
    EMIT_OP ANDI(T8, T8, 0xFF)
    EMIT_OP SUB(T0, T8, V0)
    EMIT_OP ANDI(S1, S1, 0xFE)
    EMIT_OP ADDI(T1, T8, 1)
    EMIT_OP SLTU(T1, T0, T1) // C
    EMIT_OP OR(S1, S1, T1)
    la ra, finish_opcode
    j queue_nz
    li t1, T0

.align 5
apu_cmpm: // CMP op
    // Memory-form CMP has one trailing internal idle after the comparison.
    jal jit_charge_cycles
    li t0, 1

    // Update the JIT register state
    jal load_flags
    nop

    // Emit code to compare a value with another memory value and set flags
    la t0, apu_read8
    jal emit_jal
    nop
    EMIT_OP OR(S0, ZERO, V0)
    EMIT_OP SUB(T0, V0, S0)
    EMIT_OP ANDI(S1, S1, 0xFE)
    EMIT_OP ADDI(T1, V0, 1)
    EMIT_OP SLTU(T1, T0, T1) // C
    EMIT_OP OR(S1, S1, T1)
    la ra, finish_opcode
    j queue_nz
    li t1, T0

.align 5
apu_adca: // ADC A,op
    // Update the JIT register state
    jal load_accum
    ori s1, s1, FLAG_SA
    jal load_flags
    nop

    // Emit code to add a value with carry to the accumulator
    addiu a2, a2, -(19 - 2) * 4
    bgeu a1, a2, reset_buffer
    nop
    la t0, jit_adc_a
    jal emit_jal
    nop
    EMIT_OP ANDI(T0, T7, 0xFF)
    j finish_opcode
    ori s1, s1, FLAG_NZ

.globl emit_ret1_tail
emit_ret1_tail:
    EMIT_OP OR(S1, ZERO, V0)

    // Emit code to pop the program counter from the stack
    la t0, apu_read8
    jal emit_jal
    nop
    EMIT_OP ADDI(A0, A0, 1)
    EMIT_OP OR(S0, ZERO, V0)
    la t0, apu_read8
    jal emit_jal
    nop
    EMIT_OP ADDI(A0, A0, 1)
    EMIT_OP SLL(T0, V0, 8)
    EMIT_OP OR(S0, S0, T0)
    EMIT_OP ADDI(S2, S2, 3)
    j finish_block
    nop
    .space 48

.align 5
apu_adcm: // ADC op
    // Update the JIT register state
    jal load_flags
    nop

    // Emit code to add a value with carry to another memory value
    la t0, apu_read8
    jal emit_jal
    nop
    EMIT_OP OR(S0, ZERO, V0)
    EMIT_OP ADD(A1, V0, S0)
    EMIT_OP ANDI(T1, S1, 0x1) // C
    la t0, apu_write8_jit
    jal emit_jal
    nop
    EMIT_OP ADD(A1, A1, T1)

    // Emit code to set flags for addition
    EMIT_OP ANDI(S1, S1, 0xB6)
    EMIT_OP XOR(T1, V0, S0)
    EMIT_OP XOR(T1, T1, A1)
    EMIT_OP ANDI(T1, T1, 0x10)
    EMIT_OP SRL(T1, T1, 1) // H
    EMIT_OP OR(S1, S1, T1)
    EMIT_OP SRL(T1, A1, 8) // C
    EMIT_OP OR(S1, S1, T1)
    EMIT_OP XOR(T1, A1, V0)
    EMIT_OP XOR(T2, A1, S0)
    EMIT_OP AND(T1, T1, T2)
    EMIT_OP SRL(T1, T1, 1)
    EMIT_OP ANDI(T1, T1, 0x40) // V
    EMIT_OP OR(S1, S1, T1)
    la ra, finish_opcode
    j queue_nz
    li t1, A1

.align 5
apu_sbca: // SBC A,op
    // Update the JIT register state
    jal load_accum
    ori s1, s1, FLAG_SA
    jal load_flags
    nop

    // Emit code to subtract a value with carry from the accumulator
    addiu a2, a2, -(22 - 2) * 4
    bgeu a1, a2, reset_buffer
    nop
    la t0, jit_sbc_a
    jal emit_jal
    nop
    EMIT_OP ANDI(T0, T7, 0xFF)
    j finish_opcode
    ori s1, s1, FLAG_NZ

// One indexed bus cycle and the same six-word reservation on every path.
.globl emit_indexed_x, select_mova_x, select_mova_y
emit_indexed_x:
    move t3, gp
    la t0, jit_indexed_x
emit_indexed_target:
    addiu a2, a2, -(6 - 2) * 4
    bgeu a1, a2, reset_buffer
    nop
    jal emit_jal_guest_bus
    nop
    li t0, ORI(A0, ZERO, 0)
    or t0, t0, v0
    j emit_op
    move ra, t3

select_mova_x:
    la t3, emit_abx_legacy
    lui t4, %hi(jit_mova_x)
    b select_indexed_mova
    addiu t4, t4, %lo(jit_mova_x)
select_mova_y:
    la t3, emit_aby_legacy
    la t4, jit_mova_y
select_indexed_mova:
    // All unproven addresses keep the previous indexed bus access.
    // T0 already holds the first half of the legacy ANDI instruction.
    la t1, apu_mova
    bne gp, t1, indexed_fallback
    addiu t2, t7, -0x100
    li t1, 0xFEC0 - 0x100 + 1
    sltu t2, t2, t1
    beqz t2, indexed_fallback
    nop
    move v0, t7
    la t3, finish_opcode
    ori s1, s1, FLAG_NZ | FLAG_LA | FLAG_SA
    b emit_indexed_target
    move t0, t4
indexed_fallback:
    jr t3
    nop
    .space 40

.align 5
apu_sbcm: // SBC op
    // Update the JIT register state
    jal load_flags
    nop

    // Emit code to subtract a value with carry from another memory value
    la t0, apu_read8
    jal emit_jal
    nop
    EMIT_OP OR(S0, ZERO, V0)
    EMIT_OP SUB(A1, V0, S0)
    EMIT_OP ADDI(A1, A1, -1)
    EMIT_OP ANDI(T1, S1, 0x1) // C
    la t0, apu_write8_jit
    jal emit_jal
    nop
    EMIT_OP ADD(A1, A1, T1)

    // Emit code to set flags for subtraction
    EMIT_OP ANDI(S1, S1, 0xB6)
    EMIT_OP XOR(T1, V0, S0)
    EMIT_OP XOR(T1, T1, A1)
    EMIT_OP ANDI(T1, T1, 0x10)
    EMIT_OP XORI(T1, T1, 0x10)
    EMIT_OP SRL(T1, T1, 1) // H
    EMIT_OP OR(S1, S1, T1)
    EMIT_OP ADDI(T1, V0, 1)
    EMIT_OP SLTU(T1, A1, T1) // C
    EMIT_OP OR(S1, S1, T1)
    EMIT_OP XOR(T1, V0, S0)
    EMIT_OP XOR(T2, V0, A1)
    EMIT_OP AND(T1, T1, T2)
    EMIT_OP SRL(T1, T1, 1)
    EMIT_OP ANDI(T1, T1, 0x40) // V
    EMIT_OP OR(S1, S1, T1)
    la ra, finish_opcode
    j queue_nz
    li t1, A1

.align 5
apu_asla: // ASL A
    // SPC700 implied operation has one dummy PC read.
    jal jit_charge_cycles
    li t0, 1

    // Update the JIT register state
    jal load_accum
    ori s1, s1, FLAG_SA
    jal load_flags
    nop

    // Emit code to shift the accumulator left and set flags
    EMIT_OP SLL(T7, T7, 1)
    EMIT_OP SRL(T0, T7, 8)
    EMIT_OP ANDI(T0, T0, 0x1) // C
    EMIT_OP ANDI(S1, S1, 0xFE)
    EMIT_OP OR(S1, S1, T0)
    la ra, finish_opcode
    j queue_nz
    li t1, T7

.align 5
apu_aslm: // ASL op
    // Update the JIT register state
    jal load_flags
    nop

    // Emit code to shift a memory value left and set flags
    EMIT_OP SLL(A1, V0, 1)
    EMIT_OP SRL(T0, A1, 8)
    EMIT_OP ANDI(T0, T0, 0x1) // C
    EMIT_OP ANDI(S1, S1, 0xFE)
    la t0, apu_write8_jit
    jal emit_jal
    nop
    EMIT_OP OR(S1, S1, T0)
    la ra, finish_opcode
    j queue_nz
    li t1, A1

.align 5
apu_lsra: // LSR A
    // SPC700 implied operation has one dummy PC read.
    jal jit_charge_cycles
    li t0, 1

    // Update the JIT register state
    jal load_accum
    ori s1, s1, FLAG_SA
    jal load_flags
    nop

    // Emit code to shift the accumulator right and set flags
    EMIT_OP ANDI(T7, T7, 0xFF)
    EMIT_OP ANDI(T0, T7, 0x1) // C
    EMIT_OP SRL(T7, T7, 1)
    EMIT_OP ANDI(S1, S1, 0xFE)
    EMIT_OP OR(S1, S1, T0)
    la ra, finish_opcode
    j queue_nz
    li t1, T7

.align 5
apu_lsrm: // LSR op
    // Update the JIT register state
    jal load_flags
    nop

    // Emit code to shift a memory value right and set flags
    EMIT_OP ANDI(T0, V0, 0x1) // C
    EMIT_OP SRL(A1, V0, 1)
    EMIT_OP ANDI(S1, S1, 0xFE)
    la t0, apu_write8_jit
    jal emit_jal
    nop
    EMIT_OP OR(S1, S1, T0)
    la ra, finish_opcode
    j queue_nz
    li t1, A1

.align 5
apu_rola: // ROL A
    // SPC700 implied operation has one dummy PC read.
    jal jit_charge_cycles
    li t0, 1

    // Update the JIT register state
    jal load_accum
    ori s1, s1, FLAG_SA
    jal load_flags
    nop

    // Emit code to rotate the accumulator left and set flags
    EMIT_OP SLL(T7, T7, 1)
    EMIT_OP ANDI(T1, S1, 0x1)
    EMIT_OP OR(T7, T7, T1)
    EMIT_OP SRL(T0, T7, 8)
    EMIT_OP ANDI(T0, T0, 0x1) // C
    EMIT_OP ANDI(S1, S1, 0xFE)
    EMIT_OP OR(S1, S1, T0)
    la ra, finish_opcode
    j queue_nz
    li t1, T7

.align 5
apu_rolm: // ROL op
    // Update the JIT register state
    jal load_flags
    nop

    // Emit code to rotate a memory value left and set flags
    EMIT_OP SLL(A1, V0, 1)
    EMIT_OP ANDI(T1, S1, 0x1)
    EMIT_OP OR(A1, A1, T1)
    EMIT_OP SRL(T0, A1, 8)
    EMIT_OP ANDI(T0, T0, 0x1) // C
    EMIT_OP ANDI(S1, S1, 0xFE)
    la t0, apu_write8_jit
    jal emit_jal
    nop
    EMIT_OP OR(S1, S1, T0)
    la ra, finish_opcode
    j queue_nz
    li t1, A1

.align 5
apu_rora: // ROR A
    // SPC700 implied operation has one dummy PC read.
    jal jit_charge_cycles
    li t0, 1

    // Update the JIT register state
    jal load_accum
    ori s1, s1, FLAG_SA
    jal load_flags
    nop

    // Emit code to rotate the accumulator right and set flags
    EMIT_OP ANDI(T7, T7, 0xFF)
    EMIT_OP ANDI(T0, T7, 0x1) // C
    EMIT_OP SRL(T7, T7, 1)
    EMIT_OP SLL(T1, S1, 7)
    EMIT_OP OR(T7, T7, T1)
    EMIT_OP ANDI(S1, S1, 0xFE)
    EMIT_OP OR(S1, S1, T0)
    la ra, finish_opcode
    j queue_nz
    li t1, T7

.align 5
apu_rorm: // ROR op
    // Update the JIT register state
    jal load_flags
    nop

    // Emit code to rotate a memory value right and set flags
    EMIT_OP ANDI(T0, V0, 0x1) // C
    EMIT_OP SRL(A1, V0, 1)
    EMIT_OP SLL(T1, S1, 7)
    EMIT_OP OR(A1, A1, T1)
    EMIT_OP ANDI(S1, S1, 0xFE)
    la t0, apu_write8_jit
    jal emit_jal
    nop
    EMIT_OP OR(S1, S1, T0)
    la ra, finish_opcode
    j queue_nz
    li t1, A1

.align 5
apu_deca: // DEC A
    // SPC700 implied operation has one dummy PC read.
    jal jit_charge_cycles
    li t0, 1

    // Update the JIT register state
    jal load_accum
    ori s1, s1, FLAG_SA

    // Emit code to decrement the accumulator and set flags
    EMIT_OP ADDI(T7, T7, -1)
    la ra, finish_opcode
    j queue_nz
    li t1, T7

.align 5
apu_decx: // DEC X
    // SPC700 implied operation has one dummy PC read.
    jal jit_charge_cycles
    li t0, 1

    // Update the JIT register state
    jal load_reg_x
    ori s1, s1, FLAG_SX

    // Emit code to decrement register X and set flags
    EMIT_OP ADDI(T9, T9, -1)
    la ra, finish_opcode
    j queue_nz
    li t1, T9

.align 5
apu_decy: // DEC Y
    // SPC700 implied operation has one dummy PC read.
    jal jit_charge_cycles
    li t0, 1

    // Update the JIT register state
    jal load_reg_y
    ori s1, s1, FLAG_SY

    // Emit code to decrement register Y and set flags
    EMIT_OP ADDI(T8, T8, -1)
    la ra, finish_opcode
    j queue_nz
    li t1, T8

.align 5
apu_decm: // DEC op
    // Emit code to decrement a memory value and set flags
    la t0, apu_write8_jit
    jal emit_jal
    nop
    EMIT_OP ADDI(A1, V0, -1)
    la ra, finish_opcode
    j queue_nz
    li t1, A1

.align 5
apu_inca: // INC A
    // SPC700 implied operation has one dummy PC read.
    jal jit_charge_cycles
    li t0, 1

    // Update the JIT register state
    jal load_accum
    ori s1, s1, FLAG_SA

    // Emit code to increment the accumulator and set flags
    EMIT_OP ADDI(T7, T7, 1)
    la ra, finish_opcode
    j queue_nz
    li t1, T7

.align 5
apu_incx: // INC X
    // SPC700 implied operation has one dummy PC read.
    jal jit_charge_cycles
    li t0, 1

    // Update the JIT register state
    jal load_reg_x
    ori s1, s1, FLAG_SX

    // Emit code to increment register X and set flags
    EMIT_OP ADDI(T9, T9, 1)
    la ra, finish_opcode
    j queue_nz
    li t1, T9

.align 5
apu_incy: // INC Y
    // SPC700 implied operation has one dummy PC read.
    jal jit_charge_cycles
    li t0, 1

    // Update the JIT register state
    jal load_reg_y
    ori s1, s1, FLAG_SY

    // Emit code to increment register Y and set flags
    EMIT_OP ADDI(T8, T8, 1)
    la ra, finish_opcode
    j queue_nz
    li t1, T8

.align 5
apu_incm: // INC op
    // Emit code to increment a memory value and set flags
    la t0, apu_write8_jit
    jal emit_jal
    nop
    EMIT_OP ADDI(A1, V0, 1)
    la ra, finish_opcode
    j queue_nz
    li t1, A1

.align 5
apu_addw: // ADDW YA,op
    // ADDW has one internal idle between the low and high direct-page reads.
    jal jit_charge_cycles
    li t0, 1

    // Update the JIT register state
    jal load_reg_y
    ori s1, s1, FLAG_SY | FLAG_SA
    jal load_accum
    nop
    jal load_flags
    nop

    // Emit code to load a 16-bit value from memory
    EMIT_OP OR(S0, ZERO, V0)
    la t0, apu_read8
    jal emit_jal
    nop
    EMIT_OP ADDI(A0, A0, 1)
    EMIT_OP SLL(T0, V0, 8)
    EMIT_OP OR(A1, S0, T0)

    // Keep both byte reads and their cycle debits ahead of the ALU.
    addiu a2, a2, -(24 - 2) * 4
    bgeu a1, a2, reset_buffer
    nop
    la t0, jit_add_word
    jal emit_jal
    nop
    EMIT_OP ANDI(T8, T8, 0xFF)
    j finish_opcode
    ori s1, s1, FLAG_NZ

// Share these bodies in the space previously used by the emitter.
// Keep each hot path on its own cache lines.
.align 5
jit_add_word:
    andi t7, t7, 0xFF
    sll t0, t8, 8
    or t0, t0, t7
    add t7, t0, a1
    srl t8, t7, 8
    andi s1, s1, 0xB6
    xor t1, t0, a1
    xor t1, t1, t7
    andi t1, t1, 0x1000
    srl t1, t1, 9
    or s1, s1, t1
    srl t1, t7, 16
    or s1, s1, t1
    xor t1, t7, t0
    xor t2, t7, a1
    and t1, t1, t2
    srl t1, t1, 9
    andi t1, t1, 0x40
    or s1, s1, t1
    andi t7, t7, 0xFF
    slt t0, zero, t7
    or t0, t0, t8
    jr ra
    andi a2, t0, 0xFF

.align 5
.globl jit_ret_stack
jit_ret_stack:
    // Match RET's two successive reads even at 01FF -> 0200.
    // Both addresses are always below the IPL and above all I/O.
    andi a0, a0, 0xFF
    lbu t2, apu_clock
    ori a0, a0, 0x100
    lui t1, %hi(apu_ram)
    addu t1, t1, a0
    sub s3, s3, t2
    lbu s0, %lo(apu_ram)(t1)
    addi a0, a0, 1
    sub s3, s3, t2
    lbu v0, %lo(apu_ram + 1)(t1)
    addi s2, s2, 2
    sll t0, v0, 8
    jr ra
    or s0, s0, t0

.align 5
.globl jit_read_direct
jit_read_direct:
    sll t0, s1, 3
    andi t0, t0, 0x100
    b apu_read8_ram
    or a0, a0, t0

// Use only the 80-byte gap after the unconditional direct-read branch.
// This independent 65816 handler preserves every SPC700 entry address.
#include "cpu_lda16_dsp.inc"
    .space 80 - (. - cpu_lda16_dsp_port)

.align 5
apu_subw: // SUBW YA,op
    // SUBW has one internal idle between the low and high direct-page reads.
    jal jit_charge_cycles
    li t0, 1

    // Update the JIT register state
    jal load_reg_y
    ori s1, s1, FLAG_SY | FLAG_SA
    jal load_accum
    nop
    jal load_flags
    nop

    // Emit code to load a 16-bit value from memory
    EMIT_OP OR(S0, ZERO, V0)
    la t0, apu_read8
    jal emit_jal
    nop
    EMIT_OP ADDI(A0, A0, 1)
    EMIT_OP SLL(T0, V0, 8)
    EMIT_OP OR(A1, S0, T0)

    // Emit code to subtract the value from register YA
    addiu a2, a2, -(26 - 2) * 4
    bgeu a1, a2, reset_buffer
    nop
    la t0, jit_sub_word
    jal emit_jal
    nop
    EMIT_OP ANDI(T8, T8, 0xFF)
    j finish_opcode
    ori s1, s1, FLAG_NZ

.globl emit_brk_tail
emit_brk_tail:
    jal emit_jal
    nop
    EMIT_OP ORI(A0, ZERO, 0xFFDE)
    EMIT_OP OR(S0, ZERO, V0)
    la t0, apu_read8
    jal emit_jal
    nop
    EMIT_OP ADDI(A0, A0, 1)
    EMIT_OP SLL(T0, V0, 8)
    EMIT_OP OR(S0, S0, T0)

    // Emit code to push the old program counter to the stack
    EMIT_OP ANDI(A0, S2, 0xFF)
    EMIT_OP ORI(A0, A0, 0x100)
    la t0, apu_write8_jit
    jal emit_jal
    nop
    li t0, ORI(A1, ZERO, 0)
    srl t2, a0, 8
    jal emit_op
    or t0, t0, t2
    EMIT_OP ADDI(A0, A0, -1)
    la t0, apu_write8_jit
    jal emit_jal
    nop
    li t0, ORI(A1, ZERO, 0)
    andi t2, a0, 0xFF
    jal emit_op
    or t0, t0, t2

    // Emit code to push the flags to the stack and modify current ones
    EMIT_OP ADDI(A0, A0, -1)
    la t0, apu_write8_jit
    jal emit_jal
    nop
    EMIT_OP OR(A1, ZERO, S1)
    EMIT_OP ANDI(S1, S1, 0xFB) // Clear I
    EMIT_OP ORI(S1, S1, 0x10) // Set B
    EMIT_OP ADDI(S2, S2, -3)
    j finish_block
    nop

.align 5
apu_cmpw: // CMPW YA,op
    // Update the JIT register state
    jal load_reg_y
    nop
    jal load_accum
    nop
    jal load_flags
    nop

    // Emit code to load a 16-bit value from memory
    EMIT_OP OR(S0, ZERO, V0)
    la t0, apu_read8
    jal emit_jal
    nop
    EMIT_OP ADDI(A0, A0, 1)
    EMIT_OP SLL(T0, V0, 8)
    EMIT_OP OR(A1, S0, T0)

    // Emit code to compare the value with register YA and set carry
    EMIT_OP ANDI(T8, T8, 0xFF)
    EMIT_OP ANDI(T7, T7, 0xFF)
    EMIT_OP SLL(T1, T8, 8)
    EMIT_OP OR(T1, T1, T7)
    EMIT_OP SUB(T0, T1, A1)
    EMIT_OP ANDI(S1, S1, 0xFE)
    EMIT_OP ADDI(T1, T1, 1)
    EMIT_OP SLTU(T1, T0, T1) // C
    EMIT_OP OR(S1, S1, T1)

    // Emit code to set flags for the 16-bit result
    EMIT_OP ANDI(T1, T0, 0xFF)
    EMIT_OP SLT(T1, ZERO, T1)
    EMIT_OP SRL(T0, T0, 8)
    EMIT_OP OR(T0, T0, T1)
    la ra, finish_opcode
    j queue_nz
    li t1, T0

.align 5
apu_decw: // DECW op
    // Emit code to load a 16-bit value from memory
    EMIT_OP OR(S0, ZERO, V0)
    la t0, apu_read8
    jal emit_jal
    nop
    EMIT_OP ADDI(A0, A0, 1)
    EMIT_OP SLL(T0, V0, 8)
    EMIT_OP OR(A1, S0, T0)

    // Emit code to decrement the value and store it back in memory
    EMIT_OP ADDI(A1, A1, -1)
    la t0, apu_write8_jit
    jal emit_jal
    nop
    EMIT_OP ADDI(A0, A0, -1)
    EMIT_OP ANDI(S0, A1, 0xFF)
    EMIT_OP SRL(A1, A1, 8)
    la t0, apu_write8_jit
    jal emit_jal
    nop
    EMIT_OP ADDI(A0, A0, 1)

    // Emit code to set flags for the 16-bit result
    EMIT_OP SLT(T0, ZERO, S0)
    EMIT_OP OR(T0, T0, A1)
    la ra, finish_opcode
    j queue_nz
    li t1, T0

.align 5
apu_incw: // INCW op
    // Emit code to load a 16-bit value from memory
    EMIT_OP OR(S0, ZERO, V0)
    la t0, apu_read8
    jal emit_jal
    nop
    EMIT_OP ADDI(A0, A0, 1)
    EMIT_OP SLL(T0, V0, 8)
    EMIT_OP OR(A1, S0, T0)

    // Emit code to increment the value and store it back in memory
    EMIT_OP ADDI(A1, A1, 1)
    la t0, apu_write8_jit
    jal emit_jal
    nop
    EMIT_OP ADDI(A0, A0, -1)
    EMIT_OP ANDI(S0, A1, 0xFF)
    EMIT_OP SRL(A1, A1, 8)
    la t0, apu_write8_jit
    jal emit_jal
    nop
    EMIT_OP ADDI(A0, A0, 1)

    // Emit code to set flags for the 16-bit result
    EMIT_OP SLT(T0, ZERO, S0)
    EMIT_OP OR(T0, T0, A1)
    la ra, finish_opcode
    j queue_nz
    li t1, T0

.align 5
apu_div_runtime:
    // Runtime helper for the S-SMP's non-standard DIV YA,X semantics.
    // Generated JIT state: T7=A, T8=Y, T9=X, S1=PSW.
    andi t9, t9, 0xFF
    andi t8, t8, 0xFF
    andi t7, t7, 0xFF

    // DIV preserves C/I/B/P and recomputes H/V before the quotient.
    andi s1, s1, 0xB7
    andi t0, t8, 0x0F
    andi t1, t9, 0x0F
    sltu t2, t0, t1
    xori t2, t2, 1
    sll t2, t2, 3
    or s1, s1, t2 // H = (Y&15) >= (X&15)

    sltu t2, t8, t9
    xori t2, t2, 1
    sll t2, t2, 6
    or s1, s1, t2 // V = Y >= X

    // Preserve the original 16-bit YA value for either arithmetic branch.
    sll a0, t8, 8
    or a0, a0, t7

    // Normal path is valid only while Y < 2*X. X=0 therefore always takes
    // the special path and never reaches a divide-by-zero.
    sll t0, t9, 1
    sltu t1, t8, t0
    beqz t1, apu_div_runtime_special
    nop

    div a0, t9
    mflo t7
    mfhi t8
    andi t7, t7, 0xFF
    andi t8, t8, 0xFF
    jr ra
    nop

apu_div_runtime_special:
    // A = 255 - (YA - (X<<9)) / (256-X)
    // Y = X + (YA - (X<<9)) % (256-X)
    li t0, 256
    sub t0, t0, t9
    sll t1, t9, 9
    sub a1, a0, t1
    div a1, t0
    mflo v0
    mfhi t1 // Keep v1, the register base of the running block.
    li t7, 255
    sub t7, t7, v0
    add t8, t9, t1
    andi t7, t7, 0xFF
    andi t8, t8, 0xFF
    jr ra
    nop

.align 5
apu_div: // DIV YA,X
    // One opcode fetch is already charged; DIV has 11 additional SPC700 cycles.
    jal jit_charge_cycles
    li t0, 11

    // Update the JIT register state
    jal load_reg_x
    ori s1, s1, FLAG_SY | FLAG_SA
    jal load_reg_y
    nop
    jal load_accum
    nop
    jal load_flags
    nop

    // Emit one call to the runtime helper. N/Z are still queued from A below,
    // so the existing JIT flag persistence mechanism remains authoritative.
    la t0, apu_div_runtime
    jal emit_jal
    nop
    // Neutralize the runtime JAL delay slot so queued N/Z observes new A.
    EMIT_OP SLL(ZERO, ZERO, 0)
    la ra, finish_opcode
    j queue_nz
    li t1, T7

.align 5
apu_mul: // MUL YA
    // One opcode fetch is already charged; MUL has 8 additional SPC700 cycles.
    jal jit_charge_cycles
    li t0, 8

    // Update the JIT register state
    jal load_reg_y
    ori s1, s1, FLAG_SY | FLAG_SA
    jal load_accum
    nop

    // Emit code to multiply register Y by the accumulator
    EMIT_OP ANDI(T8, T8, 0xFF)
    EMIT_OP ANDI(T7, T7, 0xFF)
    EMIT_OP MULT(T8, T7)

    // Emit code to move the result to register YA and set flags for Y
    EMIT_OP MFLO(T7)
    EMIT_OP SRL(T8, T7, 8)
    la ra, finish_opcode
    j queue_nz
    li t1, T8

.align 5
apu_clr1: // CLR1 op.b
    // Create a mask based on the opcode number
    srl t0, v1, 8
    andi t0, t0, 0x7
    li t1, 1
    sll t1, t1, t0
    xori t2, t1, 0xFF

    // Emit code to clear a bit in a memory value
    la t0, apu_write8_jit
    jal emit_jal
    nop
    li t0, ANDI(A1, V0, 0)
    la ra, finish_opcode
    j emit_op
    or t0, t0, t2

.align 5
apu_set1: // SET1 op.b
    // Create a mask based on the opcode number
    srl t0, v1, 8
    andi t0, t0, 0x7
    li t1, 1
    sll t2, t1, t0

    // Emit code to set a bit in a memory value
    la t0, apu_write8_jit
    jal emit_jal
    nop
    li t0, ORI(A1, V0, 0)
    la ra, finish_opcode
    j emit_op
    or t0, t0, t2

.align 5
apu_not1: // NOT1 op
    // Emit code to invert a bit in a memory value
    la t0, apu_write8_jit
    jal emit_jal
    nop
    EMIT_OP XOR(A1, A1, V0)
    j finish_opcode
    nop

.align 5
apu_mov1a: // MOV1 op,C
    // MOV1 mem.bit,C has one internal idle before the write.
    jal jit_charge_cycles
    li t0, 1

    // Update the JIT register state
    jal load_flags
    nop

    // Emit code to set a bit in a memory value to the carry flag
    EMIT_OP XORI(T0, A1, 0xFF)
    EMIT_OP AND(T0, T0, V0)
    EMIT_OP ANDI(T1, S1, 0x1)
    EMIT_OP SUB(T1, ZERO, T1)
    EMIT_OP AND(T1, T1, A1)
    la t0, apu_write8_jit
    jal emit_jal
    nop
    EMIT_OP OR(A1, T0, T1)
    j finish_opcode
    nop

.align 5
apu_mov1b: // MOV1 C,op
    // Update the JIT register state
    jal load_flags
    ori s1, s1, FLAG_SF

    // Emit code to set the carry flag to a bit from a memory value
    EMIT_OP AND(T0, V0, A1)
    EMIT_OP SLT(T0, ZERO, T0)
    EMIT_OP ANDI(S1, S1, 0xFE)
    EMIT_OP OR(S1, S1, T0)
    j finish_opcode
    nop

.align 5
apu_or1a: // OR1 C,op
    // OR1 has one internal idle after reading the addressed bit.
    jal jit_charge_cycles
    li t0, 1

    // Update the JIT register state
    jal load_flags
    ori s1, s1, FLAG_SF

    // Emit code to bitwise or the carry flag with a bit from a memory value
    EMIT_OP AND(T0, V0, A1)
    EMIT_OP SLT(T0, ZERO, T0)
    EMIT_OP OR(S1, S1, T0)
    j finish_opcode
    nop

.align 5
apu_or1b: // OR1 C,/op
    // OR1 /bit has one internal idle after reading the addressed bit.
    jal jit_charge_cycles
    li t0, 1

    // Update the JIT register state
    jal load_flags
    ori s1, s1, FLAG_SF

    // Emit code to bitwise or the carry flag with a negated bit from a memory value
    EMIT_OP AND(T0, V0, A1)
    EMIT_OP SLT(T0, ZERO, T0)
    EMIT_OP XORI(T0, T0, 0x1)
    EMIT_OP OR(S1, S1, T0)
    j finish_opcode
    nop

.align 5
apu_and1a: // AND1 C,op
    // Update the JIT register state
    jal load_flags
    ori s1, s1, FLAG_SF

    // Emit code to bitwise and the carry flag with a bit from a memory value
    EMIT_OP AND(T0, V0, A1)
    EMIT_OP SLT(T0, ZERO, T0)
    EMIT_OP ORI(T0, T0, 0xFE)
    EMIT_OP AND(S1, S1, T0)
    j finish_opcode
    nop

.align 5
apu_and1b: // AND1 C,/op
    // Update the JIT register state
    jal load_flags
    ori s1, s1, FLAG_SF

    // Emit code to bitwise and the carry flag with a negated bit from a memory value
    EMIT_OP AND(T0, V0, A1)
    EMIT_OP SLT(T0, ZERO, T0)
    EMIT_OP XORI(T0, T0, 0x1)
    EMIT_OP ORI(T0, T0, 0xFE)
    EMIT_OP AND(S1, S1, T0)
    j finish_opcode
    nop

.align 5
apu_eor1: // EOR1 C,op
    // EOR1 has one internal idle after reading the addressed bit.
    jal jit_charge_cycles
    li t0, 1

    // Update the JIT register state
    jal load_flags
    ori s1, s1, FLAG_SF

    // Emit code to bitwise exclusive or the carry flag with a bit from a memory value
    EMIT_OP AND(T0, V0, A1)
    EMIT_OP SLT(T0, ZERO, T0)
    EMIT_OP XOR(S1, S1, T0)
    j finish_opcode
    nop

.align 5
apu_clrc: // CLRC
    // SPC700 flag operation has one dummy PC read.
    jal jit_charge_cycles
    li t0, 1

    // Update the JIT register state
    jal load_flags
    ori s1, s1, FLAG_SF

    // Emit code to clear the C flag
    EMIT_OP ANDI(S1, S1, 0xFE)
    j finish_opcode
    nop

.align 5
apu_setc: // SETC
    // SPC700 flag operation has one dummy PC read.
    jal jit_charge_cycles
    li t0, 1

    // Update the JIT register state
    jal load_flags
    ori s1, s1, FLAG_SF

    // Emit code to set the C flag
    EMIT_OP ORI(S1, S1, 0x1)
    j finish_opcode
    nop

.align 5
apu_notc: // NOTC
    // NOTC has one dummy PC read plus one internal idle cycle.
    jal jit_charge_cycles
    li t0, 2

    // Update the JIT register state
    jal load_flags
    ori s1, s1, FLAG_SF

    // Emit code to negate the C flag
    EMIT_OP XORI(S1, S1, 0x1)
    j finish_opcode
    nop

.align 5
apu_clrv: // CLRV
    // SPC700 flag operation has one dummy PC read.
    jal jit_charge_cycles
    li t0, 1

    // Update the JIT register state
    jal load_flags
    ori s1, s1, FLAG_SF

    // Emit code to clear the V and H flags
    EMIT_OP ANDI(S1, S1, 0xB7)
    j finish_opcode
    nop

.align 5
apu_xcn: // XCN A
    // XCN has one dummy PC read plus three internal idle cycles.
    jal jit_charge_cycles
    li t0, 4

    // Update the JIT register state
    jal load_accum
    ori s1, s1, FLAG_SA

    // Emit code to reverse the accumulator's high and low nibbles
    EMIT_OP SRL(T0, T7, 4)
    EMIT_OP SLL(T1, T7, 4)
    EMIT_OP OR(T7, T0, T1)
    la ra, finish_opcode
    j queue_nz
    li t1, T7


.align 5
apu_daa_runtime:
    // DAA preserves H/V and adjusts C/A from the incoming BCD state.
    andi t7, t7, 0xFF
    andi t0, s1, 0x1
    bnez t0, apu_daa_high
    nop
    sltiu t0, t7, 0x9A
    bnez t0, apu_daa_low
    nop
apu_daa_high:
    addiu t7, t7, 0x60
    andi t7, t7, 0xFF
    ori s1, s1, 0x1
apu_daa_low:
    andi t0, s1, 0x8
    bnez t0, apu_daa_add6
    nop
    andi t0, t7, 0x0F
    sltiu t0, t0, 10
    bnez t0, apu_daa_done
    nop
apu_daa_add6:
    addiu t7, t7, 0x06
    andi t7, t7, 0xFF
apu_daa_done:
    jr ra
    nop

.align 5
apu_das_runtime:
    // DAS preserves H/V and adjusts C/A from the incoming BCD state.
    andi t7, t7, 0xFF
    andi t0, s1, 0x1
    beqz t0, apu_das_high
    nop
    sltiu t0, t7, 0x9A
    bnez t0, apu_das_low
    nop
apu_das_high:
    addiu t7, t7, -0x60
    andi t7, t7, 0xFF
    andi s1, s1, 0xFE
apu_das_low:
    andi t0, s1, 0x8
    beqz t0, apu_das_sub6
    nop
    andi t0, t7, 0x0F
    sltiu t0, t0, 10
    bnez t0, apu_das_done
    nop
apu_das_sub6:
    addiu t7, t7, -0x06
    andi t7, t7, 0xFF
apu_das_done:
    jr ra
    nop

.align 5
apu_daa: // DAA A
    // Opcode fetch is already charged; DAA has one dummy PC read + one idle.
    jal jit_charge_cycles
    li t0, 2
    jal load_accum
    ori s1, s1, FLAG_SA
    jal load_flags
    ori s1, s1, FLAG_SF
    la t0, apu_daa_runtime
    jal emit_jal
    nop
    EMIT_OP SLL(ZERO, ZERO, 0)
    la ra, finish_opcode
    j queue_nz
    li t1, T7

.align 5
apu_das: // DAS A
    // Opcode fetch is already charged; DAS has one dummy PC read + one idle.
    jal jit_charge_cycles
    li t0, 2
    jal load_accum
    ori s1, s1, FLAG_SA
    jal load_flags
    ori s1, s1, FLAG_SF
    la t0, apu_das_runtime
    jal emit_jal
    nop
    EMIT_OP SLL(ZERO, ZERO, 0)
    la ra, finish_opcode
    j queue_nz
    li t1, T7

.align 5
apu_tclr1: // TCLR1 op
    // Update the JIT register state
    jal load_accum
    nop

    // Preserve comparison flags from the first read before helper calls can
    // clobber T0. Pinned SPC700 timing performs a second real read before write.
    EMIT_OP SUB(T0, T7, V0) // CMP against first read
    jal queue_nz
    li t1, T0

    // Keep the first-read-derived write value in A1 across the second read.
    EMIT_OP XORI(T0, T7, 0xFF)
    la t0, apu_read8
    jal emit_jal
    nop
    EMIT_OP AND(A1, V0, T0) // second-read JAL delay slot; uses first V0

    la t0, apu_write8_jit
    jal emit_jal
    nop
    EMIT_OP OR(A1, A1, ZERO) // preserve write value in JAL delay slot
    j finish_opcode
    nop

.align 5
apu_tset1: // TSET1 op
    // Update the JIT register state
    jal load_accum
    nop

    // Preserve comparison flags from the first read before helper calls can
    // clobber T0. Pinned SPC700 timing performs a second real read before write.
    EMIT_OP SUB(T0, T7, V0) // CMP against first read
    jal queue_nz
    li t1, T0

    // Form the first-read-derived write value in the second-read JAL delay slot.
    la t0, apu_read8
    jal emit_jal
    nop
    EMIT_OP OR(A1, V0, T7)

    la t0, apu_write8_jit
    jal emit_jal
    nop
    EMIT_OP OR(A1, A1, ZERO) // preserve write value in JAL delay slot
    j finish_opcode
    nop
