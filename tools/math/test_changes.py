#!/usr/bin/env python3
"""Check that color math keeps the core's own work: test_changes.py SODIUM64_ELF [PICTURES] [SEED]

With 8 MB color math replaces instructions in the core, among them the end of half_screen. The core's tests run without
the replaced ones, so a new step that the core gets there would be lost unnoticed. Here both versions run on the same
random states: all that the core's instructions write must be written by ours too.

Then whole pictures run through the replaced instructions, with random color changes, skipped pictures and brightness.
The palette that the renderer gets is compared with one calculated here.
"""
import random
import struct
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parents[2] / 'scripts'))
from linked_cpu_regression import CPU, RETURN, load_elf, sx32

DMEM = 0xA4000000
MASK_SEL, FB_OFFSET, FRAME_END, VRAM_ADDRS, PALETTE_PTR, OAM_PTR, DIRTY_PTR, SECTION_PTR, FRAMEBUFFER = range(0xBC0, 0xC08, 8)
AFFINE_COUNT, OVERLAY_MAIN_SRC = 0xE8C, 0xE90
END = 224


def section(math):
    """One section for the whole picture in mode 1. With math BG1 gets a sub screen"""
    b = bytearray(64)
    b[56], b[57], b[58], b[61], b[63] = 0x21 if math else 0, 2 if math else 0, 0x15, 1, END
    b[55] = 2 if math else 0
    return bytes(b)


class Core:
    def __init__(self, path, changed):
        memory, self.symbols = load_elf(path)
        self.cpu = CPU(memory)
        self.cpu.allow_rcp_writes = True
        if changed: self.change()

    def change(self):
        """What src/upper.S does at the start with 8 MB"""
        cpu, at = self.cpu, self.symbols['changes']
        while place := cpu.read(at):
            source, count = cpu.read(at + 4), cpu.read(at + 8)
            for i in range(0, count * 4, 4): cpu.write(place + i, cpu.read(source + i))
            at += 12

    def put(self, name, value, size=4, offset=0): self.cpu.write(self.symbols[name] + offset, value, size)

    def word(self, name, offset=0): return self.cpu.read(self.symbols[name] + offset)

    def sections(self, queue, math):
        for i, byte in enumerate(section(math)): self.cpu.write(self.word('sect_queues', queue) + i, byte, 1)

    def page(self, name):
        """The upper half of an address, as lui loads it"""
        return (self.symbols[name] + 0x8000) & 0xFFFF0000


def same_work(path, states, r):
    """Returns how many states made the core's instructions write something"""
    core, ours = Core(path, False), Core(path, True)
    wrote, bad = 0, []
    for n in range(states):
        queue, own, math = r.choice((0, 4)), r.choice((0, 1)), r.random() < .5
        values = {}
        if 'pal_epoch_owner' in core.symbols:   # Which picture's palette is being made, and what is known about both
            values = {('pal_epoch_owner', 0): r.choice((0, core.page('pal_epoch_owner'), core.page('pal_epoch_owner') + 4)),
                      ('pal_epoch_flags', 0): r.randrange(5), ('pal_epoch_flags', 4): r.randrange(5)}
        for c in (core, ours):
            for (name, offset), v in values.items(): c.put(name, v, 4, offset)
            c.sections(queue, math)
            c.put('cur_line', END + 1, 2)
            c.put('frame_done', 0, 1)
            c.put('hcomp_cgram_event_count', 0, 2)
            c.cpu.pattern()
            c.cpu.regs[3], c.cpu.regs[13], c.cpu.regs[14] = own, queue, sx32(c.page('vram_table'))
            c.before = c.cpu.regs.copy()
            c.cpu.memory_writes.clear()
            c.cpu.execute(c.symbols['half_finish'])
        wrote += bool(core.cpu.memory_writes)
        for address, size, _ in core.cpu.memory_writes:
            if ours.cpu.blob(address, size) != core.cpu.blob(address, size):
                names = [k for k, v in core.symbols.items() if v & 0x1FFFFFFF == address]
                bad.append(f'state {n}: the core writes {core.cpu.read(address, size):x} to {names or hex(address)}, ours leaves {ours.cpu.read(address, size):x}')
        # t0 has the start of the video memory, and palette_ready goes on with v1, t5, t6 and the saved registers
        for i in (3, 8, 13, 14, *range(16, 24), 28, 29, 30, 31):
            if core.cpu.regs[i] != ours.cpu.regs[i]: bad.append(f'state {n}: register {i} differs')
    return wrote, bad


def shade(c, brightness):
    red, green, blue = ((c >> i & 31) * brightness >> 4 for i in (0, 5, 10))
    return (red << 11 | green << 6 | blue << 1 | 1) * 0x0001000100010001


def pictures(path, count, r):
    c = Core(path, True)
    cpu, s = c.cpu, c.symbols
    colors, queue, bad, kinds = [r.getrandbits(15) for _ in range(256)], 0, [], [0] * 8
    for i, v in enumerate(colors): cpu.write(s['cgram'] + i * 2, v, 2)
    c.put('vblank_line', 225, 1)

    def write(i, v, blank):
        colors[i] = v
        c.put('cgadd', i * 2 + 1, 2)
        c.put('cg_lsb', v & 255, 1)
        c.put('hvbjoy', 0x80 if blank else 0, 1)
        cpu.pattern()
        cpu.regs[5] = v >> 8
        cpu.execute(s['write_cgdata'])

    for n in range(count):
        c.put('frame_done', 0, 1)
        for _ in range(r.choice((0, 0, 0, 1, 5, 40))): write(r.randrange(1, 256), r.getrandbits(15), True)
        c.put('queue_id', queue, 1)
        cpu.pattern()
        cpu.execute(s['hcomp_cgram_begin_frame'])
        first = colors[:]
        for _ in range(r.choice((0, 0, 0, 1, 5, 40))): write(r.randrange(1, 256), r.getrandbits(15), False)
        math, brightness = r.random() < .5, r.choice((16, 16, 16, 7, 0))
        c.put('brightness', brightness, 1)
        cpu.pattern()
        cpu.regs[13], cpu.regs[14], cpu.regs[12] = queue, queue ^ 4, sx32(RETURN)
        if r.random() < .2:                     # This picture is skipped
            cpu.execute(s['ignore_frame'])
            continue
        c.sections(queue, math)
        c.put('section_ptr', c.word('sect_queues', queue) + 64)
        c.put('cur_line', END + 1, 2)
        cpu.regs[8] = 0
        cpu.execute(s['skip_reset'], stop=s['rsp_wait'], max_steps=3000000)
        for field, value in ((SECTION_PTR, c.word('sect_queues', queue)), (FRAME_END, END), (OAM_PTR, 0x802FE000), (FB_OFFSET, 16),
                             (FRAMEBUFFER, 0xA0200000), (PALETTE_PTR, c.word('pal_queues', queue)), (DIRTY_PTR, 0), (MASK_SEL, 0)):
            cpu.write(DMEM + field + queue, value)
        cpu.write(DMEM + AFFINE_COUNT, 0)
        cpu.write(DMEM + OVERLAY_MAIN_SRC, s['rsp_main_text_start'] + 0x3A8)
        found = c.word('math_frame')
        kinds[found] += 1
        cpu.pattern()
        cpu.regs[4] = queue
        cpu.execute(s['math_prepare'], max_steps=3000000)
        # With color changes the picture starts with the first colors
        now, at = first if found & 4 else colors, c.word('pal_queues', queue)
        wrong = [i for i in range(1, 256) if cpu.read(at + i * 8, 8) != shade(now[i], brightness)]
        if wrong: bad.append(f'picture {n}: {len(wrong)} wrong colors, the first is {wrong[0]}')
        queue ^= 4
    return kinds, bad


def main(path, count=300, seed=1):
    count, r = int(count), random.Random(int(seed))
    if 'math_look' not in load_elf(path)[1]:
        print('This build has no color math')
        return
    wrote, bad = same_work(path, count, r)
    kinds, wrong = pictures(path, count, r)
    for line in bad[:5] + wrong[:5]: print(line)
    assert not bad and not wrong, f'{len(bad)} faults at half_finish, {len(wrong)} pictures with wrong colors'
    assert min(kinds[0], kinds[3], kinds[4], kinds[7]) > count // 20, kinds
    print(f'{count} states right, the core writes something in {wrote}. {sum(kinds)} palettes right, {kinds[4] + kinds[7]} with changes in the picture')


if __name__ == '__main__': main(*sys.argv[1:])
