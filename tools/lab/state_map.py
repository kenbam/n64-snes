#!/usr/bin/env python3
"""state_map.py ELF: prints where one build keeps each SNES memory and register, as JSON.

The names, forms and conversions are described in docs/state-map.md.
"""
import json, struct, sys

# lab block id, name, symbol, size on the console, form
MEMORIES = [
    (1, 'work RAM', 'wram', 0x20000, 0),
    (2, 'video memory', 'vram', 0x10000, 1),
    (3, 'palette', 'cgram', 0x200, 1),
    (4, 'sprite memory', 'oam', 0x220, 2),
    (5, 'picture registers', 'bghofs', 0x40, 3),
    (6, 'audio RAM', 'apu_ram', 0x10000, 0),
    (7, 'audio registers', 'dsp_regs', 0x80, 0),
    (10, 'save memory', 'sram', 0x8000, 0),
]
# Single values. Width in bytes, big-endian.
VALUES = {
    'cpu': [('accumulator', 2), ('register_x', 2), ('register_y', 2), ('stack_ptr', 2), ('data_bank', 4)],
    'spc': [('apu_count', 2), ('apu_accum', 1), ('apu_reg_x', 1), ('apu_reg_y', 1), ('apu_stack', 1),
            ('apu_flags', 1), ('apu_control', 1), ('apu_timers', 3), ('apu_tmdivs', 3), ('apu_tmouts', 3),
            ('apu_inputs', 4), ('apu_outputs', 4), ('dsp_addr', 1)],
    'ppu': [('brightness', 1), ('oam_addr', 2), ('vmadd', 2), ('cgadd', 2), ('coldata', 2), ('vram_fetch', 2),
            ('mpy', 4), ('vtime', 2), ('nmitimen', 1), ('rdnmi', 1), ('timeup', 1), ('hvbjoy', 1),
            ('cur_line', 2), ('vblank_line', 1), ('fb_border', 1), ('stat78', 1), ('ophct', 2), ('opvct', 2)],
    'math': [('wrmpya', 1), ('wrdiva', 2), ('rddiv', 2), ('rdmpy', 2)],
    'dma': [('hdmaen', 1), ('dmapx', 8), ('bbadx', 8), ('a1tbx', 32), ('dastbx', 32), ('a2abx', 32),
            ('ntrlx', 8), ('unusedx', 8)],
    'input': [('joyxlh', 8), ('joy_shifts', 2)],
    'core': [('memory_map', 0x2000), ('framebuffer', 4), ('frame_count', 1), ('frame_done', 1), ('queue_id', 1)],
}
# Places in the code for a reader that hooks a build without a lab block
HOOKS = ['cpu_execute', 'vblank_start', 'trigger_nmi', 'read_joyxl', 'read_joyxh', 'write_joywr', 'input_flush']


def symbols(path):
    data = open(path, 'rb').read()
    if data[:6] != b'\x7fELF\x01\x02':
        sys.exit(f'{path}: not a 32-bit big-endian ELF')
    shoff, = struct.unpack_from('>I', data, 32)
    size, count = struct.unpack_from('>HH', data, 46)
    sections = [struct.unpack_from('>10I', data, shoff + i * size) for i in range(count)]
    found = {}
    for s in sections:
        if s[1] != 2:
            continue
        names = sections[s[6]][4]
        for at in range(s[4], s[4] + s[5], 16):
            name, value = struct.unpack_from('>II', data, at)
            end = data.index(b'\0', names + name)
            found.setdefault(data[names + name:end].decode(), []).append(value)
    return found


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    found = symbols(sys.argv[1])

    def address(name):
        places = set(found.get(name, []))
        if len(places) != 1:
            sys.exit(f'{name}: found {len(places)} times')
        return f'0x{places.pop():08X}'
    print(json.dumps({
        'memories': [dict(id=i, name=n, address=address(s), size=z, form=f) for i, n, s, z, f in MEMORIES],
        'values': {k: {n: [address(n), w] for n, w in v} for k, v in VALUES.items()},
        'hooks': {n: address(n) for n in HOOKS},
    }, indent=1))


main()
