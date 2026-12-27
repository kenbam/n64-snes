#!/usr/bin/env python3
"""scene.py EMULAB OUT.sfc: a test ROM whose steps load the RSP and the RDP in known ways.

EMULAB is a copy of n64-emulab, whose assembler builds the ROM. Every step lasts 24 frames, and all of them repeat.
Tiles, maps and colors are random numbers, no game's data."""
import pathlib
import random
import struct
import sys

FRAMES = 24
STEPS = [   # mode, layers, maps of BG1 to BG4, tiles of BG1/2, tiles of BG3/4, sprites of 16x16
    (1, 0x17, 0x40, 0x44, 0x48, 0x4C, 0x00, 0x11, 8),       # Super Mario World's counts: 1400 tiles, 1080 loads, 32 sprite tiles
    (0, 0x0F, 0x50, 0x54, 0x58, 0x5C, 0x11, 0x11, 0),       # Four full layers of 128 tiles
    (0, 0x0F, 0x60, 0x60, 0x60, 0x60, 0x11, 0x11, 0),       # Four full layers of one tile: rectangles without loads
    (1, 0x17, 0x40, 0x44, 0x48, 0x4C, 0x00, 0x11, 112),     # The first step with 448 sprite tiles
    (1, 0x01, 0x50, 0x54, 0x58, 0x5C, 0x00, 0x11, 0),       # One full layer
    (1, 0x00, 0x50, 0x54, 0x58, 0x5C, 0x00, 0x11, 0),       # Nothing but the backdrop
    (1, 0x07, 0x50, 0x54, 0x58, 0x5C, 0x00, 0x11, 0),       # Three full layers
]
SETUP = """
	STZ $2116
	STZ $2117
	LDA #$01
	STA $4300
	LDA #$18
	STA $4301
	LDA #$01
	JSR copy
	LDA #$02
	JSR copy
	STZ $2121
	LDX #$0000
fill_palette:
	LDA random_data,X
	STA $2122
	INX
	CPX #$0200
	BNE fill_palette
	LDA #$01
	STA $2101
"""
COPY = """
copy:
	STA $4304
	LDX #$8000
	STX $4302
	STX $4305
	LDA #$01
	STA $420B
	RTS
"""
SPRITES = """
	LDX #$0000
	STX $2102
	LDX #${:04X}
	STX $4312
	LDX #$0220
	STX $4315
	STZ $4310
	LDA #$04
	STA $4311
	LDA #$03
	STA $4314
	LDA #$02
	STA $420B
	LDA #$0F
	STA $2100
"""

r = random.Random(1)


def video_memory():
    v = [0] * 0x8000
    for tile in range(1, 256):                              # 16 colors. No pixel is transparent
        for y in range(8):
            v[tile * 16 + y] = r.randrange(0x10000) | 0xFF
            v[tile * 16 + 8 + y] = r.randrange(0x10000)
    for tile in range(1, 256):                              # 4 colors
        for y in range(8):
            v[0x1000 + tile * 8 + y] = r.randrange(0x10000) | 0xFF
    for i in range(0x2000, 0x4000):                         # Sprites
        v[i] = r.randrange(0x10000)

    def fill(at, share, repeat):
        last = 0
        for i in range(0x400):
            if r.random() < share:
                if not last or r.random() >= repeat:
                    last = r.randrange(1, 129)
                    last |= last % 8 << 10              # The core keeps one palette of each tile
                v[at + i] = last
    fill(0x4000, .42, .1)                                   # The level
    fill(0x4400, 1, .3)                                     # The sky behind it
    fill(0x4800, .05, 0)                                    # The status line
    for at in (0x5000, 0x5400, 0x5800, 0x5C00):
        fill(at, 1, 0)
    v[0x6000:0x6400] = [5] * 0x400
    return struct.pack('<32768H', *v)


def sprites(n):
    oam = b''                                               # 16 in a row, as a line shows no more than 34 tiles
    for i in range(128):
        tile = r.randrange(0, 256) & 0xEE
        oam += bytes([i % 16 * 15 + 4, i // 16 * 27 + 4 if i < n else 240, tile, 0x30 | tile & 0xE])
    return oam + b'\xAA' * 32


def main():
    sys.dont_write_bytecode = True
    sys.path.insert(0, sys.argv[1])
    from emulab import fuzz, testrom
    store = lambda register, value: f'\tLDA #${value:02X}\n\tSTA ${register:04X}'
    out = [fuzz._SNES_START, SETUP, fuzz._SNES_PICTURE, 'again:']
    for n, (mode, layers, *maps, low, high, _) in enumerate(STEPS):
        out += ['\tWAI', store(0x2100, 0x8F), store(0x2105, mode), store(0x212C, layers), store(0x210B, low), store(0x210C, high)]
        out += [store(0x2107 + i, m) for i, m in enumerate(maps)] + [SPRITES.format(0x8000 + n * 544)]
        for frame in range(FRAMES - 1):
            out += ['\tWAI', store(0x210D, 2 * frame), '\tSTZ $210D', store(0x210F, frame), '\tSTZ $210F']
    data = [r.randrange(256) for _ in range(512)]
    out += ['\tJMP again', COPY, fuzz._SNES_END, 'random_data:']
    out += ['\t.byte ' + ','.join(map(str, data[i:i + 32])) for i in range(0, 512, 32)]
    banks = video_memory() + b''.join(sprites(s[-1]) for s in STEPS)
    pathlib.Path(sys.argv[2]).write_bytes(testrom.snes('\n'.join(out), 'DRAWING LOAD', banks=banks))


main()
