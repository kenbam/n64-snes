# Builds that measure

`make LAB=1` gives a timed build, `make LAB=2` a checking build. Both fill the lab block that [n64-emulab](https://github.com/kenbam/n64-emulab) describes, and take a job from cartridge offset `0x1FE000`. The game must be at `0x200000`. A normal build contains nothing of this and is byte for byte the same with or without `src/lab.S`.

| | 8 MB | 4 MB |
|---|---|---|
| block | `0x807C0000`, 256 KB | `0x803F8000`, 32 KB, taken from the ROM cache |
| frame ring | 4096 | 512 |
| picture ring | 4096 | 1024 |

The lab code lies behind all other data and every hook replaces as many instructions as it adds. The core's functions and tables keep their addresses, so a timed build has the same cache conflicts as the release.

What the numbers mean:

- **work** is the frame minus the time the CPU waits for the RSP to finish or for a free framebuffer. Waiting for the cartridge counts as work.
- **cartridge** is the time spent waiting for ROM pages. Offset `0x230` of the block counts the pages.
- **RDP** is the RDP's own pipe counter.
- RSP time, sound samples and underruns are not measured yet.
- A checking build waits for the RDP before it reports a picture. Don't use its times.

With a job, the core switches on the SC64's setting for writes to cartridge memory, because the results go there. It is the only command a lab build sends. The cartridge does not keep it, and the card and the flash memory are not touched.

`make LAB=1 COUNT_RDP_WAIT=1` counts how often the RSP goes through the loop in `rdp_send` that waits for the RDP, and `COUNT_RDP_WAIT=2` counts the calls. The number is at offset `0x234` of the block and starts at `0x39000000`. The difference of the two is the wait. Not for games with Mode 7, whose part of the renderer calls `rdp_send` at its normal address.
