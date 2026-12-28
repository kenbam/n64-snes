# Builds that measure

`make LAB=1` gives a timed build, `make LAB=2` a checking build. Both fill the lab block that [n64-emulab](https://github.com/kenbam/n64-emulab) describes, and take a job from cartridge offset `0x1FE000`. The game must be at `0x200000`. A normal build contains nothing of this and is byte for byte the same with or without `src/lab.S`.

| | 8 MB | 4 MB |
|---|---|---|
| block | `0x807C0000`, 256 KB | `0x803F8000`, 32 KB, taken from the ROM cache |
| frame ring | 4096 | 512 |
| picture ring | 4096 | 1024 |

The lab code lies behind all other data and every hook replaces as many instructions as it adds. The core's functions and tables keep their addresses, so a timed build has the same cache conflicts as the release. The part that runs once at the start comes last. It may reach into the memory of the Mode 7 arrays and is cleared before they are used.

What the numbers mean:

- **work** is the frame minus the time the CPU waits for the RSP to finish or for a free framebuffer. Waiting for the cartridge counts as work.
- **cartridge** is the time spent waiting for ROM pages. Offset `0x230` of the block counts the pages.
- **RDP** is the RDP's own pipe counter.
- RSP time, sound samples and underruns are not measured yet.
- With 8 MB, offset `0x400` of the block has three 32-bit words about the job for color math: how often it ran, the ticks it took in all, and the longest. The time includes waiting for the RDP to finish the picture.
- A checking build waits for the RDP before it reports a picture. Don't use its times.

With a job, the core switches on the SC64's setting for writes to cartridge memory, because the results go there. It is the only command a lab build sends. The cartridge does not keep it, and the card and the flash memory are not touched.

## Interrupts in these builds

The core works with 64-bit values while it builds the lists for Mode 7. So an interrupt has to bring back every register it changes with all 64 bits (`sd` and `ld`), except `k0` and `k1`. Until `ac708813`, `lab_shown` saved `t0` and `t1` with 32 bits. When the interrupt came at the wrong moment, a texture command for the RDP turned into a color image command with a wrong width, and the picture was drawn over other memory. F-Zero stopped at frame 914. Release builds do not contain this code.

    python3 tools/lab/interrupts.py build/sodium64.elf

follows all paths of the interrupts in the finished program and names every register that is changed, shortened or not restored.
