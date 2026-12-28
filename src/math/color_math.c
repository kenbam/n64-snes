// Part of n64-snes, a fork of sodium64. GNU GPL version 3 or later.
// Color math on layers: adds or subtracts the sub screen or the fixed color ($2132), as $2130 and $2131 say. Only with
// 8 MB of memory.
//
// The renderer has no room for this. In frames that need it, another version of it (src/rsp_math.S) draws the main screen
// and marks the pixels that take part. If the sub screen is needed, it is drawn the same way into its own buffer. Then
// src/rsp_combine.S calculates the picture. This file changes the sections of the frame for the renderer and writes the
// list for rsp_combine.S.
// The renderer also has one palette for the whole frame. Here each section can start with RDP commands that change colors.
// Frames with modes 5 to 7 are drawn as before, and so are those that the renderer's own steps can do exactly.
#include "../upper/jobs.h"

typedef uint32_t __attribute__((may_alias)) word;
typedef uint64_t __attribute__((may_alias)) two_words;

// One section of the frame: lines with the same registers. See make_section in src/ppu.S and src/defines.h
struct section {
    uint8_t scroll[36];
    uint8_t bg_windows[2];
    uint16_t fixed, backdrop;           // 5-5-5-1 bits. The lowest bit of the backdrop: takes part in color math
    uint8_t maps[4];
    uint8_t window[4];                  // First and last pixel of both windows
    uint8_t obj_select, mode7, obj_windows, bg_logic, obj_logic, select, math, sub, main, sub_windows, main_windows;
    uint8_t mode, status, end;          // The line after the last one
} __attribute__((aligned(8)));
_Static_assert(sizeof(struct section) == 64, "struct section");

// Changes of the palette in front of a section. The section has the number of its first block in fixed
struct block { uint32_t end, zero; uint64_t command[15]; };

struct part { uint8_t first, last, operation, zero; };
struct record {                         // For src/rsp_combine.S
    uint32_t line;
    uint16_t lines;
    uint8_t parts, screen;              // screen: 1 with the sub screen
    struct part part[7];
    uint16_t color, n64_color;
    uint32_t next;                      // Line of the next record, or 0
    uint8_t next_screen, zero[3];
};
_Static_assert(sizeof(struct record) == 48, "struct record");
enum { ADD, ADD_HALF, SUBTRACT, SUBTRACT_HALF, REPLACE, BLACK, WITH_SCREEN, KEEP = 255 };

#define ALL_LAYERS 0x1F
#define BLANK 0x80                      // Section: the screen is off
#define NEW_SPRITES 0x40                // Section: comes with its own copy of the sprites
#define SCREEN_WIDTH 280                // Of the N64's picture, in pixels

// Memory between the sound code and the lab block
#define SCREEN 0x80780000u              // The sub screen, as large as a picture: 0x20D00 bytes
#define SCREEN_SECTIONS 0x807B0000u
#define COLORS 0x807A1000u              // Changed colors, four times each
#define COLORS_END 0x807A9000u
#define BLOCKS 0x80770000u              // struct block. The first one is not used
#define BLOCKS_END 0x80780000u

// The renderer's data memory, see src/defines.h. 
#define MASK_SEL 0xBC0
#define SCREEN_DATA 0xA60
#define FB_OFFSET 0xBC8
#define FRAME_END 0xBD0
#define VRAM_ADDRS 0xBD8
#define PALETTE_PTR 0xBE0
#define OAM_PTR 0xBE8
#define DIRTY_PTR 0xBF0
#define SECTION_PTR 0xBF8
#define FRAMEBUFFER 0xC00
#define RDP_INIT 0xC08
#define RDP_FILL 0xC60
#define AFFINE_COUNT 0xE8C
#define OVERLAY_MAIN_SRC 0xE90
#define EVENT_CURSOR 0xEA0
#define VRAM_COPY_LAST 0xB34
#define VRAM_COPY_HEAD 0xF68
#define SLOT 0x3A8                      // In the program
#define SLOT_SIZE 0x3E8

static const uint8_t nothing[0x400] __attribute__((aligned(16)));    // No part of the video memory has changed
struct record math_list[241] __attribute__((aligned(16)));
uint32_t math_records;                  // For the job behind this picture, see src/upper/jobs.c
extern uint32_t math_frame;             // The frame that is being handed over needs all this, bit 1: the sub screen, bit 2: palette changes
uint32_t math_loaded;                   // The renderer's program is the one for color math
uint32_t math_screen;                   // From the picture to the sub screen's buffer, or 0
static uint32_t screen_queue, drawn;

extern const uint8_t rsp_math_text_start[], rsp_math_data_start[], rsp_main_text_start[], rsp_main_data_start[];


static int uses_screen(const struct section *s) { return s->select & 2 && s->sub & ALL_LAYERS; }

// Halves the fixed color too, but not where a transparent sub screen shows it
static int halves(const struct section *s) { return s->math & 0x40 && (uses_screen(s) || !(s->select & 2)); }

static int behind(const struct section *s);

static int needed(const struct section *s) { // 0 or 1
    if (s->status & BLANK || (s->select >> 4 & 3) == 3) return 0;
    if (uses_screen(s)) {
        const uint32_t takes_part = s->math & (0x20 | (s->main & ALL_LAYERS));
        return takes_part && !(takes_part == 0x20 && behind(s));
    }
    return s->math & s->main & ALL_LAYERS && (halves(s) || s->fixed & 0xFFFE);
}

// The sections were written past the data cache. The first bytes, up to from, stay unread
static struct section *cached(uint32_t address, int from) {
    const uint32_t a = PHYSICAL(address) | 0x80000000u;
    for (int i = from; i < 64; i += 16) __asm__ volatile("cache 0x11, 0(%0)" :: "r"(a + i));
    return (struct section *)a;
}

// The core keeps a list of palette changes in the frame, see write_cgdata in src/ppu.S. Ends of sections are in it too
extern uint32_t sect_queues[2], hcomp_cgram_event_queues[2], hcomp_cgram_base_queues[2], pal_queues[2];
extern uint16_t hcomp_cgram_event_count;
extern uint8_t hcomp_cgram_event_overflow, brightness;
#define SECTION_END 0x8000
#define COLOR 0x7F8                     // Number of the color, times 8

static const uint32_t *cached_events(uint32_t queue, uint32_t count) {
    const uint32_t a = PHYSICAL(hcomp_cgram_event_queues[queue / 4]) | 0x80000000u;
    for (uint32_t i = a & ~15u; i < a + count * 4; i += 16) __asm__ volatile("cache 0x11, 0(%0)" :: "r"(i));
    return (const uint32_t *)a;
}

static int palette_changes(uint32_t queue) {
    const uint32_t count = hcomp_cgram_event_count;
    if (hcomp_cgram_event_overflow) return 0;
    const uint32_t *event = cached_events(queue, count);
    for (uint32_t i = 0; i < count; i++) if (!(event[i] & SECTION_END) && event[i] & COLOR) return 1;
    return 0;
}

// Only the backdrop takes part, with the fixed color. The usual renderer can show one color there, and takes the fixed one.
// That is right on a black backdrop
static int backdrop_only(const struct section *s) {
    return s->math & 0x20 && (s->fixed & 0xFFFE || halves(s)) && !uses_screen(s) && !(s->math & s->main & ALL_LAYERS) && !(s->select >> 6)
        && (s->backdrop & 0xFFFE || s->math & 0xC0);
}

static uint32_t with_fixed(const struct section *s) {
    uint32_t sum = 0;
    for (int i = 1; i < 16; i += 5) {
        const int a = s->backdrop >> i & 31, b = s->fixed >> i & 31;
        int c = s->math & 0x80 ? a - b : a + b;
        if (c < 0) c = 0;
        if (halves(s)) c >>= 1;
        sum |= (c > 31 ? 31 : c) << i;
    }
    return sum ? sum : 1;               // 0 would mean that there is no fixed color
}

// Does the finished frame need this? The renderer may still be busy with the one before. end: its last section's
void math_look(uint32_t queue, uint32_t end) {
    int found = 0, screen = 0, backdrops = 0;
    uint32_t first = sect_queues[queue / 4];
    math_frame = 0;
    for (int i = 0; i < 240; i++, first += sizeof(struct section)) {
        const struct section *s = cached(first, 32);   // Everything that decides lies behind the scroll values
        const uint32_t mode = s->mode & 0xF;
        if (mode >= 5 && mode <= 7) return;
        found |= needed(s);
        screen |= !(s->status & BLANK) && uses_screen(s);
        if (!found) backdrops |= backdrop_only(s);
        if (s->end == end) break;
    }
    if (palette_changes(queue)) found |= 4;
    // If one section needs it, all of them are calculated here, also those that could have done without
    if (found && screen) found |= 2;
    math_frame = found;
    if (found || !backdrops) return;
    first = sect_queues[queue / 4];
    for (int i = 0; i < 240; i++, first += sizeof(struct section)) {
        struct section *s = cached(first, 32);
        if (backdrop_only(s)) *(volatile uint16_t *)UNCACHED(&s->fixed) = with_fixed(s);
        if (s->end == end) return;
    }
}

// Is a pixel inside of the color window?
static int inside(const struct section *s, uint32_t x) {
    const uint32_t select = s->obj_windows >> 4;
    const int a = (x >= s->window[0] && x <= s->window[1]) ^ (select & 1), b = (x >= s->window[2] && x <= s->window[3]) ^ (select >> 2 & 1);
    if (!(select & 8)) return select & 2 ? a : 0;
    if (!(select & 2)) return b;
    switch (s->obj_logic >> 2 & 3) {
    case 0: return a | b;
    case 1: return a & b;
    case 2: return a ^ b;
    default: return !(a ^ b);
    }
}

static uint32_t operation(const struct section *s, int in) {
    const uint32_t clip = s->select >> 6, stop = s->select >> 4 & 3;
    const int black = clip == 3 || (clip == 1 && !in) || (clip == 2 && in);
    const int math = s->math & 0x3F && (stop == 0 || (stop == 1 && in) || (stop == 2 && !in));
    const int screen = uses_screen(s) ? WITH_SCREEN : 0;
    if (black) return math && !(s->math & 0x80) ? REPLACE + screen : BLACK;
    if (!math || !(screen || halves(s) || s->fixed & 0xFFFE)) return KEEP;
    return (s->math & 0x80 ? SUBTRACT : ADD) + (halves(s) != 0) + screen;
}

static void fill(struct record *r, const struct section *s) {
    r->parts = r->screen = 0;
    r->color = s->fixed >> 1;
    r->n64_color = s->fixed | 1;
    if (!(s->obj_windows & 0xA0)) {         // No window is on, so the whole line has one operation
        const uint32_t o = operation(s, 0);
        if (o == KEEP) return;
        r->part[0] = (struct part){0, 255, o, 0};
        r->parts = 1;
        r->screen = o >= WITH_SCREEN;
        return;
    }
    // The operation can only change where a window begins or behind its end
    for (uint32_t x = 0; x < 256;) {
        uint32_t next = 256;
        for (int i = 0; i < 4; i++) {
            const uint32_t edge = s->window[i] + (i & 1);
            if (edge > x && edge < next) next = edge;
        }
        const uint32_t o = operation(s, inside(s, x));
        r->screen |= o >= WITH_SCREEN && o != KEEP;
        struct part *p = &r->part[r->parts];
        if (o == KEEP) {}
        else if (r->parts && p[-1].operation == o && p[-1].last == x - 1) p[-1].last = next - 1;
        else p->first = x, p->last = next - 1, p->operation = o, p->zero = 0, r->parts++;
        x = next;
    }
}

// Everything that decides the parts of a section's record. Of the fixed color it only matters whether it is black
struct key { uint32_t word[4]; };
static struct key key(const struct section *s) {
    const word *w = (const word *)s;
    return (struct key){{w[11] & 0xFFFF, (w[12] & 0xFFFF0000) | ((s->fixed & 0xFFFE) != 0), w[13] & 0xFF00FFFF, w[14] & 0xFFFFFF00}};
}
_Static_assert(__builtin_offsetof(struct section, window) == 46 && __builtin_offsetof(struct section, obj_windows) == 52
    && __builtin_offsetof(struct section, math) == 56, "struct key");

// With one window: are all layers of the sub screen hidden exactly where the color window turns the math off?
static int hidden_without_math(const struct section *s) {
    const uint32_t color = s->obj_windows >> 4, on = color & 0xA, stop = s->select >> 4 & 3;
    if ((on != 2 && on != 8) || (s->sub & ALL_LAYERS & ~s->sub_windows)) return 0;
    const uint32_t inverted = on >> 1, hidden = color ^ (stop == 1 ? inverted : 0);
    const uint32_t select = (s->obj_windows & 0xF) << 16 | s->bg_windows[0] << 8 | s->bg_windows[1];
    for (int i = 0; i < 5; i++)
        if (s->sub >> i & 1 && ((select >> i * 4 ^ hidden) & (0xA | inverted))) return 0;
    return 1;
}

// Added to a black backdrop, the sub screen looks as if its layers were behind the main screen's. The renderer draws them
// there without color math, and it knows the color window for the backdrop itself. Only the backdrop takes part here
static int behind(const struct section *s) {
    static struct key last;
    static int answer;
    if (s->backdrop & 0xFFFE || s->math & 0xC0 || s->select >> 6) return 0;
    if (!(s->select & 0x30) || hidden_without_math(s)) return 1;
    // Else the math has to be on in the whole line. Many lines have the same registers: the last answer is kept
    const struct key k = key(s);
    if (k.word[0] != last.word[0] || k.word[1] != last.word[1] || k.word[2] != last.word[2] || k.word[3] != last.word[3]) {
        struct record r;
        last = k;
        fill(&r, s);
        answer = r.parts == 1 && r.part[0].first == 0 && r.part[0].last == 255 && r.part[0].operation == ADD + WITH_SCREEN;
    }
    return answer;
}

static int same(const struct record *a, const struct record *b) {
    const word *x = (const word *)a, *y = (const word *)b;
    if (a->parts != b->parts || x[9] != y[9]) return 0;
    for (int i = 0; i < a->parts; i++) if (x[2 + i] != y[2 + i]) return 0;
    return 1;
}

static int equal(const struct section *a, const struct section *b) {
    const two_words *x = (const two_words *)a, *y = (const two_words *)b;
    for (int i = 7; i >= 0; i--) if (x[i] != y[i]) return 0;
    return 1;
}

// The core lets the renderer draw the layers of several sections at once where only the backdrop changes: DEFERRED ones
// leave their lines to the next one, which has the number of these lines. With other colors that can't be
#define DEFERRED 0x20
#define LINES 0x1F

// A list of sections for the renderer. Lines that only had different math become one section
struct list { struct section *to, *last; uint32_t drawn; };

// The list is written into the data cache, see write_back. Changes s
static void add(struct list *l, struct section *s) {
    struct section *last = l->last;
    if (!(s->status & LINES)) l->drawn = 0;
    else if (s->fixed && last && last->status & DEFERRED) {
        last->status &= 0xFF ^ DEFERRED;
        l->drawn = s->status & LINES;
    }
    s->status -= l->drawn;
    const uint32_t mode = s->mode & 0xF, end = s->end;
    if (last && !s->fixed && s->status == (last->status & (0xFF ^ NEW_SPRITES)) && !(s->status & 0x3F) && mode != 2 && mode != 4) {
        s->status = last->status;
        s->end = last->end;
        s->fixed = last->fixed;
        if (equal(s, last)) {
            last->end = end;
            return;
        }
        s->status &= 0xFF ^ NEW_SPRITES;
        s->fixed = 0;
        s->end = end;
    }
    l->last = l->to++;
    *l->last = *s;
}

static void write_back(uint32_t from, uint32_t to) {
    for (; from < to; from += 16) __asm__ volatile("cache 0x15, 0(%0)" :: "r"(from));
}

static void no_window(struct section *s) { s->window[0] = s->window[1] = s->window[2] = s->window[3] = 0; }

static uint32_t shade(uint32_t c) { // As the core does it for the palette
    const uint32_t b = brightness;
    return (((c >> 11) * b >> 4) << 11) | (((c >> 6 & 31) * b >> 4) << 6) | (((c >> 1 & 31) * b >> 4) << 1) | 1;
}

static uint64_t four(uint32_t c) { return (c | c << 16) * 0x100000001ull; }

static const uint32_t *event, *events_end;
static uint32_t next_color, next_block;

static void start_colors(uint32_t queue) {
    event = events_end = 0;
    if (!(math_frame & 4)) return;
    const uint32_t count = hcomp_cgram_event_count;
    event = cached_events(queue, count);
    events_end = event + count;
    next_color = COLORS;
    next_block = 1;
    // The palette was made from the last colors of the frame. Changed ones start with the first
    const volatile uint16_t *base = (const volatile uint16_t *)hcomp_cgram_base_queues[queue / 4];
    volatile uint64_t *palette = (volatile uint64_t *)pal_queues[queue / 4];
    for (const uint32_t *e = event; e < events_end; e++) {
        const uint32_t i = (*e & COLOR) / 8, c = base[i];
        if (!(*e & SECTION_END) && i) palette[i] = four(shade((c & 31) << 11 | (c & 0x3E0) << 1 | (c >> 9 & 0x3E) | 1));
    }
}

// Writes the commands for the changes in front of the next section. Returns the number of the first block, or 0
static uint32_t colors(void) {
    volatile struct block *b = 0;
    uint32_t first = 0, n = 0, last = 0, texels = 0;
    while (event < events_end) {
        const uint32_t e = *event++;
        if (e & SECTION_END) break;
        const uint32_t i = (e & COLOR) / 8;
        if (!i || next_color == COLORS_END) continue;
        *(volatile uint64_t *)UNCACHED(next_color) = four(shade(e >> 16));
        if (n && i == last + 1) {                       // Loaded together with the one before
            texels += 4;
            b->command[n - 1] = 0x3300000000000000ull | (uint64_t)(texels - 1) << 12;
        } else {
            if (!b || n == 13) {
                if (next_block == (BLOCKS_END - BLOCKS) / sizeof *b) continue;
                if (b) b->end |= 0x80000000u;
                else first = next_block;
                b = (volatile struct block *)UNCACHED(BLOCKS) + next_block++;
                b->command[0] = 0x2600000000000000ull;  // Sync Load
                n = 1;
            }
            b->command[n++] = 0x2800000000000000ull;    // Sync Tile
            b->command[n++] = (uint64_t)(0x35108100u + i) << 32;            // Set Tile (palette)
            b->command[n++] = 0x3D10000000000000ull | PHYSICAL(next_color); // Set Texture Image
            b->command[n++] = 0x3300000000003000ull;    // Load Block
            b->command[n] = 0x2800000000000000ull;
            b->command[n + 1] = 0x3510810000000000ull;  // For the next frame
            b->end = SCREEN_DATA + 8 + (n + 2) * 8;
            texels = 4;
        }
        next_color += 8;
        last = i;
    }
    return first;
}

static void load(const uint8_t *text, const uint8_t *data, const uint32_t words[4]) {
    while (DP_STATUS & 0x40) {}         // The RDP still reads commands from the data memory
    // The part for backgrounds is the same in both programs. This frame may need another one in its place: rsp_zrows.S is
    // there already if AFFINE_COUNT is set, and src/columns.S has chosen between the normal one and rsp_columns.S
    job_transfer(0x1000, (uint32_t)text, SLOT, 0);
    job_transfer(0x1000 + SLOT + SLOT_SIZE, (uint32_t)text + SLOT + SLOT_SIZE, 4096 - SLOT - SLOT_SIZE, 0);
    if (!DMEM(AFFINE_COUNT)) job_transfer(0x1000 + SLOT, DMEM(OVERLAY_MAIN_SRC), SLOT_SIZE, 0);
    job_transfer(CONSTANTS, (uint32_t)data + CONSTANTS, 4096 - CONSTANTS, 0);
    while (SP_DMA_BUSY) {}
    SP_PC = 0;
    DMEM(RDP_INIT + 0x4) = words[0];
    DMEM(RDP_INIT + 0xC) = words[1];
    DMEM(RDP_FILL + 0x30) = words[2];
    DMEM(RDP_FILL + 0x34) = words[3];
    job_restored = 1;                   // It starts from the top
}

// The renderer has stopped, and the frame starts right after this. queue: 0 or 4
extern uint32_t math_marks;             // The renderer marks pixels, or its last picture did

void math_prepare(uint32_t queue) {
    // Set Other Modes, Set Blend Color, Set Combine: see src/rsp_main.S
    static const uint32_t marking[] = {0x00041001, 0xFFFFFF40, 0x3C081610, 0x002CFE7F}, normal[] = {0x00040001, 0xFFFFFFFF, 0x3C080E10, 0x001C8241};
    math_records = 0;
    if (!math_frame) {
        if (math_marks) load(rsp_main_text_start, rsp_main_data_start, normal);
        math_marks = math_loaded = 0;
        return;
    }
    if (!math_loaded) load(rsp_math_text_start, rsp_math_data_start, marking);
    math_marks = math_loaded = 1;

    uint32_t address = DMEM(SECTION_PTR + queue), line = 0, screen = 0;
    const uint32_t end = DMEM(FRAME_END + queue), sprites = DMEM(OAM_PTR + queue);
    // The first pixel of line 0
    const uint32_t picture = PHYSICAL(DMEM(FRAMEBUFFER + queue)) + (DMEM(FB_OFFSET + queue) - 8) * SCREEN_WIDTH * 2 + 24;
    struct list first, second;
    struct record *r = math_list;
    const struct record *known = 0;         // The last one that was filled, for a section with was
    struct key was = {{0}};
    const uint32_t start = PHYSICAL(address) | 0x80000000u;
    first.to = (struct section *)start;     // Never in front of the section that is read next
    second.to = (struct section *)SCREEN_SECTIONS;
    first.last = second.last = 0;
    first.drawn = second.drawn = 0;
    start_colors(queue);
    for (int i = 0; i < 240; i++, address += sizeof(struct section)) {
        struct section s = *cached(address, 0);
        const uint32_t block = colors();
        if (s.status & BLANK) {
            r->parts = r->screen = 0;
            known = 0;
        } else {
            const struct key k = key(&s);
            if (known && k.word[0] == was.word[0] && k.word[1] == was.word[1] && k.word[2] == was.word[2] && k.word[3] == was.word[3]) {
                if (known != r) {
                    r->parts = known->parts;
                    r->screen = known->screen;
                    for (int j = 0; j < r->parts; j++) r->part[j] = known->part[j];
                }
                r->color = s.fixed >> 1;
                r->n64_color = s.fixed | 1;
            } else fill(r, &s);
            known = r;
            was = k;
        }
        const int math = r->parts, both = r->screen;
        screen |= both;
        if (math && s.end > line) {
            r->line = picture + line * SCREEN_WIDTH * 2;
            r->lines = s.end - line;
            if (r > math_list && r[-1].line + r[-1].lines * SCREEN_WIDTH * 2 == r->line && same(r, r - 1)) r[-1].lines += r->lines;
            else r++;
        }
        line = s.end;

        // For the renderer: one screen without color windows, and marks instead of color math
        if (math_frame & 2) {
            struct section t = s;
            t.backdrop = both ? t.fixed & 0xFFFE : 0;
            t.math = 0x40 | ALL_LAYERS;         // Marks every layer and all sprites
            t.main = both ? t.sub : 0;
            t.main_windows = t.sub_windows;
            t.select = t.sub = t.sub_windows = 0;
            t.fixed = block;
            t.obj_windows &= 0x0F;
            t.obj_logic &= 0x03;
            if (!(t.main & t.main_windows)) no_window(&t);
            add(&second, &t);
        }
        s.backdrop = (s.backdrop & 0xFFFE) | (math && s.math & 0x20);
        s.math = math ? s.math & ALL_LAYERS : 0;
        s.select = s.sub = s.sub_windows = 0;
        s.fixed = block;
        s.obj_windows &= 0x0F;
        s.obj_logic &= 0x03;
        if (!(s.main & s.main_windows)) no_window(&s);
        add(&first, &s);
        if (line == end) break;
    }
    // The renderer reads on until a section ends with the picture, and with a list that has no such section it never stops
    first.last->end = end;
    if (second.last) second.last->end = end;
    math_records = r - math_list;
    for (struct record *p = math_list; p < r; p++) {
        p->next = p + 1 < r ? p[1].line : 0;
        p->next_screen = p[1].screen;
    }
    write_back(start, (uint32_t)first.to);
    write_back(SCREEN_SECTIONS, (uint32_t)second.to);
    DMEM(EVENT_CURSOR) = PHYSICAL(BLOCKS);
    math_screen = 0;
    for (uint32_t a = (uint32_t)math_list; a < (uint32_t)r; a += 16) __asm__ volatile("cache 0x19, 0(%0)" :: "r"(a));
    if (!screen || !second.last) return;    // Never without a list for this picture. math_look should have seen to it

    // The renderer goes on with the other queue, so its entries are for the sub screen. The CPU sets most of them anew
    // for the next frame, and math_continue the others
    const uint32_t other = queue ^ 4;
    math_screen = PHYSICAL(SCREEN) - PHYSICAL(DMEM(FRAMEBUFFER + queue));
    DMEM(SECTION_PTR + other) = UNCACHED(SCREEN_SECTIONS);
    DMEM(FRAME_END + other) = end;
    DMEM(FB_OFFSET + other) = DMEM(FB_OFFSET + queue);
    DMEM(MASK_SEL + other) = DMEM(MASK_SEL + queue);
    DMEM(OAM_PTR + other) = sprites;
    screen_queue = other;
    drawn = 0;
}

// The renderer has stopped again. Draws the sub screen if there is one to draw. The CPU waits for all this before it
// writes the entries of the next frame
int math_continue(void) {
    static uint32_t kept[3];
    const uint32_t q = screen_queue;
    if (!math_screen) return 0;
    if (drawn) {
        DMEM(FRAMEBUFFER + q) = kept[0];
        DMEM(DIRTY_PTR + q) = kept[1];
        DMEM(PALETTE_PTR + q) = kept[2];
        return 0;
    }
    drawn = 1;
    kept[0] = DMEM(FRAMEBUFFER + q);
    kept[1] = DMEM(DIRTY_PTR + q);
    kept[2] = DMEM(PALETTE_PTR + q);
    DMEM(FRAMEBUFFER + q) = UNCACHED(SCREEN);
    DMEM(DIRTY_PTR + q) = PHYSICAL(nothing);
    DMEM(PALETTE_PTR + q) = DMEM(PALETTE_PTR + (q ^ 4));
    // The list of src/vram_copy.S is used up. This one copies 64 bytes onto themselves: the game may write to its own
    // video memory by now
    DMEM(VRAM_COPY_LAST) = 63;
    DMEM(VRAM_COPY_LAST + 4) = DMEM(VRAM_ADDRS);
    DMEM(VRAM_COPY_LAST + 8) = DMEM(VRAM_ADDRS);
    DMEM(VRAM_COPY_HEAD) = 0;
    // Sync Pipe, before the renderer changes the RDP's picture
    while (DP_STATUS & 0x40) {}
    DP_START = RDP_FILL + 0x28;
    DP_END = RDP_FILL + 0x30;
    SP_STATUS = 0x8 | 0x4 | 0x1;      // Clear the interrupt, broke and halt
    return 1;
}
