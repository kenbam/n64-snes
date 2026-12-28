#!/usr/bin/env python3
"""Check when the linked core uses color math: test_needed.py SODIUM64_ELF

A sub screen added to a black backdrop is left to the usual renderer, see behind() in src/math/color_math.c. Every
condition of that is broken once here, and color math has to come on each time.
"""
import struct
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parents[2] / 'scripts'))
from linked_cpu_regression import CPU, load_elf

SECTIONS = 0x802F0000
MATH, SCREEN = 1, 2

# The registers of Super Mario World in a level: BG2 on the sub screen, and a color window over the whole line
USUAL = dict(bg_windows=(0, 0), sub_windows=0, backdrop=0, fixed=0x1234, window=(0, 255, 0, 0), obj_windows=0x20, obj_logic=0, select=0x12, math=0x20,
             sub=0x02, main=0x15, mode=1, status=0)

CIRCLE = dict(window=(40, 200, 0, 0), bg_windows=(0, 0x30), sub_windows=0x02)

CASES = [
    # What changes, needed parts
    ('nothing changed', {}, 0),
    ('no color window', dict(select=0x02, obj_windows=0), 0),
    ('no color window, though its edges are set', dict(select=0x02, obj_windows=0, window=(20, 99, 5, 7)), 0),
    ('another fixed color', dict(fixed=0xFFFE), 0),
    ('a layer takes part that is not on the main screen', dict(math=0x22), 0),
    ('screen off', dict(status=0x80, math=0x21), 0),
    ('BG1 takes part', dict(math=0x21), MATH | SCREEN),
    ('BG3 takes part', dict(math=0x24), MATH | SCREEN),
    ('the sprites take part', dict(math=0x30), MATH | SCREEN),
    ('halved', dict(math=0x60), MATH | SCREEN),
    ('subtracted', dict(math=0xA0), MATH | SCREEN),
    ('color 0 is not black', dict(backdrop=0x0002), MATH | SCREEN),
    ('main screen black outside of the window', dict(select=0x52), MATH | SCREEN),
    ('main screen black inside of the window', dict(select=0x92), MATH | SCREEN),
    ('main screen black everywhere', dict(select=0xD2), MATH | SCREEN),
    ('the window begins at pixel 1', dict(window=(1, 255, 0, 0)), MATH | SCREEN),
    ('the window ends at pixel 254', dict(window=(0, 254, 0, 0)), MATH | SCREEN),
    ('the window is empty', dict(window=(1, 0, 0, 0)), MATH | SCREEN),
    ('added outside of the window only', dict(select=0x22), MATH | SCREEN),
    # Opening circle: the layers of the sub screen are hidden outside of the color window
    ('the circle', CIRCLE, 0),
    ('the circle, an empty line', CIRCLE | dict(window=(1, 0, 0, 0)), 0),
    ('the circle with the second window', CIRCLE | dict(obj_windows=0x80, bg_windows=(0, 0xC0), window=(0, 0, 40, 200)), 0),
    ('the circle turned around', CIRCLE | dict(select=0x22, bg_windows=(0, 0x20)), 0),
    ('BG2 and the sprites in the circle', CIRCLE | dict(sub=0x12, sub_windows=0x12, obj_windows=0x23), 0),
    ('BG4 in the circle', CIRCLE | dict(sub=0x08, sub_windows=0x08, bg_windows=(0x30, 0)), 0),
    ('BG2 is not hidden', CIRCLE | dict(sub_windows=0), MATH | SCREEN),
    ('BG2 is hidden inside', CIRCLE | dict(bg_windows=(0, 0x20)), MATH | SCREEN),
    ('BG2 is hidden by the other window', CIRCLE | dict(bg_windows=(0, 0xC0)), MATH | SCREEN),
    ('BG2 is hidden by both windows', CIRCLE | dict(bg_windows=(0, 0xB0)), MATH | SCREEN),
    ('the sprites are not hidden', CIRCLE | dict(sub=0x12, sub_windows=0x12), MATH | SCREEN),
    ('BG4 is hidden inside', CIRCLE | dict(sub=0x08, sub_windows=0x08, bg_windows=(0x20, 0)), MATH | SCREEN),
    ('math outside, BG2 hidden outside', CIRCLE | dict(select=0x22), MATH | SCREEN),
    ('the circle, halved', CIRCLE | dict(math=0x60), MATH | SCREEN),
    ('the circle, color 0 is not black', CIRCLE | dict(backdrop=0x0002), MATH | SCREEN),
    ('the second window cuts into the first', dict(obj_windows=0xA0, obj_logic=8, window=(0, 255, 9, 9)), MATH | SCREEN),
]


# Only the backdrop takes part, with the fixed color: what changes, and the color that the usual renderer shows then
FIXED = dict(select=0, sub=0, fixed=10 << 11 | 20 << 6 | 3 << 1, backdrop=4 << 11 | 15 << 6 | 9 << 1, math=0x2C, main=1)
COLORS = [
    ('added', {}, (14, 31, 12)),
    ('added, with an empty sub screen', dict(select=2), (14, 31, 12)),
    ('added and halved', dict(math=0x6C), (7, 17, 6)),
    ('not halved with an empty sub screen', dict(math=0x6C, select=2), (14, 31, 12)),
    ('halved with a black fixed color', dict(math=0x6C, fixed=0), (2, 7, 4)),
    ('subtracted', dict(math=0xAC), (0, 0, 6)),
    ('subtracted and halved', dict(math=0xEC), (0, 0, 3)),
    ('subtracted to black', dict(math=0xAC, fixed=0xFFFE), None),
    ('black backdrop', dict(backdrop=0), (10, 20, 3)),
    ('the backdrop takes no part', dict(math=0x0C), (10, 20, 3)),
]


def section(end, **changes):
    s = USUAL | changes
    b = bytearray(64)
    struct.pack_into('>HH', b, 38, s['fixed'], s['backdrop'])
    b[36:38] = bytes(s['bg_windows'])
    b[46:50] = bytes(s['window'])
    b[59] = s['sub_windows']
    b[52], b[54], b[55], b[56], b[57], b[58] = (s[k] for k in ('obj_windows', 'obj_logic', 'select', 'math', 'sub', 'main'))
    b[61], b[62], b[63] = s['mode'], s['status'], end
    return bytes(b)


def look(cpu, symbols, sections):
    """What the core finds in a frame with these sections"""
    for i, byte in enumerate(b''.join(sections)):
        cpu.write(SECTIONS + i, byte, 1)
    cpu.write(symbols['sect_queues'], SECTIONS)
    cpu.write(symbols['hcomp_cgram_event_count'], 0, 2)
    cpu.write(symbols['hcomp_cgram_event_overflow'], 0, 1)
    cpu.pattern()
    cpu.regs[4], cpu.regs[5] = 0, sections[-1][63]
    cpu.execute(symbols['math_look'])
    return cpu.read(symbols['math_frame'])


def main(path):
    memory, symbols = load_elf(path)
    if 'math_look' not in symbols:
        print('This build has no color math')
        return
    cpu, usual = CPU(memory), section(100)
    for name, changes, expected in CASES:
        # Alone, and in the middle of a frame that otherwise needs nothing: the answer of the line before must not stay
        broken = section(150, **changes)
        for frame in ([broken], [usual, broken], [usual, broken, section(224)]):
            found = look(cpu, symbols, frame)
            assert found == expected, f'{name}, {len(frame)} sections: {found}, expected {expected}'
        assert look(cpu, symbols, [usual]) == 0, f'{name}: still on in the next frame'
    for name, changes, color in COLORS:
        assert look(cpu, symbols, [usual, section(224, **FIXED | changes)]) == 0, name
        found = cpu.read(SECTIONS + 64 + 38, 2)
        expected = color[0] << 11 | color[1] << 6 | color[2] << 1 if color else 1
        assert found == expected, f'{name}: {found:04x}, expected {expected:04x}'
        assert cpu.read(SECTIONS + 38, 2) == USUAL['fixed'], f'{name}: changed another section'
    print(f'{len(CASES)} cases and {len(COLORS)} colors right')


main(sys.argv[1])
