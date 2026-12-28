# n64-snes

A Super Nintendo emulator for the Nintendo 64, written in MIPS and RSP assembly. It is a fork of a fork, and nearly all of the emulator is other people's work:

- **[Sodium64](https://github.com/Hydr8gon/sodium64)** by Hydr8gon (Sean Maas) is the original emulator.
- **[ironangelo/sodium64](https://github.com/ironangelo/sodium64)** by Iron Angelo is what this repository continues. The much better Mode 7, the color effects and most of the speed come from there. Their description of the emulator, its controls and its limits is in [docs/README-ironangelo.md](docs/README-ironangelo.md).

If you just want to play, use a release from Iron Angelo's project. This repository exists to include the emulator in a menu for flash carts and to try larger changes: use of the Expansion Pak, measurement on the console, and comparison with accurate SNES emulators. Nothing here has been released yet.

What differs from Iron Angelo's version, and how new work is taken over, is in [UPSTREAM.md](UPSTREAM.md). Please don't report problems with this version to either author.

## Speed

Measured on a console with 8 MB (commit `b9739f64`, first 50 seconds of each game without input):

| Game | Speed | CPU time per picture, median | 95 % of the pictures take at most |
|---|---|---|---|
| Super Mario World | 99.9 % | 13.0 ms | 16.0 ms |
| Zelda: A Link to the Past | 99.8 % | 9.6 ms | 14.1 ms |
| Super Metroid | 99.6 % | 13.4 ms | 16.8 ms |
| Donkey Kong Country | 94.5 % | 9.8 ms | 29.0 ms |
| F-Zero | 89.7 % | 18.9 ms | 21.1 ms |

A picture has 16.6 ms. Newer commits are faster in an emulator, but haven't been timed on a console yet. How long the RSP takes to draw is in [docs/drawing-time.md](docs/drawing-time.md).

With 8 MB of memory, layers can be added to each other or to a color, as games do for water, fog and light, and single colors can change from line to line. Where that takes too long, every second picture is left out and the game keeps its speed: 98 % in the slowest level measured on a console, see [docs/color-math.md](docs/color-math.md).

## Tested on

- An original N64 with 8 MB and a SummerCart64: the games above.
- An Analogue 3D: four homebrew programs, played by a person who watched the frame counter. A platform game never showed less than 59, a Mode 7 racing demo stayed at 60, a Mode 7 perspective demo showed 37 once and 60 otherwise. Saving and loading works.

## Build

The pinned tools and the scripts that build every version twice and compare the result are described in [docs/builds.md](docs/builds.md).

## License

GNU GPL version 3 or later, as in both projects. See [LICENSE](LICENSE).
