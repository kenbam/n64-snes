#!/usr/bin/env python3
"""cpu_single_step.py ELF TESTS [CASES] [OPCODE...]: runs the core's 65C816 routines against SingleStepTests/65816.

Only the MIPS code of the finished build is used, in the small interpreter that the linked tests use. Memory is
flat, as the tests want it. Prints one line per opcode that differs, with the first case. The SNES time that the
core counts is compared too, with fast ROM switched on: program bytes in banks $80 to $FF take 6 master cycles, all
other accesses 8 and internal cycles 6. A build with OLD_CPU_TIME=1 is not checked for time.
"""
import collections, concurrent.futures, json, pathlib, sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / 'scripts'))
from linked_cpu_regression import CPU, RETURN, load_elf, sx32

CYCLES = 100000


class Machine(CPU):
    def __init__(self, memory):
        super().__init__(memory)
        self.guest, self.accesses = {}, 0

    def read(self, address, size=4):
        if address < 0x1000000:
            assert size == 1
            self.accesses += 1
            return self.guest.get(address, 0)
        return super().read(address, size)

    def write(self, address, value, size=4):
        if address < 0x1000000:
            assert size == 1
            self.accesses += 1
            self.guest[address] = value & 0xFF
            return
        address &= 0x1FFFFFFF
        for i, byte in enumerate((value & ((1 << 8 * size) - 1)).to_bytes(size, 'big')):
            self.memory[address + i] = byte


def real_time(case):
    fast = case['initial']['pbr'] >= 0x80
    time = 0
    for _, _, pins in case['cycles']:
        program, access = pins[1] == 'p', pins[0] == 'd' or pins[1] == 'p' or pins[2] == 'v'
        time += 6 if not access or program and fast else 8
    return time


def run(machine, symbols, case):
    """Returns the state after one instruction as the tests write it, and the memory accesses."""
    start, r = case['initial'], machine.regs
    machine.guest = {address: value for address, value in start['ram']}
    r[29] = 0
    r[20] = start['p'] | start['e'] << 8
    r[21], r[19], r[7] = CYCLES, 0, 0
    for name, key in (('accumulator', 'a'), ('register_x', 'x'), ('register_y', 'y'), ('stack_ptr', 's')):
        machine.write(symbols[name], start[key], 2)
    execute = symbols['cpu_execute']
    machine.execute(symbols['update_mode'], stop=execute, max_steps=1000)
    # The core clears these on entry to emulation mode, the tests use them there
    r[23] = start['pbr'] << 16 | start['pc']
    r[30] = start['d'] | (6 << 16 if start['d'] & 0xFF else 0)
    machine.write(symbols['data_bank'], start['dbr'] << 16)
    if 'code_speed' in symbols:
        r[31] = RETURN
        machine.execute(symbols['code_speed'], max_steps=2000)
    machine.accesses = 0
    # The other view of the same address, so that the first instruction is not taken for the end
    machine.execute(execute | 0x20000000, stop=execute, max_steps=20000)
    while case['name'][:2] in ('44', '54') and r[23] == (start['pbr'] << 16 | start['pc']):
        machine.execute(execute | 0x20000000, stop=execute, max_steps=20000)    # One byte at a time
    end = {'pc': r[23] & 0xFFFF, 'pbr': r[23] >> 16 & 0xFF, 'p': r[20] & 0xFF, 'e': r[20] >> 8 & 1, 'd': r[30] & 0xFFFF,
           'a': machine.read(symbols['accumulator'], 2), 'x': machine.read(symbols['register_x'], 2),
           'y': machine.read(symbols['register_y'], 2), 's': machine.read(symbols['stack_ptr'], 2),
           'dbr': machine.read(symbols['data_bank']) >> 16 & 0xFF}
    return end, machine.accesses, (CYCLES - r[21]) & 0xFFFFFFFF


def opcode(elf, path, count):
    memory, symbols = load_elf(elf)
    machine = Machine(memory)
    machine.pattern()
    for i in range(0x800):
        machine.write(symbols['memory_map'] + i * 4, 1)     # No registers anywhere
    wrong, first, cycles = collections.Counter(), None, collections.Counter()
    if 'write_memsel' in symbols:
        machine.regs[5] = 1
        machine.execute(symbols['write_memsel'])
        machine.pattern()
    cases = json.loads(path.read_text())
    cases = cases[::max(1, len(cases) // count)][:count]
    for case in cases:
        try:
            end, accesses, spent = run(machine, symbols, case)
        except AssertionError as error:
            wrong['stopped'] += 1
            first = first or f'{case["name"]}: {str(error)[:100]}'
            continue
        parts = [key for key, value in case['final'].items() if key != 'ram' and end[key] != value]
        if any(machine.guest.get(address, 0) != value for address, value in case['final']['ram']):
            parts.append('ram')
        if 'code_speed' in symbols and path.name[:2] != 'cb' and spent != real_time(case):     # WAI ends the line
            parts.append('time')
            cycles[real_time(case) - spent] += 1
        for part in parts:
            wrong[part] += 1
        if parts and not first:
            want = {key: case['final'][key] for key in parts if key in case['final'] and key != 'ram'}
            first = f'{case["name"]}: {({key: end[key] for key in want})} instead of {want}'
    return path.name[:4], len(cases), wrong, first, cycles


def main():
    elf, folder = sys.argv[1], pathlib.Path(sys.argv[2])
    count = int(sys.argv[3]) if len(sys.argv) > 3 else 100
    files = sorted(path for path in folder.glob('*.json') if path.name[:2] != 'db')     # STP stops the core for good
    if sys.argv[4:]:
        files = [path for path in files if path.name[:2] in sys.argv[4:]]
    bad = 0
    with concurrent.futures.ProcessPoolExecutor(4) as pool:
        for name, total, wrong, first, cycles in pool.map(opcode, [elf] * len(files), files, [count] * len(files)):
            if wrong:
                bad += 1
                print(f'{name} {total} cases, wrong: ' + ', '.join(f'{part} {n}' for part, n in wrong.most_common()) + f'  first {first}')
            slow = {k: n for k, n in cycles.items() if k}
            if slow:
                print(f'{name} time: ' + ', '.join(f'{k} master cycles missing in {n}' for k, n in sorted(slow.items())))
    print(f'{len(files) - bad} of {len(files)} opcode files without a difference')
    return bad != 0


if __name__ == '__main__':
    sys.exit(main())
