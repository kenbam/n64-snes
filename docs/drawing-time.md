# What drawing a picture costs

The SNES picture is drawn by the N64's RSP, which prepares the tiles, and the RDP, which puts them on the screen. An emulator like gopher64 never makes the RSP wait for the RDP, so its speed only shows whether the CPU is fast enough. A picture has to be done in 16.7 ms.

## Games

Milliseconds per picture, from pictures recorded in gopher64 and replayed in the simulator described below. **These are calculated, not measured on a console.** On a console the RSP took 0.90 to 0.92 times the calculated time. The RDP's share uses gopher64's assumptions and is not confirmed.

| Recorded pictures | this version | with the three changes below |
|---|---|---|
| F-Zero, race (7) | 23.0 | 19.5 |
| F-Zero, title (7) | 7.3 | 6.3 |
| The Legend of Zelda: A Link to the Past (14) | 7.5 | 7.0 |
| Super Mario World (14) | 9.1 | 8.6 |
| Donkey Kong Country (14) | 6.9 | 6.4 |

So F-Zero's race is too slow for 60 pictures per second, even with the changes. The others fit, unless the RDP needs far more time than assumed: with twice the time, Super Mario World would need about 15 ms.

## Three changes that are not in this version

They draw the same pictures, but a build with measurements (`LAB=1`) stopped in F-Zero at frame 899 with them. The cause is not known yet, so they were taken out again. They are in the commits `17de1020`, `c831d672` and `da0fc520`.

- The loop for the Mode 7 ground (`src/rsp_zrows.S`) loses half of its time waiting for values it has just loaded, and takes a branch for almost every pixel. With a vector compare that marks the pixels that need another map entry it takes 7.6 cycles per pixel instead of 10.9.
- The table with the state of the sprite tiles is loaded and stored for every sprite priority in every section of the picture, 416 transfers per picture in F-Zero's race. It can wait until the first sprite of a section is drawn, and only needs storing when a tile was decoded.
- The RSP copies all 64 KB of video memory for every picture. With the table of changes it can copy only the 1 KB blocks that changed. This saves 0.4 to 0.5 ms, and less in F-Zero's race, which changes more of it.

Larger blocks in the ground's map cache, 16 or 32 bytes instead of 8, cost the same per transfer but gained nothing in total.

## Test scenes on a console

The lab's scenes `scroll-1`, `bg0-1` and `sprite-1` ran at 62 to 85 % on a console and at 93 to 100 % in gopher64. The RSP is the limit there. These scenes show up to 2,800 random tiles at once, and the RSP decodes them again for every picture: 28.0 ms measured in `scroll-1`, 30.1 calculated. The games above spend up to 0.3 ms on decoding, because their tiles stay in the cache. The cache keeps one palette per tile, so a scene that uses the same tile with several palettes decodes it again and again.

## The simulator

`tools/draw` replays a recorded picture and counts the cycles of each instruction:

- `rsp.cpp` is the simulator from [n64-snes-audio](https://github.com/kenbam/n64-snes-audio). Its pipeline follows ares (ISC license, `LICENSE-ares`). The RDP's costs per command, line, pixel and loaded word come from gopher64's model.
- `draw.cpp` reads a recording: 4 MB of main memory and 8 KB of RSP memory for each picture, taken just before the RSP starts. With `code=` and `main=` it replaces the recorded RSP programs by new ones. The hashes of the memory and of all RDP commands show whether the picture stays the same.
- `draw.py` prints the times by label and by RDP command.
- `scene.py` builds a test ROM without any game data. Its first step has Super Mario World's numbers of tiles, loads and sprites, others load the RDP on purpose. It is meant for the console, to replace the assumed RDP costs by measured ones.

    g++ -std=c++17 -O2 -o draw tools/draw/draw.cpp tools/draw/rsp.cpp
    python3 tools/draw/draw.py ./draw build/sodium64.elf build/src RECORDING
