#!/usr/bin/env python3
# Part of n64-snes. GNU GPL version 3 or later.
"""memory_room.py ELF...: the finished program must end before the Mode 7 arrays. The linker script checks it too, but once compared wrongly and never failed."""
import struct
import sys


def symbols(path):
    """Names and physical addresses in a 32-bit big-endian ELF file"""
    d = open(path, 'rb').read()
    at, size, count = struct.unpack_from('>I', d, 32)[0], *struct.unpack_from('>2H', d, 46)
    sections = [struct.unpack_from('>10I', d, at + i * size) for i in range(count)]
    table = next(x for x in sections if x[1] == 2)
    names, found = sections[table[6]][4], {}
    for a in range(table[4], table[4] + table[5], 16):
        name, value = struct.unpack_from('>2I', d, a)
        found[d[names + name:d.index(b'\0', names + name)].decode()] = value & 0x1FFFFFFF
    return found


bad = False
for path in sys.argv[1:]:
    s = symbols(path)
    room, colors = s['m7_rows_start'] - s.get('lab_once', s['__bss_end']), s['m7_rows_limit'] - s['m7_rows_end']
    bad |= s['__bss_end'] > s['m7_rows_end']  # The start code of a lab build may lie in the arrays
    bad |= room < 0 or colors < 0 or s['__data_start'] != 0x10000
    print(f'{path}: {room} bytes free in front of the Mode 7 arrays, {colors} behind them, data at {s["__data_start"]:x}')
sys.exit(bad)
