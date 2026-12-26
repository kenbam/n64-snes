# How the CPU's time is counted

The SNES has 1364 master cycles in a line. The core takes away what each instruction costs and moves to the next line when nothing is left. The original counted 8 cycles for every memory access and nothing else, so the emulated CPU got more done in a frame than a real one. This fork counts:

- 6 cycles for each internal CPU cycle, the ones without a memory access;
- 40 cycles in each line for the memory refresh, during which the CPU stands still;
- 6 instead of 8 cycles for each byte of an instruction in banks `$80` to `$FF` once `$420D` has switched fast ROM on.

`make OLD_CPU_TIME=1` builds the original way.

## What it costs on the N64

Most internal cycles are part of a constant that the instruction subtracts anyway. Instructions without a memory access, taken branches and page crossings need one instruction more or a few. The penalty for a direct page that is not a multiple of 256 sits in the upper half of the register that holds the direct page: two instructions per access.

Fast ROM costs nothing per instruction. The assembler lists every constant that belongs to an instruction fetch in the section `fast_sites`. When a long jump goes from a slow bank to a fast one or back, `src/code_speed.S` changes them all.

## What is checked

`tests/cpu_single_step.py ELF TESTS` runs the finished build against [SingleStepTests/65816](https://github.com/SingleStepTests/65816) and compares registers, memory and time, with fast ROM switched on. The tests are made by an emulator. They are under the MIT license, are only read as data, and are not part of this repository; the version used is `307c63f5673c8c6b861c52f71ddb89212a227480`.

Known differences:

- BRK and COP count 8 instead of 6 cycles for their second byte in fast ROM.
- In 6502 mode a taken branch to another page is one cycle short.
- WAI and STP are not compared for time, MVN and MVP only byte by byte.
- Data in fast ROM still counts 8 cycles a byte.
- `$4016` and `$4017` count 6 cycles instead of 12.
- An interrupt handler that starts in bank 0 keeps the speed of the interrupted code until its first long jump.
- Addresses that wrap at the end of a bank, or of the stack page in 6502 mode, read the wrong byte.
