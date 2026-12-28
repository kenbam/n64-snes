#!/usr/bin/env python3
"""Check the lists that color math writes for the RSP, on random frames: test_lists.py SODIUM64_ELF [FRAMES] [SEED]

The rule: the RSP never starts on a list that was not written for this picture. Everything that math_look and
math_prepare decide on is random here. Then math_continue runs, and the renderer's list is read as the RSP reads it.
Also: pictures are only skipped in scenes with color math.
"""
import random
import struct
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parents[2] / 'scripts'))
from linked_cpu_regression import CPU, load_elf

SECTIONS, EVENTS, BASE, PALETTE, SPRITES = 0x802F0000, 0x802F8000, 0x802FC000, 0x802FD000, 0x802FE000
DMEM = 0xA4000000
MASK_SEL, FB_OFFSET, FRAME_END, VRAM_ADDRS, PALETTE_PTR, OAM_PTR, DIRTY_PTR, SECTION_PTR, FRAMEBUFFER = range(0xBC0, 0xC08, 8)
AFFINE_COUNT, OVERLAY_MAIN_SRC = 0xE8C, 0xE90
SECTION_END, OLD = 0x8000, 0xA5
MS = 46875


def random_section(r, end):
    b = bytearray(64)
    b[:36] = bytes(r.choice((0, 0, 7)) for _ in range(36))
    b[36:38] = bytes((r.choice((0, 0x30, r.getrandbits(8))), r.choice((0, 0x30, r.getrandbits(8)))))
    struct.pack_into('>HH', b, 38, r.choice((0, 1, 0x1234, 0xFFFE)), r.choice((0, 0, 0, 2, 0x4320)))
    b[46:50] = bytes(r.choice(((0, 255, 0, 0), (1, 0, 0, 0), (40, 200, 0, 0), (0, 254, 9, 9), [r.getrandbits(8) for _ in range(4)])))
    b[52] = r.choice((0, 0x20, 0x80, r.getrandbits(8)))
    b[53], b[54] = r.choice((0, r.getrandbits(8))), r.choice((0, r.getrandbits(4)))
    b[55] = r.choice((0, 2, 0x12, 0x02, 0x22, 0x30, r.getrandbits(8)))
    b[56] = r.choice((0, 0x20, 0x20, 0x22, 0x21, r.getrandbits(8)))
    b[57], b[58] = r.choice((0, 2, r.getrandbits(5))), r.choice((0, 0x15, 0x11, r.getrandbits(5)))
    b[59], b[60] = r.choice((0, r.getrandbits(5))), r.choice((0, r.getrandbits(5)))
    b[61], b[62], b[63] = r.choice((0, 1, 1, 9, 2, 3) * 8 + (7,)), r.choice((0, 0, 0, 0x80, 0x40)), end
    return bytes(b)


def random_events(r, sections):
    if r.random() < .4: return [], 0
    events = []
    for _ in range(sections):
        for _ in range(r.choice((0, 0, 0, 1, 3, 20))): events.append(r.getrandbits(15) << 16 | r.choice((0, r.randrange(256))) * 8)
        events.append(SECTION_END)
    return events, r.random() < .1


class Frame:
    def __init__(self, path):
        self.memory, self.symbols = load_elf(path)
        self.cpu = CPU(self.memory)
        self.cpu.allow_rcp_writes = True

    def word(self, name): return self.cpu.read(self.symbols[name])

    def put(self, address, data):
        for i, byte in enumerate(data): self.cpu.write(address + i, byte, 1)

    def call(self, name, *arguments):
        self.cpu.pattern()
        for i, a in enumerate(arguments): self.cpu.regs[4 + i] = a
        self.cpu.execute(self.symbols[name], max_steps=3000000)

    def run(self, sections, events, overflow, queue):
        cpu, s = self.cpu, self.symbols
        end = sections[-1][63]
        # What earlier pictures have left where the sub screen's list goes
        self.put(0x807B0000, bytes([OLD]) * 64 * (len(sections) + 4))
        for q in (0, 4):
            for name, address in (('sect_queues', SECTIONS), ('hcomp_cgram_event_queues', EVENTS), ('hcomp_cgram_base_queues', BASE),
                                  ('pal_queues', PALETTE)): cpu.write(s[name] + q, address)
            for field, value in ((SECTION_PTR, SECTIONS), (FRAME_END, end), (OAM_PTR, SPRITES), (FB_OFFSET, 16), (FRAMEBUFFER, 0xA0200000),
                                 (PALETTE_PTR, PALETTE), (DIRTY_PTR, 0), (MASK_SEL, 0)): cpu.write(DMEM + field + q, value)
        cpu.write(DMEM + AFFINE_COUNT, 0)
        cpu.write(DMEM + OVERLAY_MAIN_SRC, s['rsp_main_text_start'] + 0x3A8)
        self.put(SECTIONS, b''.join(sections))
        self.put(EVENTS, b''.join(struct.pack('>I', e) for e in events))
        cpu.write(s['hcomp_cgram_event_count'], len(events), 2)
        cpu.write(s['hcomp_cgram_event_overflow'], overflow, 1)
        cpu.memory_writes.clear()
        self.call('math_look', queue, end)
        self.call('math_prepare', queue)
        fresh = set()
        for address, size, _ in cpu.memory_writes: fresh.update(range(address, address + size))
        if self.word('math_frame'): self.check(queue, end, fresh)
        if not self.word('math_records'): return 0
        self.call('math_continue')
        second = self.word('math_screen') != 0
        if second: self.check(queue ^ 4, end, fresh)
        records = [cpu.blob(s['math_list'] + 48 * i, 48) for i in range(self.word('math_records'))]
        assert second == any(r[7] for r in records), 'the sub screen is needed and not drawn, or the other way around'
        return 1 + second

    def check(self, queue, end, fresh):
        """The list that the renderer reads for this queue"""
        cpu = self.cpu
        at, line = cpu.read(DMEM + SECTION_PTR + queue) & 0x1FFFFFFF, -1
        assert cpu.read(DMEM + FRAME_END + queue) == end
        for _ in range(240):
            assert all(at + i in fresh for i in range(64)), f'the renderer reads a list at {at:08x} that was not written for this picture'
            assert cpu.read(at + 63, 1) >= line, 'the lines go back'
            line = cpu.read(at + 63, 1)
            if line == end: return
            at += 64
        raise AssertionError('the list has no end')


def skipping(path, math):
    """Is a picture ever skipped if each needs 22 ms?"""
    f, now = Frame(path), 1000 * MS
    if 'skip_look' not in f.symbols: return math & 3 != 0
    cpu, s, on = f.cpu, f.symbols, 0
    for _ in range(100):
        now += 4 * MS
        cpu.cp[9] = now & 0xFFFFFFFF
        f.call('skip_submit')
        cpu.write(s['handed'], now)
        now += 22 * MS
        cpu.cp[9] = now & 0xFFFFFFFF
        cpu.write(s['job_idle'], now)
        cpu.write(s['math_frame'], math)
        f.call('skip_look')
        cpu.write(s['began'], now)
        on |= f.word('skip_pending')
    return bool(on)


def main(path, frames=400, seed=1):
    frames, r = int(frames), random.Random(int(seed))
    f = Frame(path)
    if 'math_look' not in f.symbols:
        print('This build has no color math')
        return
    kinds, bad = [0, 0, 0], []
    for i in range(frames):
        ends = sorted(r.sample(range(1, 224), r.randrange(0, 6))) + [224]
        some = [random_section(r, 224) for _ in range(2)]       # Many lines have the same registers
        sections = [r.choice(some)[:63] + bytes([e]) if r.random() < .6 else random_section(r, e) for e in ends]
        events, overflow = random_events(r, len(sections))
        try: kinds[f.run(sections, events, overflow, r.choice((0, 4)))] += 1
        except AssertionError as e: bad.append(f'frame {i}: {e}')
    for line in bad[:5]: print(line)
    for math, expected in ((1, True), (3, True), (4, False), (0, False)):
        if skipping(path, math) != expected: bad.append(''); print(f'math_frame {math}: pictures are {"not " * expected}skipped')
    assert not bad, f'{len(bad)} faults'
    assert min(kinds) > frames // 20, kinds
    print(f'{frames} frames right: {kinds[0]} without color math, {kinds[1]} with one screen, {kinds[2]} with two')


main(*sys.argv[1:])
