# What the picture still gets wrong

Found with random scenes and the reference emulators MesenCE and ares. The formulas were checked by rebuilding single lines from recorded memory and registers.

## Sprites

- **Priority between sprites.** The sprite with the lower number is in front, whatever its priority bits say. Only the winner's priority counts against the backgrounds. The core draws four passes by priority, so a sprite with a higher priority covers one with a lower number.
- **Bottom edge.** Lines count modulo 256. A sprite 64 pixels high at y = 215 also covers lines 0 to 22. The core leaves that part out.
- **Tile numbers.** Columns wrap inside the row of 16 tiles, rows inside the page of 256: `tile = (t & 0x100) | ((t + (row << 4)) & 0xF0) | ((t + column) & 0x0F)`. The core adds without wrapping.
- **Vertical flip of 16x32 and 32x64.** Upper and lower half are flipped separately. The core flips the whole sprite.
- **Limits.** A line shows at most 32 sprites and 34 sprite tiles. The core draws all of them.
- **All 128 sprites with the same priority on the screen.** The end mark of the renderer's list has no room then, and it draws other data as sprites.

## Backgrounds

- **Offset-per-tile** is missing in mode 6, and in frames that also have mode 5, 6 or 7. A frame with very many sections ignores it too, when the lists don't fit behind the sections. With 16x16 tiles MesenCE and ares disagree about which half of the tile a moved column shows. The core does it like ares; nobody has checked it on a SNES yet.
- **Modes 5 and 6.** Tile numbers of 16 pixel high tiles don't wrap at 1024. Interlace is missing.

## Mode 7

- **Flips** ($211A bits 0 and 1) are ignored. With bit 0 the pixel is 255 - x. With bit 1 the line (line on the screen + 1) is 255 minus itself.
- **Starting point.** Each product is cut on its own: `x0 = ((A*h) & ~63) + ((B*line) & ~63) + ((B*v) & ~63) + (X << 8)`, the same for y0 with C, D and Y. Then `(x0 + A*x) >> 8` per pixel. The core is up to half a texel off.

## Color math

- Sprites and layers that are only on the sub screen appear on the main screen.
- With math on only some layers, $2130 bits 6 and 7 are approximate: the fixed color is added to the backdrop before it is clipped to black.
- Frames with modes 5 to 7 ignore $2130 bits 6 and 7.
