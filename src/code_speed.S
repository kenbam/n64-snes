/*
    Part of n64-snes, a fork of sodium64. GNU GPL version 3 or later.

    FastROM. With bit 0 of $420D set, code in banks $80 to $FF is read in 6 master
    cycles a byte, and 8 everywhere else. The cost of every instruction fetch is a
    constant in the code, so the constants are changed when a long jump changes the
    speed. Data in fast ROM is still counted with 8.
*/

#include "macros.h"

#if INTERNAL_CYCLE

.globl write_memsel
.globl code_speed

.section keep.data.code_speed, "aw", @progbits
.set noreorder

.align 4
code_speed: // s7: new PC
    // Compare the speed of the new code with the one that the constants have
    lhu t0, fast_rom
    srl t1, s7, 23
    srl t2, t0, 8
    and t1, t1, t2
    andi t0, t0, 1
    bne t0, t1, change_speed
    nop
    jr ra
    nop

write_memsel: // a1: value
    // Set the speed of fast ROM, which counts from the next long jump
    andi t0, a1, 1
    sb t0, fast_rom
    jr ra
    nop

change_speed: // t1: 1 when the new code is fast
    // Add each change to its instruction, or take it back
    sb t1, fast_code
    la t2, __start_fast_sites
    la t3, __stop_fast_sites
1:
    lw t4, 0(t2)
    lw t0, 4(t2)
    bnez t1, 2f
    lw t5, 0(t4)
    negu t0, t0
2:
    addu t0, t0, t5 // Only the low half may change
    xor t0, t0, t5
    andi t0, t0, 0xFFFF
    xor t0, t0, t5
    sw t0, 0(t4)
    cache 0x19, 0(t4) // Write back data
    cache 0x10, 0(t4) // Invalidate code
    addiu t2, t2, 8
    bne t2, t3, 1b
    nop
    jr ra
    nop

.align 1
fast_rom: .byte 0 // $420D
fast_code: .byte 0 // Speed that the constants have now

#endif
