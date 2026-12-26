#!/usr/bin/env python3
"""spc_single_step.py ELF TESTS [CASES] [OPCODE...]: runs the core's SPC700 translator against SingleStepTests/spc700.

The finished build translates each instruction and the result is executed, both in the small interpreter that the
linked tests use. The core works in blocks, so a "BRA +0" follows the instruction and its four cycles are taken off.
Compares registers, memory and cycles. Cases that touch the registers at $00F0 to $00FF are left out.
"""
import collections, concurrent.futures, json, pathlib, sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / 'scripts'))
from linked_cpu_regression import CPU, load_elf

BLOCK, BUDGET, CLOCK = 0xA01C0000, 1000000, 21
FIELDS = {'a': 'apu_accum', 'x': 'apu_reg_x', 'y': 'apu_reg_y', 'sp': 'apu_stack', 'psw': 'apu_flags'}
STOPS = {'ef', 'ff'}    # SLEEP and STOP


def branches(case):
    """Bytes of the instruction, and False when it left the straight line."""
    start, ram = case['initial'], dict(case['initial']['ram'])
    size = 0
    while (start['pc'] + size) & 0xFFFF in ram and size < 3:
        size += 1
    return size


def run(cpu, s, case):
    start, end = case['initial'], case['final']
    pc, follow = start['pc'], end['pc']
    ram = dict(start['ram'])
    tail = {follow: 0x2F, (follow + 1) & 0xFFFF: 0}
    touched = set(ram) | {a for a, _, _ in case['cycles'] if a is not None}
    straight = 0 < (follow - pc) & 0xFFFF <= 3
    if any(0xF0 <= a <= 0xFF for a in touched) or straight and (set(tail) & touched - {follow} or follow in dict(end['ram'])):
        return None
    if not straight:
        tail = {}
    for address, value in {**ram, **tail}.items():
        cpu.write(s['apu_ram'] + address, value, 1)
    for key, name in FIELDS.items():
        cpu.write(s[name], start[key], 1)
    cpu.write(s['apu_count'], pc, 2)
    cpu.write(s['apu_map'] + 0x3FF, 0, 1)
    cpu.write(s['apu_clock'], CLOCK, 1)
    cpu.write(s['apu_halt'], 0, 1)
    cpu.write(s['jit_pointer'], BLOCK)
    cpu.write(s['jit_lookup'] + 4 * pc, 0)
    cpu.regs[19], cpu.regs[7] = BUDGET, 0
    cpu.execute(s['apu_execute'], stop=s['cpu_execute'])
    spent, rest = divmod(BUDGET - (cpu.regs[19] & 0xFFFFFFFF), CLOCK)
    # A taken branch ends the block by itself, one that is not taken may not
    now = cpu.read(s['apu_count'], 2)
    if straight and now == (follow + 2) & 0xFFFF:
        now, spent = follow, spent - 4
    wrong = [] if now == follow else ['pc']
    wrong += [key for key, name in FIELDS.items() if cpu.read(s[name], 1) != end[key]]
    if any(cpu.read(s['apu_ram'] + a, 1) != v for a, v in end['ram']):
        wrong.append('ram')
    if spent != len(case['cycles']) or rest:
        wrong.append(f'cycles {spent - len(case["cycles"]):+}')
    for address in (*ram, *tail, *dict(end['ram'])):
        cpu.write(s['apu_ram'] + address, 0, 1)
    return wrong


def opcode(elf, path, count):
    memory, symbols = load_elf(elf)
    cpu = CPU(memory)
    wrong, first, done = collections.Counter(), None, 0
    for case in json.loads(path.read_text())[:count]:
        cpu.memory_writes.clear()
        cpu.cache_ops.clear()
        try:
            result = run(cpu, symbols, case)
        except AssertionError as error:
            result = [f'stopped: {str(error)[:60]}']
        if result is None:
            continue
        done += 1
        wrong.update(result)
        if result and not first:
            first = case['name']
    return path.stem, done, wrong, first


def main():
    elf, folder = sys.argv[1], pathlib.Path(sys.argv[2])
    count = int(sys.argv[3]) if len(sys.argv) > 3 else 100
    files = sorted(path for path in folder.glob('*.json') if path.stem not in STOPS and (not sys.argv[4:] or path.stem in sys.argv[4:]))
    bad = 0
    with concurrent.futures.ProcessPoolExecutor(4) as pool:
        for name, total, wrong, first in pool.map(opcode, [elf] * len(files), files, [count] * len(files)):
            if wrong:
                bad += 1
                print(f'{name} {total} cases, wrong: ' + ', '.join(f'{part} {n}' for part, n in wrong.most_common()) + f'  first {first}')
    print(f'{len(files) - bad} of {len(files)} opcode files without a difference')
    return bad != 0


if __name__ == '__main__':
    sys.exit(main())
