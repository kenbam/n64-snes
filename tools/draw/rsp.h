// Copied from n64-snes-audio (sim, commit 2dc576f), with the RDP's registers, a model of its time and SP_STATUS's halt.
// A simulator of the N64's RSP for testing one program: exact results, and cycles counted by the pipeline rules
// of the emulator ares (dual issue, load delays, vector latency, branch bubbles).
#pragma once
#include <cstdint>
#include <cstring>
#include <vector>

struct Rsp {
    uint8_t dmem[4096] = {}, imem[4096] = {};
    uint8_t* rdram;
    uint32_t rdram_size;
    uint32_t r[32] = {}, pc = 0, status = 0;
    struct V { uint16_t e[8]; } v[32] = {};
    int64_t acc[8] = {};                       // 48 bits
    uint8_t vcol = 0, vcoh = 0, vccl = 0, vcch = 0, vce = 0;
    uint64_t cycles = 0, stalls = 0, instructions = 0, pairs = 0, dma_wait = 0, dma_cycles = 0, dmas = 0;
    uint32_t cost[8][1024] = {}, count[8][1024] = {};   // cycles spent at each address, by the program that is loaded there
    uint8_t part[1024] = {};                   // the program of each instruction, index in `slots`
    std::vector<uint32_t> slots = {0};         // where the program would start in main memory, 0 for what was there at the start

    // The RDP. All times in RSP cycles, which are the same as its own
    struct Model { double setup = 16, row = 16, sync = 50, pixel = 1, load = 1; bool wait = true; } model;
    uint64_t rdp_free = 0, rdp_taken = 0;      // when it is done, and when it has taken the last command
    double rdp_time[64] = {};                  // by command
    uint64_t rdp_count[64] = {}, rdp_pixels[4] = {}, rdp_texels = 0, rdp_lists = 0, rdp_bytes = 0;
    uint64_t rdp_hash = 0xcbf29ce484222325;    // of all commands
    static uint64_t hash(uint64_t h, const uint8_t* p, size_t n) { while (n--) h = (h ^ *p++) * 0x100000001b3; return h; }
    uint32_t jitter = 0;                       // not 0: seed for transfers that take a quarter to four times as long
    bool failed = false;

    Rsp(uint8_t* ram, uint32_t size) : rdram(ram), rdram_size(size) {}
    void run(uint32_t start, uint64_t limit = 10000000);  // until BREAK

    struct Op { uint32_t use, def; uint32_t vuse, vdef; uint8_t cuse, cdef; bool load, store, branch, vector, bypass; };
    static Op decode(uint32_t op);

private:
    struct Stage { bool load; uint32_t r, v; };
    struct Dma { bool active, write; uint32_t mem, ram, length, rows, step; uint64_t done; };
    Stage past[3] = {};
    bool single = false, halted = false;
    uint32_t next_pc = 0;
    bool jumped = false;
    Dma dma[2] = {};
    uint32_t dma_mem = 0, dma_ram = 0;

    void execute(uint32_t op);
    void vector(uint32_t op);
    void vector_load(uint32_t op);
    void vector_store(uint32_t op);
    uint32_t read_cop0(int n);
    void write_cop0(int n, uint32_t value);
    void settle();
    bool full();
    void rdp(uint32_t start, uint32_t end);
    uint32_t dp_start = 0, dp_status = 0, cycle_type = 0, scissor[4] = {0, 0, 4095, 4095}, texel_size = 1;
    void finish(Dma& d);
    void stall();
    void check(uint32_t address, bool write);
    void fail(const char* why, uint32_t op);
    uint32_t load(uint32_t a, int n) { uint32_t x = 0; for (int i = 0; i < n; i++) check(a + i, false), x = x << 8 | dmem[(a + i) & 4095]; return x; }
    void store(uint32_t a, int n, uint32_t x) { for (int i = n - 1; i >= 0; i--, x >>= 8) check(a + i, true), dmem[(a + i) & 4095] = uint8_t(x); }
    uint8_t byte(int reg, int b) const { return v[reg].e[b >> 1] >> (b & 1 ? 0 : 8); }
    void byte(int reg, int b, uint8_t x) { uint16_t& e = v[reg].e[b >> 1]; e = b & 1 ? (e & 0xff00) | x : (e & 0xff) | x << 8; }
};
