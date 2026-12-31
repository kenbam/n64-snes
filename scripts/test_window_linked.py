#!/usr/bin/env python3
"""Execute linked scalar window code with both RSP variants and an independent pixel oracle."""
import itertools
import sys
from pathlib import Path
from linked_cpu_regression import CPU, RETURN, load_elf, sx32
from test_gate_c_window_span_runtime import ref, selected_pixel

WHX, BOUNDS, COUNT = 0xBAE, 0xE84, 0xE8A


def check_obj_lists(memory, symbols):
    """Check all legal end cursors and the corresponding linked list reads."""
    flags = 0xea4
    dmem = memory.copy()
    for pos in range(4096):
        dmem[pos] = memory.get(0x4000000 + pos, 0)
    cpu = CPU(dmem)
    assert cpu.read(flags) == 0
    base = cpu.read((symbols['cache_ptrs'] & 4095) + 16)
    reads = []

    def load_list(c):
        reads.append(c.regs[4:7])
        c.write(0x240, 0x12345678)

    cpu.hooks[symbols['dma_read']] = load_list
    for priority, size in itertools.product(range(4), range(129)):
        transfer = [0x240, sx32(base + 512 * priority), 511]
        cpu.pattern()
        cpu.regs[8] = sx32(-1)
        cpu.regs[14] = end = 0x240 + 4 * size
        cpu.regs[15] = priority << 12
        cpu.write(flags, 0x01000100)
        cpu.write(end, 0)
        cpu.execute(symbols['finish_cache'], stop=symbols['dma_write'], max_steps=20)
        assert cpu.regs[4:7] == transfer and cpu.read(end) == 0xffffffff
        expected = bytearray((1, 0, 1, 0))
        expected[priority] = int(size == 0)
        assert cpu.blob(flags, 4) == expected

        # Poison scratch between producer and consumer. Only a proven
        # empty list in priorities 0..2 may replace a 512-byte read.
        reads.clear()
        cpu.write(0x240, 0)
        cpu.regs[7] = priority
        cpu.execute(symbols['start_objects'], stop=symbols['obj_list_ready'], max_steps=24)
        if size or priority == 3:
            assert reads == [transfer] and cpu.read(0x240) == 0x12345678
        else:
            assert not reads and cpu.read(0x240) == 0xffffffff
        assert cpu.regs[24] == sx32(-1)


def check_first_span_read(memory, symbols):
    """The delay slot reads the last priority byte before any span exists."""
    class Trace(CPU):
        def read(self, address, size=4):
            if size == 1:
                self.loads.append(address)
            return super().read(address, size)

    cpu = Trace(memory.copy())
    for value, end in itertools.product(range(256), (128, 256)):
        cpu.pattern(value)
        cpu.regs[8:10] = 1, end
        cpu.regs[12] = 1
        cpu.regs[14:16] = BOUNDS, 0
        cpu.write(BOUNDS - 1, value, 1)
        cpu.memory_writes.clear()
        cpu.loads = []
        # Exercise both the back edge and the final return. The first span
        # must start at x=1 even when a stale zero looks like its neighbour.
        stop = symbols["window_span_loop"] if end < 256 else RETURN
        cpu.execute(symbols["window_emit"], stop=stop, max_steps=24)
        assert cpu.loads == [BOUNDS - 1]
        expected = [(BOUNDS, 1, 1), (BOUNDS + 1, 1, end - 1)]
        if end == 256:
            expected.append((COUNT, 1, 1))
        assert cpu.memory_writes == expected
        assert cpu.regs[14:16] == [BOUNDS + 2, 1]


def check(path):
    memory, symbols = load_elf(Path(path))
    check_obj_lists(memory, symbols)
    check_first_span_read(memory, symbols)
    cpu = CPU(memory)
    cases = 0
    edges = [(0, 255, 0, 255), (255, 255, 0, 0), (1, 0, 255, 254),
             (6, 180, 70, 225), (0, 0, 255, 255), (210, 250, 0, 40),
             (23, 23, 23, 23), (60, 59, 31, 180), (250, 100, 255, 255),
             (20, 220, 80, 140), (0, 254, 1, 255), (12, 139, 140, 254)]
    for sel, op, want, bounds in itertools.product(range(16), range(4), range(2), edges):
        cfg = ref.decode_select(sel, op)
        bits = [selected_pixel(x, cfg, bounds) == bool(want) for x in range(256)]
        expected = ref.encode_true_spans(bits)
        cpu.pattern(cases)
        cpu.regs[4:7] = sel, op, want
        before = cpu.regs.copy()
        for i, value in enumerate(bounds):
            cpu.write(WHX + i, value, 1)
        cpu.memory_writes.clear()
        assert cpu.execute(symbols['calc_window_spans'], max_steps=700) == 'return'
        for i in range(32):
            if i not in (5, 8, 9, 10, 11, 12, 14, 15, 24):  # No caller reads a1 again
                assert cpu.regs[i] == before[i], (path, i)
        assert all(size == 1 and (addr == COUNT or BOUNDS <= addr < BOUNDS + 2 * len(expected))
                   for addr, size, value in cpu.memory_writes)
        actual = tuple((cpu.read(BOUNDS + 2*i, 1), cpu.read(BOUNDS + 2*i + 1, 1))
                       for i in range(cpu.read(COUNT, 1)))
        assert actual == expected, (path, sel, op, want, bounds, expected, actual)
        cases += 1
    print(path, cases, 'linked windows, 512 first-span reads and 516 OBJ list cases passed')


if __name__ == '__main__':
    if len(sys.argv) != 3:
        raise SystemExit("Pass the main and Mode 7 RSP ELFs")
    for elf in sys.argv[1:]:
        check(elf)
