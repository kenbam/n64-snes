#!/usr/bin/env python3
"""Compares ENVX, OUTX and ENDX with snes_spc.

registers.py rom EMULAB OUT.sfc             builds the test ROM. EMULAB is a copy of n64-emulab, whose assembler is used
registers.py files MEMORY EVENTS            the same sounds for registers.cpp
registers.py compare STATE.bin SAMPLES.bin [NEAR]
    STATE.bin: the lab's memories at frame 120, SAMPLES.bin: from registers.cpp. A change may come NEAR samples (4) earlier
    or later. MesenCE needs no more than that. The core starts a voice at once and ends it late, so it needs 28.

A program for the audio CPU reads all of them 250 times, 64 samples apart, and changes voices in between."""
import pathlib
import struct
import sys

TICKS, READS = 250, [v * 16 + 8 for v in range(8)] + [v * 16 + 9 for v in range(8)] + [0x7C]
DIRECTORY, START, RESULT = 0x0800, 0x0200, 0x3000


def block(level, end=0, filter_=0):                         # 16 samples of level * 2048
    return bytes([0xB0 | filter_ << 2 | end]) + bytes([(level & 15) * 17] * 8)


SOUNDS = [
    block(5) * 6 + block(5, 3),                             # loops
    block(-6) * 40 + block(-6, 1),                          # ends
    block(6) * 12 + block(-6) * 12 + block(6, 3),           # a slow square, loops
    block(3) * 9 + block(3, 1),                             # ends early
]
# Voice: sound, ADSR1, ADSR2, GAIN, pitch
VOICES = [(0, 0xFF, 0xE0, 0, 0x1000), (1, 0xCE, 0x72, 0, 0x0800), (2, 0, 0, 0x7F, 0x0400), (3, 0, 0, 0x40, 0x1000),
          (0, 0xFA, 0xF1, 0, 0x2000), (2, 0, 0, 0xD8, 0x0300), (1, 0x8F, 0x8E, 0, 0x1800), (0, 0, 0, 0x9C, 0x0700)]
EVENTS = [(0, 0x4C, 0xDF), (20, 0x7C, 0), (40, 0x7C, 0xFF), (60, 0x4C, 0x0A), (80, 0x5C, 0x01), (100, 0x5C, 0), (101, 0x4C, 0x01),
          (110, 0x27, 0x20), (120, 0x7C, 1), (130, 0x5C, 0x50), (150, 0x5C, 0), (160, 0x4C, 0xF8), (175, 0x27, 0xBC), (200, 0x7C, 0), (220, 0x4C, 0x20)]


def setup():
    out = [(0x6C, 0x20), (0x0C, 0x7F), (0x1C, 0x7F), (0x2C, 0), (0x3C, 0), (0x4D, 0), (0x2D, 0), (0x3D, 0), (0x5D, DIRECTORY >> 8), (0x5C, 0), (0x4C, 0)]
    for v, (sound, a1, a2, gain, pitch) in enumerate(VOICES):
        out += [(v * 16 + i, x) for i, x in enumerate((0x40, 0x40, pitch & 255, pitch >> 8, sound, a1, a2, gain))]
    return out


def sounds():
    at, table, data = DIRECTORY + 16, b'', b''
    for s in SOUNDS:
        table += struct.pack('<2H', at, at)
        at, data = at + len(s), data + s
    return table + data


def program():
    def build(at):
        lo = lambda x: [x & 255, x >> 8]
        code, labels = [], {}

        def branch(op, to):
            code.extend([op, (at.get(to, 0) - (START + len(code) + 2)) & 255])

        def label(name):
            labels[name] = START + len(code)
        code += [0x20, 0xCD, 0xEF, 0xBD, 0xCD, 0]           # CLRP; MOV SP,#$EF; MOV X,#0
        label('setup')
        code += [0xF5, *lo(at.get('table', 0)), 0x68, 0xFF]
        branch(0xF0, 'go')
        code += [0xC4, 0xF2, 0x3D, 0xF5, *lo(at.get('table', 0)), 0xC4, 0xF3, 0x3D]
        branch(0x2F, 'setup')
        label('go')                                         # Timer 0 every 64 samples. $10: result, $12: tick, $13: event
        code += [0x8F, 16, 0xFA, 0x8F, 0, 0x10, 0x8F, RESULT >> 8, 0x11, 0x8F, 0, 0x12, 0x8F, 0, 0x13, 0x8F, 1, 0xF1]
        label('wait')
        code += [0xEB, 0xFD]
        branch(0xF0, 'wait')
        code += [0x8D, 0, 0xCD, 0]
        label('read')                                       # Reads come first, then the writes of the tick
        code += [0xF5, *lo(at.get('reads', 0)), 0xC4, 0xF2, 0xE4, 0xF3, 0xD7, 0x10, 0xFC, 0x3D, 0xC8, len(READS)]
        branch(0xD0, 'read')
        code += [0x60, 0xE4, 0x10, 0x88, len(READS), 0xC4, 0x10, 0xE4, 0x11, 0x88, 0, 0xC4, 0x11, 0xF8, 0x13]
        label('event')
        code += [0xF5, *lo(at.get('events', 0)), 0x64, 0x12]
        branch(0xD0, 'done')
        code += [0x3D, 0xF5, *lo(at.get('events', 0)), 0xC4, 0xF2, 0x3D, 0xF5, *lo(at.get('events', 0)), 0xC4, 0xF3, 0x3D, 0xD8, 0x13]
        branch(0x2F, 'event')
        label('done')
        code += [0xAB, 0x12, 0xE4, 0x12, 0x68, TICKS]
        branch(0xD0, 'wait')
        label('stop')
        branch(0x2F, 'stop')
        for name, data in (('table', [x for pair in setup() for x in pair] + [255]), ('reads', READS), ('events', [x for e in EVENTS for x in e] + [255])):
            label(name)
            code += data
        return code, labels
    code, labels = build(build({})[1])
    assert len(code) <= DIRECTORY - START
    return bytes(code).ljust(DIRECTORY - START, b'\0') + sounds()


UPLOAD = """
	LDX #$BBAA
wait_ready:
	CPX $2140
	BNE wait_ready
	LDX #$0200
	STX $2142
	LDA #$01
	STA $2141
	LDA #$CC
	STA $2140
wait_begin:
	CMP $2140
	BNE wait_begin
	LDX #$0000
upload:
	LDA audio_program,X
	STA $2141
	TXA
	STA $2140
wait_byte:
	CMP $2140
	BNE wait_byte
	INX
	CPX #${size:04X}
	BNE upload
	LDX #$0200
	STX $2142
	STZ $2141
	LDA #${last:02X}
	STA $2140
forever:
	JMP forever
"""


def main():
    mode, *args = sys.argv[1:]
    if mode == 'rom':
        sys.dont_write_bytecode = True
        sys.path.insert(0, args[0])
        from emulab import fuzz, testrom
        p = program()
        p += bytes(-len(p) % 16)
        out = [fuzz._SNES_START, fuzz._SNES_PICTURE, UPLOAD.format(size=len(p), last=(len(p) + 1) & 255), fuzz._SNES_END, 'audio_program:']
        out += ['\t.byte ' + ','.join(map(str, p[i:i + 16])) for i in range(0, len(p), 16)]
        pathlib.Path(args[1]).write_bytes(testrom.snes('\n'.join(out), 'SOUND REGISTERS'))
    elif mode == 'files':
        pathlib.Path(args[0]).write_bytes(bytes(DIRECTORY) + sounds())
        pathlib.Path(args[1]).write_bytes(bytes(x for r, v in setup() for x in (255, r, v)) + bytes(x for e in EVENTS for x in e))
    else:
        compare(*args)


def compare(state, samples, near=4):
    data, i = pathlib.Path(state).read_bytes(), 0
    while i < len(data):
        kind, size = struct.unpack_from('<2I', data, i)
        if kind == 6:
            audio = data[i + 8:i + 8 + size]
        i += 8 + size
    want = pathlib.Path(samples).read_bytes()
    near = int(near)
    first = [min(t for t, reg, x in EVENTS if reg == 0x4C and x >> v & 1) for v in range(8)]
    for part, name, allowed in ((range(8), 'ENVX', 1), (range(8, 16), 'OUTX', 2), ((16,), 'ENDX', 0)):
        wrong, zero, stopped = [], 0, 0
        for tick in range(1, TICKS):                        # The reads of a tick come before its writes
            for r in part:
                at = tick * 64 + (r * 29 + 12) // 32  # One read takes 29 cycles of 32 per sample
                have = audio[RESULT + tick * 17 + r]
                around = [want[s * 17 + r] for s in range(max(0, at - near), min(TICKS * 64, at + near))]
                zero += not have
                if name == 'OUTX':
                    have, around = (have ^ 128) - 128, [(x ^ 128) - 128 for x in around]
                ok = have in around if not allowed else min(around) - allowed <= have <= max(around) + allowed
                if name == 'ENDX' and not ok:               # Each bit for itself
                    bits = [b for b in range(8) if tick > first[b] and all((x ^ have) >> b & 1 for x in around)]
                    silent = [b for b in bits if not have >> b & 1 and not want[at * 17 + b]]
                    ok, stopped = bits == silent, stopped + bool(silent)
                if not ok:
                    wrong.append((tick, r, have, min(around), max(around)))
        print(f'{name}: {len(wrong)} of {(TICKS - 1) * len(part)} reads differ, {zero} are 0' + (f', {stopped} only lack voices that are silent' if stopped else ''))
        for tick, r, have, low, high in wrong[:12]:
            print(f'    tick {tick} ' + (f'voice {r % 8}: ' if r < 16 else '') + f'{have}, snes_spc {low} to {high}')


if __name__ == '__main__':
    main()
