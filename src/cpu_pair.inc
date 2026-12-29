// SPDX-License-Identifier: GPL-3.0-or-later
.set push
.set noreorder

// A taken BMI -4 can revisit an 8-bit LDA dp. Execute complete
// iterations only within the next APU and PPU deadlines. Restrict the
// loop to a single ROM page and the bank zero WRAM mirror. The effective
// address, code and condition are stable until an event. Keep every
// opcode, operand and WRAM read, and every accumulator store.
.globl cpu_try_negative_poll
cpu_try_negative_poll:
    // At the second opcode, check APU before fetch, PPU after fetch.
    // The first opcode necessarily fits too. No speculative data access.
    // t2 is negative: the cycles from the start of LDA to the opcode of BMI.
    FAST_ROM 4
    li t2,-3*RAM_CYCLE
#if INTERNAL_CYCLE
    srl t1,s8,16 // Direct page penalty
    subu t2,t2,t1
#endif
    move s1,t2
    addu t2,s5,t2
    ble t2,s3,negative_poll_exit
    FAST_ROM -2
    slti t2,t2,RAM_CYCLE+1
    andi t1,s4,0x120
    xori t1,t1,0x20 // Native 8-bit accumulator only.
    or t1,t1,t2
    bnez t1,negative_poll_exit
    srl t1,s7,16
    andi t1,t1,0xff60 // Banks 00-1F,80-9F. Excludes LoROM DSP-1 I/O.
    bnez t1,negative_poll_exit
    andi t1,s7,0x8000
    beqz t1,negative_poll_exit
    andi t1,s7,0x1fff
    sltiu t1,t1,0x1ffc // Both instructions and post-branch PC on the same ROM page.
    beqz t1,negative_poll_exit
    nop
    lbu t1,0(s7)
    xori t1,t1,0xa5
    bnez t1,negative_poll_exit
    nop
    lbu t1,1(s7)
    addu t1,s8,t1
    andi t1,t1,0xffff
    sltiu t2,t1,0x2000 // Bank 0 WRAM mirror. No I/O or SRAM.
    beqz t2,negative_poll_exit
    nop
    lbu t2,0(t1)
    sltiu t3,t2,128
    bnez t3,negative_poll_exit
    nop
    // N is already set. Replace the low accumulator byte, clear Z.
    move a0,t2
    move s0,t1
    andi s4,s4,0xfffd
    // t3: one more iteration fits while s5 is above this. s1: cycles of an iteration, negative
    move t3,s3
    FAST_ROM -2
    slti t2,s3,RAM_CYCLE
    beqz t2,1f
    subu t3,t3,s1
    FAST_ROM -2
    li t3,RAM_CYCLE
    subu t3,t3,s1
1:
    FAST_ROM 4
    addiu s1,s1,-2*RAM_CYCLE-INTERNAL_CYCLE
    b negative_poll_loop
    subu t3,t3,s1
negative_poll_next:
    lbu t1,0(s7)
    lbu t2,1(s7)
    lbu a0,0(s0)
negative_poll_loop:
    sb a0,accumulator+1
    lbu t1,2(s7)
    lb v0,3(s7)
    bgt s5,t3,negative_poll_next
    addu s5,s5,s1
negative_poll_exit:
    j cpu_execute
    nop
.set pop
