#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Check linked Mode 7 row sampling, reuse and scalar RSP command submission."""
import random
import re
import struct
import sys
from pathlib import Path

from linked_cpu_regression import CPU, load_elf, signed, sx32


# The places of the rows and of their records are defined in the source only
RECORDS, PIXELS = (int(re.search(rf'#define {name} (0x[0-9A-Fa-f]+)', (Path(__file__).parents[1] / 'src/scale_rows.inc').read_text()).group(1), 16)
                   for name in ('RUN_RECORDS', 'RUN_PIXELS'))
ROWS = PIXELS & 0x1fffffff
SCRATCH = int(re.search(r'#define M7_TMP 0x80([0-9A-F]+)', (Path(__file__).parents[1]/'src/defines.h').read_text())[1], 16)
COMMANDS = 0xa00f0040
AFFINE_COUNT = 0x4000e8c
FIRST = 128



def exterior_scratch():
    # Precise write footprint for the texel ring, columns and wraparound.
    return ([(SCRATCH + 80 + j + off, 1) for j in range(8) for off in (0, 8)] +
            [(SCRATCH + j + 8*k, 1) for j in range(8) for k in range(8)] +
            [(SCRATCH + 64, 8)])

def sample(y, row, vram):
    h, v, a, _, _, d, cx, cy = row

    def clip(n):
        return n % 1024 - (1024 if n < 0 else 0)

    # Truncate each product separately before combining the vertical terms.
    u = 256 * cx + (clip(h - cx) * a // 64) * 64
    t = cy + (clip(v - cy) * d // 64 + (y + 1) * d // 64) // 4
    result = bytearray()
    for x in range(256):
        s = (u + a * x) // 256
        tile = 0
        if 0 <= s < 1024 and 0 <= t < 1024:
            tile = vram[2 * (128 * (t // 8) + s // 8) + 1]
        result.append(vram[2 * (64 * tile + 8 * (t % 8) + s % 8)])
    return result


def packet(y, n, pixels=PIXELS):
    return struct.pack('>16I', 0x27000000, 0, 0x35484000, 0x04000000, 0x32000000,
                       0x043fc01c, 0x3d500003, pixels + (y - FIRST) * 256, 0x26000000, 0,
                       0x33000000, 0x01000040 + ((128 * n - 1) << 12),
                       0x24430000 + 4 * (y + n + 16), 0x04030000 + 4 * (y + 16),
                       0, 0x04000400)


def color_packets(memory, s):
    """Only affine BG1 changes. Test packet ownership and arithmetic separately."""
    cpu = CPU(memory.copy())
    cpu.enforce_hilo_spacing = True
    # RGB uses +/- ENV * ENV_ALPHA + TEX0. Alpha still comes from TEX0.
    original = 0x3c080e10001c8241
    fields = [(52, 4), (28, 4), (47, 5), (15, 3),
              (37, 4), (24, 4), (32, 5), (6, 3)]
    def combine(subtract):
        word = original
        selectors = [8, 5, 12, 1] if subtract else [5, 8, 12, 1]
        for (pos, width), value in zip(fields, selectors * 2):
            word &= ~(((1 << width) - 1) << pos)
            word |= value << pos
        return word
    sync = 0x2700000000000000
    for tex in range(32):
        for fixed in range(16):
            tex8 = (tex << 3) | (tex >> 2)
            result = max(0, (tex8 * 256 - (fixed << 3) * 255 + 128) >> 8)
            assert result >> 3 == max(0, tex - fixed)
            result = min(255, (tex8 * 256 + (fixed << 3) * 255 + 128) >> 8)
            assert result >> 3 == min(31, tex + fixed)

    def exercise(slot, height, color, active, *, changes=(), light=16, static=False,
                 space=0x4000, spans=(), layers=0, dual=False):
        event = cpu.read(s['hcomp_cgram_event_queues'] + slot)
        base = cpu.read(s['sect_queues'] + slot)
        limit = event + 0x6000
        commands = limit - space
        pixels = PIXELS if static else event + 0x8000
        section = bytearray(64)
        red, green, blue = color
        struct.pack_into('>H', section, 38, red << 11 | green << 6 | blue << 1)
        section[47], section[52] = 255, 0x20
        section[55:59] = bytes((0x10, 0xa1, 0, 0x11))
        section[61], section[63] = 7, FIRST + height
        for pos, value in changes:
            section[pos] = value
        cpu.memory.update(enumerate(section, base & 0x1fffffff))
        cpu.write(s['brightness'], light, 1)
        cpu.write(s['layer_set'], layers, 1)
        cpu.pattern(slot + height)
        cpu.regs[12] = FIRST
        cpu.regs[16:24] = [FIRST, FIRST + height, sx32(base), sx32(commands), 16,
                           sx32(pixels), sx32(limit), sx32(base + 0x5000)]
        # This direct section-entry fixture bypasses m7_submit's register setup.
        cpu.regs[6], cpu.regs[3] = int(dual), 0
        if dual:
            cpu.write(s['m7_affine'], FIRST << 16 | (FIRST + height))
        cpu.memory_writes.clear()
        cpu.execute(s['m7_section'], s['m7_advance'], 2200)
        expected = b''.join(packet(y, min(8, FIRST + height - y), pixels)
                            for y in range(FIRST, FIRST + height, 8))
        if active:
            env = int.from_bytes(bytes((red << 3, green << 3, blue << 3, 255)), 'big')
            prefix = struct.pack('>QIIQ', sync, 0x3b000000, env, combine(section[56] & 128))
            restore = struct.pack('>QQ', sync, original)
            if spans:
                # The loaded CI8 strip is partitioned once. Every rectangle must
                # sample the source at its own X, including both edge pixels.
                def rect(left, right):
                    assert 0 <= left < right <= 256
                    y = (FIRST + 16) * 4
                    return struct.pack('>4I', 0x24000000 | ((12 + right) << 14) | (y + height * 4),
                                       0x04000000 | ((12 + left) << 14) | y, left << 21, 0x04000400)
                covered = b''.join(rect(l, r) for l, r in spans)
                gaps = zip([0] + [r for l, r in spans], [l for l, r in spans] + [256])
                uncovered = b''.join(rect(l, r) for l, r in gaps if l < r)
                expected = prefix + expected[8:48] + covered + restore + uncovered
                assert cpu.regs[3] == 0
            else:
                expected = prefix + expected[8:] + restore
        assert len(expected) <= min(0x440, space)
        assert cpu.blob(commands, len(expected)) == expected
        struct.pack_into('>IH', section, 0, commands, len(expected) - 1)
        assert cpu.blob(base, 64) == section
        assert cpu.regs[19] & 0xffffffff == commands + len(expected)
        for addr, size, _ in cpu.memory_writes:
            assert any(0 <= addr - (start & 0x1fffffff) <= length - size
                       for start, length in [(commands, len(expected)), (base, 6)])

    for slot in (0, 4):
        for height in (1, 2, 8, 9, 28, 112):
            for color in ((15, 15, 0), (1, 3, 5), (15, 0, 15), (0, 1, 0)):
                exercise(slot, height, color, True)
                exercise(slot, height, color, True, changes=[(56, 0x21)])
        color = (14, 8, 3)
        for height in (1, 3, 8):
            for left, right in ((1, 255), (0, 254), (0, 0), (255, 255), (81, 124)):
                bounds = ((46, left), (47, right))
                exercise(slot, height, color, True, changes=bounds, spans=((left, right + 1),))
            for a, b, c, d in ((0, 0, 1, 255), (9, 22, 32, 33), (0, 5, 25, 255), (33, 64, 251, 250)):
                pair = ((46, a), (47, b), (48, c), (49, d), (52, 0xa0), (56, 0x3d))
                spans = ((a, b + 1), (c, d + 1)) if c <= d else ((a, b + 1),)
                exercise(slot, height, color, True, changes=pair, spans=spans, dual=True)
        for extra in (((54, 4),), ((54, 8),), ((54, 12),), ((48, 45), (49, 98)), ((46, 91),)):
            exercise(slot, 2, color, False, changes=pair + extra)
        for opts in (dict(space=1080), dict(layers=1), dict(static=True), dict(light=15)):
            exercise(slot, 1, color, False, changes=bounds, **opts)
        exercise(slot, 1, color, True, changes=bounds, spans=((81, 125),), space=1088)
        exercise(slot, 9, color, False, changes=bounds)
        for pos, val in ((52, 0x30), (52, 0x60),
                         (55, 0x12), (55, 0x11), (55, 0x50), (56, 0xe1),
                         (56, 0x80), (56, 0x41), (56, 0), (57, 1), (58, 0x10), (60, 1)):
            exercise(slot, 8, color, False, changes=[(pos, val)])
        for bad in ((16, 0, 0), (0, 16, 0), (0, 0, 16), (0, 0, 0)):
            exercise(slot, 8, bad, False)
        exercise(slot, 8, color, False, light=15)
        exercise(slot, 8, color, False, static=True)
        # Either side of the last legal extra packet, aligned to 8 bytes.
        exercise(slot, 1, color, False, space=920)
        exercise(slot, 1, color, True, space=928)


def retirement(memory, s):
    # A stopped SP can still have DP reads in flight. Never write texture
    # data on a timeout, start a frozen DP or clear an older interrupt.
    class Device(CPU):
        sent = None

        def read(self, address, size=4):
            if address == 0xa410000c:
                if self.sent is not None:
                    return 0x21 if case == 'stuck' or self.steps - self.sent < 40 else 1
                return {'idle': 1, 'frozen': 0x23, 'busy': 0x741}.get(case, 0x21)
            if address == 0xa4100008:
                return 0xf60 if self.sent is not None else 0
            if address == 0xa430000c:
                return 32 if case == 'unmasked' else 8
            if address == 0xa4300008:
                return 32 if case == 'pending' or self.sent is not None else 0
            return super().read(address, size)

        def write(self, address, value, size=4):
            if address == 0xa4100004:
                self.sent = self.steps
            super().write(address, value, size)

    for case in ('idle', 'frozen', 'unmasked', 'busy', 'stuck', 'pending', 'retire'):
        cpu = Device(memory.copy())
        cpu.pattern()
        cpu.allow_rcp_writes = True
        cpu.write(s['m7_span'], (115 << 16) | 218)
        ok = case in ('idle', 'pending', 'retire')
        cpu.execute(s['m7_prepare'], s['m7_idle'] if ok else s['m7_continue'], 800000)
        expected = [(AFFINE_COUNT, 4, 0)]
        if case in ('pending', 'retire', 'stuck'):
            expected += [(0x4100000, 4, 0xf58), (0x4100004, 4, 0xf60)]
        if case == 'retire':
            expected.append((0x4300000, 4, 0x800))
        assert [w for w in cpu.memory_writes if w[0] >= 0x4000000] == expected
        assert not any(ROWS <= a < ROWS + 0x7000 or 0xf0000 <= a < 0xf2300
                       for a, _, _ in cpu.memory_writes)


def project(y, row, sel):
    h, v, a, b, c, d, cx, cy = row

    def origin(x, p, q):
        u, w = h - cx, v - cy
        u = u % 1024 - (1024 if u < 0 else 0)
        w = w % 1024 - (1024 if w < 0 else 0)
        return (4 * x + u * p // 64 + w * q // 64 + (y + 1) * q // 64) << 14

    return struct.pack('>iihhI', origin(cx, a, b), origin(cy, c, d), a, c,
                       0xfc000000 if sel else 0)


def affine_rows(cpu, s, latch):
    # Exercise the CPU producer up to the overlay DMA, including both queues.
    rows = [(1027 - i, -1025 + i, 255 + i, -117, 93 - i, 271, -3, 2) for i in range(9)]
    cpu.write(s['m7_span'], 0)
    assert s['rsp_zrows_text_size'] == 1000 and s['rsp_zrows_text_start'] % 8 == 0

    def frame(slot, result, sel=0, dirty=None, count=1023, overflow=0):
        for i, row in enumerate(rows):
            latch(FIRST + i, row, sel=sel)
        end = FIRST + len(rows)
        assert cpu.read(s['m7_affine']) == (FIRST << 16 | end)
        assert cpu.read(s['m7_affine_sel']) == sel and not cpu.read(s['m7_span'])
        event = cpu.read(s['hcomp_cgram_event_queues'] + slot)
        base = cpu.read(s['sect_queues'] + slot)
        flags = cpu.read(s['dirty_queues'] + slot)
        sections = b''.join(bytes(61) + bytes((7, 0, y)) for y in (FIRST, end, 240))
        cpu.memory.update(enumerate(sections, base & 0x1fffffff))
        cpu.write(s['hcomp_cgram_event_count'], count, 2)
        cpu.write(s['hcomp_cgram_event_overflow'], overflow, 1)
        if dirty is not None:
            cpu.write(flags + dirty, 1, 1)
        cpu.pattern(slot)
        cpu.regs[13] = slot
        regs, hi, lo = cpu.regs[:], cpu.hi, cpu.lo
        cpu.memory_writes.clear()
        cpu.execute(s['m7_prepare'], s['m7_continue'], 20000)
        assert (cpu.hi, cpu.lo) == (hi, lo)
        assert all(cpu.regs[i] == regs[i] for i in (7, 12, 13, 14, *range(16, 32)))
        assert not cpu.read(s['m7_affine'])
        io = [(AFFINE_COUNT, 4, 0)]
        if result == 'render':
            io += [(0x4040000, 4, 0x13a8), (0x4040004, 4, s['rsp_zrows_text_start']),
                   (0x4040008, 4, 999), (0x4000ea8, 4, 0x00010203),
                   (0x4000eac, 4, 0x04050607), (AFFINE_COUNT, 4, len(rows))]
        assert [w for w in cpu.memory_writes if w[0] >= 0x4000000] == io
        expected = bytearray(sections)
        commands = b''
        if result != 'fallback':
            headers = b''.join(project(FIRST + i, row, sel) for i, row in enumerate(rows))
            assert cpu.blob(event + 0x6000, len(headers)) == headers
            commands = b''.join(packet(y, min(8, end - y), event + 0x8000)
                                for y in range(FIRST, end, 8))
            assert cpu.blob(event + 0x2000, len(commands)) == commands
            struct.pack_into('>IH', expected, 64, event + 0x2000, len(commands) - 1)
        else:
            assert not cpu.read(s['m7_cached'])
        assert cpu.blob(base, len(sections)) == expected
        # Reject writes to palette events, the other queue, CI8 or reused headers.
        assert cpu.read(s['m7_released']) == (slot ^ 12 if result == 'render' else 0)
        allowed = [(s['m7_cached'], 4), (s['m7_saved'], 144), (s['m7_affine'], 4),
                   (s['m7_released'], 4),
                   (base + 64, 6 if commands else 0),
                   (event + 0x2000, len(commands)),
                   (event + 0x6000, 0 if result == 'reuse' else 16 * len(rows))]
        for addr, size, _ in cpu.memory_writes:
            if addr < 0x4000000:
                assert any(0 <= addr - (p & 0x1fffffff) <= n - size for p, n in allowed), hex(addr)
        if dirty is not None:
            cpu.write(flags + dirty, 0, 1)

    for slot in (0, 4):
        frame(slot, 'render')
    frame(0, 'reuse')
    frame(4, 'reuse', dirty=512)
    for slot, dirty in ((0, 511), (4, 0)):
        frame(slot, 'render', dirty=dirty)
        frame(slot ^ 4, 'render')
        frame(slot, 'reuse')
    # A change to any of the eight source halfwords invalidates both queues.
    for field in range(8):
        original = rows[3]
        rows[3] = tuple(x ^ (i == field) for i, x in enumerate(original))
        frame(0, 'render')
        rows[3] = original
        frame(4, 'render')
        frame(0, 'render')
        frame(4, 'reuse')
    frame(0, 'render', sel=0xc0)
    frame(4, 'render', sel=0xc0)
    frame(0, 'reuse', sel=0xc0)
    frame(4, 'fallback', sel=0xc0, count=1024)
    frame(0, 'render', sel=0xc0)
    frame(4, 'render', sel=0xc0)
    frame(0, 'fallback', sel=0xc0, overflow=1)
    frame(4, 'render', sel=0xc0)
    frame(0, 'render', sel=0xc0)
    frame(4, 'reuse', sel=0xc0)
    rows = rows[:7]
    frame(4, 'fallback')
    rows.append(rows[0])
    frame(4, 'fallback')
    rows[-1] = rows[1]
    frame(4, 'render')

    # Just inside and outside signed 16.16 at either endpoint, on each axis.
    for axis in (0, 1):
        for start in (False, True):
            for sign in (1, -1):
                for valid in (True, False):
                    center = -int(valid == (sign > 0))
                    row = [0] * 8
                    row[6 + axis] = center
                    row[0] = row[6] + (0 if start else 769)
                    row[1] = row[7] + (1024 - (FIRST + 4) if start else 0)
                    row[2 + axis * 2] = sign * (-2 if start else 8192)
                    row[3 + axis * 2] = sign * (8192 if start else 0)
                    rows[3] = row
                    frame(0, 'render' if valid else 'fallback')


def early_blank(memory, s):
    # The last call from rsp_frame still closes the current section.
    # A second dirty line must not write past the handed stream, or
    # behind the start of the next queue. HDMA must still be reached.
    cpu = CPU(memory.copy())
    for a, b in (('frame_done', 'cur_line'), ('cooldown', 'section_vals')):
        assert (s[a] + 0x8000) >> 16 == (s[b] + 0x8000) >> 16
    base = cpu.read(s['sect_queues'])
    other = cpu.read(s['sect_queues'] + 4)
    event = cpu.read(s['hcomp_cgram_event_queues'])
    cpu.write(s['section_ptr'], base + 64)
    cpu.write(s['bg_mode'], 7, 1)
    cpu.write(s['stat_flags'], 128, 1)
    cpu.write(s['frame_done'], 128, 1)
    cpu.write(s['hcomp_cgram_event_count'], 1022, 2)
    cpu.write(s['hcomp_cgram_event_ptr'], event + 4088)
    cpu.pattern()
    cpu.regs[4] = 211
    cpu.execute(s['make_section'], max_steps=180)
    assert cpu.read(base + 63, 1) == 210
    assert cpu.read(s['hcomp_cgram_event_count'], 2) == 1023
    assert cpu.read(event + 4088) & 0x8000
    cpu.write(s['section_ptr'], other)
    for y in range(212, 240):
        cpu.write(s['cur_line'], y, 2)
        cpu.write(s['sect_status'], 0x100, 2)
        cpu.memory_writes.clear()
        cpu.execute(s['m7_latched'], s['trigger_hdma'], 36)
        assert cpu.memory_writes == [(s['sect_status'] & 0x1fffffff, 2, 0x100)]
    # The normal raster still emits the dirty section, with the selected
    # precision's original cooldown increment and shift.
    cpu.write(s['frame_done'], 0, 1)
    cpu.write(s['precision_set'], 8, 1)
    cpu.write(s['cooldown'], 23, 1)
    cpu.write(s['section_ptr'], other + 64)
    cpu.write(s['cur_line'], 58, 2)
    cpu.execute(s['m7_latched'], s['trigger_hdma'], 220)
    assert cpu.read(other + 63, 1) == 57
    assert cpu.read(s['hcomp_cgram_event_count'], 2) == 1024
    assert cpu.read(s['cooldown'], 1) == (23 + cpu.read(s['section_vals'] + 11, 1)) & 255
    assert cpu.read(s['sect_status'], 2) == 23 >> cpu.read(s['section_vals'] + 9, 1)


def projection_cache(words):
    """Check the linked cache geometry, empty tags and lane carry."""
    def at(offset, *ops):
        assert words[offset // 4:offset // 4 + len(ops)] == ops, hex(offset)

    # Drain the previous display list before borrowing command memory.
    # Save the extra 800 bytes in the common IMEM prefix, spill DMEM,
    # restore DMEM, restore the saved bytes, then reload that prefix.
    at(0x008, 0x8c120ea0, 0x319100ff, 0x8c140bd8, 0x26526000, 0x26532000,
       0x40085800, 0x31080740, 0x1500fffd, 0x341ef000, 0x03d3f021,
       0x24041000, 0x27c50720, 0x0c0007d1, 0x2406031f,
       0x24040440, 0x03c02825, 0x0c0007c3, 0x24060a3f)
    at(0x2e4, 0x24040440, 0x03c02825, 0x0c0007d1, 0x24060a3f,
       0x24041000, 0x27c50720, 0x0c0007c3, 0x2406031f,
       0x8c050e90, 0x0c0007d1, 0x24a5fc58,
       0x24040040, 0x0800041c, 0x240603ff)
    assert 0x1000 + 0x320 <= 0x13a8
    assert 0x440 + 0xa40 == 0xe80 < 0xe90
    for queue, limit in ((0xbf000, 0xd7000), (0xd7000, 0xef000)):
        rows_end = queue + 0x8000 + 240 * 256
        assert rows_end == queue + 0x17000
        assert rows_end + 0x720 + 0x320 == rows_end + 0xa40 <= limit
    # Pair adjacent affine headers inside the saved/restored DMEM scratch.
    # Verify each branch delay, DMA extent, load and loop.
    at(0x0fc, 0x3b180010, 0x17000004, 0x37040a00, 0x02402825,
       0x0c0007d1, 0x2406001f, 0xc8902000, 0x26520010)
    # The previous row is read only by DMA until the fence. Header
    # reads and the final restore can use the one remaining queue slot.
    at(0x2c0, 0x40800000, 0x40930800, 0x240600ff, 0x40861800,
       0x2631ffff, 0x1620ff89, 0x26730100, 0x900c00ff, 0xca142004)
    at(0x1bc, 0x40083000, 0x1500fffe, 0x2419007f)
    assert 0x1c0 + 4 + 4 * signed(words[0x1c0 // 4], 16) == 0x1bc
    at(0x098, 0x3c0b0070, 0x356b8000)
    at(0x0ac, 0xac0b0a4c)
    # 8000 at A4E is compared to the unsigned, unflagged map key.
    assert all(v != 0x8000 for v in (*range(0, 0x8000, 2), 0x7f))
    assert 0x100 + 4 + 4 * signed(words[0x100 // 4], 16) == 0x114
    assert 0x2d4 + 4 + 4 * signed(words[0x2d4 // 4], 16) == 0xfc
    # Both halves are free: map cache ends at A00 and the next vector
    # scratch begins at A20. Existing character banks remain disjoint.
    assert 0x600 + 0x400 == 0xa00
    assert 0xa00 + 32 == 0xa20
    assert 0x440 <= 0xa00 < 0xa20 <= 0xe80
    for queue in (0xbf000, 0xd7000):
        begin, end = queue + 0x6000, queue + 0x8000
        assert begin % 32 == 0
        # Any single or packed dual run publishes a contiguous count of
        # at most 240 rows; the last odd pair reads one unused header.
        for count in range(1, 241):
            for start in range(min(count, 9)):
                packed = (start << 12) | (count - start)
                assert packed & 255 == count - start
                assert packed >> 8 == start * 16
                assert end + ((packed >> 8) << 4) + (packed & 255) * 256 == end + count * 256
                dma, half = [], 16
                for row in range(start, count):
                    ptr = begin + row * 16
                    half ^= 16
                    if not half:
                        dma.append(ptr)
                        assert ptr % 16 == 0 and ptr + 32 <= end
                    assert dma[-1] + half == ptr
                    assert 0xa00 + half + 16 <= 0xa20
                assert len(dma) == (count - start + 1) // 2
                assert dma[-1] + 32 - (begin + count * 16) == ((count - start) & 1) * 16

    # Clear map tags to zero and character tags to FFFF.
    at(0x050, 0x4a0e73ac, 0x240909a0, 0x24100a20, 0x4a0e736b,
       0xe92d200c, 0x25290010, 0x1530fffd, 0xe92e2013,
       0x2417807f, 0x24150a4e, 0x2407ffff, 0x24180010)
    tags = range(0x9a0, 0xa20, 16)
    assert [v + 192 for v in tags] == list(range(0xa60, 0xae0, 16))
    assert [v + 16 + 304 for v in tags] == list(range(0xae0, 0xb60, 16))
    at(0x31c, 0x01764823, 0x1137002c, 0x33e60fe0, 0x00097203,
       0x000e58c0, 0x01695821, 0x316b03ff, 0x000b68c2,
       0x81a80ae0, 0x916f0601, 0x00063102, 0x150e0016, 0x94c609da)
    at(0x3a4, 0x25640600, 0x31257ff8, 0x40840000, 0x02852821,
       0x40850800, 0x40801000, 0xa1ae0ae0, 0x40083000,
       0x1500fffe, 0, 0x1000ffe0, 0x916f0601)
    # The RSP rounds an encoded transfer length of zero up to eight.
    assert (0 | 7) + 1 == 8
    # A map line has eight bytes. The slot and signed tag together
    # must name a unique line even for the first and last pages.
    seen = {}
    for key in range(0, 0x8000, 2):
        descriptor = signed(key | 0x8000, 16)
        assert descriptor != signed(0x807f, 16)
        offset = (descriptor + ((descriptor >> 8) << 3)) & 0x3ff
        assert offset == (descriptor + ((descriptor >> 5) & 0x3f8)) & 0x3ff
        slot = ((key >> 3) + (key >> 8)) & 127
        # The SP DMA address selects an aligned eight-byte line. Retain
        # the low bits of the scalar address for the interleaved map byte.
        assert (0x600 + offset) & 0x1ff8 == 0x600 + 8 * slot
        assert offset & 7 == key & 6
        tag = descriptor >> 8
        assert -128 <= tag < 0 and 0xae0 + slot < 0xb60
        assert seen.setdefault((slot, tag), key & ~7) == key & ~7
        assert 0x600 + 8 * slot + (key & 6) + 1 < 0xa00
    assert len(seen) == 4096

    # LPV builds lanes 0..7 shifted by eight. SPV at element 8
    # stores twice each slot index. The last six use the upper bank.
    # Read the packed lane seed at EA8 and apply the prefix only to
    # input and output pointers, after computing the fixed spill area.
    at(0x0b0, 0xca0f2002, 0xc8123055, 0x000c4202, 0x02489021,
       0x00084100, 0x02689821, 0x4b9874ea, 0xea142004,
       0x4b92936c, 0xea12340d, 0x3c081012, 0x35082a2c, 0xac080a90,
       0xac080ad4, 0xea0d3415, 0x3c082e30, 0x35083234, 0xac080a94, 0xac080ad0)
    # The seed and the lookahead both write v10. The loop starts just
    # after the seed, reads v10 at stage 4 and only then reuses it.
    at(0x1c4, 0x2419007f, 0x4b0f0a84)
    at(0x1f0, 0x4b6f5168)
    at(0x28c, 0x4b0f0a84)
    at(0x2b8, 0x1780ffc4)
    at(0x350, 0x15e70003, 0x31ee004f, 0x03e00008, 0x02c65821,
       0x91ce0a88, 0x000f29c0, 0x02852821, 0x95c80a70,
       0x000eb180, 0x26d60100, 0x110f0008, 0x01e03825,
       0x40960000, 0x40850800, 0x40991000, 0xa5cf0a70,
       0x40083000, 0x1500fffe, 0, 0x03e00008, 0x02c65821)
    table = [(i << 8) >> 7 for i in range(8)] + list(bytes.fromhex("10122a2c2e303234"))
    alternate = [2 * (i ^ 4) for i in range(8)] + table[12:] + table[8:12]
    lookup = {0xa88 + i: v for i, v in enumerate(table)}
    lookup.update({0xac8 + i: v for i, v in enumerate(alternate)})
    assert max(lookup) < 0xae0
    slots = {}
    for tile in range(256):
        key = (tile & 15) ^ ((tile >> 4) & 4)
        entry = lookup[0xa88 + (tile & 0x4f)]
        assert entry == table[key]
        assert entry % 2 == 0 and 0xa70 + entry + 1 < 0xab0
        assert all(0xa70 + entry + off not in lookup for off in (0, 1))
        base = 0x100 + (entry << 6)
        assert base == (0x100 + key * 128 if key < 10 else 0xb80 + (key - 10) * 128)
        assert 0x100 <= base <= 0x580 or 0xb80 <= base <= 0xe00
        assert slots.setdefault(entry, key) == key
    assert len(slots) == 16
    for tile in range(192):
        assert lookup[0xa88 + (tile & 0x4f)] != lookup[0xa88 + ((tile + 64) & 0x4f)]

    # Broadcast lane seven after the comparison and preserve it across LRV.
    at(0x1a0, 0x4a0c2b21, 0x4a113b67, 0x4be5732a)
    at(0x27c, 0xea052003, 0xcaac2801)
    at(0x298, 0x4a0c2b21, 0xc9740380, 0x4a113b67, 0xea072001, 0x4be5732a)


def gather_links(code, slot):
    """Use the runtime IMEM address to check each BLTZAL return PC."""
    words = struct.unpack('>250I', code)
    projection_cache(words)
    # On a map change, mask out the 32-byte IMEM segment, scale it down
    # and read the current pixel offset from the A30 halfword array.
    decode = (0x33e60fe0, 0x00063102, 0x94c609da)
    # All lookups mask the link in the exterior branch delay slot.
    # A miss keeps the lane halfword and reloads the character after DMA.
    assert words[0x324 // 4] == decode[0]
    assert words[0x344 // 4] == words[0x3d4 // 4] == decode[1]
    assert words[0x34c // 4] == decode[2]
    assert words[0x340 // 4] == words[0x3d0 // 4] == 0x916f0601
    assert words[0x3dc // 4] == 0x00007825
    for offset, target in ((0x320, 0x3d4), (0x348, 0x3a4), (0x3cc, 0x350), (0x3d8, 0x34c)):
        assert offset + 4 + 4 * signed(words[offset // 4], 16) == target
    calls = [i for i, op in enumerate(words) if op >> 26 == 1 and op >> 16 & 31 == 16]
    assert len(calls) == 8
    targets = set()
    for lane, i in enumerate(calls):
        op = words[i]
        reg = 10 if lane % 2 == 0 else 12
        assert op >> 21 & 31 == reg
        assert words[i + 1] == 0x02c05821 | (reg << 16)  # addu t3, s6, descriptor
        target = i + 1 + signed(op, 16)
        targets.add(target)
        assert 0 <= target < len(words) and words[target] == 0x01764823  # subu t1, t3, s6
        link = slot + 4 * i + 8
        address = ((link & 0xfe0) >> 4) + (decode[2] & 0xffff)
        assert address == 0xa30 + 2 * lane, (lane, hex(link), hex(address))
    assert len(targets) == 1
    # Each texel is gathered in order before the next cache lookup.
    gathers = [i for i, op in enumerate(words) if op & ~0x780 == 0xc9740000]
    assert [words[i] for i in gathers] == [0xc9740000 | (lane << 7) for lane in range(8)]
    assert words.count(0xeb94181f) == 1
    store = words.index(0xeb94181f)
    for call, read, limit in zip(calls, gathers, calls[1:] + [store]):
        assert call + 1 < read < limit


def overlay(memory, s, rsp_path):
    # The prepass is linked at the start of IMEM but loaded into the
    # renderer slot. Check the resident jump ABI against both executables.
    cpu = CPU(memory)
    start = s['rsp_zrows_text_start']
    assert start % 8 == 0 and s['rsp_zrows_text_end'] - start == 0x3e8
    code = cpu.blob(start, 0x3e8)
    resident = None
    for name in ('rsp_main', 'rsp_mode7'):
        rsp, symbols = load_elf(Path(rsp_path).with_name(name + '.elf'))
        addresses = {k: v & 0x1fff for k, v in symbols.items()}
        assert addresses['draw_bg'] == 0x13a8 and addresses['draw_mode7_entry'] == 0x1788
        # The core only loads the renderer slot of rsp_mode7. The rest of its text
        # is in the ELF file; the image has other slots there, see the Makefile.
        imem = CPU(rsp).blob(symbols['main'], 4096)
        assert cpu.blob(s[name + '_text_start'] + 0x3a8, 0x3e8) == imem[0x3a8:0x790]
        gather_links(code, addresses["draw_bg"])
        fixed = imem[:0x3a8] + imem[0x790:]
        assert resident is None or fixed == resident
        resident = fixed
        assert struct.unpack_from('>I', code)[0] == 0x08000000 | addresses['overlay_load_main'] >> 2
        assert struct.unpack_from('>I', code, 0x3e0)[0] == 0x08000000 | addresses['overlay_load_mode7'] >> 2
        targets = {(op >> 26, (op & 0x3ffffff) << 2) for op, in struct.iter_unpack('>I', code)
                   if op >> 26 in (2, 3)}
        outside = {(op, addr) for op, addr in targets if not 0x13a8 <= addr < 0x1790}
        assert outside == {(2, addresses[k]) for k in ('overlay_load_main', 'overlay_load_mode7',
                                                        'resume_dirty')} | {
            (3, addresses['dma_read']), (3, addresses['dma_write'])}


def rows(main_path, rsp_path):
    memory, s = load_elf(main_path)
    overlay(memory, s, rsp_path)
    color_packets(memory, s)
    retirement(memory, s)
    early_blank(memory, s)
    handoff = CPU(memory.copy())
    handoff.allow_rcp_writes = True
    handoff.pattern()
    handoff.execute(s['menu_return'], s['frame_mask'] + 4, 32)
    assert handoff.memory_writes[-1] == (0x430000c, 4, 0x40)
    cpu = CPU(memory)
    cpu.allow_rcp_writes = True
    cpu.enforce_hilo_spacing = True
    assert s['__bss_end'] <= RECORDS and s['m7a'] % 8 == s['m7_saved'] % 8 == 0
    imem, r = load_elf(rsp_path)
    rsp = CPU(imem)
    assert rsp.blob(0x4000f58, 8) == bytes.fromhex('2900000000000000')
    rng = random.Random(7)
    # Rotation and the existing tile renderer still share the resident helper.
    for i in range(2048):
        shift = 3 + i % 2
        step = rng.randrange(-32768, 32768)
        dy = rng.randrange(-32768, 32768) * (i // 2 % 8)
        dx = step * ((1 << shift) - 1)
        corners = (0, dx, dy, dx + dy)
        rsp.pattern(i)
        rsp.regs[2], rsp.regs[5], rsp.regs[15] = dy, step, shift
        rsp.execute(r['min_max'], max_steps=16)
        assert signed(rsp.regs[2], 32) == min(corners)
        assert signed(rsp.regs[3], 32) == max(corners)
        assert rsp.regs[15] == shift
    vram = bytearray(rng.randbytes(65536))
    vram[1], vram[32767] = 0, 255  # First two rows read bytes 0 and 32766.
    data = [(0, 0, 878, 0, 0, 0, 0, 0), (1023, 1023, 879, 0, 0, 0, 1023, 1023),
            (3073, -1026, 1021, 0, 0, -257, 0, 128), (-1021, -1025, 1127, 0, 0, -257, 12, 127),
            (1025, 2049, 1023, 0, 0, 257, 0, 0)]
    while len(data) < 112:
        h, v = rng.randrange(-4096, 4096), rng.randrange(-4096, 4096)
        cx, cy = rng.randrange(1024), rng.randrange(1024)
        data.append((h, v, rng.randrange(878, 4096), 0, 0, rng.randrange(-900, 901), cx, cy))
    cpu.write(s['fb_border'], 8, 1)
    cpu.write(s['tm'], 1, 1)
    assert s['hvbjoy'] % 2 == 0 and s['m7_gate'] == s['hvbjoy'] + 1

    def select(value, mode):
        cpu.pattern(value)
        cpu.regs[5] = mode
        cpu.execute(s['write_bgmode'], max_steps=48)
        expected = (mode & 0xf0) | 8 if mode & 15 == 9 else mode & 0xf7
        cpu.regs[5] = value
        cpu.execute(s['write_m7sel'], max_steps=24)
        assert cpu.read(s['m7_gate'], 1) == cpu.read(s['bg_mode'], 1) == expected
        assert cpu.read(s['m7sel'], 1) == value

    for mode, sel in ((7, 0xc0), (0, 0), (9, 0x80), (4, 0x41), (0xf9, 0xc0), (0xf7, 0xc0), (7, 0x7f)):
        for status in (0, 1, 128, 129):
            cpu.write(s['hvbjoy'], status, 1)
            select(sel, mode)
            cpu.regs[21] = 300
            cpu.execute(s['read_hvbjoy'], max_steps=12)
            assert cpu.regs[2] == status
            if status & 128:
                cpu.execute(s['run_line'], s['next_line'], 12)
    cpu.write(s['hvbjoy'], 0, 1)

    def latch(y, row, mode=7, sel=0xc0):
        select(sel, mode)
        cpu.pattern(y)
        cpu.regs[16] = 0xffee if y == FIRST + 3 else y + 1  # V-count IRQ replaced s0.
        cpu.write(s['cur_line'], y + 1, 2)
        memory.update(enumerate(struct.pack('>8h', *row), s['m7hofs'] & 0x1fffffff))
        cpu.memory_writes.clear()
        cached = cpu.read(s['m7_cached'])
        cpu.execute(s['m7_latch'], s['m7_latched'], 100)
        span, record = s['m7_span'] & 0x1fffffff, (RECORDS & 0x1fffffff) + 16 * y
        ranges = [(s[k] & 0x1fffffff, 4) for k in ('m7_affine', 'm7_affine_sel', 'm7_flip', 'm7_flip_sel')]
        for addr, size, value in cpu.memory_writes:
            if addr == (s['m7_cached'] & 0x1fffffff):
                assert cached >> 31 and size == 4 and value == 0
                continue
            assert (span <= addr <= span + 4 - size or record <= addr <= record + 16 - size
                    or any(a <= addr <= a + n - size for a,n in ranges))

    def capture(count):
        for i, row in enumerate(data[:count]):
            latch(FIRST + i, row)

    # Prefix, eligible runs, other mode, flagged and trailing sections.
    ends = (127, 128, 138, 162, 187, 188, 189, 212, 239, 240, 240)
    sections = b''.join(bytes(range(61)) + bytes((1 if i == 5 else 7,
                                                  0x80 if i == 6 else (i % 2) * 0x40, end))
                        for i, end in enumerate(ends))

    def prepare(slot, count, changed):
        base = cpu.read(s['sect_queues'] + slot) & 0x1fffffff
        memory.update(enumerate(sections, base))
        memory.update(enumerate(vram, s['vram'] & 0x1fffffff))
        cpu.pattern(slot)
        cpu.regs[13] = slot
        regs, hi, lo = cpu.regs[:], cpu.hi, cpu.lo
        cpu.memory_writes.clear()
        cpu.execute(s['m7_prepare'], s['m7_continue'], 650000)
        assert cpu.memory_writes.pop(0) == (AFFINE_COUNT, 4, 0)
        assert (cpu.hi, cpu.lo) == (hi, lo)
        assert all(cpu.regs[i] == regs[i] for i in (7, 12, 13, 14, *range(16, 32)))
        assert cpu.read(s['m7_cached']) == ((FIRST << 16) | (FIRST + count) if count else 0)
        for i, row in enumerate(data[:count]):
            assert cpu.blob(PIXELS + 256 * i, 256) == sample(FIRST + i, row, vram), i

        expected, commands = bytearray(sections), bytearray()
        allowed = [(s['m7_cached'] & 0x1fffffff, 4), (s['m7_saved'] & 0x1fffffff, 144),
                   (ROWS + 0x7000, count * 16)]
        for i in range(2, len(ends)):
            if ends[i] > FIRST + count:
                break
            if sections[64 * i + 61] != 7 or sections[64 * i + 62] & 0x80 or ends[i] <= ends[i - 1]:
                continue
            ptr = COMMANDS + len(commands)
            for y in range(ends[i - 1], ends[i], 8):
                commands.extend(packet(y, min(8, ends[i] - y)))
            size = COMMANDS + len(commands) - ptr
            struct.pack_into('>IH', expected, 64 * i, ptr, size - 1)
            allowed.append((base + 64 * i, 6))
            # Check the actual DMA and DP register writes at the RSP boundary.
            imem.update(enumerate(cpu.blob(base + 64 * i, 64), 0xb80))
            rsp.regs[9] = 1
            rsp.cp_writes.clear()
            # A short packet without windows branches back. After a wait the return
            # address has only the 13 bits that the RSP looks at.
            short = size - 1 < 0x240 and not any(sections[64 * i + 59:64 * i + 61])
            rsp.execute(r['draw_mode7_entry'], r['next_layer'] & (0xffffffff if short else 0x1fff), 64)
            assert rsp.cp_writes == [(0, 0), (1, ptr), (2, size - 1), (8, 0), (9, size)]
        assert cpu.blob(base, len(sections)) == expected
        assert cpu.blob(COMMANDS, len(commands)) == commands
        allowed.append((COMMANDS & 0x1fffffff, len(commands)))
        stores = []
        scratch = []
        for addr, size, _ in cpu.memory_writes:
            if SCRATCH <= addr < SCRATCH + 96:
                scratch.append((addr, size))
                continue
            if ROWS <= addr < ROWS + 0x7000:
                stores.append((addr - ROWS, size))
            else:
                assert any(p <= addr and addr + size <= p + n for p, n in allowed), hex(addr)
        outside = 0
        for i in changed:
            _, v, _, _, _, d, _, cy = data[i]
            delta = (v - cy) % 1024 - (1024 if v < cy else 0)
            y = cy + (delta*d // 64 + (FIRST+i+1)*d // 64) // 4
            outside += not 0 <= y < 1024
        assert scratch == exterior_scratch() * outside
        assert stores == [(256 * i + j, 8) for i in changed for j in range(0, 256, 8)]

    for y, mode, sel in [(-1, 7, 0xc0), (240, 7, 0xc0), (0, 1, 0xc0), (0, 7, 0xc2),
                         (0, 7, 3), (0, 7, 0x80), (0, 6, 0)]:
        latch(y, data[0], mode, sel)
        assert not cpu.memory_writes
    for a, b, c in [(877, 0, 0), (878, 1, 0), (878, 0, -1)]:
        latch(0, (0, 0, a, b, c, 256, 0, 0))
        assert cpu.read(s['m7_span']) == 0 and cpu.read(s['m7_affine']) == 1
        assert cpu.read(s['m7_affine_sel']) == 0xc0
        cpu.write(s['m7_affine'], 0)

    cpu.write(s['tm'], 0, 1)
    latch(0, data[0])
    assert not cpu.memory_writes
    cpu.write(s['ts'], 1, 1)
    cpu.write(s['stat_flags'], 128, 1)
    latch(0, data[0])
    assert not cpu.memory_writes
    cpu.write(s['stat_flags'], 0, 1)
    for count in (112, 10):
        capture(count)
        prepare(0, count, range(count))
        prepare(4, count, [])
        if count == 112:
            # Exercise both the longest single DMA and maximum packet count.
            original = sections, ends
            for stride in (112, 1):
                ends = (127, FIRST, *range(FIRST + stride, 241, stride))
                sections = b''.join(bytes(61) + bytes((7, 0, y)) for y in ends)
                prepare(4, count, [])
            sections, ends = original
    # Change only the first half of one tag and only the second half of another.
    data[3] = (-1020, *data[3][1:])
    data[4] = (*data[4][:2], 1024, *data[4][3:])
    capture(10)
    prepare(4, 10, [3, 4])
    for slot, offset in [(0, 0), (4, 32766), (0, 32768)]:
        dirty = cpu.read(s['dirty_queues'] + slot) + offset // 64
        vram[offset] ^= 255
        cpu.write(dirty, 0x1f, 1)
        prepare(slot, 10, range(10) if offset < 32768 else [])
        cpu.write(dirty, 0, 1)
    # A 113-row run must invalidate the previous result and leave the queue intact.
    latch(FIRST - 1, data[0])
    capture(112)
    assert cpu.read(s['m7_span']) == ((FIRST - 1) << 16 | 240)
    prepare(0, 0, [])
    affine_rows(cpu, s, latch)
    print('Mode 7 linked rows, affine projection, cache invalidation and RSP submission passed')


def exterior_rows(path):
    """Run the linked static row selector with signed and wrapping coordinates."""
    memory, symbols = load_elf(path)
    cpu = CPU(memory.copy())
    vram = bytes((i * 37 + (i >> 5) * 19 + (i >> 11) * 73) & 255
                 for i in range(65536))
    cpu.memory.update(enumerate(vram, symbols['vram'] & 0x1fffffff))
    xs = [-2147483648, -262145, -262144, -2049, -2048, -257, -256,
          -1, 0, 1, 255, 256, 2047, 2048, 262143, 262144, 2147483647]
    ys = [-2147483648, -1025, -1024, -9, -8, -1, 0, 7, 8, 1023,
          1024, 1025, 2047, 2147483647]
    steps = [-32768, -878, -1, 0, 1, 255, 256, 877, 878, 879, 2047,
             2048, 32765, 32766, 32767]
    cases = [(x, y, steps[(i * 3 + j) % len(steps)])
             for i, y in enumerate(ys) for j, x in enumerate(xs)]
    rng = random.Random(419)
    cases.extend((rng.randrange(-2**31, 2**31), rng.choice(ys),
                  rng.randrange(-32768, 32768)) for _ in range(32))
    count = 0
    for i, (x, y, step) in enumerate(cases):
        valid_y = 0 <= y < 1024
        row, mapbase = (y & 7) * 16, (y & 0x3f8) * 32
        expected = bytearray()
        cursor = x & 0xffffffff
        for _ in range(256):
            tile = (vram[mapbase + ((cursor >> 10) & 254) + 1]
                    if valid_y and cursor < 0x40000 else 0)
            expected.append(vram[tile * 128 + row + ((cursor >> 7) & 14)])
            cursor = (cursor + step) & 0xffffffff
        cpu.pattern(i)
        cpu.steps = 0
        cpu.regs[8], cpu.regs[9], cpu.regs[13] = sx32(x), sx32(y), sx32(step)
        cpu.regs[23] = sx32(PIXELS)
        cpu.regs[4] = sx32(symbols['vram'] + mapbase)
        cpu.regs[5] = sx32(symbols['vram'] + row)
        preserve = (4, 5, 13, *range(16, 26), 28, 29, 30, 31)
        live = [cpu.regs[j] for j in preserve], cpu.hi, cpu.lo
        cpu.memory_writes.clear()
        cpu.execute(symbols['m7_pixels'] - 12, stop=symbols['m7_next'],
                    max_steps=10000)
        assert cpu.blob(PIXELS, 256) == expected, (x, y, step)
        prefix = [] if valid_y else exterior_scratch()
        assert [a[:2] for a in cpu.memory_writes] == prefix + [
            (ROWS + j, 8) for j in range(0, 256, 8)]
        assert cpu.regs[8] & 0xffffffff == cursor
        assert cpu.regs[14] & 0xffffffff == PIXELS + 256
        assert cpu.regs[15] & 0xffffffff == PIXELS + 256
        assert cpu.regs[6] == int(valid_y)
        assert cpu.regs[3] & 0xffffffffffffffff == int.from_bytes(expected[-8:], "big")
        assert ([cpu.regs[j] for j in preserve], cpu.hi, cpu.lo) == live
        if not valid_y:
            assert cpu.steps < 1150, (x, y, step, cpu.steps)
            count += 1
    assert len(cases) == 270 and count == 189
    print('Mode 7 linked exterior/in-range rows (270 cases) passed')


if __name__ == '__main__':
    rows(sys.argv[1], sys.argv[2])
    exterior_rows(sys.argv[1])
