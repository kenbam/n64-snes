#!/usr/bin/env python3
"""Check that RESET saves the cartridge RAM, with 4 and with 8 MB: test_reset.py SODIUM64_ELF

After the button is pressed, every picture's interrupt goes through reset_seen. The RSP's interrupt is no picture. It is
only switched on with 8 MB, but the renderer raises it with 4 MB too, and nobody clears it there.
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parents[2] / 'scripts'))
from linked_cpu_regression import CPU, load_elf

MI_INTR, MI_MASK = 0xA4300008, 0xA430000C
SP, VI = 1, 8


def pictures(path, mask, raised, writes_until, only_rsp=False):
    """Pictures from the button to the save. The game writes to the cartridge RAM in each of the first writes_until"""
    memory, symbols = load_elf(path)
    cpu = CPU(memory)
    cpu.allow_rcp_writes = True
    cpu.write(MI_MASK, mask)
    cpu.cp[13] = 0x1400                     # The button, and an interrupt of the MIPS Interface
    ends = []
    cpu.hooks[symbols['vi_interrupt']] = lambda cpu: ends.append('goes on')
    cpu.hooks[symbols['reset_save']] = lambda cpu: ends.append('saves')
    for n in range(1, 40):
        cpu.write(symbols['sram_dirty'], n <= writes_until, 1)
        cpu.write(MI_INTR, raised if only_rsp else raised | VI)
        cpu.pattern()
        cpu.execute(symbols['reset_seen'])
        if ends[-1] == 'saves': return n
    return None


def main(path):
    # 8 pictures without a write, at most 18 in all: see src/end_branch.S. The console leaves half a second
    for memory, mask in (('4 MB', VI), ('8 MB', VI | SP)):
        for raised in (0, SP) if mask == VI else (0,):
            for writes, expected in ((0, 8), (1, 9), (5, 13), (99, 18)):
                n = pictures(path, mask, raised, writes)
                assert n == expected, f'{memory}, RSP interrupt {"" if raised else "not "}raised, {writes} pictures with writes: ' + (
                    f'saved after {n} pictures instead of {expected}' if n else 'the save is lost')
    assert pictures(path, VI | SP, SP, 0, True) is None, "8 MB: the RSP's interrupt counts as a picture"
    print('The save is kept with 4 and 8 MB')


main(sys.argv[1])
