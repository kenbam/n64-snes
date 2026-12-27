// combine TEXT DATA: tests src/rsp_combine.S. Runs it on random lines with every operation and random parts, compares each
// pixel with the SNES's rules, and prints the cycles per line of 256 pixels. Exits with 1 if a pixel is wrong.
// g++ -std=c++17 -O2 -o combine tools/math/combine.cpp tools/draw/rsp.cpp
// TEXT and DATA are the sections of build/src/rsp_combine.elf (objcopy -O binary -j .text and -j .data).
#include "../draw/rsp.h"
#include <algorithm>
#include <cstdio>
#include <cstring>
#include <memory>
#include <random>

static std::vector<uint8_t> load(const char* name) {
    std::vector<uint8_t> v(4096);
    FILE* f = fopen(name, "rb");
    if (!f) { perror(name); exit(1); }
    v.resize(fread(v.data(), 1, v.size(), f)); fclose(f);
    return v;
}

enum { ADD, ADD_HALF, SUBTRACT, SUBTRACT_HALF, REPLACE, BLACK, WITH_SCREEN };
static const char* names[] = {"add", "add, half", "subtract", "subtract, half", "replace", "black"};

// One pixel as the N64 has it: red on top, five bits per color, the lowest bit is the mark
static uint16_t expect(uint16_t a, uint16_t screen, uint16_t fixed, int operation) {
    const bool with = operation >= WITH_SCREEN, marked = a & 1;
    operation %= WITH_SCREEN;
    if (operation == BLACK) return 1;
    const uint16_t b = with ? screen : fixed;
    if (operation == REPLACE) return marked ? b | 1 : 1;
    if (!marked) return a | 1;
    const bool half = operation & 1 && (!with || screen & 1);
    uint16_t out = 1;
    for (int s : {11, 6, 1}) {
        const int x = a >> s & 31, y = b >> s & 31;
        int c = operation < SUBTRACT ? x + y : std::max(x - y, 0);
        if (half) c >>= 1;
        out |= std::min(c, 31) << s;
    }
    return out;
}

int main(int argc, char** argv) {
    if (argc < 3) return 2;
    const auto text = load(argv[1]), data = load(argv[2]);
    std::mt19937 random(1);
    int wrong = 0;
    const uint32_t LIST = 0x1000, PICTURE = 0x100000, SCREEN = 0x200000;
    const int LINES = 224;
    for (int test = 0; test < 12 + 200; test++) {
        std::vector<uint8_t> ram(0x800000);
        auto put = [&](uint32_t a, uint32_t v, int n) { while (n--) ram[a++] = v >> n * 8; };
        auto get = [&](uint32_t a) { return uint16_t(ram[a] << 8 | ram[a + 1]); };
        std::vector<uint16_t> want(LINES * 256);
        for (int y = 0; y < LINES; y++) for (int x = 0; x < 256; x++) {
            put(PICTURE + y * 560 + x * 2, random(), 2);
            put(SCREEN + y * 560 + x * 2, random(), 2);
        }
        int records = 0;
        for (int y = 0; y < LINES;) {
            const int lines = test < 12 ? LINES : std::min<int>(LINES - y, 1 + random() % 8);
            const uint32_t r = LIST + records++ * 48;
            const uint16_t fixed = random() & 0xFFFE;
            int parts = 0, x = 0, screen = 0;
            std::vector<int> operation(256, -1);
            if (test < 12) parts = 1, put(r + 8, 0x00FF0000 | test << 8, 4), std::fill(operation.begin(), operation.end(), test), screen = test >= WITH_SCREEN;
            else for (; parts < 7;) {
                x += random() % 3 ? 0 : random() % 60;
                if (x > 255) break;
                const int last = std::min<int>(255, x + random() % 90), o = random() % 12;
                put(r + 8 + parts++ * 4, x << 24 | last << 16 | o << 8, 4);
                screen |= o >= WITH_SCREEN;
                for (; x <= last; x++) operation[x] = o;
            }
            if (!parts) { records--; for (int i = 0; i < 256; i++) want[y * 256 + i] = get(PICTURE + y * 560 + i * 2); y++; continue; }
            put(r, PICTURE + y * 560, 4); put(r + 4, lines, 2); put(r + 6, parts, 1); put(r + 7, screen, 1);
            put(r + 36, fixed >> 1, 2); put(r + 38, fixed | 1, 2);
            for (int i = 0; i < lines; i++, y++) for (int p = 0; p < 256; p++) {
                const uint16_t a = get(PICTURE + y * 560 + p * 2);
                want[y * 256 + p] = operation[p] < 0 ? a | 1 : expect(a, get(SCREEN + y * 560 + p * 2), fixed, operation[p]);
            }
        }
        for (int i = 0; i + 1 < records; i++) memcpy(&ram[LIST + i * 48 + 40], &ram[LIST + i * 48 + 48], 4), ram[LIST + i * 48 + 44] = ram[LIST + i * 48 + 48 + 7];
        auto rsp = std::make_unique<Rsp>(ram.data(), uint32_t(ram.size()));
        memcpy(rsp->imem, text.data(), text.size());
        memcpy(rsp->dmem, data.data(), data.size());
        auto word = [&](uint32_t a, uint32_t v) { for (int i = 0; i < 4; i++) rsp->dmem[a + i] = v >> (24 - i * 8); };
        word(0xF68, LIST); word(0xF6C, SCREEN - PICTURE);
        rsp->run(0, 40000000);
        int bad = rsp->failed;
        for (int y = 0; y < LINES; y++) for (int x = 0; x < 256; x++) if (get(PICTURE + y * 560 + x * 2) != want[y * 256 + x]) {
            if (!bad++) printf("test %d line %d pixel %d: %04x, not %04x\n", test, y, x, get(PICTURE + y * 560 + x * 2), want[y * 256 + x]);
        }
        wrong += bad != 0;
        if (test < 12) printf("%-15s %-17s %6.0f cycles per line, %.2f ms for 224 lines\n", names[test % 6], test < 6 ? "fixed color" : "second screen", double(rsp->cycles) / LINES, rsp->cycles / 62500.0);
    }
    printf("%d of 212 tests failed\n", wrong);
    return wrong != 0;
}
