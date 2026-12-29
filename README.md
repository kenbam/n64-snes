# n64-snes

A Super Nintendo emulator for the Nintendo 64, written in MIPS and RSP assembly. It is a fork of a fork, and nearly all of the emulator is other people's work:

- **[Sodium64](https://github.com/Hydr8gon/sodium64)** by Hydr8gon (Sean Maas) is the original emulator.
- **[ironangelo/sodium64](https://github.com/ironangelo/sodium64)** by Iron Angelo is what this repository continues. The much better Mode 7, the color effects and most of the speed come from there. Their description of the emulator, its controls and its limits is in [docs/README-ironangelo.md](docs/README-ironangelo.md).

**[Download the latest build](https://github.com/kenbam/n64-snes/releases/tag/latest-build)**, for [Atomic64Menu](https://github.com/kenbam/Atomic64Menu). It is replaced with every tested build. To play without that menu, use a release from Iron Angelo's project.

Please don't report problems with this version to either author.

## What this version adds

Compared with [Iron Angelo's version](https://github.com/ironangelo/Sodium64-Plus) as of December 29, 2026. It includes their work up to pull request #116.

**Games**

- Mega Man X2 and X3 run, with their [Cx4 chip](docs/cx4.md). They need the Expansion Pak.

**Picture**

- [Color math](docs/color-math.md) between whole layers, for water, fog, shadows and light. Iron Angelo's version draws a set of common cases. This one calculates the rest too, with the Expansion Pak.
- [Mosaic](docs/mosaic.md), the effect that turns the picture into large squares between scenes.
- Columns that scroll on their own in modes 2 and 4.
- Both halves of the tiles in the high-resolution modes 5 and 6, at half width.
- Single colors that change from line to line, with the Expansion Pak.

**Sound**

- Games can read back how loud each voice is and whether it has ended.
- The fastest attack rises as quickly as on a SNES, and volume changes reach a voice that is already playing.

**Accuracy**

- [The CPU takes the time it takes on a SNES](docs/cpu-time.md): internal cycles, memory refresh, fast ROM and the fixed part of DMA. Before, games got more done in a frame than on the real console.
- The main CPU sees answers from the sound CPU at the right time.
- Several rare CPU cases are fixed, such as 16-bit decimal addition and jumps that wrap within a bank.

**Memory**

- With the Expansion Pak the whole game is read into memory at the start.

What is still wrong in the picture is listed in [docs/picture-faults.md](docs/picture-faults.md), and the missing chips, such as the Super FX and SA-1, in [docs/extra-chips.md](docs/extra-chips.md). The two versions have not been timed side by side, so the table below doesn't say which one is faster.

## Speed

Measured on a console with 8 MB (commit `d3c77081`, first 50 seconds of each game without input):

| Game | Speed | CPU time per picture, median | 95 % of the pictures take at most |
|---|---|---|---|
| Zelda: A Link to the Past | 100.0 % | 8.3 ms | 13.0 ms |
| Super Mario World | 99.9 % | 12.5 ms | 15.4 ms |
| Super Metroid | 99.8 % | 11.8 ms | 14.8 ms |
| Donkey Kong Country | 99.6 % | 8.5 ms | 14.9 ms |
| Donkey Kong Country, level 31 (color math), commit `53ae26ef` | 97.9 % | 12.0 ms | 17.0 ms |
| Mega Man X2 (Cx4) | 98.6 % | 15.3 ms | 18.0 ms |
| F-Zero (Mode 7) | 96.7 % | 15.8 ms | 18.7 ms |
| Super Mario Kart (Mode 7) | 93.3 % | 11.8 ms | 21.2 ms |
| Pilotwings (Mode 7) | 91.8 % | 12.4 ms | 19.7 ms |
| Mega Man X3 (Cx4) | 91.1 % | 15.2 ms | 19.9 ms |

A picture has 16.6 ms. The level of Donkey Kong Country was played by a script for 60 seconds, and 2827 of its 3600 pictures were shown. Mega Man X2 and X3 were played by a script for 83 seconds, of which the last 68 count. [How the Cx4 works here](docs/cx4.md). How long the RSP takes to draw is in [docs/drawing-time.md](docs/drawing-time.md).

With 8 MB of memory, layers can be added to each other or to a color, as games do for water, fog and light, and single colors can change from line to line. Where that takes too long, every second picture is left out and the game keeps its speed, see [docs/color-math.md](docs/color-math.md).

## Tested on

- An original N64 with 8 MB and a SummerCart64: the games above.
- An Analogue 3D: four homebrew programs, played by a person who watched the frame counter. A platform game never showed less than 59, a Mode 7 racing demo stayed at 60, a Mode 7 perspective demo showed 37 once and 60 otherwise. Saving and loading works.

## Build

The pinned tools and the scripts that build every version twice and compare the result are described in [docs/builds.md](docs/builds.md).

## License

GNU GPL version 3 or later, as in both projects. See [LICENSE](LICENSE).
