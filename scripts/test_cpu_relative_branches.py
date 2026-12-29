#!/usr/bin/env python3
"""Check the linked 65C816 relative branches through opcode dispatch."""
import argparse
from pathlib import Path

from linked_cpu_regression import CPU, load_elf, signed


BRANCHES = (
    (0x80, "bra", 0, False),
    (0x82, "brl", 0, False),
    (0x10, "bpl", 0x80, False),
    (0x30, "bmi", 0x80, True),
    (0x50, "bvc", 0x40, False),
    (0x70, "bvs", 0x40, True),
    (0x90, "bcc", 0x01, False),
    (0xB0, "bcs", 0x01, True),
    (0xD0, "bne", 0x02, False),
    (0xF0, "beq", 0x02, True),
)
MODE_TABLES = (("opcodes_e", 0x130), ("opcodes_16", 0))
POSITIONS = (0x0000, 0x0001, 0x007E, 0x8000, 0xFF7D, 0xFFFC, 0xFFFE, 0xFFFF)
DISPLACEMENTS = {1: range(256), 2: (0, 1, 0x7FFF, 0x8000, 0x8001, 0xFFFE, 0xFFFF)}


def internal(symbols):
    # Master clocks of a CPU cycle without a memory access, 0 in a build with the old timing
    return 6 if "cpu_abx8" in symbols else 0


class BranchCPU(CPU):
    def __init__(self, memory, instruction_pc, instruction):
        super().__init__(memory)
        self.instruction = {instruction_pc + i: byte for i, byte in enumerate(instruction)}
        self.operand_reads = []

    def read(self, address, size=4):
        address &= 0x1FFFFFFF
        if address in self.instruction:
            assert size == 1
            self.operand_reads.append(address)
            return self.instruction[address]
        return super().read(address, size)


def execute(memory, symbols, opcode, handler, table, flags, pc, operand, taken):
    cpu = BranchCPU(memory, pc, bytes((opcode,)) + operand)
    cpu.regs[19] = 0                  # APU scheduling threshold
    cpu.regs[20] = flags
    cpu.regs[21] = 256                # Guest clock units before the next event
    cpu.regs[22] = symbols[table]
    cpu.regs[23] = pc
    dispatch = symbols["cpu_execute"]
    entry = symbols["cpu_" + handler]
    cpu.execute(dispatch, stop=entry, max_steps=24)
    cpu.execute(entry, stop=dispatch, max_steps=48)

    next_pc = pc + 1 + len(operand)
    expected = next_pc
    if taken:
        displacement = signed(int.from_bytes(operand, "little"), 8 * len(operand))
        # The emulator's existing fetch/advance rules own the bank. Displacement
        # arithmetic must change only the low 16 bits of the post-operand PC.
        expected = (next_pc & ~0xFFFF) | ((next_pc + displacement) & 0xFFFF)
    assert cpu.regs[23] == expected, ("relative destination", handler, pc, operand.hex(), flags)
    assert cpu.regs[20:23] == [flags, 256 - (1 + len(operand)) * 8 - taken * internal(symbols), symbols[table]]
    assert cpu.operand_reads == list(range(pc, next_pc))
    assert cpu.memory_writes == [] and cpu.cache_ops == []
    return cpu.steps


def check(memory, symbols, reference):
    total = shorter = 0
    for opcode, handler, flag, flag_set in BRANCHES:
        size = 2 if handler == "brl" else 1
        for table, mode_flags in MODE_TABLES:
            for bank in (0x20, 0x7E, 0xFF):
                for position in POSITIONS:
                    pc = (bank << 16) | position
                    for displacement in DISPLACEMENTS[size]:
                        # BEQ's existing CLI/LDA idle detector reads at -4.
                        # Its inputs here contain no matching LDA/CLI pair.
                        operand = displacement.to_bytes(size, "little")
                        for condition in ((False, True) if flag else (False,)):
                            taken = not flag or condition == flag_set
                            flags = mode_flags | (flag if condition else 0)
                            args = (opcode, handler, table, flags, pc, operand, taken)
                            steps = execute(memory, symbols, *args)
                            if reference:
                                original_steps = execute(*reference, *args)
                                assert original_steps - steps == int(taken and handler != "beq")
                            total += 1
                            shorter += int(taken and handler != "beq")
    return total, shorter


def check_mutation(memory, symbols):
    # Remove the emitted BRA jump delay slot. The cross-bank case must fail
    # specifically at the relative-destination assertion.
    entry = symbols["cpu_bra"] & 0x1FFFFFFF
    delay = entry + 7 * 4
    assert CPU(memory).read(delay - 4) >> 26 == 2
    assert CPU(memory).read(delay) & 63 == 38  # XOR
    fault = memory.copy()
    for offset in range(4):
        fault[delay + offset] = 0
    try:
        execute(fault, symbols, 0x80, "bra", "opcodes_e", 0x130, 0x20FFFD, b"\x01", True)
    except AssertionError as error:
        assert error.args[0][0] == "relative destination", error
    else:
        raise AssertionError("missing BRA delay slot escaped")


def check_beq_idle(memory, symbols):
    pc = 0x208002
    dispatch = symbols["cpu_execute"]
    entry = symbols["cpu_beq"]
    for cli, halted in ((0x58, True), (0xEA, False)):
        cpu = BranchCPU(memory, pc - 2, bytes((0xA5, 0, 0xF0, 0xFC, cli)))
        flags = 0x132
        cpu.regs[20:24] = [flags, 256, symbols["opcodes_e"], pc]
        cpu.execute(dispatch, stop=entry, max_steps=24)
        cpu.execute(entry, stop=dispatch, max_steps=48)
        assert cpu.regs[23] == pc - 2
        assert cpu.regs[20:22] == [flags | (0x200 if halted else 0), 0 if halted else 240 - internal(symbols)]
        reads = [pc, pc + 1, pc + 2]
        if halted:
            reads.append(pc - 2)
        assert cpu.operand_reads == reads


def check_native_poll(memory, symbols):
    """Only whole LDA dp / BEQ pairs fit before the next APU or PPU event."""
    memory = memory.copy()
    dispatch = symbols["cpu_execute"]
    acc = symbols["accumulator"]

    def check(budget, apu, *, pc=0x208040, dp=0x0120, data=0, mode=0xB2,
              opcode=0xA5, eligible=True, high=0):
        cpu = BranchCPU(memory, pc, bytes((opcode, 7, 0xF0, 0xFC, 0xEA)))
        address = (dp + 7) & 0xFFFF
        cpu.instruction[address] = data
        cpu.instruction[address + 1] = high
        cpu.write(acc, 0x5A37, 2)
        cpu.memory_writes.clear()
        table = "opcodes_8" if mode & 0x20 else "opcodes_r8"
        # Start at the taken branch, after its opcode and before its operand.
        cpu.regs[19:24] = [apu, mode, budget + 8 + internal(symbols), symbols[table], pc + 2]
        cpu.regs[30] = dp
        cpu.execute(symbols["cpu_beq"], stop=dispatch, max_steps=512)
        # APU checks precede each opcode, PPU checks follow its fetch.
        remaining = budget
        width = 1 if mode & 0x20 else 2
        while eligible and not data and not (width == 2 and high) and remaining > apu and remaining > 8:
            branch = remaining - 8 * (2 + width)
            if branch <= apu or branch <= 8:
                break
            remaining = branch - 16 - internal(symbols)
        consumed = remaining != budget
        assert signed(cpu.regs[21], 32) == remaining
        assert cpu.regs[19] == apu and cpu.regs[23] == pc
        assert cpu.regs[20] == (mode & ~0x80 if consumed else mode)
        result = 0x5A00 if width == 1 else 0
        assert cpu.read(acc, 2) == (result if consumed else 0x5A37)
        expected = [((acc + 2 - width) & 0x1FFFFFFF, width, 0)] if consumed else []
        assert cpu.memory_writes == expected
        assert all(a < 0x2000 or a >= 0x8000 or pc <= a <= pc+4 for a in cpu.operand_reads)
        if not eligible and address != 0x1FFF:
            assert address not in cpu.operand_reads

    for budget in (8, 24, 32, 33, 40, 41, 72, 73, 88, 89, 108, 240, 1364):
        for mode, cost in ((0xB2, 24), (0x92, 32)):
            for apu in (0, 1, 8, 24, 48, max(0, budget - cost - 1), max(0, budget - cost)):
                check(budget, apu, mode=mode)
    check(240, 0, dp=0x1FF8)
    check(240, 0, dp=0x1FF7, mode=0x12)
    check(240, 0, dp=0x1FF8, mode=0x12, eligible=False)
    check(240, 0, high=1, mode=0x12)
    check(240, 0, high=1, mode=0x32)
    check(240, 0, dp=0xFFFD)
    check(240, 0, data=1)
    for case in (dict(dp=0x1FF9), dict(dp=0x4200), dict(pc=0x7E9040),
                 dict(pc=0x207800), dict(opcode=0x25)):
        check(240, 0, eligible=False, **case)


def check_result_flags(memory, symbols):
    """Branch conditions must see the same N and Z with either ALU entry."""
    for width in (8, 16):
        sign = 1 << (width - 1)
        for value in (0, 1, sign - 1, sign, sign + 1, 2 * sign - 1):
            for old in (0, 2, 0x80, 0x82, 0x1FF):
                for cleared in (False, True):
                    entry = f"set_nz{width}" + ("_cleared" if cleared else "")
                    cpu = CPU(memory)
                    cpu.regs[4] = value
                    preserved = old & ~0x82
                    cpu.regs[20] = preserved if cleared else old
                    cpu.execute(symbols[entry], stop=symbols["cpu_execute"], max_steps=12)
                    nz = (0x80 if value & sign else 0) | (2 if value == 0 else 0)
                    assert cpu.regs[20] == preserved | nz
                    assert cpu.regs[4] == value
                    assert not cpu.memory_writes


def check_negative_poll(memory, symbols, fast=False):
    """A taken BMI -4 may re-enter LDA dp while both deadlines permit it."""
    patcher = CPU(memory.copy())
    acc = symbols["accumulator"]
    if fast:
        for site in range(symbols["__start_fast_sites"], symbols["__stop_fast_sites"], 8):
            at, change = patcher.read(site), patcher.read(site + 4)
            op = patcher.read(at)
            patcher.write(at, (op & ~0xFFFF) | ((op + change) & 0xFFFF))
    memory = patcher.memory
    code = 6 if fast else 8  # An access to the program

    def check(budget, apu, *, pc=0x008040, dp=0x120, data=0x80,
              mode=0xB2, opcode=0xA5, offset=0xFC):
        cpu = BranchCPU(memory, pc, bytes((opcode, 7, 0x30, offset)))
        address = (dp + 7) & 0xFFFF
        cpu.instruction[address] = data
        cpu.write(acc, 0x5A37, 2)
        cpu.memory_writes.clear()
        table = "e" if mode & 0x100 else ("16", "r8", "a8", "8")[(mode >> 4) & 3]
        table = symbols["opcodes_" + table + ("d" if mode & 8 else "")]
        cpu.regs[19:24] = [apu, mode, budget + code + (6 if mode & 0x80 else 0), table, pc + 2]
        penalty = 6 if dp & 0xFF else 0
        cpu.regs[30] = penalty << 16 | dp
        lda = 2 * code + 8 + penalty
        cpu.execute(symbols["cpu_bmi"], stop=symbols["cpu_execute"], max_steps=760)

        target = pc + 4
        if mode & 0x80:
            target = (target & ~0xFFFF) | ((target + signed(offset, 8)) & 0xFFFF)
        expected_reads = [pc + 3]
        remaining = budget
        pairs = 0
        # APU before fetch, PPU after fetch. BMI costs two accesses and an internal cycle.
        bank = pc >> 16
        safe = (bank < 0x20 or 0x80 <= bank < 0xA0) and (pc & 0xFFFF) >= 0x8000
        if (safe and target == pc and (mode & 0x120) == 0x20
                and pc >> 13 == (pc + 4) >> 13):
            while remaining - lda > apu and remaining - lda > code:
                expected_reads.append(pc)
                if opcode != 0xA5:
                    break
                expected_reads.append(pc + 1)
                if address >= 0x2000:
                    break
                expected_reads.append(address)
                if data < 128:
                    break
                expected_reads.extend((pc + 2, pc + 3))
                remaining -= lda + 2 * code + 6
                pairs += 1

        assert signed(cpu.regs[21], 32) == remaining
        assert (cpu.regs[19], cpu.regs[22], cpu.regs[23]) == (apu, table, target)
        assert cpu.regs[20] == (mode & ~2 if pairs else mode)
        assert cpu.read(acc, 2) == (0x5A00 | data if pairs else 0x5A37)
        assert cpu.operand_reads == expected_reads
        assert cpu.memory_writes == [((acc + 1) & 0x1FFFFFFF, 1, data)] * pairs

    for apu in (0, 8, 9, 20, 83, 221, 992, 1296):
        for n in range(4):
            for edge in (-1, 0, 1):
                for flags in (0xA0, 0xB2, 0xBA):
                    for dp in (0x100, 0x120):
                        lda = 2 * code + 8 + (6 if dp & 0xFF else 0)
                        check(max(code, apu) + lda + (lda + 2 * code + 6) * n + edge, apu, dp=dp, mode=flags)
    for value in range(256):
        check(241, 13, pc=(value << 16) | 0x80A4)
        check(241, 13, data=value)
        check(241, 13, opcode=value)
        check(241, 13, offset=value)
    for page in (0x8040, 0x9FFB, 0x9FFC, 0xFFFB, 0xFFFC, 0x4300):
        for dp in (0, 0x1FF8, 0x1FF9, 0x4100, 0x6000, 0xFFFD):
            check(1364, 0, pc=page, dp=dp)
    for mode in (0x1B2, 0x92, 0x80, 0x32):
        check(240, 0, mode=mode)


def check_mode_tables(memory, symbols):
    # Exercise the linked selector itself. Every decimal table must be at
    # the same displacement from its binary partner, including emulation.
    cpu = CPU(dict(memory))
    native = ("16", "r8", "a8", "8")
    tables = set()
    for flags in range(1024):
        mode = "e" if flags & 0x100 else native[(flags >> 4) & 3]
        name = "opcodes_" + mode + ("d" if flags & 8 else "")
        cpu.steps = 0
        cpu.regs[20] = flags
        cpu.execute(symbols["update_mode"], stop=symbols["cpu_execute"], max_steps=50)
        selected = cpu.regs[22] & 0xFFFFFFFF
        assert selected == symbols[name], (flags, name, hex(selected))
        tables.add(selected)
    assert len(tables) == 10
    for table in tables:
        for opcode, handler, _, _ in BRANCHES:
            assert cpu.read(table + 8 * opcode) == symbols["cpu_" + handler]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("elf", type=Path)
    parser.add_argument("--reference", type=Path)
    args = parser.parse_args()
    memory, symbols = load_elf(args.elf)
    reference = load_elf(args.reference) if args.reference else None
    total, shorter = check(memory, symbols, reference)
    check_mode_tables(memory, symbols)
    check_beq_idle(memory, symbols)
    check_mutation(memory, symbols)
    check_native_poll(memory, symbols)
    check_result_flags(memory, symbols)
    check_negative_poll(memory, symbols)
    check_negative_poll(memory, symbols, fast=True)
    instruction_count = f", {shorter} one-instruction reductions against reference" if reference else ""
    print(f"CPU_RELATIVE_BRANCHES PASS: {total} branch cases, 1024 mode selections, two BEQ idle cases, 120 N/Z cases, 1352 BMI polling cases, one emitted fault rejected{instruction_count}")


if __name__ == "__main__":
    main()
