#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Differential, linked Mode 7 handoff. Run independently of tools on the console."""

from pathlib import Path
from collections import ChainMap
from itertools import product
import random, struct
import argparse
from linked_cpu_regression import CPU, load_elf
from test_mode7_rows import RECORDS, project

MASK = 0x1FFFFFFF


class Core(CPU):
    def read(self, addr, size=4):
        a = addr & MASK
        if a == 0x4040010:
            self.polls += 1
            v = int(self.polls > self.busy)
            if v:
                self.status_before_halt = (
                    self.read(self.sym["m7_phase"]) if "m7_phase" in self.sym else 0
                )
                self.halted = True
            return v
        if a >= 0x4000000:
            assert self.halted, (hex(a), self.polls)
            if a == 0x410000C:
                return 0x23 if self.freeze else 1
            if a == 0x4040018:
                return 0
        return super().read(addr, size)

    def write(self, addr, value, size=4):
        if self.watch:
            a = addr & MASK
            assert any(base <= a <= base + n - size for base, n in self.allowed), (
                hex(a),
                self.allowed,
            )
        return super().write(addr, value, size)


def texels(headers, vram):
    buf = bytearray()
    for x, y, a, c, f in struct.iter_unpack(">iihhI", headers):
        assert f == 0
        for i in range(256):
            u = ((x + i * a * 256) // 65536) % 1024
            v = ((y + i * c * 256) // 65536) % 1024
            tile = vram[1 + 2 * (u // 8 + (v // 8) * 128)]
            buf.append(vram[2 * (64 * tile + 8 * (v % 8) + u % 8)])
    return bytes(buf)


def io_header_zero(seq):
    return [v for a, n, v in seq if a == 0x4000E8C] == [0]


def trial(pair, rows, first, slot, busy, sel, case, ordinal, lease=0):
    end = first + len(rows)
    snaps = []
    for new, (mem, s) in enumerate(pair):
        c = Core(ChainMap({}, mem))
        c.watch = False
        c.sym = s  # The control always goes through normal HALT-first submission.
        # A release reference that predates staging can use the real delay.
        c.busy = busy if new or "m7_phase" not in s else 0
        c.halted = False
        c.polls = 0
        c.freeze = case == "freeze"
        loc = lambda key: s[key] & MASK
        event = c.read(s["hcomp_cgram_event_queues"] + slot) & MASK
        other = c.read(s["hcomp_cgram_event_queues"] + (slot ^ 4)) & MASK
        sect = c.read(s["sect_queues"] + slot) & MASK
        for i, row in enumerate(rows):
            h, v, a, b, z, d, x, y = row
            c.memory.update(
                enumerate(struct.pack(">8h", h, v, x, y, a, b, z, d), (RECORDS & MASK) + 16 * (i + first))
            )
        c.write(s["m7_affine"], 0 if case == "absent" else (first << 16) | end)
        c.write(s["m7_affine_sel"], sel)
        c.write(s["m7_span"], 0)
        c.write(s["m7_cached"], 0x80000000 if case == "cache" else 0)
        c.write(s["m7_flip"], 0xFFFFFFFF if case == "flip" else 0)
        c.write(s["hcomp_cgram_event_count"], 1024 if case == "full" else 1023, 2)
        c.write(s["hcomp_cgram_event_overflow"], int(case == "overflow"), 1)
        c.write(s["queue_id"], slot ^ 4, 1)
        ends = [first, *range(first + 56, end, 56), end, 240]
        sections = b"".join(bytes(61) + bytes((7, 0, y)) for y in ends)
        c.memory.update(enumerate(sections, sect))
        if "m7_released" in s:
            c.write(s["m7_released"], lease)
        data = random.Random(ordinal).randbytes(32768)
        c.memory.update(enumerate(data, loc("vram")))
        c.pattern(ordinal)
        c.regs[13] = slot
        c.regs[3] = 64 * (ordinal % 13)
        c.allow_rcp_writes = True
        c.write(0x4000C00, 0x80243210)
        c.write(0x4000C04, 0x80301234)
        c.memory_writes.clear()
        c.allowed = [(loc("m7_saved"), 144), (event + 0x6000, 16 * len(rows))]
        if new:
            c.allowed.append((loc("m7_phase"), 4))
        if "m7_pre_io" in s:
            c.allowed.append((loc("m7_pre_io"), 16))
        assistable = bool(
            busy
            and new
            and case in ("good", "freeze")
            and len(rows) >= 32
            and sel == 0
            and lease == slot + 8
        )
        prefix = min(8, busy - 1) if assistable else 0
        out0 = event + 0x8000
        if prefix:
            c.allowed.append((out0, 256 * prefix))
        c.watch = True
        # The only allowed pre-retirement writes are private CPU spills and
        # this completed queue's unavailable-to-consumer header reservation.
        c.execute(s["rsp_wait"], s["half_install"])
        c.watch = False
        assert c.halted and c.polls == c.busy + 1 + int(assistable and prefix < 8), (
            busy,
            c.polls,
            prefix,
        )
        state = ([c.regs[i] for i in (3, 4, 5, 6, 7, 12, 13, 14, *range(16, 32))], c.hi, c.lo)
        observe = bool(
            busy
            and new
            and case in ("good", "freeze")
            and len(rows) >= 8
            and rows[0][2:6] != rows[-1][2:6]
        )
        attempt = bool(busy and new and case not in ("flip", "cache", "absent"))
        status = 1 + 4 * prefix if observe else 2 if attempt else 0
        assert c.status_before_halt == status, (
            case,
            slot,
            busy,
            c.status_before_halt,
            status,
            ordinal,
        )
        early = list(c.memory_writes)
        assert not early or new
        if observe:
            expected = b"".join(project(first + i, r, sel) for i, r in enumerate(rows))
            assert c.blob(event + 0x6000, len(expected)) == expected
            if prefix:
                truth = texels(expected[:prefix * 16], data)
                assert c.blob(out0, prefix * 256) == truth, (
                    ordinal,
                    slot,
                    prefix,
                    c.blob(out0, 12),
                    truth[:12],
                )
                assert sorted((a, n) for a, n, v in early if a >= out0 and a < event + 0x18000) == [
                    (a, 8) for a in range(out0, out0 + prefix * 256, 8)
                ]
        else:
            assert not any(event <= a < event + 0x18000 for a, n, v in early) or case == "range"
        c.memory_writes.clear()
        # Menu return after the clip/compositor step. These owners cannot
        # change RUN_RECORDS, current input queue or the new phase word.
        c.execute(s["menu_return"], s["frame_mask"])
        post = list(c.memory_writes)
        if new:
            assert c.read(s["m7_phase"]) == 0
            if "m7_released" in s:
                passed = bool(c.read(0x4000E8C))
                assert c.read(s["m7_released"]) == ((slot ^ 12) if passed else 0)
                if prefix:
                    assert c.read(0x4000E8C) == (0 if c.freeze else (prefix << 12) | (len(rows) - prefix))
                    assert c.blob(out0, prefix * 256) == truth
        assert not c.cp_writes and not c.cache_ops
        assert not any(other <= a < other + 0x18000 for a, n, v in early + post)
        if attempt:
            assert not any(event + 0x6000 <= a < event + 0x8000 for a, n, v in post)
        if attempt and case == "range":
            assert (
                sum(event + 0x6000 <= a < event + 0x8000 for a, n, v in early)
                == (len(rows) - 2) * 2 + 1
            )
            assert io_header_zero(post)
        # A canceled DP cannot publish a list, pixels or an affine DMA.
        io = [t for t in post if t[0] >= 0x4000000]
        if c.freeze:
            assert io == [(0x4000E8C, 4, 0)]
            assert not any(event <= a < event + 0x18000 for a, n, v in post)
            assert c.blob(sect, len(sections)) == sections
        live = (
            c.blob(sect, len(sections)),
            c.blob(event + 0x2000, 4096),
            c.read(s["m7_cached"]),
            c.read(s["m7_affine"]),
            c.read(s["m7_flip"]),
        )
        out = ([c.regs[i] for i in (7, 12, 13, 14, *range(16, 32))], c.hi, c.lo)
        # Link-time movement of a payload is legal only with identical bytes.
        assert [t for t in io if t[0] == 0x4040004] in (
            [],
            [(0x4040004, 4, s["rsp_zrows_text_start"])],
        )
        lanes = [(0x4000EA8, 4, 0x00010203), (0x4000EAC, 4, 0x04050607)]
        if "m7_launch" in s and c.read(0x4000E8C):
            assert io[-3:-1] == lanes and io[-1][0] == 0x4000E8C
            assert (io[-1][2] >> 8) == prefix * 16
            io = io[:-3] + [io[-1]]
        stream = [
            0 if a == 0x4040004 else (v & 255) + prefix if a == 0x4000E8C and v else v for a, n, v in io
        ]
        if not c.freeze:
            live += (c.blob(event + 0x6000, len(rows) * 16),)
        snaps.append((state, out, live, [(a, n) for a, n, v in io], stream))
    assert snaps[0] == snaps[1], (case, busy, slot, ordinal, [a == b for a, b in zip(*snaps)])
    return int(observe)


def main(left, right):
    pair = [load_elf(p) for p in (left, right)]
    # The separate row tests exercise the paired-header RSP payload.
    for elf in ["main", "mode7", "clip"]:
        ref = left.parent / "src" / ("rsp_" + elf + ".elf")
        assert load_elf(ref)[0] == load_elf(right.parent / "src" / ("rsp_" + elf + ".elf"))[0], elf
    s = pair[1][1]
    assert {"m7_phase", "m7_released", "m7_pre_io"} <= s.keys()
    assert (
        all(0 <= s[n] - s["m7_span"] < 32768 for n in ("m7_affine", "m7_flip"))
        and s["m7_span"] % 8 == 0
        and s["m7_cached"] == s["m7_span"] + 4
    )
    count = stages = 0
    for slot, busy, sel, case in product(
        [0, 4],
        [0, 1, 5],
        [0, 192],
        [
            "good",
            "freeze",
            "full",
            "overflow",
            "cache",
            "flip",
            "equal",
            "short",
            "range",
            "absent",
        ],
    ):
        n = 7 if case == "short" else 9
        first = 110
        rows = [(1027 - i, -1025 + i, 255 + i, -117, 93 - i, 271, -3, 2) for i in range(n)]
        if case == "equal":
            rows[-1] = rows[0]
        if case == "range":
            rows[-2] = (1000, 1000, 32767, 32767, 32767, 32767, 0, 0)
        stages += trial(pair, rows, first, slot, busy, sel, case, count)
        count += 1
    for slot, n in product([0, 4], [8, 83, 177, 239]):
        rows = [(-99 + i, -430 - i, 0, -700 + i, 810 - i, 0, 318, 220) for i in range(n)]
        stages += trial(pair, rows, 1, slot, 3, 0, "good", count)
        count += 1
    if "m7_released" in s:
        for i, (n, busy, slot, sel, permit, case) in enumerate(
            [
                (177, 22, 0, 0, 8, "good"),
                *((177, p, 4, 0, 12, "good") for p in range(2, 10)),
                (177, 4, 4, 0, 12, "good"),
                (134, 4, 0, 0, 12, "good"),
                (177, 1, 4, 0, 12, "good"),
                (40, 5, 4, 0, 12, "freeze"),
                (32, 21, 4, 0, 12, "good"),
                (32, 2, 0, 0, 8, "good"),
                (31, 3, 0, 0, 8, "good"),
                (117, 2, 4, 192, 12, "good"),
                (77, 2, 4, 0, 12, "overflow"),
                (37, 2, 0, 0, 8, "full"),
                (228, 2, 4, 0, 12, "absent"),
            ]
        ):
            rng = random.Random(i)
            rows = [
                (
                    rng.randint(-1438, 1520),
                    rng.randint(-1303, 1748),
                    0 if i == 0 else rng.randint(-1215, 1984),
                    rng.randint(-1458, 1499),
                    rng.randint(-1750, 1621),
                    n - j,
                    333,
                    -44,
                )
                for j in range(n)
            ]
            stages += trial(pair, rows, 6, slot, busy, sel, case, count, permit)
            count += 1
    assert count == 148 and stages > 0
    print("PASS", count, "staged", stages, flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("elf", type=Path)
    parser.add_argument(
        "--reference-elf",
        type=Path,
        help="Optional pre-staging build. Otherwise compare both paths in the tested ELF.",
    )
    opt = parser.parse_args()
    main(opt.reference_elf or opt.elf, opt.elf)
