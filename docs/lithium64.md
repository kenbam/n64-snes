# What fits from lithium64

[lithium64](https://github.com/UsaRandom/lithium64) by UsaRandom is another continuation of sodium64, under the same GPL-3.0. Read at `d7c1bfd`. Nothing of it is in this repository yet. The numbers in this file are UsaRandom's, from ares and an M64, and not measured here.

## Worth taking

- **Background and sprite tiles with 16 colors that don't contain the palette** (`fe9378a`, `6c089a8`, `d38237e`). A cached tile then stays valid when the palette changes, and one copy serves all palettes. Its author saw no change in speed in Donkey Kong Country. The gain should be in games that draw the same tiles with several palettes. It needs about 120 lines in the RSP program, which has no room left, so something has to move out first.
- **Skipping sprite rows outside the current section** (`42f83ff`). It depends on the change above. It helps in pictures with many sections.

## Only after a measurement on a console

**The RDP command stream in RDRAM** (`2d7e41f` to `7adaf0b`). Here the RSP waits until the RDP has finished a list before it sends the next one. The stream removes that wait. On the console it did not pay off for lithium64: Donkey Kong Country ran at 40 fps with it and at 47 before, because the RDP then reads its commands from the same memory as its textures. Without a limit on how far the RDP may fall behind, cached tiles were overwritten before they were drawn. lithium64 kept the stream because it removed a hazard in its older way of sending. Our `rdp_send` waits longer and does not have that hazard.

First measure on a console how long the RSP waits in `rdp_send`. If that is a small part of the picture's time, the stream can only lose.

## Not needed

- **Echo, main volume, limits, ENDX and the reset value of FLG** (`40203bc`, `77fd4f6`, `9be81c6`, `a8b9f98`). Our DSP code lacks echo, main volume and ENDX too, but the sound program for the RSP that is being written separately brings all of them.
- **A larger ROM cache with 8 MB** (`9be81c6`). `rom_memory.S` keeps games up to 4 MB in memory whole.
