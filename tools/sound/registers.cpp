// registers.cpp MEMORY EVENTS OUT: runs snes_spc's sound chip through the schedule of registers.py.
// Writes ENVX and OUTX of all voices and ENDX after every sample. GNU GPL version 3 or later.
#include "SPC_DSP.h"
#include <cstdio>
#include <vector>
static unsigned char ram[0x10000 + 64];
static std::vector<unsigned char> file(const char *name) {
    std::vector<unsigned char> d(0x20000); FILE *f = fopen(name, "rb"); d.resize(fread(d.data(), 1, d.size(), f)); fclose(f); return d;
}
int main(int, char **a) {
    const auto memory = file(a[1]), events = file(a[2]);        // events: tick (255: before the start), register, value
    FILE *out = fopen(a[3], "wb");
    SPC_DSP dsp; static short samples[1 << 20];
    for (size_t i = 0; i < memory.size(); i++) ram[i] = memory[i];
    dsp.init(ram); dsp.reset(); dsp.set_output(samples, 1 << 20);
    size_t e = 0;
    for (; events[e] == 255; e += 3) { dsp.run(32); dsp.write(events[e + 1], events[e + 2]); }
    dsp.run(32 * 64);
    for (int tick = 0; tick < 250; tick++)                      // 64 samples per tick, which starts with its writes
        for (int sample = 0; sample < 64; sample++) {
            if (sample == 0) for (; e < events.size() && events[e] == tick; e += 3) dsp.write(events[e + 1], events[e + 2]);
            dsp.run(32);
            unsigned char r[17];
            for (int v = 0; v < 8; v++) r[v] = dsp.read(v * 16 + 8), r[8 + v] = dsp.read(v * 16 + 9);
            r[16] = dsp.read(0x7C);
            fwrite(r, 1, 17, out);
        }
}
