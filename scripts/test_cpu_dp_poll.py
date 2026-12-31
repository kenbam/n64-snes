#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Linked S-CPU zero-poll regression: no commercial ROM, external data or timing claims."""

import argparse
from collections import Counter
import json
from pathlib import Path
import random

from linked_cpu_regression import CPU, load_elf, sx32

RAM_CYCLE = 8


def run(
    cpu,
    symbols,
    cycles,
    apu,
    mode,
    *,
    pc=0x318000,
    dp=0x12,
    direct=0,
    opcode=0xA5,
    low=0,
    high=0,
    emulation=False,
):
    cpu.pattern(77)
    regs = cpu.regs
    status = 0x82 | mode | (0x100 if emulation else 0)
    regs[21], regs[19], regs[20] = sx32(cycles), sx32(apu), status
    regs[23], regs[30], regs[8] = sx32(pc), direct, 0xA5
    initial = tuple(regs)
    accumulator = symbols["accumulator"]
    cpu.write(accumulator, 0xCDEF, 2)
    cpu.write(pc, opcode, 1)
    cpu.write(pc + 1, dp, 1)
    addr = (direct + dp) & 0xFFFF
    cpu.write(addr, low, 1)
    cpu.write(addr + 1, high, 1)
    cpu.memory_writes.clear()

    start = cpu.steps
    cpu.execute(symbols["try_dp_poll"], stop=symbols["cpu_execute"])
    writes = cpu.memory_writes.copy()
    final = tuple(cpu.regs)
    acc = cpu.read(accumulator, 2)

    byte_mode = bool(mode & 0x20)
    # A taken branch spends one internal cycle, 0 in a build with the old timing
    internal = 6 if "cpu_abx8" in symbols else 0
    cost = (5 if byte_mode else 6) * RAM_CYCLE + internal
    branch = 2 * RAM_CYCLE + internal
    first_second_dispatch = cycles - cost + branch
    # Independent specification: complete LDA/BEQ pairs only in native
    # ordinary ROM, reading zero ordinary WRAM, and never cross a scheduler
    # boundary at the second dispatch. Re-test on every subsequent call.
    admitted = (
        not (pc >> 16 & 0x40)
        and 0x8000 <= pc & 0xFFFF <= 0xFFFB
        and not emulation
        and first_second_dispatch > apu
        and first_second_dispatch > RAM_CYCLE
        and opcode == 0xA5
        and addr < 0x2000
        and not low
        and (byte_mode or (addr < 0x1FFF and not high))
    )
    remaining = cycles
    pairs = 0
    if admitted:
        while remaining - cost + branch > max(apu, RAM_CYCLE):
            remaining -= cost
            pairs += 1
        assert pairs > 0
        expected = list(initial)
        expected[2] = 0  # Final RAM byte.
        expected[4] = 0
        expected[8] = int(addr < 0x1FFF)
        expected[11] = sx32(-cost)
        expected[16] = addr
        expected[20] = status & 0xFF7F
        expected[21] = sx32(remaining)
        if not byte_mode:
            expected[6] = 0
        for scratch in (1, 9, 10):  # cpu_execute reads none of these
            expected[scratch] = final[scratch]
        assert final == tuple(expected), (
            "admitted GPRs",
            pairs,
            [
                (i, actual, wanted)
                for i, (actual, wanted) in enumerate(zip(final, expected))
                if actual != wanted
            ],
        )
        assert acc == (0xCD00 if byte_mode else 0), ("accumulator", acc)
        assert writes == [
            ((accumulator + int(byte_mode)) & 0x1FFFFFFF, 1 if byte_mode else 2, 0)
        ], ("writes", writes)
    else:
        # The rejected optimization must leave all architectural state
        # intact, including PC, timing debt, flags, stack and accumulator.
        scratch = {1, 2, 8, 9, 10, 11}
        assert all(final[i] == initial[i] for i in range(32) if i not in scratch), (
            "rejected architectural state",
            final,
        )
        assert acc == 0xCDEF and not writes, ("rejected writes", writes)
    return final, acc, writes, cpu.steps - start, pairs


def mutation_checks(cpu, symbols):
    """Show that timing and rollback proofs fail if changed."""
    helper = symbols["dp_poll_threshold_setup"]
    loop = symbols["dp_poll_pair"]
    # Locate exact linked instructions using their encoding, not source line.
    checked = []
    branch = 2 * RAM_CYCLE + (6 if "cpu_abx8" in symbols else 0)
    for name, address, wanted, replacement in [
        ("threshold_too_low", helper + 24, 0x254A0000 | -branch & 0xFFFF, 0x254A0000 | -branch - 8 & 0xFFFF),
        ("lost_extra_debit_rollback", loop + 16, (21 << 21) | (11 << 16) | (21 << 11) | 35, 0),
    ]:
        word = cpu.read(address)
        assert word == wanted, ("unknown mutation site", name, hex(word), hex(wanted))
        cpu.write(address, replacement)
        try:
            try:
                run(cpu, symbols, 120, 55, 0x20)
            except AssertionError:
                checked.append(name)
            else:
                raise AssertionError(("mutation not detected", name))
        finally:
            cpu.write(address, word)
    return checked


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("elf", type=Path)
    parser.add_argument("--reference-elf", type=Path)
    parser.add_argument("--json-output", type=Path)
    args = parser.parse_args()
    image, syms = load_elf(args.elf)
    cpu = CPU(image)
    baseline = None
    if args.reference_elf:
        old, old_syms = load_elf(args.reference_elf)
        baseline = CPU(old)
        assert syms["accumulator"] == old_syms["accumulator"], "matching layout required"
    tests = []
    rng = random.Random(1234)
    for mode, cost in [(0x20, 40), (0, 48), (0x20, 46), (0, 54)]:
        for cycles in [
            0,
            1,
            7,
            8,
            9,
            23,
            24,
            31,
            32,
            39,
            40,
            41,
            47,
            48,
            49,
            55,
            56,
            57,
            79,
            80,
            81,
            127,
            128,
            129,
            255,
            256,
            257,
            511,
            512,
            513,
            1023,
            1024,
            1025,
            1360,
            1364,
        ]:
            for count in [0, 1, 2, 3, 4, 5, 8, 16, 24, 32, 34]:
                for delta in (-1, 0, 1):
                    tests.append((cycles, cycles - cost * count + 16 + delta, mode, {}))
            for apu in [-2147483648, -1000, -1, 0, 7, 8, 9, 2147483647]:
                tests.append((cycles, apu, mode, {}))
    for _ in range(1000):
        tests.append(
            (rng.randrange(0, 1365), rng.randrange(-1300, 1365), rng.choice((0, 0x20)), {})
        )
    for opts in [
        {"pc": 0x31FFFC},
        {"pc": 0x418000},
        {"pc": 0x317FFF},
        {"direct": 0x1FEE},
        {"direct": 0x1FED, "high": 1},
        {"opcode": 0xA6},
        {"low": 1},
        {"high": 1},
        {"direct": 0xFFF0},
        {"emulation": True},
    ]:
        for mode in (0, 0x20):
            tests.append((1000, -1000, mode, opts))
    # Re-use the same CPU and memory: a scheduler boundary may change
    # either the ROM opcode or the WRAM value, so the next optimization
    # attempt must never reuse the previous zero decision.
    for mode in (0, 0x20):
        tests.extend(
            (500, -1000, mode, opts)
            for opts in ({}, {"low": 2}, {}, {"opcode": 0xA6}, {}, {"high": 1}, {})
        )
    savings = Counter()
    admitted = 0
    for cycles, apu, mode, opts in tests:
        result = run(cpu, syms, cycles, apu, mode, **opts)
        admitted += bool(result[4])
        if baseline:
            reference = run(baseline, old_syms, cycles, apu, mode, **opts)
            assert result[:3] == reference[:3], (
                "reference state mismatch",
                cycles,
                apu,
                mode,
                opts,
                result,
                reference,
            )
            assert result[4] == reference[4]
            savings[reference[3] - result[3]] += 1
    mutation_names = mutation_checks(cpu, syms)
    report = {
        "cases": len(tests),
        "admitted": admitted,
        "mutations_detected": mutation_names,
        "scope": "linked architectural instructions; not native timing",
    }
    if baseline:
        report["reference_full_state_cases"] = len(tests)
        report["saved_instruction_count_distribution"] = sorted(savings.items())
    if args.json_output:
        args.json_output.write_text(json.dumps(report, indent=2) + "\n")
    print("PASS", json.dumps(report, sort_keys=True))


if __name__ == "__main__":
    main()
