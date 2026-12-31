#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
#!/usr/bin/env python3
"""Compare linked VBlank CGRAM MDMA to the scalar byte-port reference."""

import argparse
from itertools import product
import json
from pathlib import Path
from linked_cpu_regression import CPU, load_elf

RAM_CYCLE = 8


def sample(address, seed):
    return (address * 47 + (address >> 8) + (address >> 16) + seed) & 255


class Bus(CPU):
    def __init__(self, mem, sym):
        super().__init__(mem)
        self.sym = sym
        self.reads = []
        self.seed = 0
        self.before = []
        self.allowed = None

    def read(self, address, size=4):
        if 0 <= address < 0x1000000:
            assert size == 1
            assert super().read(self.sym["io_disable"], 1) == 1
            self.reads.append(address)
            return sample(address, self.seed)
        return super().read(address, size)


def init(c, s, ch, mode, pos, src, length, blank, phase, seed, port=0x22):
    c.pattern(seed)
    c.regs[5], c.regs[21] = 1 << ch, 0x9000
    c.seed = seed
    c.reads.clear()
    c.before_instruction.clear()
    for name, v, n in (
        ("cgadd", pos, 2),
        ("cg_lsb", 0x53, 1),
        ("brightness", seed % 16, 1),
        ("coldata", 0x321F, 2),
        ("main_color", 0x1234, 2),
        ("sub_color", 0x5678, 2),
        ("sect_status", 0x40, 2),
        ("hvbjoy", 0x80 if blank else 0, 1),
        ("frame_done", int(phase == "closed"), 1),
        ("queue_id", (seed & 1) * 4, 1),
        ("hcomp_cgram_event_count", 7, 2),
        ("hcomp_cgram_event_overflow", 0, 1),
        ("pal_epoch_flags", 1, 4),
        ("io_disable", 0, 1),
    ):
        c.write(s[name], v, n)
    c.write(s["pal_epoch_flags"] + 4, 1)
    queue = c.read(s["hcomp_cgram_event_queues"] + (seed & 1) * 4)
    c.write(s["hcomp_cgram_event_ptr"], queue + 28)
    c.write(queue + 24, 0x11223344)
    c.write(queue + 28, 0x55667788)
    for i in range(256):
        c.write(s["cgram"] + i * 2, (seed * 251 + i * 97) ^ 0x8000, 2)
    for i in range(8):
        c.write(s["dmapx"] + i, mode if i == ch else 0, 1)
        c.write(s["bbadx"] + i, port if i == ch else 4, 1)
        c.write(s["a1tbx"] + i * 4, src if i == ch else 0x7E2000 + i * 16)
        c.write(s["dastbx"] + i * 4, 0x5A0000 + (length if i == ch else 2))
    c.memory_writes.clear()
    return queue


def run(c, s, ch, mode, pos, src, length, blank=1, phase="vblank", seed=0):
    queue = init(c, s, ch, mode, pos, src, length, blank, phase, seed)
    hits = []
    if "dma_cgram_pair" in s:
        c.before_instruction[s["dma_cgram_pair"]] = lambda _: hits.append(1)
    steps = c.steps
    c.execute(s["write_mdmaen"], max_steps=110000)
    state = {}
    for name, n in (
        ("cgram", 512),
        ("cgadd", 2),
        ("cg_lsb", 1),
        ("main_color", 2),
        ("sub_color", 2),
        ("sect_status", 2),
        ("hcomp_cgram_event_count", 2),
        ("hcomp_cgram_event_ptr", 4),
        ("hcomp_cgram_event_overflow", 1),
        ("pal_epoch_flags", 8),
        ("a1tbx", 32),
        ("dastbx", 32),
        ("a2abx", 32),
        ("dmapx", 8),
        ("bbadx", 8),
        ("io_disable", 1),
        ("hvbjoy", 1),
        ("frame_done", 1),
        ("queue_id", 1),
        ("coldata", 2),
        ("brightness", 1),
    ):
        state[name] = c.blob(s[name], n)
    state["event_queue"] = c.blob(queue, 28 + 4 * max(2, length))
    final_writes = {}
    for address, n, value in c.memory_writes:
        for offset, b in enumerate(value.to_bytes(n, "big")):
            final_writes[address + offset] = b
    regs = [c.regs[i] for i in (2, 4, 5, *range(16, 26), 28, 30)]
    assert c.regs[21] & 0xFFFFFFFF == (0x9000 - length * RAM_CYCLE) & 0xFFFFFFFF
    assert c.read(s["io_disable"], 1) == 0
    assert c.read(s["cgadd"], 2) == (pos + length) & 0xFFFF
    assert c.read(s["a1tbx"] + ch * 4) == (src & ~0xFFFF) | ((src + length) & 0xFFFF)
    assert c.read(s["dastbx"] + ch * 4) == 0x5A0000
    assert c.reads == [(src & ~0xFFFF) | ((src + i) & 0xFFFF) for i in range(length)]
    assert c.regs[2] == sample(c.reads[-1], seed)
    return state, final_writes, regs, c.reads.copy(), c.steps - steps, bool(hits)


def eligible(pos, src, length, blank, mode):
    end = (src & 65535) + length - 1
    bank = src >> 16
    mapped = end < 65536 if bank in (0x7E, 0x7F) else not bank & 0x40 and end < 8192
    return bool(
        blank
        and (mode & 0x9F) in (0, 2, 6)
        and not (pos & 1 or src & 1 or length & 1)
        and 0 < length <= 512
        and mapped
    )


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("elf", type=Path)
    p.add_argument("--reference-elf", type=Path, help="Optional build before paired CGDATA writes")
    p.add_argument("--json-output", type=Path)
    a = p.parse_args()
    old, s0 = load_elf(a.reference_elf or a.elf)
    new, s1 = load_elf(a.elf)
    c0, c1 = Bus(old, s0), Bus(new, s1)
    if not a.reference_elf:
        # In the reference interpreter only, restore the old jump directly
        # to the next port test. The original delay slot still sets t1.
        def jump(name):
            return 0x08000000 | ((s0[name] >> 2) & 0x03FFFFFF)

        fall = s0["dma_fixed_fallback"]
        assert c0.read(fall) == jump("dma_cgram_route")
        assert c0.read(fall + 4) == 0x3109001D  # andi t1,t0,0x1d
        c0.write(fall, jump("dma_oam"))
    assert all(
        s0[name] == s1[name]
        for name in (
            "cgram",
            "cgadd",
            "cg_lsb",
            "a1tbx",
            "dastbx",
            "cpu_execute",
            "hvbjoy",
            "frame_done",
        )
    )
    cases = 0
    gains = []
    # Entire palette wraps, raw bit15, overlapping DMA channel choices,
    # exact end of all WRAM mirrors and both WRAM banks.
    for ch, mode, pos, (src, n) in product(
        (0, 3, 7),
        (0, 2, 6, 0x62),
        (0, 2, 0x1FE, 0xFFFE, 0x1000),
        (
            (0x500, 512),
            (0x7F0000, 512),
            (0x1FFE, 2),
            (0x3F1E00, 512),
            (0x801E00, 512),
            (0xBF1E00, 512),
            (0x7E1FFE, 4),
            (0x7FFFE0, 32),
        ),
    ):
        args = (ch, mode, pos, src, n, 1, "vblank", cases % 16)
        x, y = run(c0, s0, *args), run(c1, s1, *args)
        assert x[:4] == y[:4], (args, [k for k in x[0] if x[0][k] != y[0][k]], x[2], y[2])
        assert not x[-1]
        assert y[-1] == eligible(pos, src, n, 1, mode), (args, y[-1])
        if y[-1]:
            gains.append((x[4] - y[4], n))
        cases += 1
    # Complete rejected scalar paths still match, including active palette
    # epochs, odd latch/address and bank wrapping with full bus order.
    for pos, src, n, blank, phase in (
        (1, 0x500, 4, 1, "vblank"),
        (0, 0x501, 4, 1, "vblank"),
        (0, 0x1FFE, 4, 1, "vblank"),
        (0, 0x7EFFFE, 4, 1, "vblank"),
        (0, 0x500, 3, 1, "vblank"),
        (0, 0x500, 2, 0, "active"),
        (0, 0x500, 512, 0, "closed"),
        (0xFFFE, 0x500, 4, 0, "active"),
        (0, 0x408000, 4, 1, "vblank"),
        (0, 0x500, 514, 1, "vblank"),
    ):
        args = (1, 0, pos, src, n, blank, phase, 5)
        x, y = run(c0, s0, *args), run(c1, s1, *args)
        assert x[:4] == y[:4] and not y[-1], (args, x[0], y[0])
        cases += 1
    # Unsupported modes and other ports must fall back before reading.
    guards = 0
    for mode, port, n in [(m, 0x22, 4) for m in (1, 3, 4, 5, 7, 8, 16, 24, 128, 130, 134)] + [
        (0, 0x23, 4),
        (2, 0x23, 4),
        (0, 0x22, 0),
    ]:
        init(c1, s1, 0, mode, 0, 0x500, n, 1, "vblank", 1, port)
        target = s1["io_cpu" if mode & 0x80 else "cpu_io"]
        c1.execute(s1["write_mdmaen"], stop=target, max_steps=250)
        assert not c1.reads, (mode, port, n)
        guards += 1
    # Deliberate faults must be detected by the same exact-state oracle.
    mutation_names = []
    route, loop = s1["dma_cgram_route"], s1["dma_cgram_pair"]
    for name, addr, expected, replacement, blank in (
        ("active_event_gate", route + 0x3C, 0x11000000, 0, 0),
        ("raw_color_shift", loop + 8, 0x00024200, 0x000241C0, 1),
        ("missing_guest_debit", loop + 0x2C, 0x22B5FFF0, 0, 1),
        ("missing_low_latch", loop + 0x34, 0xA0250000, 0, 1),
        ("missing_backdrop_update", loop + 0x40, 0x11A00000, 0x10000003, 1),
    ):
        original = c1.read(addr)
        if name in ("active_event_gate", "missing_low_latch", "missing_backdrop_update"):
            assert original & 0xFFFF0000 == expected, (name, hex(original))
        else:
            assert original == expected, (name, hex(original))
        args = (0, 0, 0, 0x500, 4, blank, "vblank" if blank else "active", 7)
        x = run(c0, s0, *args)
        c1.write(addr, replacement)
        try:
            try:
                y = run(c1, s1, *args)
                assert x[:4] == y[:4], name
            except AssertionError:
                mutation_names.append(name)
            else:
                raise AssertionError(("undetected mutation", name))
        finally:
            c1.write(addr, original)
    result = {
        "differential_cases": cases,
        "guard_cases": guards,
        "mutations_detected": mutation_names,
        "optimized": len(gains),
        "min_saved_per_byte": min(v / n for v, n in gains),
        "max_saved_per_byte": max(v / n for v, n in gains),
        "saved_full_palette_range": [
            min(v for v, n in gains if n == 512),
            max(v for v, n in gains if n == 512),
        ],
        "scope": "linked exact sequential reads, final state/writes, cycle debt, no physical timing claim",
    }
    if a.json_output:
        a.json_output.write_text(json.dumps(result, indent=2) + "\n")
    print("PASS", json.dumps(result))


if __name__ == "__main__":
    main()
