#!/usr/bin/env python3
# Part of n64-snes. GNU GPL version 3 or later.
"""save_rom.py OUT.smc [PAUSE [EVERY [FINE [SHOW]]]]: a SNES program that saves 8 KB again and again.

Every byte of a save is its number, so a save that is not whole is easy to see. PAUSE pictures pass
in the middle of each save, EVERY pictures between two saves. FINE moves everything by a fraction of
a picture. The number of the newest save is in work RAM at 0, the pictures since the start at 2.

With SHOW 1 the screen is blue while it saves. A save memory that is not full of FF was written before
a reset: two seconds of green if that save is whole and red if not, then it goes on saving.
With SHOW 2 every picture has color math on a layer."""
import struct
import sys


def program(pause, every, fine, show):
    code, labels, jumps = bytearray(), {}, []

    def put(*b): code.extend(b)
    def label(n): labels[n] = len(code)
    def branch(op, n): put(op, 0); jumps.append((len(code) - 1, n, 1))
    def call(n): put(0x20, 0, 0); jumps.append((len(code) - 2, n, 2))

    def wait(n):  # n pictures
        if n:
            put(0xA0, n & 255, n >> 8)       # LDY #n
            call('pictures')

    def color(c):  # of the whole screen
        put(0x9C, 0x21, 0x21)                # STZ $2121
        for b in (c & 255, c >> 8):
            put(0xA9, b, 0x8D, 0x22, 0x21)   # LDA #b, STA $2122
        put(0xA9, 0x0F, 0x8D, 0x00, 0x21)    # LDA #$0F, STA $2100

    put(0x78, 0x18, 0xFB, 0xC2, 0x10)        # SEI, CLC, XCE, REP #$10: A 8 bits, X and Y 16
    put(0xA2, 0xFF, 0x1F, 0x9A)              # LDX #$1FFF, TXS
    put(0x9C, 0x00, 0x42)                    # STZ $4200
    put(0x64, 0, 0x64, 2, 0x64, 3)           # STZ 0, 2, 3
    if show == 2:
        for value, register in ((0x0F, 0x00), (0x00, 0x05), (0x01, 0x2C), (0x21, 0x31), (0xE1, 0x32)):
            put(0xA9, value, 0x8D, register, 0x21)
    if show == 1:
        put(0x9C, 0x05, 0x21, 0x9C, 0x2C, 0x21)  # STZ $2105, STZ $212C: the backdrop only
        put(0xAF, 0x00, 0x00, 0x70)          # LDA $700000
        put(0x85, 0)                         # STA 0
        put(0xC9, 0xFF)                      # CMP #$FF
        branch(0xF0, 'new')                  # BEQ
        put(0xA2, 0, 0)                      # LDX #0
        label('compare')
        put(0xDF, 0x00, 0x00, 0x70)          # CMP $700000,X
        branch(0xD0, 'torn')                 # BNE
        put(0xE8, 0xE0, 0x00, 0x20)          # INX, CPX #$2000
        branch(0xD0, 'compare')              # BNE
        color(0x03E0)
        branch(0x80, 'seen')                 # BRA
        label('torn')
        color(0x001F)
        label('seen')
        wait(120)
        branch(0x80, 'go')                   # BRA
        label('new')
        put(0x64, 0)                         # STZ 0
        label('go')
        color(0x7C00)
    wait(30)
    put(0xA2, fine & 255, fine >> 8)         # LDX #fine
    label('fine')
    put(0xCA)                                # DEX
    branch(0x10, 'fine')                     # BPL
    label('save')
    put(0xE6, 0)                             # INC 0
    if show == 1:
        put(0xA5, 0, 0xC9, 0xFF)             # LDA 0, CMP #$FF: never a number
        branch(0xD0, 'number')               # BNE
        put(0xA9, 1, 0x85, 0)                # LDA #1, STA 0
        label('number')
    put(0xA2, 0, 0)                          # LDX #0
    for half in (0x1000, 0x2000):
        label(half)
        put(0xA5, 0)                         # LDA 0
        put(0x9F, 0x00, 0x00, 0x70)          # STA $700000,X
        put(0xE8)                            # INX
        put(0xE0, half & 255, half >> 8)     # CPX #half
        branch(0xD0, half)                   # BNE
        if half == 0x1000:
            wait(pause)
    wait(every)
    branch(0x80, 'save')                     # BRA
    label('pictures')
    put(0xAD, 0x12, 0x42)                    # LDA $4212
    branch(0x30, 'pictures')                 # BMI: until the vertical blank ends
    label('blank')
    put(0xAD, 0x12, 0x42)
    branch(0x10, 'blank')                    # BPL: until it begins
    put(0xE6, 2)                             # INC 2
    put(0x88)                                # DEY
    branch(0xD0, 'pictures')                 # BNE
    put(0x60)                                # RTS
    for at, n, size in jumps:
        if size == 1:
            d = labels[n] - at - 1
            assert -128 <= d < 128
            code[at] = d & 255
        else:
            code[at:at + 2] = struct.pack('<H', 0x8000 + labels[n])
    return code


def rom(pause=0, every=90, fine=0, show=0):
    d = bytearray(b'\xEA' * 0x8000)
    c = program(pause, every, fine, show)
    d[:len(c)] = c
    d[0x7FC0:0x8000] = bytes(64)
    d[0x7FC0:0x7FD5] = b'SAVE TEST            '
    d[0x7FD5:0x7FDA] = bytes((0x20, 0x02, 5, 3, 1))  # LoROM, RAM and battery, 32 KB, 8 KB of RAM
    d[0x7FFC:0x7FFE] = b'\x00\x80'
    d[0x7FDC:0x7FDE] = b'\xFF\xFF'
    s = sum(d) & 0xFFFF
    d[0x7FDC:0x7FE0] = struct.pack('<2H', s ^ 0xFFFF, s)
    return bytes(d)


if __name__ == '__main__':
    open(sys.argv[1], 'wb').write(rom(*map(int, sys.argv[2:])))
