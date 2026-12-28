#!/usr/bin/env python3
# Part of n64-snes. GNU GPL version 3 or later.
"""black_chart.py ELF: src/black.S must not write into a chart that the frame has just been given for addition or clipping."""
import sys
sys.path.insert(0, 'scripts')
from linked_cpu_regression import CPU, load_elf

DMEM, CHART = 0x04000000, 0x04000000 + 0xDE8 - 0x80
memory, s = load_elf(sys.argv[1])
flags = s['black_used']


def frame(overlay, high, window=0, tokens=1):
    """One frame with a single Mode 1 section, after one with the tokens of the black step in the chart"""
    c = CPU(dict(memory)); c.allow_rcp_writes = True
    c.write(flags, 1, 1); c.write(flags + 3, tokens, 1)
    c.write(s['cur_line'], 225, 2); c.write(s['frame_done'], 0, 1)
    c.regs[13] = 0
    section = c.read(s['sect_queues'])
    for i in range(64): c.write(section + i, 0, 1)
    c.write(section + 55, window, 1); c.write(section + 61, 1, 1); c.write(section + 63, 224, 1)
    c.write(DMEM + 0xE94, overlay)
    for at in (0x0C, 0x18, 0x28, 0x38, 0x48): c.write(CHART + at, 0x40004000)
    for i, w in enumerate(high): c.write(CHART + 0x80 + 4 * i, w)
    c.execute(s['black_frame'], stop=s['hires_frame'], max_steps=4000)
    return c


usual = s['rsp_mode7_text_start'] + 0x3A8
clip = s['rsp_clip_text_start']
slot = s['black_slot'] if 'black_slot' in s else s['rsp_mode7_text_start'] + 2936
# The addition has a slot of its own, so the usual address stays in this one
charts = {'add': (usual, (0x06808109, 0x824983C0, 0xD8F00848)), 'add behind BG3': (usual, (0x0646C0D8, 0xF0808109, 0x08824948)),
          'half': (usual, (0x06808109, 0x82498390, 0x0848A846)), 'clip': (clip, (0x09498081, 0x08824883, 0x40000000))}
for name, (overlay, high) in charts.items():
    for before in (overlay, slot) if overlay == usual else (overlay,):
        for window in (0, 0x80):
            c = frame(before, high, window)
            found = tuple(c.read(CHART + 0x80 + 4 * i) for i in range(3))
            assert found == high, f'{name}, window {window:x}: the chart became ' + ' '.join(f'{x:08x}' for x in found)
            if name != 'clip' or not window:
                assert c.read(CHART + 0x18) == 0x48830000 and c.read(CHART + 0x0C) == 0 and c.read(DMEM + 0xE94) == overlay, (name, window)
c = frame(usual, (0x06808109, 0x08824948, 0x83464000))
assert c.read(CHART + 0x88) == 0x83460000 and c.read(CHART + 0x18) == 0x48830000
c = frame(usual, (0x06808109, 0x08824948, 0x83460000), window=0x40, tokens=0)
assert c.read(CHART + 0x88) == 0x83464000 and c.read(CHART + 0x18) == 0x48834000 and c.read(DMEM + 0xE94) == slot
print('BLACK_CHART PASS')
