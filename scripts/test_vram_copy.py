#!/usr/bin/env python3
"""Exercise the linked VRAM producer and both scalar RSP dispatchers.

Run with the unstripped CPU ELF. DMA, busy and semaphore behavior are
modeled here. Cache visibility, RSP timing and interrupts are out of scope.
"""
from itertools import product
from pathlib import Path
import random
import struct
import sys

from check_rsp_branch_delay_slots import hazards
from linked_cpu_regression import CPU, load_elf, sx32


PAGE, BLOCK, PAGES = 1024, 64, 64
RECORD = struct.Struct('>III')


def records(flags, live, shadow):
    """An independent oracle for the warm case, in SP consumption order."""
    result = []
    for page in reversed(range(PAGES)):
        group = flags[16*page:16*page+16]
        lanes = {i % 4 for i, flag in enumerate(group) if flag}
        if not lanes:
            continue
        offset, command = page * PAGE, PAGE - 1
        if len(lanes) == 1:
            offset += BLOCK * lanes.pop()
            command = (3 * BLOCK << 20) | (3 << 12) | (BLOCK - 1)
        result.append((command, live + offset, shadow + offset))
    return result or [(BLOCK - 1, live, shadow)]


class DMA(dict):
    """COP0 for the linked dma_read, dma_write and dma_wait routines."""

    def __init__(self, sp, tile, src, dst):
        self.sp, self.tile = sp, tile
        self.buffers = {2: src, 3: dst}
        self.log, self.poll = [], []
        self.released = False

    def get(self, reg, default=None):
        if reg == 11:  # DP status in the delay slot of jr ra
            return 0
        assert reg == 6 and self.poll
        return self.poll.pop()

    def __setitem__(self, reg, value):
        assert not self.poll and not self.released
        if reg == 7:
            assert value == 0 and self.log and len(self.log) % 2 == 0
            self.released = True
        elif reg in (0, 1):
            super().__setitem__(reg, value)
        else:
            assert reg == 2 + len(self.log) % 2
            base, data = self.buffers[reg]
            local, offset = self[0], self[1] - base
            size = ((value & 4095) | 7) + 1
            count, skip = ((value >> 12) & 255) + 1, value >> 20
            assert local == self.tile and size * count <= PAGE
            assert (offset | skip | local) % 8 == 0
            for _ in range(count):
                assert 0 <= offset <= len(data) - size
                if reg == 2:
                    self.sp.memory.update(enumerate(data[offset:offset+size], local))
                else:
                    data[offset:offset+size] = self.sp.blob(local, size)
                local += size
                offset += size + skip
            self.log.append((value, self[1]))
            self.poll = [0, 1]  # force one busy iteration and a final idle poll


def check(path):
    memory, s = load_elf(path)
    cpu = CPU(memory)
    cpu.allow_rcp_writes = True
    start, end = s['vram_copy_list'], s['vram_copy_list_end']
    assert start < end and (start | end) % 4 == 0
    jal = 0x0c000000 | ((start >> 2) & 0x3ffffff)
    call, = [pc for pc in range(s['set_buffer'], s['frame_wait'], 4) if cpu.read(pc) == jal]
    assert cpu.read(call + 4) == 0x0f  # sync
    banks = []
    for name in ('rsp_main', 'rsp_mode7'):
        file = path.parent / 'src' / (name + '.elf')
        assert not hazards(file)
        image, r = load_elf(file)
        sp = CPU(image)
        # Of rsp_mode7 only the renderer slot is loaded. The image has other slots in the rest.
        at, size = (0x3a8, 0x3e8) if name == 'rsp_mode7' else (0, 4096)
        assert sp.blob(r['_start'] + at, size) == cpu.blob(s[name + '_text_start'] + at, size)
        banks.append((sp, r))

    sp0, r0 = banks[0]
    dmem = r0['_start'] - 4096
    live, shadow = s['vram'] | 0x20000000, sp0.read(r0['vram_addrs'])
    assert abs((shadow & 0x1fffffff) - (live & 0x1fffffff)) >= PAGES * PAGE
    # Two list words precede the vectors. Affine count precedes overlay pointers.
    head, affine = r0['vec_data'] - 8, r0['overlay_main_src'] - 4
    tile = sp0.read(r0['draw_frame']) & 0xffff
    oam = dmem + tile + 2 * PAGE
    limit = oam + PAGES * RECORD.size
    stat = s['stat_flags'] - s['bghofs']
    for sp, r in banks:
        for key in ('_start', 'vram_addrs', 'vec_data', 'overlay_main_src'):
            assert r[key] == r0[key]
        assert sp.read(r['vram_addrs']) == shadow and sp.read(head, 8) == 0
        assert sp.read(r['vram_loop']) & 0xffff == limit - RECORD.size - dmem
    # The background part for mosaic lies in a table that the renderer fills before it reads it, see the Makefile
    data, expected = cpu.blob(s['rsp_main_data_start'], 4096), sp0.blob(dmem, 4096)
    image, r = load_elf(path.parent / 'src' / 'rsp_mosaic.elf')
    slot = CPU(image).blob(r['_start'] + 0x3a8, 1000)
    assert data[64:64 + 1000] == slot
    assert data[:64] == expected[:64] and data[64 + 1000:] == expected[64 + 1000:]

    rng = random.Random(0x766d)
    source = rng.randbytes(PAGE * PAGES)

    def fill(address, data):
        memory.update(enumerate(data, address & 0x1fffffff))

    def produce(flags, slot, warm):
        fill(cpu.read(s['dirty_queues'] + slot), flags)
        cpu.pattern(17 + slot)
        cpu.regs[13] = slot
        before, hilo = cpu.regs[:], (cpu.hi, cpu.lo)
        cpu.memory_writes.clear()
        cpu.execute(call, call + 8, max_steps=70000)
        assert cpu.regs[8] == sx32(live) and cpu.regs[31] == sx32(call + 8)
        assert cpu.regs[5:8] == before[5:8], 'live I/O operands changed'
        assert cpu.regs[12:31] == before[12:31] and (cpu.hi, cpu.lo) == hilo
        plan = records(flags, live, shadow) if warm else [(PAGE - 1, live, shadow)]
        first = limit - len(plan) * RECORD.size
        assert oam <= first < limit and cpu.read(head + 4) == 1
        assert cpu.read(head) == (first - limit + RECORD.size) & 0xffffffff
        assert cpu.blob(first, limit - first) == b''.join(RECORD.pack(*row) for row in plan)
        return first, plan

    fill(live, source)
    cases = [set(), {0}, {15, 16}, {0, 1023}, {16, 17}, {16, 20, 24, 28},
             set(range(1024)), set(range(0, 1024, 4)), set(range(1, 553, 4))]
    cases += [set(rng.sample(range(1024), n)) for n in (1, 16, 32, 64, 411)]
    tests = [(marks, marks, 1, 1) for marks in cases]
    tests += [({16, 450, 1023}, {16, 450, 1023}, v, o) for v, o in ((0, 0), (0, 1), (1, 0))]
    # A missing or displaced mark must leave a detectable stale byte.
    tests += [(set(), {700}, 1, 1), ({257}, {258}, 1, 1)]
    for slot, (marks, changes, valid, replace_oam) in product((0, 4), tests):
        fill(dmem, rng.randbytes(4096))
        cpu.write(head + 4, valid)
        cpu.write(cpu.read(s['sect_queues'] + slot) + stat, 0x81 | (replace_oam << 6), 1)
        cpu.write(cpu.read(s['sect_queues'] + (slot ^ 4)) + stat, (1 - replace_oam) << 6, 1)
        fill(cpu.read(s['dirty_queues'] + (slot ^ 4)), b'\xff' * 1024)
        prior = bytearray(source if valid else rng.randbytes(len(source)))
        for block in changes:
            prior[block * BLOCK] ^= 1
            prior[(block + 1) * BLOCK - 1] ^= 128
        fill(shadow, prior)
        warm = valid and replace_oam
        first, plan = produce(bytes(31 if i in marks else 0 for i in range(1024)), slot, warm)
        allowed = {(p, 4) for p in range(first, limit, 4)} | {(head, 4)}
        if not valid:
            allowed.add((head + 4, 4))
        if not warm:
            assert first >= oam + 544
            allowed.update((shadow + p, 8) for p in range(PAGE, len(source), 8))
        assert {(p, n) for p, n, _ in cpu.memory_writes} == {(p & 0x1fffffff, n) for p, n in allowed}
        # Include the live pointer store, stopping before the semaphore read.
        cpu.execute(call + 8, s['frame_wait'] - 4, max_steps=16)
        assert cpu.read(r0['vram_addrs'] + 4) == live
        seed, copied = cpu.blob(dmem, 4096), cpu.blob(shadow, len(source))
        for (sp, r), project in product(banks, (0, 1)):
            # Scalar RSP loads use the low 4 KiB, code uses linked IMEM addresses.
            sp.memory.update(enumerate(seed))
            sp.write(affine - dmem, project)
            sp.memory_writes.clear()
            sp.cp_writes.clear()
            sp.pattern()
            sp.regs[29] = slot
            result = bytearray(copied)
            sp.cp = DMA(sp, tile, (live, source), (shadow, result))
            sp.execute(r['draw_frame'], r['draw_bg'] + 8 if project else r['resume_dirty'], 6000)
            assert sp.cp.released and sp.regs[4] == tile and sp.regs[6] == PAGE - 1
            assert sp.regs[29] == slot and not sp.memory_writes
            assert sp.cp.log == [(cmd, address) for cmd, src, dst in plan for address in (src, dst)]
            assert (result == source) == (marks == changes)

    # Batch all 16-bit page masks across the 64 pages of each submission.
    cpu.write(head + 4, 1)
    cpu.write(cpu.read(s['sect_queues']) + stat, 64, 1)
    for first in range(0, 65536, PAGES):
        flags = bytes((1, 31, 128, 255)[(i + mask) % 4] if mask & (1 << i) else 0
                      for mask in range(first, first + PAGES) for i in range(16))
        produce(flags, 0, True)
    print('PASS VRAM copy, both queues and banks, ordinary and affine, 65536 masks')


if __name__ == '__main__':
    check(Path(sys.argv[1]))
