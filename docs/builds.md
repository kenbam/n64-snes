# Repeatable builds

## The link order depends on the machine

Two people building the same commit can get different programs. `make` lists the source files in the order of the machine's locale. With `LANG=C`, `apu.S` is linked before `apu_alu.S`; with `LANG=en_US.UTF-8` it comes after it. The same happens to other files with an underscore. The functions between them move to other addresses and share the instruction cache with other functions.

One of the author's own tests fails for this reason on a build made with `en_US.UTF-8`: `test_apu_lookup_reset` expects the order of the C locale.

The Makefile now sorts by byte value, which gives the C order everywhere. The original has the same problem. Whether it explains the changed speed in its [issue 37](https://github.com/Hydr8gon/sodium64/issues/37) is a guess. In an emulator with a model of the caches (gopher64), the order of the `en_US.UTF-8` locale takes 1.0 % more time per frame in F-Zero's demo race (`ed21d60a`, frames 1500 to 2990). Nothing has been measured on a console.

The libdragon version, which the issue suspects, does not change the program. The original gives the same ELF with five libdragon commits from October 2024 to September 2026. Only the boot code and the container of the ROM differ.

## Tools

GCC 14.2.0 and binutils 2.44, both built from source for `mips64-elf`. libdragon at `39d0d6096130836a65710da6730290701d060272`.

    tools/repro/sdk.sh LIBDRAGON_REPO COMMIT TOOLCHAIN OUT
    tools/repro/build.sh SOURCE SDK OUT
    tools/repro/check.sh SOURCE BUILD

`build.sh` builds twice in folders with different names and fails if one byte differs. Run it without network and without access to your home folder.

## Results

SHA-256, C locale. Each was built twice with identical results.

| Version | ELF | ROM |
|---|---|---|
| Hydr8gon `a4c75d38` | `41e0325aa5fa0ed2694b1ccf6faafbdb5e18e53db57e4b955a57e63d7738f6e4` | `3b0fba66f10174a98b2e942dd23dcae48fe68ae92e4d5800999ebbd363a0300f` |
| Iron Angelo `1c52fc08` | `5dd64afa4bf555aa37dd493e15e5e16e1f9d0e254cd0c8badcd3091d4386663e` | `79295f5171aec7b32defa486c2e31ae631206a18be975c856b2624cc924890b4` |
| Iron Angelo `ed21d60a`, and this repository before its first change to the core | `a96a61b5270c3b8c59181b87443023d7f46f7c993712edd5b796a9dedc2e49a1` | `5e383950345675e76e2402b95d98b92f6228f33eb6a0ea53785927f84290508f` |
| lithium64 `d7c1bfdb` | `8a3afb8cc63ca13ba37839276e7ac9c0cf9aac5c1ee4c176b7a530303ae2d818` | `32b54a42f1a2774557222dd1a511253526502fbf328d506e121300d6e14aa658` |

## Before a build goes on a card

- `tools/repro/check.sh` passes for exactly these bytes.
- The games in the README's speed table have run on a console, and the table has their numbers and the commit.

## Keep addresses when you change code

The CPU's caches are direct mapped, so the place of code and tables decides which of them push each other out. A table of 256 bytes and a few instructions in the audio CPU's translator moved the main CPU's tables and the sound code. That alone made F-Zero 6 % slower: 45.49 instead of 48.39 frames a second (gopher64, frames 1500 to 2990). With the same code behind everything else it runs at 48.50.

- New code and tables go into a file of their own, in a section `keep.data.*`, and into `LAST_OBJS` in the `Makefile`.
- A changed routine keeps its length. Jump out to the new file when it doesn't fit.
- `tests/moved.py OLD.elf NEW.elf` lists what moved. It should name nothing but the end of the image.

## Room left

New code has two places in the lower 4 MB. `src/mode7_memory.ld` and `src/cpu_layout.ld` stop every build, release and lab, in which one of them is too full. Free bytes after mosaic was added:

| Place | Release | LAB=1 | LAB=2 |
|---|---|---|---|
| Between the code and the data, up to `0x80010000`: section `.code_end` | 472 | 56 | 56 |
| Between the data and the Mode 7 arrays, up to `m7_rows_start` (`0x800B5400`): sections `keep.data.*` | 1592 | 288 | 64 |

So a change that has to work in all three builds has 56 and 64 bytes. The check fails with "The code reaches into the data" or "Image overlaps fixed Mode 7 row records". Code that is only needed with 8 MB goes into the upper memory, see `src/upper/memory.ld`.
