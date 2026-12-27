# Upstream

This repository continues [ironangelo/sodium64](https://github.com/ironangelo/sodium64), which continues [Hydr8gon/sodium64](https://github.com/Hydr8gon/sodium64). The full history of both is kept, with its authors.

- Branch `master`: Iron Angelo's branch, unchanged.
- Branch `main`: `master` plus our commits.
- Base: `ed21d60a80291a3e1da4269152fcf931d2f442a9` of 2026-12-26.

## How new work comes in

Iron Angelo's project moves daily. A new version is taken like this:

1. Fetch it, wait three days, or read every line of the difference first.
2. Read the difference since the last import. Changes to build scripts, workflows, tools and anything binary come first.
3. Build it with our pinned tools and run the linked tests (`tools/repro`).
4. Move `master` forward, merge it into `main`, and run the comparison with the reference emulators.
5. Add the commits to the table below.

In new code that sends `SYNC_FULL`, check the wait behind it. It has to end only when all of `0x770` in `DP_STATUS` is clear, or at the DP interrupt. On a console the command bit (`0x40`) alone goes off too early, and commands sent then can hang the RDP until the power is switched off. All places in the code were read for this on 2026-12-27.

Our own changes stay small and apart, in new files where that is possible, so that step 4 stays easy.

## Our changes to existing files

| File | Change |
|---|---|
| `src/rsp_main.S`, `rsp_hires.S`, `hires.S` | Modes 5 and 6 draw both characters of a tile at half width. The renderer has a second version of its background part for them (new files). |
| `src/rsp_black.S`, `black.S` | Bits 6 and 7 of `$2130` make the main screen black (new files). |
| `src/rsp_columns.S`, `columns.S` | Modes 2 and 4 give each column of tiles its own scroll position (new files). |
| `Makefile` | New code is linked last, see `docs/builds.md`. |
| `Makefile` | The link order no longer depends on the locale of the machine. |
| `Makefile` | `LAB=1` and `LAB=2` builds, `OLD_CPU_TIME=1`, and the link position of `lab.o` and `rom_memory.o` behind all other data. |
| `README.md` | Moved to `docs/README-ironangelo.md`. |
| `src/dsp.S`, `input.S`, `main.S`, `memory.S`, `ppu.S` | Hooks for lab builds, only inside `#ifdef SODIUM64_LAB`. |
| `src/memory.S` | `memory_init` ends with a jump to `rom_memory` (new file), which reads the whole game into an 8 MB console. |
| `src/cpu.S`, `cpu_control.S` | JSL, RTL, RTI and mode changes in 6502 mode; `(nnnn,X)` jumps wrap within the bank. |
| `src/cpu_alu.S` | Overflow flag of 16-bit decimal ADC. |
| `src/cpu*.S`, `dma.S`, `macros.h`, `defines.h`, `ppu.S`, `memory.S` | The CPU takes the time that it takes on a SNES: internal cycles, memory refresh, fast ROM, the fixed part of DMA and HDMA (`code_speed.S` and `dma_time.S`, new files). `OLD_CPU_TIME=1` builds the old timing. |
| `src/apu_emitter.S` | An audio CPU store to a port starts a new block (`audio_ports.S`, new file). `OLD_APU_PORTS=1` builds the old way. |
| `src/dma.S` | Clearing a bit of `$420C` in the middle of a picture stops the channel. `scripts/test_oam_dma.py` expects that. |
| `src/rsp_main.S` | Tile data of backgrounds wraps at the end of video memory. |
| `src/rsp_main.S`, `rsp_mode7.S` | The palette is loaded with 1024 texels. It was one more than fits. |
| `src/rsp_zrows.S` | The loop for the Mode 7 ground has a new order without waits. The results are the same. |
| `src/rsp_main.S` | The state of the sprite tiles is loaded and stored only when it is needed. |
| `src/rsp_main.S`, `rsp_mode7.S`, `ppu.S` | Only the changed blocks of video memory are copied for a picture. |
| `src/memory.S` | `memory_map` lies 1 KB higher, so that its entries for bank 0 no longer share data cache lines with the first bytes of the game's RAM. |
| `src/cpu_control.S`, `cpu_place.ld` | The loop that waits for a byte in memory lies where its instruction cache lines are little used (new file checks the address). |
| `src/apu.S`, `apu_emitter.S` | A compiled block that crosses a 64-byte page is kept when its bytes are unchanged. It was compiled again after every write to one of its pages. |
| `src/dsp.S` | Reads of `VxENVX`, `VxOUTX` and `ENDX` return the state of the voices (`voice_state.S`, new file). It was what the game last wrote, mostly 0. |
| `src/dsp.S` | The fastest attack (rate 15) adds 1024 per sample. It added 32. |
| `src/dsp.S` | A write to `VxGAIN` counts for a voice that already plays. |
| `src/scale_rows.inc`, `mode7_memory.ld`, `scripts/test_mode7_rows.py` | The Mode 7 row records lie 256 bytes higher, to leave room for more code. |
| `tools/sound/` | A test program for these registers and its comparison with snes_spc, which is in n64-snes-audio (new files). |
| `tools/lab/interrupts.py` | Checks in the finished program that interrupts bring every register back with 64 bits (new file). |
| `tools/draw/` | Simulator for the drawing time (new files). `rsp.cpp` and `rsp.h` come from [n64-snes-audio](https://github.com/kenbam/n64-snes-audio) `2dc576fb7235db25af6bff86a8c384031fe3faa4` with additions. |
| `scripts/test_cpu_relative_branches.py`, `test_hdma.py`, `test_oam_dma.py`, `test_vram_dma.py` | Accept both CPU timings. |

## Imported commits

The starting point was `1c52fc08` of 2026-12-22 with everything before it. The source changes from there to `ed21d60a` were read in full. New test scripts were only searched for network access, process starts and evaluated code; none was found that matters. No binary files, no changes to the converter or to the tool setup.

| Commit | Author | Date | Subject |
|---|---|---|---|
| `b6d2ee5f` | ironangelo | 2026-12-23 | Show BG2 under objects when Mode 1 adds it to a black main screen |
| `81f062dd` | Iron Angelo | 2026-12-23 | Merge PR #68: restore the platform under Cranky in Mode 1 |
| `d305fa03` | ironangelo | 2026-12-23 | Draw a uniform Mode 1 window stack once and mask its exterior on the RSP |
| `4b8b70b8` | ironangelo | 2026-12-23 | Construct the uninitialized diagnostic lease in the packaging test |
| `ec802a9c` | Iron Angelo | 2026-12-24 | Merge PR #69: draw uniform Mode 1 apertures once and preserve their edges |
| `54009008` | ironangelo | 2026-12-24 | Restore disjoint Mode 1 fixed subtraction and clip shared layers once |
| `47bdd89d` | ironangelo | 2026-12-24 | Finish the blank section when INIDISP submits a frame early |
| `8fb7d23f` | Iron Angelo | 2026-12-24 | Merge PR #70: restore Mode 1 fixed subtraction and clip shared layers once |
| `279d9dc6` | ironangelo | 2026-12-24 | Blend isolated Mode 1 sub backgrounds and retain rain during full addition |
| `e9b1da33` | Iron Angelo | 2026-12-24 | Merge PR #71: preserve Mode 1 sub-screen color during ordinary play and flashes |
| `a03495f0` | ironangelo | 2026-12-24 | Dispatch absolute word loads through the existing I/O read table |
| `24e36337` | Iron Angelo | 2026-12-24 | Merge PR #72: avoid repeated faults for absolute word I/O reads |
| `853ae6dd` | ironangelo | 2026-12-24 | Reuse the SPC700 code offset and page tag in one lookup |
| `156afe7b` | Iron Angelo | 2026-12-24 | Merge PR #73: reuse single-page SPC700 JIT entries |
| `61d89572` | ironangelo | 2026-12-24 | Call mapped SNES I/O handlers directly for absolute byte transfers and word loads |
| `f85b32a2` | Iron Angelo | 2026-12-24 | Merge PR #74: dispatch absolute I/O through the mapped handler tables |
| `8f86904b` | ironangelo | 2026-12-24 | Reuse the BRR filter 3 history term and fold sample clipping into storage |
| `6b79bd18` | Iron Angelo | 2026-12-24 | Merge PR #75: reuse the BRR filter 3 history term |
| `d468c776` | ironangelo | 2026-12-24 | Reuse the SPC700 state base for JIT lookups and page updates |
| `cceb4a4d` | Iron Angelo | 2026-12-24 | Merge PR #76: reduce SPC700 memory and JIT lookup overhead |
| `19514974` | ironangelo | 2026-12-24 | Preserve BG2 coverage in Mode 3 subscreen addition |
| `1070f6e1` | Iron Angelo | 2026-12-24 | Merge PR #77: preserve BG2 coverage in Mode 3 subscreen addition |
| `9bd80de7` | Iron Angelo | 2026-12-24 | Preserve Mode 7 scaling precision within the texture footprint |
| `12c6f349` | Iron Angelo | 2026-12-24 | Merge PR #78: preserve Mode 7 scaling precision within the texture footprint |
| `0406f9be` | ironangelo | 2026-12-24 | Avoid redundant Mode 7 map half-row DMA |
| `e0803f48` | Iron Angelo | 2026-12-24 | Merge PR #79: avoid redundant Mode 7 map half-row DMA |
| `c909d328` | Iron Angelo | 2026-12-24 | Fix Mode 0 background palette banks while preserving tile-cache hits |
| `3ce69ea0` | Iron Angelo | 2026-12-24 | Merge PR #80: fix Mode 0 background palette banks |
| `8b895337` | Iron Angelo | 2026-12-26 | Render wide Mode 7 scale runs from scanline transforms |
| `4d4651ad` | Iron Angelo | 2026-12-26 | Merge PR #81: fix wide Mode 7 maps and reduce rendering cost |
| `1821bf4c` | Iron Angelo | 2026-12-26 | Project perspective Mode 7 rows on the RSP using latched transforms |
| `acd66209` | Iron Angelo | 2026-12-26 | Merge PR #82: fix Mode 7 perspective on the RSP |
| `3896069f` | Iron Angelo | 2026-12-26 | Reuse Mode 7 characters and compute map byte offsets in the RSP row overlay |
| `3663db33` | Iron Angelo | 2026-12-26 | Batch complete native LDA dp and BEQ polls within both scheduler boundaries |
| `01f5a92d` | Iron Angelo | 2026-12-26 | Merge pull request #83 from ironangelo/perf/mode7-poll-and-lookup |
| `fe881f83` | Iron Angelo | 2026-12-26 | Reduce HDMA setup and combine paired Mode 7 matrix writes |
| `17e769ee` | Iron Angelo | 2026-12-26 | Merge pull request #84 from ironangelo/perf/hdma-matrix-pairs |
| `4e0a6b24` | Iron Angelo | 2026-12-26 | Restore fixed-color add and subtract on affine Mode 7 backgrounds |
| `f9eb9cf8` | Iron Angelo | 2026-12-26 | Merge pull request #85 from ironangelo/fix/mode7-affine-horizon |
| `f169846c` | Iron Angelo | 2026-12-26 | Keep each DSP voice pitch and sample history on one cache line |
| `52b222f5` | Iron Angelo | 2026-12-26 | Merge pull request #86 from ironangelo/perf/dsp-voice-locality |
| `70d6056b` | ironangelo | 2026-12-26 | Render guarded dual Mode 7 affine views and color windows |
| `15476627` | Iron Angelo | 2026-12-26 | Render guarded dual Mode 7 affine views and color windows (#87) |
| `2526b96f` | ironangelo | 2026-12-26 | Refresh project README with measured progress and setup |
| `b8c00c8d` | ironangelo | 2026-12-26 | Keep project presentation focused on this fork |
| `cab4a5a5` | Iron Angelo | 2026-12-26 | Refresh Sodium64 project presentation and setup guide |
| `e2e4d9ee` | ironangelo | 2026-12-26 | Fix byte-bus masking for CPU multiplication and division |
| `ed21d60a` | Iron Angelo | 2026-12-26 | Fix SNES byte-width writes to multiplication and division registers |
