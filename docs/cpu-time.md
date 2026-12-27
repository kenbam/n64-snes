# How the CPU's time is counted

The SNES has 1364 master cycles in a line. The core takes away what each instruction costs and moves to the next line when nothing is left. The original counted 8 cycles for every memory access and nothing else, so the emulated CPU got more done in a frame than a real one. This fork counts:

- 6 cycles for each internal CPU cycle, the ones without a memory access;
- 40 cycles in each line for the memory refresh, during which the CPU stands still;
- 6 instead of 8 cycles for each byte of an instruction in banks `$80` to `$FF` once `$420D` has switched fast ROM on;
- nothing for the second fetch of the opcode at the end of a line, which the core reads again after the line event. It used to pay twice, 8 cycles in every line;
- 16 cycles for each DMA and for each line with HDMA switched on, and 8 for each channel. The 16 stand for one cycle of 8 and two waits for the clock that take about 4 each on average. HDMA costs the 16 even after all its channels are done, until `$420C` is 0.

`make OLD_CPU_TIME=1` builds the original way.

## What it costs on the N64

Most internal cycles are part of a constant that the instruction subtracts anyway. Instructions without a memory access, taken branches and page crossings need one instruction more or a few. The penalty for a direct page that is not a multiple of 256 sits in the upper half of the register that holds the direct page: two instructions per access.

Fast ROM costs nothing per instruction. The assembler lists every constant that belongs to an instruction fetch in the section `fast_sites`. When a long jump goes from a slow bank to a fast one or back, `src/code_speed.S` changes them all.

## The audio CPU's ports

The audio CPU's code is translated in blocks of about 20 cycles. A block runs at once, so a value it wrote to `$F4` to `$F7` reached the main CPU up to a whole block too early. Uploads to the audio CPU wait for such an answer after every byte. In Donkey Kong Country one byte took about 50 audio cycles where MesenCE needs 66, and the scenes after an upload began dozens of frames too soon. A store to a port with a direct or absolute address now starts a new block. Reads do not: with a new block at reads too, Donkey Kong Country had the video memory of MesenCE in 1,069 of 3,000 frames, without them in 2,987. `make OLD_APU_PORTS=1` builds the original way.

Timers and sound registers are still read and written at the start of the block they are in. So are port reads, and ports reached through an index or a pointer.

`tests/spc_single_step.py ELF TESTS` checks the translator against [SingleStepTests/spc700](https://github.com/SingleStepTests/spc700) `67d15f492b2740964abd4efd1229e0ec9c342228`, also MIT and data only. 249 of 254 opcodes have the right registers, memory and cycles in 40 cases each. CALL, PCALL, RET, RETI and TCALL go wrong when the stack wraps around in its page.

## What is checked

`tests/cpu_single_step.py ELF TESTS` runs the finished build against [SingleStepTests/65816](https://github.com/SingleStepTests/65816) and compares registers, memory and time, with fast ROM switched on. The tests are made by an emulator. They are under the MIT license, are only read as data, and are not part of this repository; the version used is `307c63f5673c8c6b861c52f71ddb89212a227480`.

Known differences:

- BRK and COP count 8 instead of 6 cycles for their second byte in fast ROM.
- In 6502 mode a taken branch to another page is one cycle short.
- WAI and STP are not compared for time, MVN and MVP only byte by byte.
- Data in fast ROM still counts 8 cycles a byte.
- `$4016` and `$4017` count 6 cycles instead of 12.
- An interrupt handler that starts in bank 0 keeps the speed of the interrupted code until its first long jump.
- Code that runs over the end of a bank goes on in the next one. Checking that in every instruction would cost speed.
- Addresses that wrap at the end of a bank, or of the stack page in 6502 mode, read the wrong byte.
