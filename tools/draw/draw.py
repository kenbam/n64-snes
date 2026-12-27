#!/usr/bin/env python3
"""draw.py PROGRAM ELF RSP_FOLDER DUMP [from=N] [to=N] [NAME=VALUE...]: where the time of recorded pictures goes.

PROGRAM is the built draw.cpp, ELF the core that made the dump, RSP_FOLDER has its rsp_*.elf files.
from and to choose pictures by their place in the dump. The other names are the costs in rsp.h's Model."""
import collections
import pathlib
import struct
import subprocess
import sys

COMMANDS = {0x24: 'texture rectangle', 0x25: 'texture rectangle', 0x27: 'sync pipe', 0x28: 'sync tile', 0x26: 'sync load', 0x29: 'sync full',
            0x2D: 'set scissor', 0x2F: 'set other modes', 0x30: 'load palette', 0x33: 'load block', 0x36: 'fill rectangle', 0x3D: 'set texture',
            0x0A: 'mode 7 tile'}


def symbols(path):
    b = pathlib.Path(path).read_bytes()
    at, = struct.unpack_from('>I', b, 32)
    n, = struct.unpack_from('>H', b, 48)
    sections = [struct.unpack_from('>10I', b, at + 40 * i) for i in range(n)]
    out = {}
    for s in sections:
        if s[1] == 2:
            names = sections[s[6]][4]
            for i in range(s[5] // 16):
                name, value = struct.unpack_from('>II', b, s[4] + 16 * i)
                out[b[names + name:b.index(b'\0', names + name)].decode()] = value
    return out


def main():
    program, elf, folder, dump, *model = sys.argv[1:]
    limits = {k: int(v) for k, v in (m.split('=') for m in model) if k in ('from', 'to', 'hash')}
    model = [m for m in model if m.split('=')[0] not in limits]
    core, folder = symbols(elf), pathlib.Path(folder)
    with open(dump, 'rb') as f:
        f.seek(core['sect_queues'] & 0x7FFFFF)
        queues = struct.unpack('>2I', f.read(8))
    code = {name: symbols(folder / f'rsp_{name}.elf') for name in ('main', 'mode7', 'hires', 'black', 'columns', 'zrows', 'clip')}
    slot = 0x3A8
    places = {core['rsp_main_text_start']: 'main', core['rsp_mode7_text_start']: 'mode7', core['rsp_mode7_text_start'] + 1936 - slot: 'hires',
              core['rsp_mode7_text_start'] + 2936 - slot: 'black', core['rsp_mode7_data_start'] - slot: 'columns'}
    for name in ('zrows', 'clip'):              # Linked at 0, but they run in the slot
        places[core[f'rsp_{name}_text_start'] - slot] = name
        code[name] = {k: v + slot for k, v in code[name].items()}
    places = {k & 0x7FFFFF: v for k, v in places.items()} | {0: 'main'}
    pointer = code['main']['section_ptr'] & 0xFFF
    out = subprocess.run([program, dump, f'{pointer:x}', f'{queues[0]:x}', f'{queues[1]:x}', *(f'program={k:x}' for k in sorted((k for k in places if k), key=lambda k: (places[k] != 'main', places[k] == 'zrows'))), *model], capture_output=True, text=True)
    print(out.stderr[:2000], end='')
    pictures, slots = [], {}
    for line in out.stdout.splitlines():
        w = line.split()
        if w[0] == 'picture':
            p = {w[i]: int(w[i + 1]) for i in range(0, len(w), 2)}
            p |= {'rdp': collections.Counter(), 'number': collections.Counter(), 'code': collections.Counter(), 'runs': collections.Counter()}
            pictures.append(p)
        elif w[0] == 'pixels':
            p['one'], p['two'], p['copy'], p['fill'] = map(int, w[1:])
        elif w[0] == 'hash':
            p['hash'] = ' '.join(w[1:])
        elif w[0] == 'rdp':
            name = COMMANDS.get(int(w[1], 16), 'other')
            p['number'][name] += int(w[2])
            p['rdp'][name] += float(w[3])
        elif w[0] == 'slot':
            slots[w[1]] = places.get(int(w[2], 16), w[2])
        elif w[0] == 'at':
            at, name = int(w[2], 16), slots[w[1]]
            labels = [(v & 0xFFF, k) for k, v in code.get(name, {}).items() if v >> 12 == 0xA4001 and (v & 0xFFF) <= at]
            label = max(labels)[1] if labels else '?'
            p['code'][label if name == 'main' else name + ':' + label] += int(w[3])
        else:
            print(line)
    ms = lambda x: x / 62500
    if limits.get('hash'):
        for p in pictures:
            print(f"{ms(p['all']):6.2f} {p['hash']}" + (' FAILED' if p['failed'] else ''))
        return
    print('   frame  all ms  RSP ms   lists  tiles drawn  loads  sprites+other  pixels: 1-cycle 2-cycle fill   DMA ms  RDP busy ms')
    for p in pictures:
        print(f"{p['frame']:8}  {ms(p['all']):6.2f}  {ms(p['rsp']):6.2f}  {p['lists']:6}  {p['number']['texture rectangle']:11}  {p['number']['load block']:5}  "
              f"{p['number']['mode 7 tile']:13}  {p['one']:15} {p['two']:7} {p['fill']:6}  {ms(p['dma']):6.2f}  {ms(sum(p['rdp'].values())):6.2f}" + (' FAILED' if p['failed'] else ''))
    pictures = pictures[limits.get('from', 0):limits.get('to', len(pictures))]
    n = len(pictures) or 1
    print('\nRSP, ms per picture (time in rdp_send is the wait for the RDP)')
    total = sum((p['code'] for p in pictures), collections.Counter())
    for k, v in total.most_common(40):
        print(f'{ms(v / n):8.3f}  {k}')
    print('\nRDP, ms per picture and number')
    total, number = sum((p['rdp'] for p in pictures), collections.Counter()), sum((p['number'] for p in pictures), collections.Counter())
    for k, v in total.most_common():
        print(f'{ms(v / n):8.3f}  {number[k] / n:7.0f}  {k}')


main()
