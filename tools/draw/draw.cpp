// draw DUMP SECTION_PTR QUEUE1 QUEUE2 [program=START...] [NAME=VALUE...]: draws the recorded pictures and prints where the time goes.
// With code=FILE, the program in FILE takes the place of the slot's program that a picture starts with, to compare a new version.
// main=FILE does it for the main program, whose place is the first program=, and olddata=FILE newdata=FILE for the words of its data that differ:
// the hashes of main memory without the programs and of the RDP's commands have to stay the same.
// A dump is 4 MB of main memory and 8 KB of RSP memory. draw.py calls this.
#include "rsp.h"
#include <cstdio>
#include <cstdlib>
#include <algorithm>
#include <memory>
#include <string>

int main(int argc, char** argv) {
    if (argc < 5) return 2;
    FILE* in = fopen(argv[1], "rb");
    if (!in) { perror(argv[1]); return 1; }
    const uint32_t pointer = strtoul(argv[2], 0, 16), queue[2] = {uint32_t(strtoul(argv[3], 0, 16)), uint32_t(strtoul(argv[4], 0, 16))};
    Rsp::Model model;
    std::vector<uint32_t> programs;
    std::vector<uint8_t> code, body, data[2];
    auto load = [](const std::string& name) {
        std::vector<uint8_t> v(4096);
        FILE* f = fopen(name.c_str(), "rb");
        if (!f) { perror(name.c_str()); exit(1); }
        v.resize(fread(v.data(), 1, v.size(), f)); fclose(f);
        return v;
    };
    for (int i = 5; i < argc; i++) {
        const std::string s = argv[i]; const auto e = s.find('='); const std::string name = s.substr(0, e); const double x = atof(s.c_str() + e + 1);
        if (name == "code") code = load(s.substr(e + 1)), code.resize(1000);
        else if (name == "main") body = load(s.substr(e + 1));
        else if (name == "olddata") data[0] = load(s.substr(e + 1));
        else if (name == "newdata") data[1] = load(s.substr(e + 1));
        else if (name == "program") programs.push_back(strtoul(s.c_str() + e + 1, 0, 16)); else if (name == "setup") model.setup = x; else if (name == "row") model.row = x; else if (name == "sync") model.sync = x;
        else if (name == "pixel") model.pixel = x; else if (name == "load") model.load = x; else if (name == "wait") model.wait = x != 0; else return 2;
    }
    std::vector<uint8_t> ram(0x800000), small(8192);
    for (int picture = 0; fread(ram.data(), 0x400000, 1, in) == 1 && fread(small.data(), 8192, 1, in) == 1; picture++) {
        auto r = std::make_unique<Rsp>(ram.data(), uint32_t(ram.size()));
        r->model = model;
        memcpy(r->dmem, small.data(), 4096);
        memcpy(r->imem, small.data() + 4096, 4096);
        const uint32_t frame = uint32_t(r->dmem[0xff0] << 24 | r->dmem[0xff1] << 16 | r->dmem[0xff2] << 8 | r->dmem[0xff3]);
        memset(r->dmem + 0xff0, 0, 16);                 // $v31, a constant that the program writes over after loading it
        auto word = [&](uint32_t a) { return uint32_t(r->dmem[a] << 24 | r->dmem[a + 1] << 16 | r->dmem[a + 2] << 8 | r->dmem[a + 3]); };
        const int side = word(pointer) == queue[0] ? 0 : word(pointer + 4) == queue[1] ? 4 : -1;
        if (side < 0) { printf("skip %d %x %x\n", picture, word(pointer), word(pointer + 4)); continue; }
        // The CPU may have put another program into the slot before the start
        size_t best = 0, most = 0;
        for (size_t p = 0; p < programs.size(); p++) {
            size_t same = 0;
            for (uint32_t i = 0x3a8; i < 0x790; i++) same += r->imem[i] == ram[programs[p] + i];
            if (same > most) most = same, best = p;
        }
        if (most) {
            r->slots.push_back(programs[best]);
            for (int i = 0x3a8 / 4; i < 0x790 / 4; i++) r->part[i] = 1;
            if (programs[best] == programs.back()) std::copy(code.begin(), code.end(), r->imem + 0x3a8), std::copy(code.begin(), code.end(), ram.begin() + programs[best] + 0x3a8);
        }
        if (!body.empty()) {
            for (uint32_t i = 0; i < 4096; i++) if (i < 0x3a8 || i >= 0x790 || programs[best] == programs[0]) r->imem[i] = body[i];
            std::copy(body.begin(), body.end(), ram.begin() + programs[0]);
            for (size_t i = 0; i < data[0].size(); i++) if (data[0][i] != data[1][i]) r->dmem[i] = data[1][i];
        }
        // The program ends the start with `li sp, 0`, which has to name this picture's queue
        for (int i = 0; i < 0x100; i += 4) if (r->imem[i] == 0x24 && r->imem[i + 1] == 0x1d) { r->imem[i + 3] = side; break; }
        r->run(0, 40000000);
        const uint64_t all = std::max(r->cycles, r->rdp_free);
        typedef unsigned long long u;
        printf("picture %d frame %u failed %d rsp %llu all %llu lists %llu bytes %llu texels %llu dma %llu dmas %llu\n", picture, frame, r->failed, (u)r->cycles, (u)all,
               (u)r->rdp_lists, (u)r->rdp_bytes, (u)r->rdp_texels, (u)r->dma_cycles, (u)r->dmas);
        for (uint32_t p : programs) std::fill_n(ram.begin() + p + (p == programs[0] ? 0 : 0x3a8), p == programs[0] ? 4096 : 1000, 0);
        printf("hash %llx %llx\n", (u)Rsp::hash(0xcbf29ce484222325, ram.data(), 0x400000), (u)r->rdp_hash);
        printf("pixels %llu %llu %llu %llu\n", (u)r->rdp_pixels[0], (u)r->rdp_pixels[1], (u)r->rdp_pixels[2], (u)r->rdp_pixels[3]);
        for (int c = 0; c < 64; c++) if (r->rdp_count[c]) printf("rdp %02x %llu %.0f\n", c, (u)r->rdp_count[c], r->rdp_time[c]);
        for (size_t p = 0; p < r->slots.size(); p++) {
            printf("slot %zu %x\n", p, r->slots[p]);
            for (int i = 0; i < 1024; i++) if (r->cost[p][i]) printf("at %zu %x %u %u\n", p, i * 4, r->cost[p][i], r->count[p][i]);
        }
    }
}
