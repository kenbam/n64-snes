# Mosaic

`$2106` draws chosen background layers in squares of 2 to 16 pixels. Every square has the color of its upper left pixel. Games use it to blur a picture between scenes; Super Mario World does it when a level begins.

- **Modes 0, 1, 3:** `src/rsp_mosaic_slot.inc` draws the layer's squares in the place of its tiles. It is loaded only in frames that use mosaic.
- **Mode 7:** the CPU calculates one line per row of squares, and the RDP draws it as high as the squares are (`src/mosaic/mode7.c`). This needs 8 MB of memory. With 4 MB the layer is drawn without mosaic.
- A game pays nothing until it uses mosaic for the first time: only then `write_mosaic` lets the frames go through `mosaic_frame`. After that, a frame without mosaic takes 0.003 to 0.011 ms longer (five games, in an emulator with a model of the caches).

- Sizes 2 and 3 need thousands of squares. In the test program below, where every tile is different, one layer of size 2 took 25 to 32 ms in an emulator, and several layers of size 2 or 3 up to 44 ms. From size 8 on, every picture of it was in time. The transition in Super Mario World, 28 pictures with sizes 15 to 2, has one late picture.

`src/mosaic.S` explains where the register is kept and what the CPU prepares.

## What is missing

- Frames with their own scroll position per column (modes 2, 4 and 6), and mode 5, are drawn without mosaic.
- When a game changes the size within the picture, the SNES first finishes the row of squares it is in. Here the next row begins at the right line too, but the rest of the old row already has the new width, and with size 1 it ends at once.
- With the sound on the RSP (a build without `OLD_SOUND`), `src/mosaic.S` needs a hook where it loads its version of the background part, like `hook_columns` in `src/columns.S`. Without it, mosaic is drawn wrong from the second picture on. The Makefile always sets `OLD_SOUND` today.

## Check

`tools/mosaic/mosaic_rom.py` writes a SNES program with random pictures: each stays for four frames without mosaic and for four with it. All sizes come up, with random layers, flips, 16x16 tiles, windows and scroll positions. The words `sprites`, `lines`, `math` and `mode7` add sprites, sizes that change within the picture, color math, and Mode 7. The second file it writes is a script for n64-emulab, which then draws the same pictures with this core and with a reference emulator.

In Mode 7 the reference differs in two ways, and there this core follows the formula of the registers. With vertical flip, the lines within a square go on by two instead of repeating. And at the edge of a map without wrapping, a square is cut off where the map ends.
