# Color math

The SNES can add a second picture, the sub screen, or one fixed color to the main picture, or subtract them, and halve the result. Games use it for water, fog, shadows, light and transparent layers. The original core has no calculation for this. It recognizes a few cases that the N64 can draw another way, and otherwise shows the layers as if there was no math.

With 8 MB of memory the RSP now calculates it, in a job behind the drawing:

1. When a picture is done, `src/math/color_math.c` looks through its sections. If no layer takes part, or one of the original special cases fits, nothing changes. Nothing changes either if the sub screen is only added to a black backdrop: its layers then look as if they were behind the main screen's, and the original drawing does that. Super Mario World uses it this way. `tools/math/test_needed.py` checks when color math comes on. If one section needs it, all sections of the picture are calculated.
2. Otherwise a variant of the drawing program (`src/rsp_math.S`) draws the main screen. The lowest bit of each pixel, which the picture itself doesn't need, says if it takes part.
3. If the sub screen is needed, the same program draws it into its own buffer. There the bit says if a layer is at that pixel.
4. `src/rsp_combine.S` calculates the picture line by line, 32 pixels at a time, with the five bits per color of the SNES. Windows for the color math split a line into up to seven parts.

Sections that only differ in the fixed color or in the color window are drawn as one, so a gradient over the whole height costs less drawing than before.

The same variant changes single colors of the palette between sections. Before, all lines had the colors from the end of the picture.

The renderer reads a list of sections until one ends with the picture, and a list without such a section would keep it busy forever. So the CPU ends every list with the last line, and starts the second drawing only with a list that it has written for this picture. `tools/math/test_lists.py` checks that with random pictures.

The original drawing always puts the layers of the sub screen behind those of the main screen. When the fixed color is chosen, or nothing on the main screen takes part, the SNES doesn't show them. `src/sub_screen.S` leaves them out then, except in modes 5 and 6 and with bit 3 of `$2133`, which show both screens side by side. It only calculates when a game writes one of the six registers that decide it, and only from the first layer on the sub screen on. `tools/math/test_sub_screen.py` checks this.

If only the backdrop takes part, with the fixed color, the CPU calculates the color and the original drawing shows it. Before, the backdrop had the fixed color itself then.

With 4 MB of memory everything is as before, because the programs and the second buffer don't fit. `make OLD_MATH=1` builds without all this.

## When there isn't enough time

Some scenes need more time per picture than the N64 has at 60 Hz. The game would run in slow motion then, with its sound. `src/math/skip.c` shows every second picture instead, and the game keeps its speed.

- The time is measured in every picture, for the CPU and the RSP. The names of games play no part.
- Skipping starts when the pictures take too long on average and leaving some out saves at least 1 ms per frame. A game that is slow by itself keeps all its pictures. Skipping ends after 45 pictures in a row with enough time.
- It only happens in scenes with color math, never in mode 7. Changed colors alone don't count. The menu's own setting for skipped pictures goes first.
- A sprite that blinks every frame would always be there or never. So the core changes over to the other half of the frames now and then, and quickly while sprites come and go every other time.
- A picture is never drawn into a framebuffer that is on the screen or due next.

`make ALL_PICTURES=1` builds without skipping.

Measured on a console with 8 MB, 50 to 60 seconds each, commit `2b49c24d`:

| Game | Speed | Frames | Pictures shown |
|---|---|---|---|
| Super Mario World | 99.96 % | 3000 | all |
| Zelda: A Link to the Past | 99.97 % | 3000 | all |
| Donkey Kong Country, level A5 | 99.18 % | 3600 | all |
| Donkey Kong Country, level 16 | 98.55 % | 3600 | 3064 |
| Donkey Kong Country, level 31 | 97.96 % | 3600 | 2838 |

With commit `53ae26ef`, Super Mario World has 99.90 %, Zelda 99.94 % and level 31 97.91 % with 2827 pictures. That is slightly slower than above. The README has the current speeds.

Without skipping, the same code runs level 16 at 91.6 % and level 31 at 72.6 %. In a test program with a sprite that blinks every frame, the sprite is on the screen 50.2 % of the time.

An emulator is too fast in scenes with color math: gopher64 gave 96.7 % and 81.7 % for the same two levels without skipping. Without color math it is within one percentage point of the console. So numbers for color math only count from a console.

## What is missing

- Colors get the brightness of the screen before they are added. The SNES adds first, stops at white, and then makes the result darker. So in a fade, a sum that should have stopped at white comes out too bright, most around half brightness. Donkey Kong Country does this for 27 frames when it fades out of a white picture. Its pictures are closer to the right ones than before on average, but late in the fade single pixels are up to 13 of 31 steps off.
- Pictures with modes 5 to 7 are drawn the old way.
- A gradient or wave that changes a register other than the fixed color, the color window or the backdrop on each line still gets coarser towards the bottom of the picture. The setting "frame precision" says how much. With the highest setting each line has its own section, and drawing takes much longer.
