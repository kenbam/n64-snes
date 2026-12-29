# Upstream

This repository continues [ironangelo/sodium64](https://github.com/ironangelo/sodium64), which continues [Hydr8gon/sodium64](https://github.com/Hydr8gon/sodium64). The full history of both is kept, with its authors.

- Branch `master`: Iron Angelo's branch, unchanged.
- Branch `main`: `master` plus our commits.
- Base: `e4385fd2491f6d5d4fd46c5e803ca61a02e28499` of 2026-12-28.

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
| `src/memory.S` | `memory_map` lies 1 KB higher, so that its entries for bank 0 no longer share data cache lines with the first bytes of the game's RAM. |
| `src/cpu_control.S`, `cpu_place.ld` | The loop that waits for a byte in memory lies where its instruction cache lines are little used (new file checks the address). |
| `src/apu.S`, `apu_emitter.S` | A compiled block that crosses a 64-byte page is kept when its bytes are unchanged. It was compiled again after every write to one of its pages. |
| `src/dsp.S` | Reads of `VxENVX`, `VxOUTX` and `ENDX` return the state of the voices (`voice_state.S`, new file). It was what the game last wrote, mostly 0. |
| `src/dsp.S` | The fastest attack (rate 15) adds 1024 per sample. It added 32. |
| `src/dsp.S` | A write to `VxGAIN` counts for a voice that already plays. |
| `src/scale_rows.inc`, `mode7_memory.ld`, `scripts/test_mode7_rows.py` | The Mode 7 row records lie 256 bytes higher, to leave room for more code. |
| `tools/sound/` | A test program for these registers and its comparison with snes_spc, which is in n64-snes-audio (new files). |
| `tools/lab/interrupts.py` | Checks in the finished program that interrupts bring every register back with 64 bits (new file). |
| `src/upper.S`, `src/upper/` | With 8 MB of memory, code in the upper 4 MB, and jobs for the RSP behind the graphics (new files). |
| `src/math.S`, `src/math/`, `rsp_math.S`, `rsp_combine.S` | Color math on layers and palette changes between sections, with 8 MB of memory (new files), see [docs/color-math.md](docs/color-math.md). `OLD_MATH=1` builds without it. |
| `src/mosaic.S`, `src/mosaic/`, `src/rsp_mosaic.S`, `src/rsp_mosaic_slot.inc` | Mosaic on background layers (new). `memory.S` calls it for `$2106`, `$211A` and `$212B` |
| `src/rsp_main.S` | Parts inside `#ifdef MATH` for `rsp_math.S`. |
| `src/rsp_main.S`, `rsp_mode7.S` | The end of a picture also raises the RSP's interrupt, which only `src/upper.S` switches on. |
| `src/main.S`, `ppu.S`, `lab.S`, `columns.S`, `black.S`, `rom_memory.S` | Labels for `src/upper.S` and `math.S`, and the call that connects them with 8 MB. |
| `tools/math/` | A test for `rsp_combine.S` (new file). |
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

### After the common base `ed21d60a`

All of these up to `813563fb` are part of our history since the merges of 2026-12-28 and 2026-12-29. Merge commits without own changes are left out.

| Commit | Subject | In ours |
|---|---|---|
| `8af745a2`, `3962b7b6` | DSP-1 projection with a clipped view | As theirs, first taken as `e4f80d3d`. |
| `30dbf3d5`, `bdd37596` | Bank of indirect HDMA | As theirs, first taken as `d2e27999`. |
| `0ccafe58` | Windows with a fixed color on affine Mode 7 | As theirs, first taken as `e79c4a15`. |
| `fccfe6b4` | Both Mode 7 regions with a subtract mask | As theirs, first taken as `31ef973e`. |
| `0affbc78` | Last visible line before a forced blank | As theirs, first taken as `19da55a3`. |
| `10633281` | APU timer update away from the BRR decoder | As theirs. The linker script `cpu_layout.ld` stands before ours, `cpu_place.ld`. |
| `7b69c778` | Write back only changed groups of video memory | As theirs. |
| `43357923` | List of changed video memory, made by the CPU | As theirs. It replaces our own way, where the RSP read the table of changes (`b9739f64`). In the USB build the data of `rsp_mode7.o` stays, because our column renderer lies there. |
| `e691aab6` | SPC700 register base in generated blocks | As theirs. |
| `1d6a5c81` | SPC700 state away from an opcode's cache lines | As theirs. |
| `36e99aa0` | First visible pixel of background windows | Ours does the same without the two `nop`: `492587cc`. |
| `f597c01b` | Mode 7 and sprite transfers, blocks across a page | Mostly the same as `fe835831`, `36260971`, `60424fb2` and `e3316fd8`. Theirs where only the form differed, our place for the memory map. |
| `79f6bd58`, `99e01b95` | README and roadmap | Their roadmap. Our README stays, theirs of the common base is in `docs/README-ironangelo.md`. |
| `972790be` | HDMA, SPC writes, BRR decoding, DSP-1 normalization | As theirs, with our time for HDMA table reads. |
| `1d42f2c9` | DMA of single bytes from work RAM to one VRAM port | As theirs. |
| `77032830` | Colors added over the last part of a picture | As theirs, but the new section is marked as data (`"aw"`) like all other code there. `n64sym` of our pinned tools stops otherwise, with their plain commit too. |
| `89ecbde6` | DMA of byte pairs to VRAM from a cartridge page or mapped work RAM | As theirs. The new file is linked last. Otherwise it moves our code behind it, and F-Zero takes 0.2 ms more per picture in gopher64. |
| `fb13a97e` | Mode 7 rows that lie outside the map skip the map lookup | As theirs. The new file is linked last and marked as data (`"aw"`), for the same reasons as the two before. Their check now has our address of the rows. |
| `e4385fd2` | One exception for a 16-bit read from the DSP-1 | As theirs, but the Makefile puts the new file into the gap before `memory.o` and checks the six instructions in `cpu_lda16` and `cpu_bit16m` that it relies on. Behind the other code it shares instruction cache lines with busy code of our core. Then both DSP-1 games get slower: in gopher64 Pilotwings runs at 87.6 % of full speed instead of 89.6 %, Super Mario Kart at 90.1 % instead of 90.3 %. |
| `3f20f41f` | Palette: convert only the groups that changed since the last picture of the same buffer | As theirs. `half_finish` now ends in `palette_lease_finish`. Color math replaces its instructions, so `math_first` in `src/math.S` ends there too, and `tools/math/test_changes.py` checks that. Their tests `test_palette_epoch_reuse.py` and `test_palette_epoch_lifecycle.py` need a build from before for comparison and are not in `check.sh`. |
| `cb800dad` | Bounds check for the colors added over the last part of a picture | As theirs. Their fixed layer and precision settings are left out: ours stay in the menu. So are the tests for them. |
| `f630175c` | Handlers moved in the instruction cache, shorter exits of SPC700 blocks | As theirs. |
| `27de1320` | More handlers moved, one shared exit for SPC700 flags, Mode 7 rows partly outside the map | Their places with our handlers, which count internal cycles and fast ROM. The Mode 7 arrays and the queues for colors lie 8 KB higher, because the new code didn't fit under them. |
| `602e4aa1` | Eight pixels per store in turned Mode 7 pictures | As theirs. |
| `813563fb` | Shorter flag code, loops that wait for a negative value, DSP fields from one base | The loops count our CPU time, with fast ROM and unaligned direct pages. Their code lies behind the other data, because our settings take its place. The DSP still checks the sound setting. |

After every import, a trial merge shows what stands in the way of the next one: `git merge-tree --write-tree main upstream/master`. On 2026-12-27 it found 9 places in 7 files of `src` before this merge and none after it.
