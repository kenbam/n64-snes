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

.globl apu_bpl
.globl apu_bmi
.globl apu_bvc
.globl apu_bvs
.globl apu_bcc
.globl apu_bcs
.globl apu_bne
.globl apu_beq
.globl apu_bbc1
.globl apu_bbs1
.globl apu_cbne
.globl apu_dbnzy
.globl apu_dbnzm
.globl apu_bra
.globl apu_jmp
.globl apu_jmpm
.globl apu_call
.globl apu_tcall1
.globl apu_pcall
.globl apu_ret
.globl apu_ret1
.globl apu_brk
.globl apu_clrp
.globl apu_setp
.globl apu_ei
.globl apu_di

.text
.set noreorder

.align 5
apu_bpl: // BPL dest
    // Sign-extend the offset value and add it to the PC
    jal jit_read8
    nop
    sll v0, v0, 24
    sra v0, v0, 24

    // Update the JIT register state
    jal load_flags
    add v0, v0, a0
    jal emit_test_n
    ori s1, s1, FLAG_PC
    EMIT_OP BNE(T0, ZERO, 3)
    li t0, ORI(S0, ZERO, 0)
    jal emit_op
    or t0, t0, a0 // delay slot: fallthrough PC on both paths
    jal jit_emit_runtime_cycles
    li t0, 2
    andi v0, v0, 0xFFFF
    li t0, ORI(S0, ZERO, 0)
    la ra, finish_block
    j emit_op
    or t0, t0, v0 // taken target

// Only a terminal branch can read the queued byte without materializing
// PSW first. Both outcomes must still publish the same flags at exit.
emit_test_n:
    andi t1, s1, FLAG_NZ
    li t0, ANDI(T0, S1, 0x80)
    beqz t1, emit_op
    nop
    li t0, ANDI(T0, A2, 0x80)
    j emit_op
    nop

.align 5
apu_bmi: // BMI dest
    // Sign-extend the offset value and add it to the PC
    jal jit_read8
    nop
    sll v0, v0, 24
    sra v0, v0, 24

    // Update the JIT register state
    jal load_flags
    add v0, v0, a0
    jal emit_test_n
    ori s1, s1, FLAG_PC
    EMIT_OP BEQ(T0, ZERO, 3)
    li t0, ORI(S0, ZERO, 0)
    jal emit_op
    or t0, t0, a0 // delay slot: fallthrough PC on both paths
    jal jit_emit_runtime_cycles
    li t0, 2
    andi v0, v0, 0xFFFF
    li t0, ORI(S0, ZERO, 0)
    la ra, finish_block
    j emit_op
    or t0, t0, v0 // taken target

emit_test_z:
    andi t1, s1, FLAG_NZ
    bnez t1, emit_queued_z
    li t5, 3 // branch displacement
    li t0, ANDI(T0, S1, 2)
    j emit_op
    nop

.align 5
apu_bvc: // BVC dest
    // Sign-extend the offset value and add it to the PC
    jal jit_read8
    nop
    sll v0, v0, 24
    sra v0, v0, 24
    add v0, v0, a0

    // Update the JIT register state
    jal load_flags
    ori s1, s1, FLAG_PC

    // Emit code to branch if the V flag is clear
    EMIT_OP ANDI(T0, S1, 0x40) // V
    EMIT_OP BNE(T0, ZERO, 3)
    li t0, ORI(S0, ZERO, 0)
    jal emit_op
    or t0, t0, a0 // delay slot: fallthrough PC on both paths
    jal jit_emit_runtime_cycles
    li t0, 2
    andi v0, v0, 0xFFFF
    li t0, ORI(S0, ZERO, 0)
    la ra, finish_block
    j emit_op
    or t0, t0, v0 // taken target

.align 5
apu_bvs: // BVS dest
    // Sign-extend the offset value and add it to the PC
    jal jit_read8
    nop
    sll v0, v0, 24
    sra v0, v0, 24
    add v0, v0, a0

    // Update the JIT register state
    jal load_flags
    ori s1, s1, FLAG_PC

    // Emit code to branch if the V flag is set
    EMIT_OP ANDI(T0, S1, 0x40) // V
    EMIT_OP BEQ(T0, ZERO, 3)
    li t0, ORI(S0, ZERO, 0)
    jal emit_op
    or t0, t0, a0 // delay slot: fallthrough PC on both paths
    jal jit_emit_runtime_cycles
    li t0, 2
    andi v0, v0, 0xFFFF
    li t0, ORI(S0, ZERO, 0)
    la ra, finish_block
    j emit_op
    or t0, t0, v0 // taken target

.align 5
apu_bcc: // BCC dest
    // Sign-extend the offset value and add it to the PC
    jal jit_read8
    nop
    sll v0, v0, 24
    sra v0, v0, 24
    add v0, v0, a0

    // Update the JIT register state
    jal load_flags
    ori s1, s1, FLAG_PC

    // Emit code to branch if the C flag is clear
    EMIT_OP ANDI(T0, S1, 0x1) // C
    EMIT_OP BNE(T0, ZERO, 3)
    li t0, ORI(S0, ZERO, 0)
    jal emit_op
    or t0, t0, a0 // delay slot: fallthrough PC on both paths
    jal jit_emit_runtime_cycles
    li t0, 2
    andi v0, v0, 0xFFFF
    li t0, ORI(S0, ZERO, 0)
    la ra, finish_block
    j emit_op
    or t0, t0, v0 // taken target

.align 5
apu_bcs: // BCS dest
    // Sign-extend the offset value and add it to the PC
    jal jit_read8
    nop
    sll v0, v0, 24
    sra v0, v0, 24
    add v0, v0, a0

    // Update the JIT register state
    jal load_flags
    ori s1, s1, FLAG_PC

    // Emit code to branch if the C flag is set
    EMIT_OP ANDI(T0, S1, 0x1) // C
    EMIT_OP BEQ(T0, ZERO, 3)
    li t0, ORI(S0, ZERO, 0)
    jal emit_op
    or t0, t0, a0 // delay slot: fallthrough PC on both paths
    jal jit_emit_runtime_cycles
    li t0, 2
    andi v0, v0, 0xFFFF
    li t0, ORI(S0, ZERO, 0)
    la ra, finish_block
    j emit_op
    or t0, t0, v0 // taken target

.align 5
apu_bne: // BNE dest
    // Sign-extend the offset value and add it to the PC
    jal jit_read8
    nop
    sll v0, v0, 24
    sra v0, v0, 24

    // Update the JIT register state
    jal load_flags
    add v0, v0, a0
    jal emit_test_z
    ori s1, s1, FLAG_PC
    lui t0, BNE(T0, ZERO, 3) >> 16
    jal emit_op
    xor t0, t0, t5
    li t0, ORI(S0, ZERO, 0)
    jal emit_op
    or t0, t0, a0 // delay slot: fallthrough PC on both paths
    jal jit_emit_runtime_cycles
    li t0, 2
    andi v0, v0, 0xFFFF
    li t0, ORI(S0, ZERO, 0)
    la ra, finish_block
    j emit_op
    or t0, t0, v0 // taken target

emit_queued_z:
    // The queued byte is zero exactly when PSW.Z would be set.
    // Reverse BEQ/BNE and test A2 instead of generating a mask in t0.
    ori s1, s1, FLAG_EXIT_Z
    lui t5, (BEQ(T0, ZERO, 3) ^ BNE(A2, ZERO, 3)) >> 16
    jr ra
    ori t5, t5, 3

.align 5
apu_beq: // BEQ dest
    // Sign-extend the offset value and add it to the PC
    jal jit_read8
    nop
    sll v0, v0, 24
    sra v0, v0, 24

    // Update the JIT register state
    jal load_flags
    add v0, v0, a0
    // A five-byte MOV / BEQ can have a timer-poll continuation.
    // Keep its inline flags and the original return selector.
    subu t1, a0, s0
    addiu t1, t1, -5
    bnez t1, 1f
    nop
    jal update_nz
    nop
1:
    jal emit_test_z
    ori s1, s1, FLAG_PC
    lui t0, BEQ(T0, ZERO, 3) >> 16
    jal emit_op
    xor t0, t0, t5
    li t0, ORI(S0, ZERO, 0)
    jal emit_op
    or t0, t0, a0 // delay slot: fallthrough PC on both paths
    jal jit_emit_runtime_cycles
    li t0, 2
    andi v0, v0, 0xFFFF
    li t0, ORI(S0, ZERO, 0)
    la ra, finish_block
    j emit_op
    or t0, t0, v0 // taken target

.align 5
apu_bbc1: // BBC op.b,dest
    // BranchBit has one fixed idle cycle before the displacement fetch.
    jal jit_charge_cycles
    li t0, 1

    // Create a mask based on the opcode number
    srl t0, v1, 8
    li t1, 1
    sll t2, t1, t0

    // Sign-extend the offset value and add it to the PC
    jal jit_read8
    ori s1, s1, FLAG_PC // Update the JIT register state
    sll v0, v0, 24
    sra v0, v0, 24
    add v0, v0, a0

    // Emit code to branch if a bit in a memory value is clear.
    li t0, ANDI(T0, V0, 0)
    jal emit_op
    or t0, t0, t2
    EMIT_OP BNE(T0, ZERO, 3) // nonzero => BBC not taken
    li t0, ORI(S0, ZERO, 0)
    jal emit_op
    or t0, t0, a0
    jal jit_emit_runtime_cycles
    li t0, 2
    andi v0, v0, 0xFFFF
    li t0, ORI(S0, ZERO, 0)
    la ra, finish_block
    j emit_op
    or t0, t0, v0

.align 5
apu_bbs1: // BBS op.b,dest
    // BranchBit has one fixed idle cycle before the displacement fetch.
    jal jit_charge_cycles
    li t0, 1

    // Create a mask based on the opcode number
    srl t0, v1, 8
    li t1, 1
    sll t2, t1, t0

    // Sign-extend the offset value and add it to the PC
    jal jit_read8
    ori s1, s1, FLAG_PC // Update the JIT register state
    sll v0, v0, 24
    sra v0, v0, 24
    add v0, v0, a0

    // Emit code to branch if a bit in a memory value is set.
    li t0, ANDI(T0, V0, 0)
    jal emit_op
    or t0, t0, t2
    EMIT_OP BEQ(T0, ZERO, 3) // zero => BBS not taken
    li t0, ORI(S0, ZERO, 0)
    jal emit_op
    or t0, t0, a0
    jal jit_emit_runtime_cycles
    li t0, 2
    andi v0, v0, 0xFFFF
    li t0, ORI(S0, ZERO, 0)
    la ra, finish_block
    j emit_op
    or t0, t0, v0

.align 5
apu_cbne: // CBNE op,dest
    // CBNE has one fixed idle cycle beyond its addressing-mode work.
    jal jit_charge_cycles
    li t0, 1

    // Sign-extend the offset value and add it to the PC
    jal jit_read8
    nop
    sll v0, v0, 24
    sra v0, v0, 24
    add v0, v0, a0

    // Update the JIT register state
    jal load_accum
    ori s1, s1, FLAG_PC

    // Emit code to branch if the accumulator doesn't equal a memory value.
    EMIT_OP ANDI(T7, T7, 0xFF)
    EMIT_OP BEQ(T7, V0, 3) // equal => not taken
    li t0, ORI(S0, ZERO, 0)
    jal emit_op
    or t0, t0, a0
    jal jit_emit_runtime_cycles
    li t0, 2
    andi v0, v0, 0xFFFF
    li t0, ORI(S0, ZERO, 0)
    la ra, finish_block
    j emit_op
    or t0, t0, v0

.align 5
apu_dbnzy: // DBNZ Y,dest
    // DBNZ Y has a dummy PC read and one fixed idle cycle.
    jal jit_charge_cycles
    li t0, 2

    // Sign-extend the offset value and add it to the PC
    jal jit_read8
    nop
    sll v0, v0, 24
    sra v0, v0, 24
    add v0, v0, a0

    // Update the JIT register state
    jal load_reg_y
    ori s1, s1, FLAG_SY | FLAG_PC

    // Emit code to decrement register Y and branch if it's not zero.
    EMIT_OP ANDI(T8, T8, 0xFF)
    EMIT_OP ADDI(T8, T8, -1)
    EMIT_OP BEQ(T8, ZERO, 3) // zero => not taken
    li t0, ORI(S0, ZERO, 0)
    jal emit_op
    or t0, t0, a0
    jal jit_emit_runtime_cycles
    li t0, 2
    andi v0, v0, 0xFFFF
    li t0, ORI(S0, ZERO, 0)
    la ra, finish_block
    j emit_op
    or t0, t0, v0

.align 5
apu_dbnzm: // DBNZ op,dest
    // Sign-extend the offset value and add it to the PC
    jal jit_read8
    ori s1, s1, FLAG_PC // Update the JIT register state
    sll v0, v0, 24
    sra v0, v0, 24
    add v0, v0, a0

    // Emit code to decrement a memory value and branch if it's not zero.
    la t0, apu_write8_jit
    jal emit_jal
    nop
    EMIT_OP ADDI(A1, V0, -1)
    EMIT_OP BEQ(A1, ZERO, 3) // zero => not taken
    li t0, ORI(S0, ZERO, 0)
    jal emit_op
    or t0, t0, a0
    jal jit_emit_runtime_cycles
    li t0, 2
    andi v0, v0, 0xFFFF
    li t0, ORI(S0, ZERO, 0)
    la ra, finish_block
    j emit_op
    or t0, t0, v0

.align 5
apu_bra: // BRA dest
    // BRA always spends two internal cycles after fetching displacement.
    jal jit_charge_cycles
    li t0, 2

    // Sign-extend the offset value and add it to the PC
    jal jit_read8
    ori s1, s1, FLAG_PC // Update the JIT register state
    sll t2, v0, 24
    sra t2, t2, 24
    add t2, t2, a0
    andi t2, t2, 0xFFFF

    // Emit code to branch unconditionally
    li t0, ORI(S0, ZERO, 0)
    la ra, finish_block
    j emit_op
    or t0, t0, t2

.align 5
apu_jmp: // JMP op
    // Emit code to jump to an address
    EMIT_OP OR(S0, ZERO, A0)
    j finish_block
    ori s1, s1, FLAG_PC // Update the JIT register state

.align 5
apu_jmpm: // JMP [op]
    // Emit code to jump to an address from memory
    EMIT_OP OR(S0, ZERO, V0)
    EMIT_OP ADDI(A0, A0, 1)
    la t0, apu_read8
    jal emit_jal
    ori s1, s1, FLAG_PC // Update the JIT register state
    EMIT_OP ANDI(A0, A0, 0xFFFF)
    EMIT_OP SLL(T0, V0, 8)
    EMIT_OP OR(S0, S0, T0)
    j finish_block
    nop

.align 5
apu_call: // CALL op
    // CALL has one idle before stack pushes and two idles after them.
    jal jit_charge_cycles
    li t0, 3

    // Update the JIT register state
    jal load_stack
    ori s1, s1, FLAG_SS | FLAG_PC

    // Emit code to jump and push the old program counter to the stack
    EMIT_OP OR(S0, ZERO, A0)
    b emit_push_pc
    nop

// CALL, TCALL and PCALL store the return high byte at 0100..01FF,
// then the low byte at 00FF..01FE. At the lower boundary FF is the
// unhandled write port. Both bytes and both page epochs still commit
// in bus order, even within one tag. v1 is the live apu_count base.
jit_push_pc:
    andi a0, s2, 0xFF
    ori a0, a0, 0x100
    srl t0, a1, 8
    lui t2, %hi(apu_ram)
    addu t2, t2, a0
    sb t0, %lo(apu_ram)(t2)
    srl t1, a0, 6
    sll t1, t1, 2
    addu t1, v1, t1
    lw t0, %lo(SPC_TAGS)(t1)
    addi a0, a0, -1
    addi t0, t0, 1
    sw t0, %lo(SPC_TAGS)(t1)
    addiu t2, t2, -1
    sb a1, %lo(apu_ram)(t2)
    srl t1, a0, 6
    sll t1, t1, 2
    addu t1, v1, t1
    lw t0, %lo(SPC_TAGS)(t1)
    andi a1, a1, 0xFF
    addi t0, t0, 1
    sw t0, %lo(SPC_TAGS)(t1)
    lbu t0, %lo(SPC_CLOCK)(v1) // The set clock, for both writes
    addi s2, s2, -2
    sll t0, t0, 1
    jr ra
    sub s3, s3, t0
    .space 16

.align 5
apu_tcall1: // TCALL n
    // TCALL has a dummy PC read plus two internal idle cycles.
    jal jit_charge_cycles
    li t0, 3

    // Create an address based on the opcode number
    srl t0, v1, 7
    sll t0, t0, 1
    li t1, 0xFFDE
    sub t7, t1, t0

    // Update the JIT register state
    jal load_stack
    ori s1, s1, FLAG_SS | FLAG_PC

    // Emit code to jump to an address from memory
    la t0, apu_read8
    jal emit_jal
    nop
    li t0, ORI(A0, ZERO, 0)
    jal emit_op
    or t0, t0, t7
    EMIT_OP OR(S0, ZERO, V0)
    la t0, apu_read8
    jal emit_jal
    nop
    EMIT_OP ADDI(A0, A0, 1)
    EMIT_OP SLL(T0, V0, 8)
    EMIT_OP OR(S0, S0, T0)

    // Emit code to push the old program counter to the stack
    b emit_push_pc
    nop
#ifndef SODIUM64_REMOTE
    // Preserve the game layout. The standalone USB bench needs this
    // space before page-aligned SRAM for the larger host-built bridge.
    .space 124
#endif

.align 5
apu_pcall: // PCALL uu
    // PCALL has one pre-push and one post-push idle cycle.
    jal jit_charge_cycles
    li t0, 2

    // Fetch the high-page parameter. Preserve it in v0 across load_stack;
    // full_address uses t2 as scratch while emitting the stack-pointer load.
    jal jit_read8
    nop

    // Update the JIT register state
    jal load_stack
    ori s1, s1, FLAG_SS | FLAG_PC
    ori t2, v0, 0xFF00

    // Emit code to jump to an address in the highest page of RAM
    li t0, ORI(S0, ZERO, 0)
    jal emit_op
    or t0, t0, t2

    // Emit code to push the old program counter to the stack
emit_push_pc:
    // Retain the original eight-word reservation and count both bus
    // cycles at compile time. The second is counted by emit_jal_guest_bus.
    addiu a2, a2, -(8 - 2) * 4
    bgeu a1, a2, reset_buffer
    nop
    lw t1, jit_block_cycles
    addiu t1, t1, 1
    sw t1, jit_block_cycles
    la t0, jit_push_pc
    jal emit_jal_guest_bus
    nop
    li t0, ORI(A1, ZERO, 0)
    jal emit_op
    or t0, t0, a0
    j finish_block
    nop
#ifndef SODIUM64_REMOTE
    .space 16 // The helpers before apu_brk have 32 bytes more, for the set clock
#endif

.align 5
apu_ret: // RET
    // RET has a dummy PC read plus one internal idle cycle.
    jal jit_charge_cycles
    li t0, 2

    // Update the JIT register state
    jal load_stack
    ori s1, s1, FLAG_SS | FLAG_PC

    // Replace ten words by a call and its delay slot.
    addiu a2, a2, -(10 - 2) * 4
    bgeu a1, a2, reset_buffer
    nop
    la t0, jit_ret_stack
    // The former li/la pair counted one read in the terminal compiler
    // budget. Both bus cycles are still charged separately at runtime.
    jal emit_jal_guest_bus
    nop
    EMIT_OP ADDI(A0, S2, 1)
    j finish_block
    nop

// The other compact bus sequence keeps the live direct page and reads
// ARAM at execution time. Its operand is known to be below F0.
.globl emit_direct_read
emit_direct_read:
    addiu a2, a2, -(4 - 2) * 4
    bgeu a1, a2, reset_buffer
    nop
    la t0, jit_read_direct
    jal emit_jal_guest_bus
    nop
    li t0, ORI(A0, ZERO, 0)
    or t0, t0, v0
    j emit_op
    move ra, gp

    .space 32 // Preserve subsequent instruction addresses.

.align 5
apu_ret1: // RET1
    // RET1 has a dummy PC read plus one internal idle cycle.
    jal jit_charge_cycles
    li t0, 2

    // Update the JIT register state
    jal load_stack
    ori s1, s1, FLAG_SS | FLAG_SF | FLAG_LF | FLAG_PC
    li t0, ~FLAG_NZ
    and s1, s1, t0

    // Emit code to pop the flags from the stack
    EMIT_OP ADDI(A0, S2, 1)
    EMIT_OP ANDI(A0, A0, 0xFF)
    la t0, apu_read8
    jal emit_jal
    nop
    EMIT_OP ORI(A0, A0, 0x100)
    j emit_ret1_tail
    nop

// Retain the four cache lines before BRK and the original emitter entries.
// A0 is the unsigned base. The entire [base, base+255] is ordinary RAM.
.align 5
.macro INDEXED_MOV reg
    andi \reg, \reg, 0xFF
    lui t0, %hi(apu_ram)
    lbu t1, %lo(SPC_CLOCK)(v1)
    addu a0, a0, \reg
    addu t0, t0, a0
    lbu v0, %lo(apu_ram)(t0)
    sub s3, s3, t1
    move t7, v0
    jr ra
    move a2, v0
.endm
.globl jit_mova_x, jit_mova_y, jit_indexed_x
jit_mova_x:
    INDEXED_MOV t9
jit_mova_y:
    INDEXED_MOV t8

// The direct page is always in 0000..01FF. Retain the full I/O read
// path on page zero, including the ordinary pre-handler cycle debit.
jit_indexed_x:
    add t0, t9, a0
    sll a0, s1, 3
    andi t0, t0, 0xFF
    andi a0, a0, 0x100
    or a0, a0, t0
    andi t2, a0, 0xFFF0
    lbu t1, %lo(SPC_CLOCK)(v1)
    beq t2, 0xF0, io_read8
    sub s3, s3, t1
    lui t0, %hi(apu_ram)
    addu t0, t0, a0
    jr ra
    lbu v0, %lo(apu_ram)(t0)

.align 5
apu_brk: // BRK
    // BRK has a dummy PC read plus one internal idle cycle.
    jal jit_charge_cycles
    li t0, 2

    // Update the JIT register state
    jal load_stack
    ori s1, s1, FLAG_SS | FLAG_SF | FLAG_PC
    jal load_flags
    nop
    jal update_nz
    nop

    // Emit code to jump to an address stored at 0xFFDE
    la t0, apu_read8
    j emit_brk_tail
    nop

// Share each arithmetic sequence without moving the generated block
// boundaries. The first mask occupies the caller's delay slot.
.globl jit_adc_a
jit_adc_a:
    add t7, t0, v0
    andi t1, s1, 0x1
    add t7, t7, t1
    andi s1, s1, 0xb6
    xor t1, t0, v0
    xor t1, t1, t7
    andi t1, t1, 0x10
    srl t1, t1, 1
    or s1, s1, t1
    srl t1, t7, 8
    or s1, s1, t1
    xor t1, t7, t0
    xor t2, t7, v0
    and t1, t1, t2
    srl t1, t1, 1
    andi t1, t1, 0x40
    or s1, s1, t1
    jr ra
    andi a2, t7, 0xFF
.globl jit_sbc_a
jit_sbc_a:
    sub t7, t0, v0
    addi t7, t7, -1
    andi t1, s1, 0x1
    add t7, t7, t1
    andi s1, s1, 0xb6
    xor t1, t0, v0
    xor t1, t1, t7
    andi t1, t1, 0x10
    xori t1, t1, 0x10
    srl t1, t1, 1
    or s1, s1, t1
    addi t1, t0, 1
    sltu t1, t7, t1
    or s1, s1, t1
    xor t1, t0, v0
    xor t2, t0, t7
    and t1, t1, t2
    srl t1, t1, 1
    andi t1, t1, 0x40
    or s1, s1, t1
    jr ra
    andi a2, t7, 0xFF
.globl jit_sub_word
jit_sub_word:
    andi t7, t7, 0xff
    sll t0, t8, 8
    or t0, t0, t7
    sub t7, t0, a1
    srl t8, t7, 8
    andi s1, s1, 0xb6
    xor t1, t0, a1
    xor t1, t1, t7
    andi t1, t1, 0x1000
    xori t1, t1, 0x1000
    srl t1, t1, 9
    or s1, s1, t1
    addi t1, t0, 1
    sltu t1, t7, t1
    or s1, s1, t1
    xor t1, t0, a1
    xor t2, t0, t7
    and t1, t1, t2
    srl t1, t1, 9
    andi t1, t1, 0x40
    or s1, s1, t1
    andi t7, t7, 0xff
    slt t0, zero, t7
    or t0, t0, t8
    jr ra
    andi a2, t0, 0xFF

.align 5
apu_clrp: // CLRP
    // SPC700 P-flag operation has one dummy PC read.
    jal jit_charge_cycles
    li t0, 1

    // Update the JIT register state
    jal load_flags
    ori s1, s1, FLAG_SF

    // Emit code to clear the P flag
    EMIT_OP ANDI(S1, S1, 0xDF)
    j finish_opcode
    nop


.align 5
apu_setp: // SETP
    // SPC700 P-flag operation has one dummy PC read.
    jal jit_charge_cycles
    li t0, 1

    // Update the JIT register state
    jal load_flags
    ori s1, s1, FLAG_SF

    // Emit code to set the P flag
    EMIT_OP ORI(S1, S1, 0x20)
    j finish_opcode
    nop


.align 5
apu_di: // DI
    // SPC700 I-flag operation has one dummy PC read plus one idle cycle.
    jal jit_charge_cycles
    li t0, 2

    // Update the JIT register state
    jal load_flags
    ori s1, s1, FLAG_SF

    // Emit code to clear the I flag
    EMIT_OP ANDI(S1, S1, 0xFB)
    j finish_opcode
    nop


// CMP A,op. Its first mask runs in the emitted call's delay slot.
.globl jit_compare_a
jit_compare_a:
    sub t0, t7, v0
    andi s1, s1, 0xFE
    addi t1, t7, 1
    sltu t1, t0, t1
    or s1, s1, t1
    jr ra
    andi a2, t0, 0xFF

.align 5
apu_ei: // EI
    // SPC700 I-flag operation has one dummy PC read plus one idle cycle.
    jal jit_charge_cycles
    li t0, 2

    // Update the JIT register state
    jal load_flags
    ori s1, s1, FLAG_SF

    // Emit code to set the I flag
    EMIT_OP ORI(S1, S1, 0x4)
    j finish_opcode
    nop
