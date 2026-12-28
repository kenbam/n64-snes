#!/usr/bin/env python3
"""endless_rom.py ROM [NUMBER]: a SNES program that starts Cx4 programs which never end, or return without a call.

The core has to stop each of them. The screen is green when all are done, and otherwise shows red
with the number of the one that hangs as its brightness, in steps of 4.
With NUMBER, from 0, only that program runs."""
import struct
import sys

STOP, NOP, RETURN, SKIP = 0xFC00, 0, 0x3C00, 0x2400


def jump(to): return 0x0800 | to
def call(to): return 0x2800 | to
def page(to): return 0x7C00 | to


FAR = 0x200
programs = [  # The pages that belong together: number, instructions. The first one is started
    [(0, [STOP])],
    [(1, [jump(0)])],
    [(2, [page(3), jump(0) | FAR]), (3, [page(2), jump(0) | FAR])],
    [(4, [NOP] * 256)],                                             # Over the end of the page
    [(5, [jump(254)] + [STOP] * 253 + [SKIP, STOP])],               # Skips from the end of the page to its start
    [(6, [RETURN])],
    [(7, [w for i in range(16) for w in (call(2 * i + 2), RETURN)] + [RETURN])],  # Fills the stack, then only returns
]

if len(sys.argv) > 2:
    programs = [programs[int(sys.argv[2])]]

code = bytearray((0x78, 0x18, 0xFB, 0xE2, 0x20, 0xC2, 0x10, 0x9C, 0x00, 0x42))


def register(address, value):
    code.extend((0xA9, value, 0x8D, address & 255, address >> 8))


def screen(color):
    register(0x2100, 0x80)
    register(0x2121, 0)
    register(0x2122, color & 255)
    register(0x2122, color >> 8)
    register(0x2100, 0x0F)


for a in (0x212C, 0x212D, 0x2130, 0x2131, 0x2105, 0x2106, 0x420C):
    register(a, 0)
register(0x7F49, 0x00)
register(0x7F4A, 0x80)
register(0x7F4B, 0x02)
cartridge = bytearray(struct.pack('<H', STOP) * 0x10000)
for i, program in enumerate(programs):
    screen(4 * (i + 1))
    register(0x7F4D, program[0][0])
    register(0x7F4E, 0)
    register(0x7F4F, 0)
    for number, words in program:
        at = 0x10000 + number * 512
        cartridge[at:at + len(words) * 2] = struct.pack(f'<{len(words)}H', *words)
screen(0x03E0)
code.extend((0x80, 0xFE))

cartridge[:len(code)] = code
cartridge[0x7FBF] = 0x10
cartridge[0x7FC0:0x7FD5] = b'CX4 ENDLESS          '
cartridge[0x7FD5:0x7FDA] = bytes((0x20, 0xF3, 7, 0, 1))
cartridge[0x7FFC:0x7FFE] = b'\0\x80'
cartridge[0x7FDC:0x7FE0] = b'\xFF\xFF\0\0'
total = sum(cartridge) & 0xFFFF
cartridge[0x7FDC:0x7FE0] = struct.pack('<2H', total ^ 0xFFFF, total)
open(sys.argv[1], 'wb').write(cartridge)
