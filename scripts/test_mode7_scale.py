#!/usr/bin/env python3
"""Check Mode 7 writes and texture origins in the linked CPU and RSP images."""
import itertools
import sys

from linked_cpu_regression import CPU, load_elf, signed


def registers(path):
    memory, symbols = load_elf(path)
    cpu = CPU(memory)
    for field, writer in (('m7hofs', 'bg1hofs'), ('m7vofs', 'bg1vofs'),
                          ('m7x', 'm7x'), ('m7y', 'm7y')):
        for raw in (0, 1023, 1024, 4095, 4096, 8191, 8192, 16383, 32768, 65535):
            cpu.pattern(raw)
            cpu.write(symbols['m7_old'], raw & 255, 1)
            cpu.regs[5] = raw >> 8
            cpu.execute(symbols['write_' + writer], stop=symbols['update_frame'], max_steps=32)
            assert cpu.read(symbols[field], 2) == (signed(raw, 13) & 65535), (field, raw)
            assert cpu.read(symbols['m7_old'], 1) == raw >> 8


def multiply(cpu):
    # Only the scalar setup is under test. Model the existing signed COP2 helper.
    product = signed(cpu.regs[4], 16) * signed(cpu.regs[5], 16)
    cpu.regs[2], cpu.regs[3] = product & 0xffffffff, product & 0xffff0000


class Setup(CPU):
    def read(self, address, size=4):
        op = super().read(address, size)
        if size == 4 and 0xa4001000 <= address < 0xa4002000 and op & ~3 == 0xe9b92000:
            # SQV v25, offset(t5). The constant is initialized once by the RSP.
            assert self.regs[13] == 0xaa0
            self.memory.update(enumerate(b'\x01\x00' * 8, 0xaa0 + 16 * (op & 3)))
            return 0
        return op


def origins(path):
    memory, symbols = load_elf(path)
    cpu = Setup(memory)
    cpu.hooks[symbols['multiply']] = multiply
    # Stop at the first vector operation that sets up the RDP gradients.
    stop = next(pc for pc in range(symbols['mode7_origin'], symbols['mode7_width'], 4)
                if cpu.read(pc) >> 26 == 18)
    values = (-4096, -1025, -1024, -1, 0, 1, 1023, 1024, 4095)
    matrices = [(878, 0, 0, 257), (257, 0, 0, -878),
                (257, 0, 0, 271), (-877, 0, 0, 877), (0, 0, 0, 0),
                (32767, 0, 0, -32768), (110, 80, -80, 110), (0, -151, 151, 0)]
    count = 0
    for h, x, row, (a, b, c, d) in itertools.product(values, values, (0, 117, 223), matrices):
        v, y = x, h
        cpu.pattern(count)
        cpu.regs[9], cpu.regs[26] = 1, row
        for i, word in enumerate((h, v, a, b, c, d, x, y)):
            cpu.write(0xb94 + i * 2, word, 2)
        cpu.execute(symbols['draw_mode7_entry'], stop=stop, max_steps=96)
        def clip(delta):
            return delta % 1024 - (1024 if delta < 0 else 0)
        if b or c or 7 * max(abs(a), abs(d)) > 24 * 256:
            u = a * clip(h - x) + b * (clip(v - y) + row + 1)
            w = c * clip(h - x) + d * (clip(v - y) + row + 1)
        else:
            u = (a * clip(h - x)) // 64 * 64
            w = (d * clip(v - y)) // 64 * 64 + d * (row + 1)
        assert cpu.regs[24] & 0xffffffff == (u + 256 * x) & 0xffffffff
        assert cpu.regs[25] & 0xffffffff == (w + 256 * y) & 0xffffffff
        count += 1
    print('Mode 7 register writes and', count, 'linked origins passed')


def character_reuse(path):
    # Run the linked scalar gather loop. Model its aligned vector loads and
    # packed stores so every pixel and each DMA can be checked separately.
    class Gather(Setup):
        def read(self, address, size=4):
            op = super().read(address, size)
            if size != 4 or not (0xa4001000 <= address < 0xa4002000):
                return op
            row = op >> 16 & 7
            if op == 0xc8802000 + row * 0x10001:  # LQV from CHAR_DATA
                assert self.regs[4] == 0xae0
                vectors[row] = self.blob(0xae0 + row * 16, 16)
                return 0
            if op == 0xe9003000 + row * 0x10004:  # SPV to the output tile
                stores.append((self.regs[8] + row * 32, vectors[row][::2]))
                return 0
            return op

    memory, symbols = load_elf(path)
    cpu = Gather(memory)
    vectors = [None] * 8

    def read_character(cpu):
        dst, src, size = cpu.regs[4:7]
        assert (dst, size) == (0xae0, 127)
        key, low = divmod(src - base, 128)
        assert low == 0 and 0 <= key <= 255
        reads.append(key)
        cpu.memory.update(enumerate(data[key], dst))

    def read_map(cpu):
        # Check both halves of each prefilled row, including the X reset.
        dest = cpu.regs[4] - 0xa60
        y, offset = divmod(dest, 16)
        assert offset in (0, 8) and y < height
        assert cpu.regs[10:12] == [256 * y, 2 * start + offset]
        if start < 124:
            assert dest == 0 and cpu.regs[6] == (240 << 20 | (height - 1) << 12 | 15)
        else:
            assert cpu.regs[6] == 7
        maps.append(dest)

    cpu.hooks[symbols['dma_read']] = read_character
    cpu.hooks[symbols['mode7_read']] = read_map
    count = 0
    for width, height, start in itertools.product(range(1, 5), range(1, 5), (0, 1, 2, 3, 123, 124, 127)):
        for pattern in [(0,), (255,), (1, 129), (3, 3, 67, 3), (0, 255, 255, 0)]:
            # A new section can change VRAM even with the same character ID.
            for epoch in range(2):
                base = 0x10000
                data = {k: bytes((k + i + epoch) & 255 for i in range(128)) for k in pattern}
                cpu.pattern(count)
                cpu.write(0xbd8, base)
                cpu.execute(symbols['mode7_setup'], max_steps=32)
                assert cpu.blob(0xaa0, 64) == b'\x01\x00' * 32
                previous = {}
                for shift in (0, 0, 1):
                    maps, reads, stores, expected, keys = [], [], [], [], []
                    cpu.regs[2:4] = width - 1, height - 1
                    cpu.regs[28], cpu.regs[30] = 0, start
                    for i in reversed(range(width * height)):
                        y, x = divmod(i, width)
                        key = pattern[(i + shift) % len(pattern)]
                        cpu.write(0xa61 + 16 * y + 2 * ((start & 3) + x), key, 1)
                        if previous.get((x, y)) == key:
                            continue
                        previous[x, y] = key
                        keys.append(key)
                        for row in range(8):
                            expected.append((256 * y + 8 * x + 32 * row, data[key][16 * row:16 * row + 16:2]))
                    cpu.execute(symbols['set_texels'], stop=symbols['dma_write'], max_steps=1100)
                    assert maps == ([0] if start < 124 else list(range(0, 16 * height, 8)))
                    assert stores == expected
                    assert reads == [k for k, _ in itertools.groupby(keys)]
                    assert cpu.regs[4] == 0 and cpu.regs[6] == 256 * height - 1
                    count += 1
    print('Mode 7 linked texture gathers passed', count)


if __name__ == '__main__':
    registers(sys.argv[1])
    origins(sys.argv[2])
    character_reuse(sys.argv[2])
