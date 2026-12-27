#!/usr/bin/env python3
"""rsp_stops.py ELF...: checks that no RSP program stops itself near a branch.

If the RSP stops between a branch and its delay slot, it still jumps after the CPU has loaded another program and set
the address to 0. So behind every write to SP_STATUS and every break there have to be FREE instructions that are no
branches, and neither may lie in a delay slot. A write counts always, because its value is not known here.
Data in .text can look like an instruction. Give the ELF files of the programs, not the N64's.
"""
import pathlib, struct, sys

FREE = 4


def text(path):
    data = pathlib.Path(path).read_bytes()
    assert data[:6] == b'\x7fELF\x01\x02', f'{path}: not a 32-bit big-endian ELF file'
    start, = struct.unpack_from('>I', data, 32)
    size, count, names = struct.unpack_from('>3H', data, 46)
    sections = [struct.unpack_from('>10I', data, start + i * size) for i in range(count)]
    for s in sections:
        at = sections[names][4] + s[0]
        if data[at:data.index(b'\0', at)] == b'.text':
            return s[3], struct.unpack_from(f'>{s[5] // 4}I', data, s[4])
    raise ValueError(f'{path}: no .text')


def branches(word):
    return word >> 26 in range(1, 8) or (word >> 26 == 0 and word & 0x3F in (8, 9))


def stops(word):
    # break, or mtc0 to c4 (SP_STATUS)
    return (word >> 26 == 0 and word & 0x3F == 0x0D) or (word >> 21 == 0x204 and word >> 11 & 31 == 4)


def faults(words):
    for i, word in enumerate(words):
        if not stops(word):
            continue
        if i and branches(words[i - 1]):
            yield i, 'in a delay slot'
        for j in range(1, FREE + 1):
            if i + j >= len(words) or branches(words[i + j]):
                yield i, f'only {j - 1} instructions before a branch or the end'
                break


def main():
    nop, stop, brk, b = 0, 0x40882000, 0x0000000D, 0x1000FFFF
    assert not list(faults([nop, stop] + [nop] * FREE + [b, nop])) and not list(faults([brk] + [nop] * 8))
    assert len(list(faults([stop] + [nop] * (FREE - 1) + [b, nop]))) == 1 and len(list(faults([b, brk] + [nop] * 8))) == 1
    bad = 0
    for path in sys.argv[1:]:
        base, words = text(path)
        found = list(faults(words))
        print(f'{path}: {sum(map(stops, words))} stops, {len(found)} faults')
        for i, why in found:
            print(f'  {(base & 0x1FFF) + i * 4:04x}: {why}')
        bad += len(found)
    return bool(bad)


if __name__ == '__main__':
    sys.exit(main())
