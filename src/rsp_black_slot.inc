// Bits 6 and 7 of $2130, 1: black outside of the color window, 2: inside.
draw_bg:
get_offsets:
finish_tile:
decode_tile4:
decode_tile16:
decode_tile256:
    // Another part of the frame needs the backgrounds again
    b overlay_load_main
    move v0, t0

draw_black:
    lbu t0, CGWSEL
    srl a2, t0, 6
    beqz a2, next_layer
    lbu a0, WOBJSEL
    srl a0, a0, 4
    lbu a1, WOBJLOG
    srl a1, a1, 2
    andi a1, a1, 0x3
    jal calc_window_spans
    srl a2, a2, 1

    // Black, or the fixed color where the math adds it to the backdrop: everywhere,
    // or in the same part of the screen
    lbu t0, CGWSEL
    lbu t1, CGADSUB
    li t2, 0xFF
    andi t3, t0, 0x2
    bnez t3, set_color
    srl t3, t0, 4
    andi t3, t3, 0x3
    beqz t3, 1f
    srl t0, t0, 6
    add t0, t0, t3 // 1 and 2 mean outside and inside for black, the opposite for math
    addi t0, t0, -3
    bnez t0, set_color
    nop
1:
    andi t1, t1, 0xA0
    bne t1, 0x20, set_color
    lhu t0, SUB_COLOR
    andi t1, t0, 0x3E // B
    sll t1, t1, 10
    or t2, t2, t1
    andi t1, t0, 0x7C0 // G
    sll t1, t1, 13
    or t2, t2, t1
    andi t1, t0, 0xF800 // R
    sll t1, t1, 16
    or t2, t2, t1
set_color:
    sw t2, RDP_FILL + 20

    lbu s0, WIN_COUNT
    li s1, WIN_BOUNDS
    lw s2, FILLREC_MASK
black_span:
    // Fill from the first to the last pixel of a span
    beqz s0, next_layer
    lw t0, RDP_FILL + 36
    and t0, t0, s2
    lbu t1, 0(s1)
    addi t1, t1, 12
    sll t1, t1, 14
    or t0, t0, t1
    sw t0, RDP_FILL + 36
    lw t0, RDP_FILL + 32
    and t0, t0, s2
    lbu t1, 1(s1)
    addi t1, t1, 13
    sll t1, t1, 14
    or t0, t0, t1
    sw t0, RDP_FILL + 32
    li a0, RDP_FILL
    jal rdp_send
    li a1, RDP_WINDOW
    addi s0, s0, -1
    b black_span
    addi s1, s1, 2

    .org draw_bg - main + 0x3E0
draw_mode7_entry:
    // Mode 7 and the modes 5 and 6 need other versions
    b draw_black
    nop
