# n64-snes

A Super Nintendo emulator for the Nintendo 64, written in MIPS and RSP assembly. It is a fork of a fork, and nearly all of the emulator is other people's work:

- **[Sodium64](https://github.com/Hydr8gon/sodium64)** by Hydr8gon (Sean Maas) is the original emulator.
- **[ironangelo/sodium64](https://github.com/ironangelo/sodium64)** by Iron Angelo is what this repository continues. The much better Mode 7, the color effects and most of the speed come from there. Their description of the emulator, its controls and its limits is in [docs/README-ironangelo.md](docs/README-ironangelo.md).

If you just want to play, use a release from Iron Angelo's project. This repository exists to include the emulator in a menu for flash carts and to try larger changes: use of the Expansion Pak, measurement on the console, and comparison with accurate SNES emulators. Nothing here has been released yet.

What differs from Iron Angelo's version, and how new work is taken over, is in [UPSTREAM.md](UPSTREAM.md). Please don't report problems with this version to either author.

## Speed

No game has been timed on a console yet, so there is no promise of full speed. What was measured where is in [docs/drawing-time.md](docs/drawing-time.md).

## Build

The pinned tools and the scripts that build every version twice and compare the result are described in [docs/builds.md](docs/builds.md).

## License

GNU GPL version 3 or later, as in both projects. See [LICENSE](LICENSE).
