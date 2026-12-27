/*
    Part of n64-snes, a fork of sodium64. GNU GPL version 3 or later.

    The audio CPU's writes to the ports. A translated block runs at once and pays at
    its end, so the main CPU would see a value at $F4-$F7 up to a whole block too
    early. An instruction that writes a port starts a new block.
*/

#include "macros.h"

#ifndef OLD_APU_PORTS

.globl check_ports

.section keep.data.audio_ports, "aw", @progbits
.set noreorder

.align 5
check_ports: // a0: next instruction, t0: %hi(jit_block_cycles)
    // End the block here when it is long enough
    lw t0, %lo(jit_block_cycles)(t0)
    slti t0, t0, 21
    beqz t0, end_block
    srl t0, a0, 6

    // Look at the next instruction
    lbu t1, apu_map(t0)
    la t2, apu_ram
    addu t2, t2, a0
    addu t2, t2, t1
    lbu t0, 0(t2)
    lbu t0, port_writes(t0)
    beqz t0, go_on
    lbu t1, 1(t2)
    lbu t2, 2(t2)
    andi t1, t1, 0xFC
    andi t3, t0, 4
    bnez t3, check_absolute
    xori t1, t1, 0xF4
    andi t3, t0, 1
    beqz t3, check_second
    andi t2, t2, 0xFC
    beqz t1, end_block
check_second:
    andi t3, t0, 2
    beqz t3, go_on
    xori t1, t2, 0xF4
    move t2, zero
check_absolute:
    or t1, t1, t2
    beqz t1, end_block
    nop
go_on:
    j next_opcode
    nop
end_block:
    j finish_block
    nop

// Opcodes that store to an address: 1 direct page in the first operand byte,
// 2 direct page in the second one, 4 absolute
port_writes:
    .byte 0:0x8F, 2 // MOV d,#n
    .byte 0:0x34, 1, 4, 0, 0, 0, 4, 0, 1, 4, 0, 0, 0 // MOV d,A  !a,A  !a,X  d,Y  !a,Y
    .byte 0:8, 1, 0, 1, 0, 0, 0, 0, 0 // MOV d,X  MOVW d,YA
    .byte 0:0x1A, 2, 0, 0, 0, 0, 0 // MOV d,d

#endif
