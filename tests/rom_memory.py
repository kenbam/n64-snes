#!/usr/bin/env python3
"""rom_memory.py ELF: checks where the core maps a game, with 8 MB and with 4 MB of memory.

Runs memory_init of the finished build in the interpreter of the linked tests, with made-up games of every size.
"""
import pathlib, random, sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / 'scripts'))
from linked_cpu_regression import CPU, load_elf, sx32

CART, BUFFER = 0x10000000, 0x200000


def game(size_byte, high, chips=0, save=0):
    size = 0x400 << size_byte
    data = bytearray(random.Random(size + high).randbytes(size))
    header = 0xFFC0 if high else 0x7FC0
    for at in (0x7FDC, 0xFFDC):     # Random data must not look like a header
        if at + 4 <= size:
            data[at:at + 4] = b'\1\2\3\4'
    data[header + 0x15:header + 0x20] = bytes([0x21 if high else 0x20, chips, size_byte, save, 1, 0x33, 0, 0xCB, 0xED, 0x34, 0x12])
    return bytes(data)


def boot(memory, symbols, data, at, megabytes):
    cpu = CPU(memory.copy())
    cpu.pattern()
    cpu.allow_rcp_writes = True
    cpu.write(0x04000000, megabytes << 20)
    cpu.memory.update((CART + at + i, byte) for i, byte in enumerate(data[:0x10000]))   # Headers
    cpu.execute(symbols['memory_init'], max_steps=400000)
    table = [cpu.read(symbols['memory_map'] + i * 4) for i in range(0x800)]
    dma = {a: v for a, size, v in cpu.memory_writes if a in (0x04600000, 0x04600004, 0x0460000C)}
    return table, dma


def main():
    memory, symbols = load_elf(sys.argv[1])
    checks = 0
    for high in (False, True):
        for size_byte in range(7 if high else 5, 13):
            data = game(size_byte, high, save=3)
            for at in (0x104000, 0x200000):
                small, none = boot(memory, symbols, data, at, 4)
                large, dma = boot(memory, symbols, data, at, 8)
                assert not none, 'the small console must not load anything at the start'
                assert dma == {0x04600000: BUFFER, 0x04600004: CART + at, 0x0460000C: len(data) - 1}, (hex(len(data)), dma)
                for page, (old, new) in enumerate(zip(small, large)):
                    if CART <= old < 0x20000000:
                        offset = old - CART - at
                        assert 0 <= offset <= len(data) - 0x2000 and offset % 0x2000 == 0
                        assert new == (BUFFER + offset) >> 6 | 0x1B, (page, hex(old), hex(new))
                        checks += 1
                    else:
                        assert new == old, (page, hex(old), hex(new))
    print(f'ok, {checks} pages')


main()
