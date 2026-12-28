# Games with extra chips

Apart from the DSP-1, none of these chips are supported yet. This page is a plan, with counts from real play. The first step should be the Cx4, for Mega Man X2 and X3.

| Chip | US games | Work per frame in play (usual / 95 %) | Expected time on the N64's CPU | Expected speed |
|---|---|---|---|---|
| Cx4 | Mega Man X2, X3 | 3,000 to 5,700 / 14,000 instructions | 0.6 to 1.2 / 3 ms | Full. The wireframe intro of X2 needs 205,000 and will be slow |
| S-DD1 | Street Fighter Alpha 2 | 1,200 / 3,300 bytes unpacked | 3 / 9 ms, less for data that was unpacked before | Close to full, slower scene changes |
| DSP-2 | Dungeon Master | 2,000 / 2,500 bytes sent | about 1 ms | Full |
| DSP-4 | Top Gear 3000 | 1,750 / 2,400 bytes sent | 2 to 3 ms | Close to full |
| ST010 | F1 ROC II | 800 to 900 bytes sent | below 1 ms | As fast as the rest of the game allows |
| OBC1 | Metal Combat | Only addresses, no calculation | almost nothing | Full, but the game is made for the Super Scope, which the core doesn't have |
| Super FX | Yoshi's Island | 27,000 / 59,000 instructions | 2 / 5 ms | Close to full |
| | Star Fox | 55,000 / 76,000 | 5 / 7 ms | 80 to 100 % |
| | Vortex | 58,000 / 132,000 | 5 / 11 ms | 70 to 100 % |
| | Stunt Race FX | 86,000 / 124,000 | 7 / 11 ms | 70 to 90 % |
| | Doom | 96,000 / 186,000 | 8 / 16 ms | 60 to 90 % |
| | Dirt Trax FX | 129,000 / 217,000 | 11 / 19 ms | 50 to 80 % |
| SA-1 | Kirby Super Star | 8,000 to 10,000 / 16,000 | 4 to 5 / 9 ms | 80 to 100 % |
| | Kirby's Dream Land 3 | 9,400 / 13,600 | 5 / 7 ms | 85 to 100 % |
| | Super Mario RPG | 11,400 to 13,800 / 25,000 | 6 to 7 / 13 ms | 70 to 100 % |
| | Power Rangers Zeo | 19,800 | up to 11 ms | 60 to 80 % |
| | PGA Tour 96, PGA European Tour | mostly 0, 31,000 while it calculates | 0, then 16 ms | Full, with slow moments |

The counts are measured. Times and speeds are estimates. They assume 50 cycles of the N64 for an instruction of the SA-1, 20 for the Cx4, and 8 for the Super FX if its code is translated to MIPS code. A Super FX interpreter takes about 25 and would triple the times. Games without a chip take 9 to 14 ms of the 16.7 ms per frame today. Star Fox 2 never got past its map in the test, so it has no numbers.

Leaving out pictures only saves drawing. It doesn't help a game whose chip keeps the CPU busy, and that is the case for the slow Super FX and SA-1 games.

## Order

1. **Cx4.** Two games, little work per frame. The program is in the cartridge. The chip also has 1,024 fixed numbers inside, and all of them follow from six formulas (1/x, square root, sine, arcsine, tangent, cosine), so nothing has to be shipped.
2. **Super FX, a proof.** One routine of Yoshi's Island is translated to MIPS code and measured on a console. That shows whether the numbers above hold. Then an interpreter to get the games right, then the whole translator. A frame uses at most 18 KB of Super FX code, so translated code fits easily.
3. **S-DD1.** One small decoder. Unpacked data can be kept in the upper memory.
4. **DSP-4, ST010, DSP-2, OBC1.** One game each. These chips, except the OBC1, have a program inside that can't be shipped. So the core has to do what their commands do, as it does for the DSP-1. No player needs a dump then.
5. **SA-1.** The CPU core exists, but it keeps its state in fixed places and has to work for a second CPU. The SA-1 waits in a loop for two thirds to three quarters of its time in the Kirby games and Super Mario RPG. Those loops must be found and skipped, or no game gets near full speed.

SA-1 before Super FX is possible too. The Super FX comes first here because Yoshi's Island and Star Fox need less, and the chip is simpler to check: it starts, runs, and stops.

## Memory

All of this needs 8 MB. The game takes 0x80200000 to 0x80600000 at most, and the core's own part of the upper memory begins at 0x80742000. In between, 1.2 MB are free. That holds the chips' own memory (up to 256 KB), translated code and unpacked data. The low memory only gets jumps to the upper code, put in at the start of a game with such a chip. Other games keep exactly the code they have.

With 4 MB these games stay unsupported.

## Where the knowledge comes from

- [MesenCE](https://github.com/nesdev-org/MesenCE), GPL version 3 or later: Cx4, Super FX, SA-1, S-DD1, OBC1. Used to compare results. No code is taken from it.
- [ares](https://github.com/ares-emulator/ares), ISC license: the same chips, and the processor inside the DSP-2, DSP-4 and ST010.
- The S-DD1 decoder by Andreas Naive in MesenCE is in the public domain.
- [fullsnes](https://problemkaputt.de/fullsnes.txt) describes the registers and commands of most chips. Facts only, no text from it.
- Snes9x is not used: its license forbids selling, which doesn't fit the GPL.

The DSP-2, DSP-4 and ST010 commands can be checked by comparing with MesenCE, which runs the real programs if the owner of a dump provides them. The dumps stay out of the repository.

## How it was counted

MesenCE ran each game for 7,200 frames with pressed buttons, and some without. The numbers are from the frames in play. Instructions of the SA-1 count as waiting if the same place comes up again within 16 instructions with the same registers and nothing was written. Power Rangers Zeo showed no waiting by this rule, so its real work may be smaller.
