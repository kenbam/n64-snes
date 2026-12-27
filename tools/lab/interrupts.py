#!/usr/bin/env python3
"""interrupts.py ELF...: every register an interrupt changes has to come back with all 64 bits.

Follows all paths from the interrupt entries of the finished program to eret. Finds registers that are
changed without being saved, saved with 32 bits (sw), or not restored with ld. The same for HI and LO.
TLB handlers are left out: they run in place of a SNES memory access and return results in registers."""
import struct
import sys

ENTRIES = ('vi_interrupt', 'sound_interrupt', 'profile_interrupt')
NAMES = 'zero at v0 v1 a0 a1 a2 a3 t0 t1 t2 t3 t4 t5 t6 t7 s0 s1 s2 s3 s4 s5 s6 s7 t8 t9 k0 k1 gp sp s8 ra hi lo'.split()
FREE = {0, 26, 27}
HI, LO = 32, 33


class Program:
    def __init__(self, path):
        d = self.data = open(path, 'rb').read()
        assert d[:4] == b'\x7fELF' and d[5] == 2
        wide = d[4] == 2
        header = struct.unpack_from('>16sHHIQQQIHHHHHH' if wide else '>16sHHIIIIIHHHHHH', d)
        self.sections = [struct.unpack_from('>IIQQQQIIQQ' if wide else '>IIIIIIIIII', d, header[6] + i * header[11])
                         for i in range(header[12])]
        self.symbols = {}
        for s in self.sections:
            if s[1] != 2:
                continue
            names = self.sections[s[6]][4]
            for at in range(s[4], s[4] + s[5], 24 if wide else 16):
                if wide:
                    name, _, _, section, value, _ = struct.unpack_from('>IBBHQQ', d, at)
                else:
                    name, value, _, _, _, section = struct.unpack_from('>IIIBBH', d, at)
                if section:
                    self.symbols[d[names + name:d.index(b'\0', names + name)].decode()] = value & 0xffffffff
        self.labels = sorted((v, k) for k, v in self.symbols.items() if not k.isupper() and v >> 28 == 8)

    def word(self, address):
        for s in self.sections:
            start = s[3] & 0xffffffff
            if s[1] == 1 and s[2] & 2 and start <= address < start + s[5]:
                return struct.unpack_from('>I', self.data, s[4] + address - start)[0]
        raise ValueError(f'no code at {address:08x}')

    def place(self, address):
        near = [x for x in self.labels if x[0] <= address]
        return f'{address:08x} {near[-1][1]}+{address - near[-1][0]:#x}' if near else f'{address:08x}'


def check(program, entry):
    """Returns the faults as {(place, text)} and the number of instructions."""
    faults = set()

    def run(w, pc, state):
        """One instruction without its jump. state: the sets of saved and of changed registers."""
        saved, dirty = state
        op, rs, rt, rd, f = w >> 26, w >> 21 & 31, w >> 16 & 31, w >> 11 & 31, w & 63
        writes, restored = [], []

        def fault(text):
            faults.add((program.place(pc), text))
        if op == 0:
            if f in (0x10, 0x12):                           # mfhi, mflo: a save while HI or LO are still the old ones
                source = HI if f == 0x10 else LO
                writes = [rd]
                if source not in dirty:
                    saved = saved | {source}
            elif f in (0x11, 0x13):                         # mthi, mtlo
                restored = [HI if f == 0x11 else LO]
            elif 0x18 <= f <= 0x1f:
                writes = [HI, LO]
            elif f not in (0x08, 0x0c, 0x0d, 0x0f) and not 0x30 <= f <= 0x36:
                writes = [rd]
        elif op == 1:
            writes = [31] if rt & 0x10 else []
        elif op == 3:
            writes = [31]
        elif op == 0x37:                                    # ld
            restored = [rt]
        elif 8 <= op <= 0xf or op in (0x18, 0x19, 0x1a, 0x1b, 0x30, 0x34, 0x38, 0x3c) or 0x20 <= op <= 0x27:
            writes = [rt]
        elif op == 0x3f:                                    # sd
            if rt not in dirty:
                saved = saved | {rt}
        elif 0x28 <= op <= 0x2e:
            if rt not in FREE and rt not in dirty and rt not in saved:
                fault(f'stores {NAMES[rt]} of the interrupted code with less than 64 bits')
                saved = saved | {rt}
        elif op == 0x10 and rs in (0, 1):
            writes = [rt]
        elif op in (0x11, 0x31, 0x35):
            fault('uses the floating point unit')
        for r in restored:
            if r in saved:
                dirty = dirty - {r}
            else:
                writes.append(r)
        for r in writes:
            if r in FREE:
                continue
            if r not in saved:
                fault(f'changes {NAMES[r]} without saving it')
                saved = saved | {r}
            dirty = dirty | {r}
        return saved, dirty

    todo, seen = [(entry, (frozenset(), frozenset()), ())], set()
    while todo:
        at = todo.pop()
        if at in seen:
            continue
        seen.add(at)
        assert len(seen) < 500000, 'too many paths'
        pc, state, calls = at
        w = program.word(pc)
        op, rs, rt, f = w >> 26, w >> 21 & 31, w >> 16 & 31, w & 63
        if w == 0x42000018:                                 # eret
            for r in state[1]:
                faults.add((program.place(pc), f'returns with a changed or shortened {NAMES[r]}'))
            continue
        state = run(w, pc, state)
        if not (1 <= op <= 7 or 0x14 <= op <= 0x17 or op == 0 and f in (8, 9)):
            todo.append((pc + 4, state, calls))
            continue
        slot = run(program.word(pc + 4), pc + 4, state)
        near = pc + 4 + ((w & 0xffff ^ 0x8000) - 0x8000) * 4
        if op in (2, 3):
            target = pc & 0xf0000000 | (w & 0x3ffffff) << 2
            todo.append((target, slot, calls + (pc + 8,) if op == 3 else calls))
        elif op == 0:
            if f == 8 and rs == 31 and calls:
                todo.append((calls[-1], slot, calls[:-1]))
            else:
                faults.add((program.place(pc), f'jumps through {NAMES[rs]}, which this check cannot follow'))
        elif op == 1 and rt & 0x10:                         # bal and the others with a link
            todo += [(near, slot, calls + (pc + 8,)), (pc + 8, slot, calls)]
        else:
            likely = op >= 0x14 or op == 1 and rt & 2
            todo.append((near, slot, calls))
            if not (op == 4 and rs == rt):
                todo.append((pc + 8, state if likely else slot, calls))
    return faults, len({x[0] for x in seen})


def main():
    bad = 0
    for path in sys.argv[1:]:
        program = Program(path)
        assert 'vi_interrupt' in program.symbols, 'no vi_interrupt in ' + path
        for name in ENTRIES:
            if name in program.symbols:
                faults, count = check(program, program.symbols[name])
                print(f'{path} {name}: {count} instructions, {len(faults)} faults')
                for place, text in sorted(faults):
                    print(f'  {place}: {text}')
                bad += len(faults)
    sys.exit(bool(bad))


if __name__ == '__main__':
    main()
