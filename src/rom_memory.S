/*
    Part of n64-snes, a fork of sodium64. GNU GPL version 3 or later.

    With 8 MB of memory the whole game is copied once at the start. A TLB miss
    then finds a ready entry, and no game waits for the cartridge again. With
    4 MB nothing changes: tlbl_rom loads pages of 8 KB when they are needed.
*/

#include "defines.h"

.globl rom_memory

.equ UPPER_LOADED, 0xA0240000 // See the Makefile

// Upper memory from 0x80440000 belongs to the remote and profile builds.
#if defined(SODIUM64_REMOTE) || defined(SODIUM64_PROFILE)
.equ ROM_LIMIT, 0x240000
#else
.equ ROM_LIMIT, 0x400000
#endif

// Behind all other data, so that nothing else moves
.section keep.data.rom_memory, "aw", @progbits
.set noreorder

.align 5
rom_memory: // t8: address of the game in the cartridge. End of memory_init
    lw t0, 0xA4000000 // Memory size, left in DMEM by the boot code
    li t1, 0x800000
    bne t0, t1, rom_end
    nop

#ifndef NO_UPPER
    // Connect the code for the upper memory. The loader left it below the game's place
    lui t0, UPPER_LOADED >> 16
    move t9, ra
    jalr t0
    nop
    move ra, t9
#endif

    // Find the last page of the game that is mapped
    la t0, memory_map
    addiu t1, t0, 0x2000
    move t2, t8
    li t6, 0x10000000
rom_scan:
    lw t3, 0(t0)
    addiu t0, t0, 4
    sltu t4, t3, t6 // Not a ROM page
    bnez t4, 1f
    sltu t4, t2, t3
    beqz t4, 1f
    nop
    move t2, t3
1:  bne t0, t1, rom_scan
    nop
    subu t2, t2, t8
    addiu t2, t2, 0x2000 // Size
    li t3, ROM_LIMIT
    sltu t3, t3, t2
    bnez t3, rom_end
    nop

    // No old line of the data cache may be written over the game
    li t0, 0x80000000
    addiu t1, t0, 0x2000
1:  cache 0x01, 0(t0)
    addiu t0, t0, 16
    bne t0, t1, 1b
    nop

    lui t0, 0xA460 // PI register upper address
    li t1, ROM_BUFFER & 0x1FFFFFFF
    sw t1, 0x0000(t0) // PI_DRAM_ADDR
    sw t8, 0x0004(t0) // PI_CART_ADDR
    addiu t2, t2, -1
    sw t2, 0x000C(t0) // PI_WR_LEN
1:  lw t2, 0x0010(t0) // PI_STATUS
    andi t2, t2, 0x3
    bnez t2, 1b
    nop

    // Turn cartridge addresses into TLB EntryLo0 values
    subu t1, t1, t8
    la t0, memory_map
    addiu t2, t0, 0x2000
rom_map:
    lw t3, 0(t0)
    sltu t4, t3, t6
    bnez t4, 1f
    addu t3, t3, t1
    srl t3, t3, 6
    ori t3, t3, 0x1B // Cache, Valid, Global
    sw t3, 0(t0)
1:  addiu t0, t0, 4
    bne t0, t2, rom_map
    nop

rom_end:
    jr ra
    nop
