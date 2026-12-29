#!/usr/bin/env python3
"""Check the linked VRAM writeback addresses, not cache timing or visibility."""
from itertools import product
import sys

from linked_cpu_regression import CPU, load_elf


def check(path):
    memory, s = load_elf(path)
    cpu = CPU(memory)
    table, vram = s['vram_table'], s['vram']
    assert not (table & 7 or vram & 15)

    # Two frames cover all eight-byte presence masks, including the high lanes.
    cases = [bytes(1024), b'\x1f' * 1024]
    cases += [bytes(1 << lane if mask & (1 << lane) else 0
                    for mask in range(start, start + 128) for lane in range(8))
              for start in (0, 128)]
    for slot, flags in product((0, 4), cases):
        queue = cpu.read(s['dirty_queues'] + slot)
        other = cpu.read(s['dirty_queues'] + (slot ^ 4))
        untouched = cpu.blob(other, 1024)
        memory.update(enumerate(flags, table & 0x1fffffff))
        cpu.write(s['frame_done'], 1, 1)
        cpu.pattern()
        cpu.regs[13] = slot
        cpu.write(s['pal_epoch_owner'], 0)
        if 'suffix_submit_end' in s:cpu.write(s['suffix_submit_end'], 0xA016C700)
        before = cpu.regs.copy()
        cpu.memory_writes.clear()
        cpu.cache_ops.clear()
        cpu.execute(s['palette_ready'], stop=s['rsp_wait'])
        expected = [(0x19, vram + offset) for block in range(0, 1024, 8)
                    if any(flags[block:block+8])
                    for offset in range(64*block, 64*block + 512, 16)]
        assert cpu.cache_ops == expected, ('wrong writeback lines', slot, len(expected))
        assert cpu.blob(table, 1024) == bytes(1024)
        assert cpu.blob(queue, 1024) == flags and cpu.blob(other, 1024) == untouched
        writes = {(address, n) for address, n, _ in cpu.memory_writes}
        assert cpu.read(s['pal_epoch_owner']) == 0
        assert cpu.read(s['pal_epoch_flags'] + slot) == 0
        extra = set()
        if 'suffix_submit_end' in s:
            assert cpu.read(s['suffix_submit_end']) == 0
            extra.add((s['suffix_submit_end'] & 0x1fffffff, 4))
        assert writes == {((base & 0x1fffffff) + i, 8)
                          for base in (table, queue) for i in range(0, 1024, 8)} | {
            (s['pal_epoch_owner'] & 0x1fffffff, 4),
            ((s['pal_epoch_flags'] + slot) & 0x1fffffff, 4)} | extra
        assert cpu.regs[5:8] == before[5:8] and cpu.regs[12:14] == before[12:14]
        assert cpu.regs[3] == 0
    # The accepted half-screen route must keep its result through the loop.
    # Two Mode 1 sections, transparent BG3 and all sprites outside the picture.
    rows, obj = cpu.read(s['sect_queues']), cpu.read(s['oam_queues'])
    for i in range(0, 512, 4):
        cpu.write(obj + i, 0xe0000000)
    for off, end in ((0, 0x4000), (64, 224)):
        cpu.write(rows + off + 52, 0x82)
        cpu.write(rows + off + 56, 0x72011600)
        cpu.write(rows + off + 60, 0x00080000 | end)
    cpu.write(s['frame_done'], 0, 1)
    cpu.write(s['fb_border'], 8, 1)
    cpu.write(s['hcomp_cgram_event_count'], 3, 2)
    cpu.write(table + 1023, 31, 1)
    cpu.regs[13] = 0
    cpu.cache_ops.clear()
    cpu.execute(s['palette_ready'], stop=s['rsp_wait'])
    assert cpu.regs[3] == 128 and cpu.read(cpu.read(s['dirty_queues']) + 1023, 1) == 31
    assert [p for op, p in cpu.cache_ops if op == 0x19] == list(range(vram+65024, vram+65536, 16))
    print('PASS VRAM writeback, both queues, 256 group masks and half-screen submission')


if __name__ == '__main__':
    check(sys.argv[1])
