#!/usr/bin/env python3
"""Replay linked HDMA against byte-at-a-time SNES register writes."""
from itertools import product
from pathlib import Path
import sys

from linked_cpu_regression import CPU, load_elf, signed, sx32, RETURN


OFFSETS = ((0,), (0, 1), (0, 0), (0, 0, 1, 1), (0, 1, 2, 3),
           (0, 1, 0, 1), (0, 0), (0, 0, 1, 1))


def fixed_time(symbols, channels):
    # Master clocks of a DMA besides its bytes, 0 in a build with the old timing
    return 16 + 8 * channels if "cpu_abx8" in symbols and "start_dma" in symbols else 0


class ChannelBus(CPU):
    def write(self, address, value, size=4):
        if 0x7E0000 <= address <= 0x800010:
            assert size == 1 and self.memory[self.disable] == 1
            self.writes.append((address, value & 255))
            return
        super().write(address, value, size)

    def read(self, address, size=4):
        if 0x7E0000 <= address <= 0x800010:
            assert size == 1 and self.memory[self.disable] == 1
            self.reads.append(address)
            # ROM refills and I/O exceptions may use a0 and t0-t3.
            for reg in (4, 8, 9, 10, 11):
                self.regs[reg] = 0x12340000 + reg
            return self.source[address]
        return super().read(address, size)


def check(elf):
    memory, s = load_elf(elf)
    cpu = ChannelBus(memory)
    cpu.disable = s['io_disable'] & 0x1FFFFFFF
    cpu.enforce_hilo_spacing = True
    total = 0

    def transfer(ch, mode, port, lines, reload, payload):
        nonlocal total
        bit = 1 << ch
        table, indirect = 0x7EFFFF, 0x7FFFFF
        cpu.pattern()
        cpu.regs[21] = 200
        cpu.reads = []
        cpu.source = {}
        cpu.write(s['io_disable'], 0, 1)
        cpu.write(s['hdma_mask'], bit, 1)
        cpu.write(s['end_mask'], 0, 1)
        cpu.write(s['dmapx'] + ch, mode, 1)
        cpu.write(s['bbadx'] + ch, port, 1)
        cpu.write(s['ntrlx'] + ch, lines, 1)
        cpu.write(s['a2abx'] + ch * 4, table)
        cpu.write(s['dastbx'] + ch * 4, indirect)
        matrix = [0x8010, 0x8101, 0x0203, 0x0405]
        for i, word in enumerate(matrix):
            cpu.write(s['m7a'] + 2 * i, word, 2)
        latch, mpy, dirty, wh0 = 0xB9, 0xABCDEF01, 0x42, 0xEA
        cpu.write(s['m7_old'], latch, 1)
        cpu.write(s['mpy'], mpy)
        cpu.write(s['sect_status'], dirty, 2)
        cpu.write(s['whx'], wh0, 1)

        # Model one line, including the different pointer update rules.
        counter = (lines - 1) & 255
        first = (counter & 127) == 0
        if first:
            counter = reload
            cpu.source[table] = reload
            table += 1
        enabled = not (first and not counter)
        if enabled and (first or counter & 128):
            offsets = OFFSETS[mode & 7]
            if mode & 64:
                if first:
                    cpu.source[table] = 0xFE
                    cpu.source[table + 1] = 0x3F
                    table += 2
                    indirect = 0x7F3FFE
                start = indirect
                indirect = indirect & 0xFF0000 | (indirect + len(offsets)) & 0xFFFF
            else:
                start = table
                table = table & 0xFF0000 | (table + len(offsets)) & 0xFFFF
            # Existing bus model remains unchanged for an unaligned unit
            # straddling the bank and for the direct table itself. This PR
            # fixes only the independent persistent DASB carry at unit end.
            for i, (offset, byte) in enumerate(zip(offsets, payload)):
                cpu.source[start + i] = byte
                if port == 0x26:
                    if byte != wh0:
                        dirty = 0x100
                    wh0 = byte
                    continue
                index = port - 0x1B + offset
                matrix[index] = (byte << 8) | latch
                latch = byte
                dirty |= 0x100
                if index <= 1:
                    mpy = signed(matrix[0], 16) * signed(matrix[1] >> 8, 8) & 0xFFFFFFFF

        cpu.memory_writes.clear()
        cpu.write(s['hdmaen'], bit, 1)
        cpu.execute(s.get('hdma_line', s['trigger_hdma']), max_steps=480)
        assert cpu.reads == list(cpu.source)
        # The read of a new line counter is part of the fixed time
        fixed = fixed_time(s, 1)
        assert cpu.regs[21] == 200 - 8 * (len(cpu.reads) - (first and fixed > 0)) - fixed
        assert cpu.read(s['io_disable'], 1) == 0
        assert cpu.read(s['hdma_mask'], 1) == (bit if enabled else 0)
        assert cpu.read(s['end_mask'], 1) == (0 if enabled else bit)
        assert cpu.read(s['ntrlx'] + ch, 1) == counter
        assert cpu.read(s['a2abx'] + ch * 4) == table
        assert cpu.read(s['dastbx'] + ch * 4) == indirect
        assert cpu.read(s['sect_status'], 2) == dirty
        assert cpu.read(s['whx'], 1) == wh0
        assert cpu.read(s['m7_old'], 1) == latch
        assert cpu.read(s['mpy']) == mpy
        assert [cpu.read(s['m7a'] + 2 * i, 2) for i in range(4)] == matrix
        total += 1

    states = [(1, 0), (1, 0x90), (0x81, 1), (2, 0), (0x82, 0), (0, 0)]
    for ch, mode, (lines, reload) in product(range(8), range(8), states):
        for flags in (0, 0x40):
            ports = (0x1B,)
            if mode in (2, 6):
                ports = (0x1B, 0x1C, 0x1D, 0x1E, 0x26)
            elif mode in (3, 7):
                # A+B, B+C (must retain the B product), C+D.
                ports = (0x1B, 0x1C, 0x1D)
            for port in ports:
                transfer(ch, flags | mode, port, lines, reload, (0x25, 0x80, 0xFE, 0x75))
    # Read the product back on another channel. A reversed transfer
    # with the same mode bits must still go through the read handlers.
    for mode in (2, 6):
        for port in range(0x1B, 0x1F):
            cpu.pattern()
            cpu.regs[21] = 128
            cpu.reads, cpu.writes = [], []
            cpu.source = {0x7E0020: 0x81, 0x7E0021: 0x7F}
            cpu.write(s['hdma_mask'], 0x81, 1)
            cpu.write(s['hdmaen'], 0x81, 1)
            cpu.write(s['mpy'], 0xFAC3, 4)
            cpu.write(s['m7a'], 0x8000, 2)
            cpu.write(s['m7b'], 0xFF20, 2)
            for channel, flags, dest in ((0, mode, port), (7, mode | 0x80, 0x34)):
                cpu.write(s['ntrlx'] + channel, 0x82, 1)
                cpu.write(s['dmapx'] + channel, flags, 1)
                cpu.write(s['bbadx'] + channel, dest, 1)
                cpu.write(s['a2abx'] + 4 * channel, 0x7E0020 + channel * 16)
            cpu.execute(s.get('hdma_line', s['trigger_hdma']), max_steps=480)
            byte = {0x1B: 0x7F, 0x1C: 0}.get(port, 0xC3)
            assert cpu.reads == [0x7E0020, 0x7E0021]
            assert cpu.writes == [(0x7E0090, byte), (0x7E0091, byte)]
            assert cpu.regs[21] == 96 - fixed_time(s, 2) and cpu.read(s['io_disable'], 1) == 0
            total += 1
    print(f"HDMA PASS, {total} channel cases")


def check_indirect_bank(elf):
    """Exercise the actual linked pointer store, and aligned end + next line.

    Reference semantics: DSP-independent SNES HDMA indirect address is
    16 bits and its bank is a separate 8-bit register (Ares cpu.hpp/dma.cpp,
    pinned emulator commit 17813a3ccda21ab9bd45f09bfc2f91196dbf50ff).
    Within-unit straddling and direct-table boundary reads are separate
    pre-existing limitations, not assertions of corrected byte semantics.
    """
    memory, s = load_elf(elf)
    cpu = CPU(memory)
    total = 0
    for ch, bank, width, offset in product(range(8), range(256), (1, 2, 4),
                                          (0, 1, 0xfffc, 0xfffd, 0xfffe, 0xffff)):
        slot = s['dastbx'] + 4 * ch
        value = bank << 16 | offset
        cpu.pattern(ch)
        # The prepared t5 holds the signed-high bank and channel byte index.
        cpu.regs[13] = sx32(((s['dastbx'] + 0x8000) & 0xffff0000) + 4 * ch)
        cpu.regs[25] = width
        cpu.regs[18] = value
        cpu.write(slot, value)
        before = cpu.regs.copy()
        cpu.memory_writes.clear()
        cpu.execute(s['indir_increment'], s['hdma_ready'], max_steps=4)
        expected = bank << 16 | ((offset + width) & 0xffff)
        assert cpu.read(slot) == expected, (ch, bank, width, offset, hex(cpu.read(slot)), hex(expected))
        assert cpu.memory_writes == [((slot + 2) & 0x1fffffff, 2, (offset + width) & 0xffff)]
        before[9] = sx32(value + width)
        assert cpu.regs == before
        total += 1

    # Actual linked trigger_hdma: every legal width ends exactly at bank
    # boundary (no cross-bank byte within this unit) then reads the same
    # bank's low address on the next repeat line. Include direction/aliases.
    bus = ChannelBus(memory)
    bus.disable = s['io_disable'] & 0x1fffffff
    bus.enforce_hilo_spacing = True
    for ch, bank, mode, reverse, port_index in product(range(8), (0x7e, 0x7f), range(8), (False, True), range(4)):
        if port_index and (reverse or mode not in (2, 6)):
            continue
        width = len(OFFSETS[mode])
        base = bank << 16
        start = base | (0x10000 - width)
        bit = 1 << ch
        bus.pattern()
        bus.regs[21] = 300
        bus.reads, bus.writes = [], []
        bus.source = {start + i: (0x31 + 17 * i) & 255 for i in range(width)}
        bus.source.update({base + i: (0x82 + 11 * i) & 255 for i in range(width)})
        bus.write(s['io_disable'], 0, 1)
        bus.write(s['hdmaen'], bit, 1)
        bus.write(s['hdma_mask'], bit, 1)
        bus.write(s['end_mask'], 0, 1)
        bus.write(s['dmapx'] + ch, mode | 0x40 | (0x80 if reverse else 0), 1)
        bus.write(s['bbadx'] + ch, 0x34 if reverse else 0x1b + port_index, 1)
        bus.write(s['ntrlx'] + ch, 0x83, 1)
        bus.write(s['dastbx'] + 4 * ch, start)
        bus.write(s['a2abx'] + 4 * ch, 0x7e0120)
        bus.write(s['m7_old'], 0x65, 1)
        for line, expected_start in enumerate((start, base)):
            bus.regs[31] = sx32(RETURN)
            bus.execute(s['trigger_hdma'], max_steps=480)
            expected_next = base | ((expected_start + width) & 0xffff)
            assert bus.read(s['dastbx'] + 4 * ch) == expected_next
            assert bus.read(s['io_disable'], 1) == 0
            assert bus.read(s['a2abx'] + 4 * ch) == 0x7e0120
            assert bus.regs[21] == 300 - 8 * width * (line + 1)
            if not reverse and mode in (2, 6):
                expected_word = bus.source[expected_start] | bus.source[expected_start + 1] << 8
                assert bus.read(s['m7a'] + 2 * port_index, 2) == expected_word
                assert bus.read(s['m7_old'], 1) == bus.source[expected_start + 1]
            # Read DASB through its linked register accessor as well.
            saved_ra = bus.regs[31]
            bus.regs[4] = 0x4307 | (ch << 4)
            bus.regs[31] = sx32(RETURN)
            bus.execute(s['read_dasbx'], max_steps=32)
            assert bus.regs[2] == bank
            bus.regs[31] = saved_ra
            accesses = bus.writes if reverse else bus.reads
            got = [x[0] for x in accesses[-width:]] if reverse else accesses[-width:]
            assert got == list(range(expected_start, expected_start + width)), (ch, bank, mode, reverse, got)
        # Reload direct table and consume a fresh indirect entry: the same
        # DASB stays selected, independent of previous unit address wrap.
        bus.write(s['a1tbx'] + 4 * ch, 0x7e0120)
        bus.regs[31] = sx32(RETURN)
        bus.execute(s['reload_hdma'], max_steps=480)
        assert bus.read(s['dastbx'] + 4 * ch) >> 16 == bank
        bus.source.update({0x7e0120: 0x82, 0x7e0121: 0x40, 0x7e0122: 0x3f})
        bus.source.update({base + 0x3f40 + i: 0x99 + i for i in range(width)})
        bus.reads, bus.writes = [], []
        bus.regs[31] = sx32(RETURN)
        bus.execute(s['trigger_hdma'], max_steps=480)
        assert bus.read(s['dastbx'] + 4 * ch) == base | (0x3f40 + width)
        # hdma_line counts the read of the line counter, where a build has it
        table = 2 if fixed_time(s, 1) else 3
        assert bus.regs[21] == 300 - 8 * (width * 3 + table)
        accesses = bus.writes if reverse else bus.reads
        got = [x[0] for x in accesses[-width:]] if reverse else accesses[-width:]
        assert got == list(range(base + 0x3f40, base + 0x3f40 + width))
        total += 1
    print(f"HDMA_INDIRECT_BANK PASS {total} linked pointer and full transfer cases")


if __name__ == '__main__':
    check_indirect_bank(Path(sys.argv[1]))
    check(Path(sys.argv[1]))
