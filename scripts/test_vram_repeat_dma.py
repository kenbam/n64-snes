"""Compare mode-0 fixed-source VRAM transfers to the same ELF's scalar port."""
from itertools import product
import sys

from test_vram_pair_mapped import Bus, load_elf


def test(elf):
    mem, s = load_elf(elf)
    dirty = s["vram_table"] & 0x1fffffff

    def run(scalar, channel, src, kind, refill, n, pos, port, step, busy):
        c = Bus(mem.copy(), s, src, 1, busy, kind, refill)
        c.pattern()
        if scalar:
            # Use the original per-byte loop without changing channel registers.
            c.write(s["dma_fixed_entry"], 0x08000000 | ((s["cpu_io"] >> 2) & 0x03ffffff))
            c.write(s["dma_fixed_entry"] + 4, 0)
        c.regs[5] = 1 << channel
        # The CPU may be between the two byte stores of MEM_WRITE16.
        c.regs[6] = 0x5a00 | c.regs[5]
        c.regs[21] = 0x3000
        c.write(s["vmadd"], pos, 2)
        c.write(s["vram_trans"], 0)
        c.write(s["vram_incl"], step if port == 24 else 0, 1)
        c.write(s["vram_inch"], step if port == 25 else 0, 1)
        c.write(s["dmapx"] + channel, 8, 1)
        c.write(s["bbadx"] + channel, port, 1)
        c.write(s["a1tbx"] + channel * 4, src)
        c.write(s["dastbx"] + channel * 4, 0x5a0000 + n)
        c.memory_writes.clear()
        c.execute(s["write_mdmaen"], max_steps=n * 135 + 2500)
        assert c.regs[6] == 0x5a00 | (1 << channel), 'lost upper byte of CPU store'
        assert c.reads == [src] * n and c.polls == busy + (n if scalar else 1)
        assert c.refills == int(bool(refill)) and not c.busy and not c.held
        assert c.read(s["io_disable"], 1) == 0 and c.regs[21] & 0xffffffff == (0x3000 - n * 8) & 0xffffffff
        assert c.read(s["vmadd"], 2) == (pos + n * step) & 0x7fff
        assert c.read(s["a1tbx"] + channel * 4) == src
        assert c.read(s["dastbx"] + channel * 4) == 0x5a0000
        # Preserve ordered writes, including repeated destinations, dirty tags,
        # the PI transfer and updates by the linked ROM page eviction handler.
        excluded = {(s[k] & 0x1fffffff) + 4 * channel + 2 for k in ("a1tbx", "dastbx")}
        excluded.add(s["vmadd"] & 0x1fffffff)
        writes = [r for r in c.memory_writes if r[0] not in excluded]
        assert sum(dirty <= a < dirty + 1024 for a, size, v in writes) == n
        regs = [c.regs[i] for i in (2, 4, 5, 6, *range(16, 26), 28, 30)]
        return (writes, regs, c.cp, c.tlb), c.steps

    count = 0
    for channel, port, step, (source, n, pos), (kind, refill) in product(
        (0, 7), (24, 25), (0, 1, 32, 128),
        ((0x80ffff, 16, 0x7fff), (0x7e1fff, 33, 31), (0x008000, 65, 0)),
        ((0x10104000, "fresh"), (0x10104000, "evict"), (0x1c1f, "fresh"), (0x1c1f, "")),
    ):
        args = channel, source, kind, refill, n, pos, port, step, count % 4
        ref, old_steps = run(True, *args)
        fast, steps = run(False, *args)
        assert ref == fast and steps < old_steps, args
        count += 1
    for port, kind, size, remap in (
        (24, 0, 64, 0), (25, 0x0ffc, 64, 0), (24, 0x1c1f, 15, 0),
        (25, 0x10104000, 0, 0), (24, 0x10104000, 17, 1), (26, 0x10104000, 64, 0),
    ):
        src = 0x400000
        c = Bus(mem.copy(), s, src, 1, 0, kind, "")
        c.pattern()
        c.regs[5] = 1
        c.write(s["dmapx"], 8, 1)
        c.write(s["bbadx"], port, 1)
        c.write(s["a1tbx"], src)
        c.write(s["dastbx"], size)
        c.write(s["vram_trans"], remap)
        c.execute(s["write_mdmaen"], stop=s["cpu_io"], max_steps=180)
        assert not c.polls and not c.reads
    print("REPEAT_VRAM_DMA_LINKED PASS", count, "scalar pairs and 6 fallback cases")


if __name__ == "__main__":
    test(sys.argv[1])
