# Where the core keeps the SNES

Every SNES memory lies in one piece in main memory, at an address fixed at link time. The 65C816's program counter, flags and direct page live in MIPS registers while the core runs. Everything else is in RDRAM or the data cache.

`tools/lab/state_map.py ELF` prints the addresses of any build. They change with every build, so never copy one into a tool. The map was read from the source of `ed21d60a` and checked against that build's symbols. It has not been compared with a running SNES emulator yet.

## Read through the data cache

Work RAM, video memory, palette, sprite memory and all registers are written through the CPU's data cache. RDRAM can be older than the truth. A reader outside has to look into the cache first. Only save memory and the queues for the RSP are written uncached. Video memory is written back once per frame, before the RSP copies it.

## Memories

| Id | Memory | Symbol | Size | Form |
|---|---|---|---|---|
| 1 | work RAM | `wram` | 128 KB | 0 |
| 2 | video memory | `vram` | 64 KB | 1 |
| 3 | palette | `cgram` | 512 | 1, ignore bit 15 of each color |
| 4 | sprite memory | `oam` | 544 | 2 |
| 5 | picture registers | `bghofs` | 64 | 3 |
| 6 | audio RAM | `apu_ram` | 64 KB | 0 |
| 7 | audio chip registers | `dsp_regs` | 128 | 0, see below |
| 8 | CPU registers | several | | 4 |
| 9 | cartridge state | DSP-1 only, `cmd_func` onward | | not described yet |
| 10 | save memory | `sram` | up to 32 KB, real size from the game's header | 0 |
| 11 | program ROM | cartridge, `0xB0200000` | from the game's header | 0 |

**Form 0:** byte for byte.

**Form 1:** 16-bit words with the two bytes swapped. The byte at SNES address *n* is at *n* XOR 1.

**Form 2:** the first 512 bytes as form 1, the last 32 as form 0.

**Form 3:** the block of picture registers that the core copies for each part of a frame:

| Offset | Register | Stored as |
|---|---|---|
| 00, 08 | BG1 to BG4 horizontal scroll, then vertical | 16 bits each, only the low 10 bits of the value |
| 10 | `$210C`, `$210B` | one byte each, in this order |
| 12 | `$2103:2102` | bits 15, 8 and 7 to 0 |
| 14, 16 | `$210D`, `$210E` for Mode 7 | signed, 13 bits extended to 16 |
| 18 to 1E | `$211B` to `$211E` | 16 bits |
| 20, 22 | `$211F`, `$2120` | signed, 13 bits extended to 16 |
| 24 | `$2124`, `$2123` | one byte each, in this order |
| 26, 28 | colors derived from palette and `$2132` | N64 format, not SNES state |
| 2A | `$2107` to `$210A` | bytes |
| 2E | `$2126` to `$2129` | bytes |
| 32 to 3C | `$2101`, `$211A`, `$2125`, `$212A`, `$212B`, `$2130`, `$2131`, `$212D`, `$212C`, `$212F`, `$212E` | one byte each, in this order. With 8 MB, `$212D` is 0 while nothing takes the sub screen; what the game wrote is in `sub_layers` in `src/sub_screen.S` |
| 3D | `$2105` | 8 means 09 (mode 1 with BG3 in front), otherwise the value with bit 3 cleared |
| 3E | flags | bit 7: forced blank, bit 6: sprite memory changed |

Outside that block:

| Register | Symbol | Conversion |
|---|---|---|
| `$2100` | `brightness`, flag bit 7 above | brightness 0 is 0, otherwise stored value minus 1 |
| `$2181` to `$2183` | `wmadd` | 32 bits |
| `$2116/7` | `vmadd` | word address, 15 bits |
| `$2115` | `vram_trans`, `vram_incl`, `vram_inch` | split up, the original byte is not kept |
| `$2121` | `cgadd` | byte address, may exceed 511; use bits 8 to 0 |
| `$2132` | `coldata` | 15-bit SNES color |
| `$2133` | `fb_border`, `vblank_line` | only the overscan bit is kept |
| `$2134` to `$2136` | `mpy` | signed 32 bits |
| `$4200` | `nmitimen` | as written |
| `$4209/A` | `vtime` | 9 bits |
| `$4210`, `$4211`, `$4212` | `rdnmi`, `timeup`, `hvbjoy` | flag in bit 7. The horizontal blank bit is computed on reading. |
| `$4202`, `$4204/5` | `wrmpya`, `wrdiva` | |
| `$4214/5`, `$4216/7` | `rddiv`, `rdmpy` | |
| `$4218` to `$421F` | `joyxlh` | four 16-bit values, player 1 first |

Brightness N shows a color as color * (N + 1) / 16, and 0 is black, as [fullsnes](https://problemkaputt.de/fullsnes.txt) describes `$2100`. MesenCE calculates color * N / 15, so its fades are up to 2 of 31 steps darker. That is not a fault of the core.

**DMA**, eight entries each: `dmapx` (`$43x0`), `bbadx` (`$43x1`), `a1tbx` (bank and address, 24 bits in 32), `dastbx` (indirect bank and size or address, 24 in 32), `a2abx` (HDMA table bank and address, 24 in 32), `ntrlx`, `unusedx`. `hdmaen` is `$420C`.

## Form 4: the CPU

| Register | Where | Conversion |
|---|---|---|
| PC with bank | MIPS `s7` | low 24 bits |
| P | MIPS `s4` | low 8 bits, standard order |
| E | MIPS `s4` | bit 8 |
| waiting (WAI) | MIPS `s4` | bit 9 |
| D | MIPS `s8` | low 16 bits. The upper half holds the 6 master cycles that each access costs when D is not a multiple of 256. |
| A | `accumulator` | 16 bits. In 8-bit mode the high byte is B, as on the SNES. |
| X, Y, S | `register_x`, `register_y`, `stack_ptr` | 16 bits |
| DBR | `data_bank` | 32 bits, bank in bits 23 to 16 |

These registers are complete on entry to `cpu_execute`, `vblank_start` and `trigger_nmi`. Inside an instruction they may be half done. MIPS `s5` holds the master cycles left in the current line, `s3` the same for the audio CPU and `a3` for the audio chip.

A lab build writes this record before events 2, 3 and 4. All fields are 32 bits, zero-extended:

    00 PC with bank   04 A   08 X   0C Y   10 S   14 D   18 DBR (0 to 255)
    1C P              20 E   24 WAI 28 line    2C master cycles left in the line

## The audio CPU

`apu_count` is its PC, `apu_accum`, `apu_reg_x`, `apu_reg_y` and `apu_stack` the registers, `apu_flags` PSW in standard order. They are complete between translated blocks, which is the case whenever the main CPU or the picture unit runs.

`apu_inputs` holds what the SNES wrote to `$2140` to `$2143`, `apu_outputs` what the audio CPU answered. `apu_ram` always contains the RAM below the boot ROM.

`dsp_regs` keeps what was **written**. The core never updates ENVX, OUTX and ENDX, so registers x8, x9 and 7C must be left out of any comparison. The running state of the voices (`mode_funcs`, `counters`, `envelopes`, `cur_samples`) has its own form and is not described here.

## When it is safe to look

| Event | Place in the code | State |
|---|---|---|
| frame | `vblank_start` | reached at a scanline boundary, line 225 or 240, after the CPU instruction that crossed it. The core works line by line, so the instruction can end some cycles late. |
| poll by automatic read | first call of `read_joyxl` or `read_joyxh` after `input_flush` | the CPU is inside the reading instruction: PC points at that instruction, and earlier parts of a 16-bit read are done |
| poll by hand | `write_joywr`, bit 0 going from 1 to 0 | the CPU is inside the writing instruction |
| vertical blank interrupt | `trigger_nmi` with `a1` = 0 | after the push, at the first instruction of the handler |

`trigger_nmi` with `a1` = 4 is the line interrupt.

## Registers the core does not implement

A comparison finds these at once. They are missing features, so report them once and mask them:

- `$2106` mosaic in modes 2 and 4 to 6. The size lies in bits 2 to 5 of `m7sel`, minus 1, and the layers in bits 4 to 7 of `wobjlog`, both 0 without mosaic;
- `$2133`: everything except overscan;
- `$4207/8` horizontal interrupt position. `$420D` (fast ROM) changes only the time of instruction bytes, not of data;
- `$4201` and the counter latch through it;
- scrolling keeps the previous byte of any scroll register in full. The SNES mixes three bits of it differently for horizontal scroll;
- ENVX, OUTX and ENDX, as said above.
