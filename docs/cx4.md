# The Cx4 of Mega Man X2 and X3

The chip calculates sprites, wireframes and distances. Its program lies in the cartridge. `src/cx4/translate.c` turns it into code for the N64's CPU, one page of 256 instructions when the page is first entered. This needs 8 MB of memory.

`src/cx4/cx4.c` runs the same program one instruction after the other. It is the simpler one and defines what is right. In an emulator with a model of the caches, 7,200 frames of play took this long:

| | Interpreter | Translated |
|---|---|---|
| Mega Man X2 | 22.3 s, 3.1 ms per frame | 3.3 s, 0.5 ms per frame |
| Mega Man X3 | 11.8 s, 1.6 ms per frame | 1.9 s, 0.3 ms per frame |

Translated code never has to be thrown away: the program is in the cartridge and can't change. The room is enough for all 16 pages at the longest translation of every instruction, and the build stops if that is no longer so. After a RESET everything is translated again.

Both games only use pages 0 to 15. A program that starts in a later page runs in the interpreter, and a jump from translated code to such a page stops it. A program that never ends is stopped after 262,144 jumps back, returns and changes of the page.

- **Memory:** the SNES sees 8 KB at `$6000` to `$7FFF` in banks `$00` to `$3F` and `$80` to `$BF`. Reads and DMA go at full speed. A write raises an exception, as writes to the cartridge do. It stores the byte, and at `$7F47` (copy) and `$7F4F` (start) the chip does its work at once. So the busy bit in `$7F5E` is never set.
- **Other games:** nothing in the core changes. `cx4_setup` looks for `$F3` and `$10` in the header, puts the 8 KB into the memory map and two instructions into `tlbm_exception`.
- **The numbers in the chip:** `tools/cx4/table.py` calculates all 1,024 of them. They are the same as those in MesenCE.

It is written from the description in [fullsnes](https://problemkaputt.de/fullsnes.txt). No code comes from another emulator.

## What is missing

- The time that the chip takes. Results are there at once.
- Skipping on overflow, and the instructions that fullsnes doesn't describe. The two games use none of them. A program that does is stopped, and lab builds count it.
- The memory at `$7000` to `$7F3F` and the chip's registers between runs are plain memory.

## Check

`tools/cx4/replay.c` runs the same code on a PC. It takes a recording of MesenCE: the chip's state at each start and stop, and before each instruction for the first 25 runs of each function. A recording contains parts of the game, so none is in the repository.

A build with `LAB=2` runs both for every start of the chip and counts the ones that end differently.

Both games were played for 7,200 frames with pressed buttons. All 12,672 runs of the chip, 87.7 million instructions, end with the same registers and the same memory. In the lab build the translated code ended every start in the same script like the interpreter.

On a console with 8 MB, 68 seconds of play ran at 97.9 % of full speed in Mega Man X2 and at 90.8 % in Mega Man X3, without a gap in the sound.

`tools/cx4/endless_rom.py` writes a SNES program that starts Cx4 programs which never end: a loop, two pages that jump to each other, a page without an end, a skip from the end of a page to its start, a return without a call, and returns that go around in a full stack. The screen turns green when the core has stopped all of them.
