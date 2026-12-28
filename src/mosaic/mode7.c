// Part of n64-snes, a fork of sodium64. GNU GPL version 3 or later.
// Mosaic on the background of Mode 7. Only with 8 MB of memory; with 4 MB it is drawn without mosaic.
//
// All lines of a row of squares are the same. The CPU calculates one, and the RDP draws it as high as the squares are.
#include "../upper/jobs.h"

typedef uint32_t __attribute__((may_alias)) word;
typedef volatile uint64_t __attribute__((may_alias)) two_words;

// See struct section in src/math/color_math.c
#define SECTION 64
#define LIST(s) (*(reg *)((s) + 0))             // Both together tell the renderer to run a list, see mode7_rows
#define LIST_LAST(s) (*(volatile uint16_t *)((s) + 4))
#define MATRIX(s, i) (*(volatile int16_t *)((s) + 20 + 2 * (i)))
enum { HOFS, VOFS, A, B, C, D, X, Y };
#define SELECT(s) (*(volatile uint8_t *)((s) + 51))
#define LAYERS(s) (*(volatile uint8_t *)((s) + 54))
#define SHOWN(s) (*(volatile uint8_t *)((s) + 57) | *(volatile uint8_t *)((s) + 58))
#define MODE(s) (*(volatile uint8_t *)((s) + 61))
#define STATUS(s) (*(volatile uint8_t *)((s) + 62))
#define END(s) (*(volatile uint8_t *)((s) + 63))

// Color math needs this memory only for its own pictures, and those never have Mode 7
#define ROWS 0xA0780000u                        // 224 x 256 pixels
#define LISTS 0xA0790000u                       // 224 x 64 bytes
#define ROWS_PER_LOAD 8                         // What the texture memory holds

extern const uint8_t vram[], fb_border;
extern const uint32_t sect_queues[];

// How far to go down in the texture per line, and where to begin, for squares of 2 to 16 pixels. With these numbers every
// line of eight rows gets the right one
static const uint8_t begin[17] = {[2] = 8, 5, 4, 4, 3, 2, 2, 2, 1, 2, 1, 1, 2, 2, 1};
static const uint16_t step[17] = {[2] = 512, 343, 256, 202, 170, 147, 128, 113, 103, 93, 85, 79, 73, 68, 64};

static int clip(int n) { return n & 0x2000 ? n | ~1023 : n & 1023; }

static void calculate(uint32_t s, uint32_t to, uint32_t line, uint32_t size) {
    const uint32_t select = SELECT(s);
    const int a = MATRIX(s, A), c = MATRIX(s, C);
    const int h = clip(MATRIX(s, HOFS) - MATRIX(s, X)), v = clip(MATRIX(s, VOFS) - MATRIX(s, Y));
    const int y0 = select & 2 ? 254 - line : line + 1;
    int x = (MATRIX(s, X) << 8) + (a * h & ~63) + (MATRIX(s, B) * v & ~63) + (MATRIX(s, B) * y0 & ~63);
    int y = (MATRIX(s, Y) << 8) + (c * h & ~63) + (MATRIX(s, D) * v & ~63) + (MATRIX(s, D) * y0 & ~63);
    int dx = a * size, dy = c * size;
    if (select & 1) {
        x += 255 * a;
        y += 255 * c;
        dx = -dx;
        dy = -dy;
    }
    uint64_t pixels = 0;
    for (uint32_t at = 0, next = 0, color = 0; at < 256; at++) {
        if (at == next) {
            const int outside = (x | y) >> 18;
            uint32_t tile = 0;
            if (!outside || !(select & 0x80)) tile = vram[(y >> 11 & 127) << 8 | (x >> 11 & 127) << 1 | 1];
            color = outside && (select & 0xC0) == 0x80 ? 0 : vram[tile << 7 | (y >> 8 & 7) << 4 | (x >> 8 & 7) << 1];
            next += size;
            x += dx;
            y += dy;
        }
        pixels = pixels << 8 | color;
        if ((at & 7) == 7) *(two_words *)(to + at - 7) = pixels;
    }
}

// Commands that draw rows from the texture memory, in the form of m7_packet in src/scale_rows.inc
static uint32_t draw(uint32_t list, uint32_t from, uint32_t rows, uint32_t top, uint32_t bottom, uint32_t size) {
    two_words *to = (two_words *)list;
    to[0] = 0x2700000000000000;                 // Wait for the last ones
    to[1] = 0x3548400004000000;
    to[2] = 0x32000000043FC01C;
    to[3] = 0x3D50000300000000 | PHYSICAL(from);
    to[4] = 0x2600000000000000;
    to[5] = 0x3300000001000000 | ((rows << 19) - 4032);
    const uint32_t above = fb_border + 8;
    to[6] = (uint64_t)(0x24430000 | (bottom + above) << 2) << 32 | 0x04030000 | (top + above) << 2;
    to[7] = rows == 1 ? 0x04000000 : (uint64_t)begin[size] << 32 | 0x04000000 | step[size];
    return list + 64;
}

void mosaic_mode7(uint32_t queue, uint32_t last) {
    uint32_t row = ROWS, list = LISTS, first = 0, end, next = 0; // next: first line of the next row of squares
    for (uint32_t s = sect_queues[queue / 4]; ; s += SECTION, first = end) {
        end = END(s);
        const uint32_t size = (SELECT(s) >> 2 & 15) + 1;
        if (first < end && (MODE(s) & 7) == 7 && size > 1 && LAYERS(s) & 0x10 && SHOWN(s) & 1 && !(STATUS(s) & 0x80)) {
            const uint32_t start = list;
            uint32_t line = first;
            if (next > first) {                 // The rest of a row that began above, with the registers of this section
                const uint32_t to = next < end ? next : end;
                calculate(s, row, next > size ? next - size : 0, size);
                list = draw(list, row, 1, line, to, size);
                row += 256;
                line = to;
            }
            while (line < end) {
                const uint32_t top = line, from = row;
                uint32_t rows = 0;
                for (; line < end && rows < ROWS_PER_LOAD; line += size, rows++, row += 256) calculate(s, row, line, size);
                list = draw(list, from, rows, top, line < end ? line : end, size);
            }
            LIST(s) = start;
            LIST_LAST(s) = list - start - 1;
        }
        while (next < end) next += size;
        if (end == last) break;
    }
}
