#!/usr/bin/env python3
"""mosaic_rom.py ROM SCRIPT [SEED] [sprites] [lines] [mode7] [math]: a SNES program with random pictures, each first without and then with mosaic.

Every picture stays for four frames. SCRIPT gets the lines that keep one of each for n64-emulab. With the word sprites,
sprites lie between the layers. With mode7, all pictures are in Mode 7. With math, they
have color math. With lines, HDMA changes $2106 within the picture."""
import random
import struct
import sys

PICTURES, REGISTERS = 128, 40
rom, script = sys.argv[1:3]
seed = int(sys.argv[3]) if len(sys.argv) > 3 else 1
r = random.Random(seed)

code, places, jumps = bytearray(), {}, []


def put(*b):
    code.extend(b)


def register(address, value):
    put(0xA9, value, 0x8D, address & 255, address >> 8)


def branch(op, name):
    put(op, 0)
    jumps.append((len(code) - 1, name))


def dma(target, mode, bank, address, size):
    for i, value in enumerate((mode, target, address & 255, address >> 8, bank, size & 255, size >> 8)):
        register(0x4300 + i, value)
    register(0x420B, 1)


put(0x78, 0x18, 0xFB, 0xC2, 0x10, 0xE2, 0x20, 0xA2, 0xFF, 0x1F, 0x9A, 0x9C, 0x00, 0x42)
register(0x2100, 0x80)
for a in (0x2123, 0x2124, 0x2125, 0x212A, 0x212B, 0x212E, 0x212F, 0x2130, 0x2131, 0x2133, 0x2101, 0x420C, 0x2106):
    register(a, 0)
register(0x2115, 0x80)
put(0x9C, 0x16, 0x21, 0x9C, 0x17, 0x21)
dma(0x18, 1, 1, 0x8000, 0x8000)
dma(0x18, 1, 2, 0x8000, 0x8000)
put(0x9C, 0x21, 0x21)
dma(0x22, 0, 0, 0xF800, 0x200)
put(0x9C, 0x02, 0x21, 0x9C, 0x03, 0x21)
dma(0x04, 0, 0, 0xFA00, 0x220)
put(0x64, 0, 0x64, 1, 0x64, 2, 0x64, 3)
for i, value in enumerate((0x00, 0x06, 0x00, 0xFD, 0x00)):
    register(0x4310 + i, value)
places['frame'] = len(code)
put(0xAD, 0x12, 0x42)
branch(0x30, 'frame')
places['blank'] = len(code)
put(0xAD, 0x12, 0x42)
branch(0x10, 'blank')
# Registers of picture (frame / 4) % PICTURES: X = that * 2 * REGISTERS
put(0xC2, 0x20, 0xA5, 0, 0x4A, 0x4A, 0x29, PICTURES - 1, 0, 0x0A, 0x0A, 0x0A, 0x0A, 0x85, 2, 0x0A, 0x0A, 0x65, 2, 0xAA, 0xE2, 0x20)
put(0xA9, REGISTERS, 0x85, 4)
places['register'] = len(code)
put(0xA9, 0, 0xEB, 0xBD, 0x00, 0x90, 0xA8, 0xE8, 0xBD, 0x00, 0x90, 0xE8, 0x99, 0x00, 0x21, 0xC6, 4)
branch(0xD0, 'register')
register(0x420C, 2 if 'lines' in sys.argv else 0)
put(0xC2, 0x20, 0xE6, 0, 0xE2, 0x20)
branch(0x80, 'frame')
for at, name in jumps:
    code[at] = (places[name] - at - 1) & 255
    assert -128 <= places[name] - at - 1 < 128, name

bank = bytearray(b'\xEA' * 0x8000)
assert len(code) < 0x1000
bank[:len(code)] = code
notes = []
for p in range(PICTURES):
    if p % 2 == 0:
        mode, large = r.choice((0, 1, 1, 9, 3)), r.getrandbits(4) << 4
        layers = r.choice((15, 15, 1, 2, 4, 8, 3, 7))
        w = [(0x05, mode | large)]
        w += [(0x07 + i, r.randrange(16) * 4 | r.getrandbits(2)) for i in range(4)]
        w += [(0x0B, r.getrandbits(8) & 0x77), (0x0C, r.getrandbits(8) & 0x77)]
        w += [(a, r.getrandbits(8) if i == 0 else r.getrandbits(2)) for a in range(0x0D, 0x15) for i in range(2)]
        window = r.random() < .25
        w += [(0x23, r.getrandbits(8) if window else 0), (0x24, r.getrandbits(8) if window else 0)]
        w += [(a, r.getrandbits(8)) for a in (0x26, 0x27, 0x28, 0x29, 0x2A)]
        w += [(0x2C, layers | (16 if 'sprites' in sys.argv else 0)), (0x2E, 15 if window else 0)]
        if 'mode7' in sys.argv:
            mode, large, layers, window = 7, 0, 1, False
            select = r.choice((0, 0x80, 0xC0)) | r.getrandbits(2)
            size = r.choice((0x60, 0x100, 0x180, 0x400))
            matrix = [r.randrange(-size, size) for _ in range(4)]
            if r.random() < .5:
                matrix[1] = matrix[2] = 0
            values = [r.randrange(-1024, 2048), r.randrange(-1024, 2048), *matrix, r.randrange(1024), r.randrange(1024)]
            w = [(0x05, 7), (0x1A, select), (0x23, 0), (0x24, 0), (0x2C, 1 | (16 if 'sprites' in sys.argv else 0)), (0x2E, 0)]
            for a, v in zip((0x0D, 0x0E, 0x1B, 0x1C, 0x1D, 0x1E, 0x1F, 0x20), values):
                w += [(a, v & 255), (a, v >> 8 & 255)]
        if 'math' in sys.argv:
            w += [(0x2D, r.getrandbits(4)), (0x30, r.choice((0, 2, 2))), (0x31, r.getrandbits(8) | 1 << r.randrange(6))]
            w += [(0x32, color << 5 | r.getrandbits(5)) for color in (1, 2, 4)]
        assert len(w) < REGISTERS - 1  # The rest switches the picture on
        w += [(0x00, 0x0F)] * (REGISTERS - 1 - len(w))
        squares, value = 0, 0
    else:
        squares = p // 2 % 16
        value = squares << 4 | r.choice((15, 15, layers, r.getrandbits(4)))
    row = w + [(0x06, value)]
    assert len(row) == REGISTERS
    for i, (a, v) in enumerate(row):
        at = 0x1000 + (p * REGISTERS + i) * 2
        bank[at:at + 2] = bytes((a, v))
    notes.append(f"# {p * 4 + 5}: mode {mode} large {large >> 4:x} layers {layers:x} windows {int(window)}" + (f' select {select:02x} ' + ' '.join(map(str, values)) if mode == 7 else '') + f" $2106 {value:02x}")
for i in range(256):
    bank[0x7800 + 2 * i:0x7802 + 2 * i] = struct.pack('<H', r.getrandbits(15))
bank[0x7A00:0x7C20] = bytes(r.getrandbits(8) for _ in range(0x220))
# Few sprites, so that no line has more than the SNES can draw
for i in range(24, 128):
    bank[0x7A01 + 4 * i] = 0xF0
line, table = 0, bytearray()
while line < 224:
    n = r.randrange(20, 60)
    table += bytes((n, r.randrange(1, 16) << 4 | r.choice((15, 15, r.randrange(1, 16)))))
    line += n
bank[0x7D00:0x7D00 + len(table) + 1] = table + b'\0'
bank[0x7FC0:0x7FD5] = b'MOSAIC TEST          '
bank[0x7FD5:0x7FDA] = bytes((0x20, 0, 7, 0, 1))
bank[0x7FFC:0x7FFE] = b'\0\x80'
bank[0x7FDC:0x7FE0] = b'\xFF\xFF\0\0'
# Half of the tiles have empty pixels, so that the layers behind can be seen
video = bytearray(r.getrandbits(8) & (r.getrandbits(8) if i & 64 else 255) for i in range(0x10000))
data = bank + video + bytes(0x8000)
total = sum(data) & 0xFFFF
data[0x7FDC:0x7FE0] = struct.pack('<2H', total ^ 0xFFFF, total)
open(rom, 'wb').write(data)
with open(script, 'w', newline='\n') as f:
    f.write(f'end {PICTURES * 4 + 12}\n' + '\n'.join(notes) + '\n' + ''.join(f'frame {p * 4 + 5} picture\n' for p in range(PICTURES)))
