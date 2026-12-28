#!/usr/bin/env python3
"""Check when the linked core hides the sub screen: test_sub_screen.py SODIUM64_ELF

Writes random values to the registers that decide it, in a random order, and compares the $212D that the next section
would get with the rule. A changed value also has to begin a new section.
"""
import random
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parents[2] / 'scripts'))
from linked_cpu_regression import CPU, load_elf

SUB, SELECT, MATH, MAIN, MODE, SETINI = NAMES = 'sub_ts', 'sub_cgwsel', 'sub_cgadsub', 'sub_tm', 'sub_bgmode', 'sub_setini'


def expected(r):
    if r[MODE] & 7 in (5, 6) or r[SETINI] & 8:  # Both screens are shown side by side
        return r[SUB]
    takes_part = r[SELECT] & 2 and r[SELECT] & 0x30 != 0x30 and r[MATH] & (0x20 | r[MAIN] & 0x1F)
    return r[SUB] if takes_part else 0


def main(path):
    memory, symbols = load_elf(path)
    if 'sub_screen' not in symbols:
        print('This build has no color math')
        return
    cpu, rng, now, hidden = CPU(memory), random.Random(1), dict.fromkeys(NAMES, 0), 0
    places = {'write_cgwsel': SELECT, 'write_tm': MAIN, 'write_bgmode': MODE, 'hook_cgadsub': MATH}
    before = [cpu.read(symbols[p]) for p in places]
    for value in 0, 0xE0, 0x13:  # Only layers on the sub screen connect the other handlers
        assert [cpu.read(symbols[p]) for p in places] == before
        cpu.pattern()
        cpu.regs[5] = now[SUB] = value
        cpu.execute(symbols[SUB])
        assert cpu.read(symbols['ts'], 1) == 0
    for p, name in places.items():
        assert cpu.read(symbols[p]) == 2 << 26 | symbols[name] >> 2 & 0x3FFFFFF and cpu.read(symbols[p] + 4) == 0
    for _ in range(20000):
        name = rng.choice(NAMES)
        now[name] = rng.choice((rng.getrandbits(8), 0, 0x20, 0x02, 0x30, 1 << rng.randrange(8)))
        before = cpu.read(symbols['ts'], 1)
        cpu.write(symbols['sect_status'], 0, 2)
        cpu.pattern()
        cpu.regs[5] = now[name]
        cpu.execute(symbols[name])
        found = cpu.read(symbols['ts'], 1)
        assert found == expected(now), f'{now}: {found:02x}, expected {expected(now):02x}'
        assert found == before or cpu.read(symbols['sect_status'], 2) == 0x100, f'{now}: no new section'
        for other, place in ((SELECT, 'cgwsel'), (MATH, 'cgadsub'), (MAIN, 'tm')):
            assert cpu.read(symbols[place], 1) == now[other], f'{place} is wrong'
        hidden += found != now[SUB]
    print(f'20000 writes right, the sub screen hidden after {hidden} of them')


main(sys.argv[1])
