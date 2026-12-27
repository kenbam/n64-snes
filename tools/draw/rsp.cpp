// The pipeline model follows ares (ISC license, Copyright (c) 2004-2025 ares team, Near et al).
#include "rsp.h"
#include <cmath>
#include <cstdio>
#include <algorithm>

#define RD (op >> 11 & 31)
#define RT (op >> 16 & 31)
#define RS (op >> 21 & 31)
#define VD (op >> 6 & 31)

void Rsp::fail(const char* why, uint32_t op) {
    if (!failed) fprintf(stderr, "RSP: %s at %03x (%08x), cycle %llu\n", why, pc, op, (unsigned long long)cycles);
    failed = halted = true;
}

// A program must not touch memory that a transfer is still using.
void Rsp::check(uint32_t a, bool write) {
    a &= 4095;
    for (auto& d : dma) if (d.active && (write || !d.write) && a >= d.mem && a < d.mem + d.length * d.rows) fail(write ? "write into a running transfer" : "read of a running transfer", a);
}

Rsp::Op Rsp::decode(uint32_t op) {
    Op o = {};
    auto use = [&](int n) { o.use |= 1u << n; };
    auto def = [&](int n) { o.def |= 1u << n; o.bypass = true; };
    auto late = [&](int n) { o.def |= 1u << n; o.load = true; };
    switch (op >> 26) {
    case 0x00:
        switch (op & 63) {
        case 0x00: case 0x02: case 0x03: def(RD); use(RT); break;
        case 0x08: use(RS); o.branch = true; break;
        case 0x09: def(RD); use(RS); o.branch = true; break;
        case 0x0d: o.branch = true; break;
        default: def(RD); use(RS); use(RT);
        }
        break;
    case 0x01: use(RS); if (RT & 16) def(31); o.branch = true; break;
    case 0x02: o.branch = true; break;
    case 0x03: def(31); o.branch = true; break;
    case 0x04: case 0x05: use(RS); use(RT); o.branch = true; break;
    case 0x06: case 0x07: use(RS); o.branch = true; break;
    case 0x08: case 0x09: case 0x0a: case 0x0b: case 0x0c: case 0x0d: case 0x0e: def(RT); use(RS); break;
    case 0x0f: def(RT); break;
    case 0x10: if (RS == 0) late(RT); else use(RT); o.load = o.store = true; break;
    case 0x12:
        if (!(op >> 25 & 1)) {
            o.load = o.store = true;
            switch (RS) {
            case 0: late(RT); o.vuse = 1u << RD; break;
            case 2: late(RT); o.cuse = 1 << (RD & 3); break;
            case 4: use(RT); o.vdef = 1u << RD; break;
            case 6: use(RT); o.cdef = 1 << (RD & 3); break;
            }
            break;
        }
        o.vector = true;
        {
            int f = op & 63;
            uint32_t d = 1u << VD, s = 1u << RD, t = 1u << RT;
            if (f == 0x37) break;
            o.vdef = d;
            if (f == 0x1d) break;
            o.vuse = f >= 0x30 ? t : s | t;
            if ((f >= 0x10 && f <= 0x15)) o.cuse = o.cdef = 1;
            if (f >= 0x20 && f <= 0x27) o.cuse = o.cdef = f >= 0x24 && f <= 0x26 ? 7 : 3;
        }
        break;
    case 0x20: case 0x21: case 0x23: case 0x24: case 0x25: late(RT); use(RS); break;
    case 0x28: case 0x29: case 0x2b: use(RT); use(RS); o.store = true; break;
    case 0x32: use(RS); o.load = true; o.vdef = RD == 11 ? 0xffu << (RT & ~7) : 1u << RT; break;
    case 0x3a: use(RS); o.store = true; o.vuse = RD == 11 ? 0xffu << (RT & ~7) : 1u << RT; break;
    }
    return o;
}

void Rsp::stall() {
    past[2] = past[1]; past[1] = past[0]; past[0] = {};
    cycles++; stalls++;
}

void Rsp::run(uint32_t start, uint64_t limit) {
    pc = start; halted = failed = false; single = false;
    for (auto& p : past) p = {};
    uint64_t end = cycles + limit;
    while (!halted) {
        if (cycles > end) { fail("still running", 0); break; }
        uint64_t began = cycles;
        uint32_t at = pc;
        auto fetch = [&](uint32_t a) { a &= 4095; return uint32_t(imem[a] << 24 | imem[a + 1] << 16 | imem[a + 2] << 8 | imem[a + 3]); };
        uint32_t op0 = fetch(pc);
        Op a = decode(op0);
        bool slot = jumped;               // this one is in a delay slot
        uint32_t target = next_pc;
        jumped = false;
        Op both = a;
        uint32_t defs = a.bypass ? 0 : a.def, uses = a.use;
        bool pair = false;
        uint32_t op1 = 0;
        if (!single && !a.branch) {
            op1 = fetch(pc + 4);
            Op b = decode(op1);
            if (a.vector != b.vector && !(a.vdef & (b.vuse | b.vdef)) && !(a.cdef & (b.cuse | b.cdef)) && !slot) {
                pair = true;
                uses |= b.use; if (!b.bypass) defs |= b.def;
                both.vuse |= b.vuse; both.vdef |= b.vdef; both.load |= b.load; both.store |= b.store; both.branch |= b.branch;
            }
        }
        // Waits come first, so that a transfer or a status register is seen at the right time.
        defs &= ~1u;
        if (uses & past[0].r) stall(), stall(); else if (uses & past[1].r) stall();
        if (both.vuse & past[0].v) stall(), stall(), stall(); else if (both.vuse & past[1].v) stall(), stall(); else if (both.vuse & past[2].v) stall();
        if (both.store) while (past[1].load) stall();
        settle();
        for (auto& d : dma) if (d.active && !d.write && d.mem & 4096 && (pc | 4096) + (pair ? 8 : 4) > d.mem && (pc | 4096) < d.mem + d.length * d.rows) fail("program part that is still loading", op0);
        execute(op0); instructions++;
        r[0] = 0;
        pc = (pc + 4) & 4095;
        if (pair && !halted) { execute(op1); r[0] = 0; pc = (pc + 4) & 4095; instructions++; pairs++; }
        past[2] = past[1]; past[1] = past[0]; past[0] = {both.load, defs, both.vdef};
        cycles++;
        single = both.branch;
        if (slot) {
            pc = target;
            stall();
            if (pc & 4) single = true;
        }
        cost[part[at >> 2]][at >> 2] += uint32_t(cycles - began), count[part[at >> 2]][at >> 2]++;
    }
    for (auto& d : dma) if (d.active) { cycles = std::max(cycles, d.done); }
    settle();
}

void Rsp::finish(Dma& d) {
    d.active = false;
    for (uint32_t i = 0; i < d.rows; i++) {
        const uint32_t ram = d.ram + i * (d.length + d.step), mem = d.mem + i * d.length;
        uint8_t* here = d.mem & 4096 ? imem + (mem & 4095) : dmem + mem;
        if (ram + d.length > rdram_size) { fail("transfer outside of memory", ram); return; }
        if (d.write) memcpy(rdram + ram, here, d.length); else memcpy(here, rdram + ram, d.length);
    }
    if (d.mem & 4096) {
        const uint32_t from = d.ram - (d.mem & 4095);
        size_t n = 0;
        while (n < slots.size() && slots[n] != from) n++;
        if (n == 8) return fail("too many programs", d.ram);
        if (n == slots.size()) slots.push_back(from);
        for (uint32_t i = 0; i < d.length; i += 4) part[((d.mem & 4095) + i) >> 2] = uint8_t(n);
    }
}

void Rsp::settle() {
    if (dma[0].active && cycles >= dma[0].done) {
        finish(dma[0]);
        dma[0] = dma[1];
        dma[1].active = false;
        if (dma[0].active && cycles >= dma[0].done) settle();
    }
}

// On the console the queue has room again a moment before the last bytes of the first transfer are there. How long is not
// known, but it was enough to read them too early.
bool Rsp::full() { return dma[1].active && cycles + 32 < dma[0].done; }

uint32_t Rsp::read_cop0(int n) {
    switch (n) {
    case 4: return status | (dma[0].active ? 4 : 0) | (dma[1].active ? 8 : 0);
    case 5: if (full()) dma_wait++; return full();
    case 6: if (dma[0].active) dma_wait++; return dma[0].active;
    case 7: return 0;
    case 11: return (model.wait && cycles < rdp_taken ? 0x40 : 0) | dp_status;
    }
    fail("unknown register", n);
    return 0;
}

void Rsp::write_cop0(int n, uint32_t x) {
    switch (n) {
    case 0: dma_mem = x & 0x1ff8; return;
    case 1: dma_ram = x & 0xfffff8; return;
    case 2: case 3: {
        if (full()) return fail("transfer queue is full", x);
        if (dma[1].active) cycles = dma[0].done, settle();
        const uint32_t length = (x & 0xfff | 7) + 1, rows = (x >> 12 & 255) + 1, step = x >> 20 & ~7u, all = length * rows;
        if ((dma_mem & 4095) + all > 4096) return fail("transfer shape", x);
        Dma& d = dma[0].active ? dma[1] : dma[0];
        // Start-up time and the part above 8 bytes per cycle as the console's memory needs it (about 37 cycles).
        uint32_t time = 37 + (n == 3 ? std::max(length * 217 / 1000, 15u) : std::max(length * 23 / 100, 22u)) * rows;
        time = std::max(time, 30 + all / 8);
        if (jitter) {
            jitter ^= jitter << 13; jitter ^= jitter >> 17; jitter ^= jitter << 5;
            time = time * (1 + jitter % 16) / 4;
        }
        d = {true, n == 3, dma_mem, dma_ram, length, rows, step, std::max(cycles, dma[0].active ? dma[0].done : 0) + time};
        dma_cycles += time; dmas++;
        return;
    }
    case 4: if (x & 2) halted = true;
        for (int s = 0; s < 8; s++) { if (x >> (9 + s * 2) & 1) status &= ~(1 << (7 + s)); if (x >> (10 + s * 2) & 1) status |= 1 << (7 + s); } return;
    case 7: return;
    case 8: dp_start = x & 0xff8; return;
    case 9: rdp(dp_start, x & 0xff8); return;
    case 11: if (x & 2) dp_status |= 1; return;
    }
    fail("unknown register", n);
}

// Costs as in gopher64's model: a fixed part per command, one per line that reads memory, one per pixel or 64 bits.
void Rsp::rdp(uint32_t start, uint32_t end) {
    auto word = [&](uint32_t a) { return uint32_t(dmem[a] << 24 | dmem[a + 1] << 16 | dmem[a + 2] << 8 | dmem[a + 3]); };
    double t = double(std::max(cycles, rdp_free));
    rdp_lists++, rdp_bytes += end - start;
    rdp_hash = hash(rdp_hash, dmem + start, end - start);
    for (uint32_t a = start; a < end;) {
        const uint32_t w = word(a), x = word(a + 4), c = w >> 24 & 63;
        const uint32_t size = c == 0x24 || c == 0x25 ? 16 : c >= 8 && c < 16 ? 32 + (c & 4 ? 64 : 0) + (c & 2 ? 64 : 0) + (c & 1 ? 16 : 0) : 8;
        double time = 0;
        auto area = [&](int xl, int yl, int xh, int yh, bool textured) {
            if (cycle_type >= 2) xl += 4, yl += 4;
            const int wide = std::min(xl >> 2, int(scissor[2] >> 2)) - std::max(xh >> 2, int(scissor[0] >> 2));
            const int high = std::min(yl >> 2, int(scissor[3] >> 2)) - std::max(yh >> 2, int(scissor[1] >> 2));
            const double pixels = wide > 0 && high > 0 ? double(wide) * high : 0;
            rdp_pixels[cycle_type] += uint64_t(pixels);
            time = model.setup + pixels * (cycle_type == 0 ? 1 : cycle_type == 1 ? 2 : 0.25) * model.pixel + (textured && high > 0 ? high * model.row : 0);
        };
        rdp_taken = uint64_t(t);
        if (c >= 0x26 && c <= 0x29) time = model.sync;
        else if (c == 0x24 || c == 0x25) area(w >> 12 & 4095, w & 4095, x >> 12 & 4095, x & 4095, true);
        else if (c == 0x36) area(w >> 12 & 4095, w & 4095, x >> 12 & 4095, x & 4095, false);
        else if (c == 0x33) { const uint32_t n = (x >> 12 & 4095) - (w >> 12 & 4095) + 1; rdp_texels += n; time = model.setup + model.row + n * (4 << texel_size) / 64 * model.load; }
        else if (c == 0x30) time = model.setup + model.row + ((x >> 14 & 1023) - (w >> 14 & 1023) + 1) * model.load;
        else if (c == 0x3d) texel_size = w >> 19 & 3;
        else if (c == 0x2d) scissor[0] = w >> 12 & 4095, scissor[1] = w & 4095, scissor[2] = x >> 12 & 4095, scissor[3] = x & 4095;
        else if (c == 0x2f) cycle_type = w >> 20 & 3;
        else if (c >= 8 && c < 16) {
            const int yl = int32_t(w << 18) >> 18, ym = int32_t(x << 2) >> 18, yh = int32_t(x << 18) >> 18;
            const int64_t xl = int32_t(word(a + 8)), xh = int32_t(word(a + 16)), slope = int32_t(word(a + 20));
            const double wide = std::min(std::abs(double(xh + slope * (ym - yh) / 4 - xl)) / 65536, 256.0), high = std::max(0, (yl - yh) / 4);
            // Mode 7 draws rectangles with this command: the middle vertex is at the top or the bottom
            const double pixels = wide * high;
            rdp_pixels[cycle_type] += uint64_t(pixels);
            time = model.setup + pixels * (cycle_type == 1 ? 2 : 1) * model.pixel + high * model.row;
        }
        rdp_count[c]++, rdp_time[c] += time, t += time;
        a += size;
    }
    rdp_free = uint64_t(t);
}

void Rsp::execute(uint32_t op) {
    const int32_t imm = int16_t(op);
    const uint32_t a = r[RS], b = r[RT], address = a + imm;
    auto branch = [&](bool taken, uint32_t target) { if (taken) jumped = true, next_pc = target & 4095; };
    const uint32_t near = pc + 4 + imm * 4;
    switch (op >> 26) {
    case 0x00:
        switch (op & 63) {
        case 0x00: r[RD] = b << VD; return;
        case 0x02: r[RD] = b >> VD; return;
        case 0x03: r[RD] = int32_t(b) >> VD; return;
        case 0x04: r[RD] = b << (a & 31); return;
        case 0x06: r[RD] = b >> (a & 31); return;
        case 0x07: r[RD] = int32_t(b) >> (a & 31); return;
        case 0x08: branch(true, a); return;
        case 0x09: r[RD] = pc + 8; branch(true, a); return;
        case 0x0d: halted = true; return;
        case 0x20: case 0x21: r[RD] = a + b; return;
        case 0x22: case 0x23: r[RD] = a - b; return;
        case 0x24: r[RD] = a & b; return;
        case 0x25: r[RD] = a | b; return;
        case 0x26: r[RD] = a ^ b; return;
        case 0x27: r[RD] = ~(a | b); return;
        case 0x2a: r[RD] = int32_t(a) < int32_t(b); return;
        case 0x2b: r[RD] = a < b; return;
        }
        break;
    case 0x01: if (RT & 16) r[31] = pc + 8; branch(RT & 1 ? int32_t(a) >= 0 : int32_t(a) < 0, near); return;
    case 0x03: r[31] = pc + 8; [[fallthrough]];
    case 0x02: branch(true, op << 2); return;
    case 0x04: branch(a == b, near); return;
    case 0x05: branch(a != b, near); return;
    case 0x06: branch(int32_t(a) <= 0, near); return;
    case 0x07: branch(int32_t(a) > 0, near); return;
    case 0x08: case 0x09: r[RT] = a + imm; return;
    case 0x0a: r[RT] = int32_t(a) < imm; return;
    case 0x0b: r[RT] = a < uint32_t(imm); return;
    case 0x0c: r[RT] = a & uint16_t(op); return;
    case 0x0d: r[RT] = a | uint16_t(op); return;
    case 0x0e: r[RT] = a ^ uint16_t(op); return;
    case 0x0f: r[RT] = op << 16; return;
    case 0x10: if (RS == 0) r[RT] = read_cop0(RD); else write_cop0(RD, b); return;
    case 0x12: vector(op); return;
    case 0x20: r[RT] = int8_t(load(address, 1)); return;
    case 0x21: r[RT] = int16_t(load(address, 2)); return;
    case 0x23: r[RT] = load(address, 4); return;
    case 0x24: r[RT] = load(address, 1); return;
    case 0x25: r[RT] = load(address, 2); return;
    case 0x28: store(address, 1, b); return;
    case 0x29: store(address, 2, b); return;
    case 0x2b: store(address, 4, b); return;
    case 0x32: vector_load(op); return;
    case 0x3a: vector_store(op); return;
    }
    fail("unknown instruction", op);
}

static int offset7(uint32_t op) { return int32_t(op << 25) >> 25; }

void Rsp::vector_load(uint32_t op) {
    const int e = op >> 7 & 15, t = RT, kind = RD;
    static const uint8_t shift[12] = {0, 1, 2, 3, 4, 4, 3, 3, 4, 4, 0, 4};
    uint32_t a = r[RS] + offset7(op) * (1 << shift[kind < 12 ? kind : 0]);
    int n;
    switch (kind) {
    case 0: case 1: case 2: case 3: n = std::min(1 << kind, 16 - e); break;
    case 4: n = std::min<int>(16 - (a & 15), 16 - e); break;
    case 5:                 // The part of the 16 bytes before the address goes to the end of the register
        for (int i = 16 - int(a & 15) + e; i < 16; i++) byte(t, i, load((a & ~15u) + i - (16 - (a & 15) + e), 1));
        return;
    case 6: case 7: {
        uint32_t index = (a & 7) - e;
        for (int i = 0; i < 8; i++) v[t].e[i] = load((a & ~7u) + ((index + i) & 15), 1) << (kind == 6 ? 8 : 7);
        return;
    }
    case 8:                 // Every second byte
        for (int i = 0; i < 8; i++) v[t].e[i] = load((a & ~7u) + (((a & 7) - e + i * 2) & 15), 1) << 7;
        return;
    case 11: {
        uint32_t begin = a & ~7u, off = (e + (a & 8)) & 15;
        for (int i = 0; i < 8; i++) for (int k = 0; k < 2; k++, off = (off + 1) & 15) byte((t & 24) + ((e / 2 + i) & 7), i * 2 + k, load(begin + off, 1));
        return;
    }
    default: return fail("unknown vector load", op);
    }
    for (int i = 0; i < n; i++) byte(t, e + i, load(a + i, 1));
}

void Rsp::vector_store(uint32_t op) {
    const int e = op >> 7 & 15, t = RT, kind = RD;
    static const uint8_t shift[12] = {0, 1, 2, 3, 4, 4, 3, 3, 4, 4, 0, 4};
    uint32_t a = r[RS] + offset7(op) * (1 << shift[kind < 12 ? kind : 0]);
    int n;
    switch (kind) {
    case 0: case 1: case 2: case 3: n = 1 << kind; break;
    case 4: n = 16 - (a & 15); break;
    case 7: for (int i = 0; i < 8; i++) store(a + i, 1, (e + i) & 8 ? v[t].e[(e + i) & 7] >> 8 : v[t].e[(e + i) & 7] >> 7); return;
    case 6: for (int i = 0; i < 8; i++) store(a + i, 1, e + i & 8 ? v[t].e[(e + i) & 7] >> 7 : v[t].e[(e + i) & 7] >> 8); return;
    case 11: {
        int element = 16 - (e & ~1), base = (a & 7) - (e & ~1);
        for (int i = 0; i < 8; i++) for (int k = 0; k < 2; k++) store((a & ~7u) + (base++ & 15), 1, byte((t & 24) + i, element++ & 15));
        return;
    }
    default: return fail("unknown vector store", op);
    }
    for (int i = 0; i < n; i++) store(a + i, 1, byte(t, (e + i) & 15));
}

void Rsp::vector(uint32_t op) {
    if (!(op >> 25 & 1)) {
        const int e = op >> 7 & 15;
        switch (RS) {
        case 0: r[RT] = int16_t(byte(RD, e) << 8 | byte(RD, (e + 1) & 15)); return;
        case 2: r[RT] = (RD & 3) == 0 ? int16_t(vcoh << 8 | vcol) : (RD & 3) == 1 ? int16_t(vcch << 8 | vccl) : vce; return;
        case 4: byte(RD, e, r[RT] >> 8); if (e < 15) byte(RD, e + 1, r[RT]); return;
        case 6: if ((RD & 3) == 0) vcoh = r[RT] >> 8, vcol = r[RT]; else if ((RD & 3) == 1) vcch = r[RT] >> 8, vccl = r[RT]; else vce = r[RT]; return;
        }
        return fail("unknown move", op);
    }
    static const uint8_t pick[16][8] = {{0,1,2,3,4,5,6,7}, {0,1,2,3,4,5,6,7}, {0,0,2,2,4,4,6,6}, {1,1,3,3,5,5,7,7}, {0,0,0,0,4,4,4,4}, {1,1,1,1,5,5,5,5},
        {2,2,2,2,6,6,6,6}, {3,3,3,3,7,7,7,7}, {0,0,0,0,0,0,0,0}, {1,1,1,1,1,1,1,1}, {2,2,2,2,2,2,2,2}, {3,3,3,3,3,3,3,3}, {4,4,4,4,4,4,4,4},
        {5,5,5,5,5,5,5,5}, {6,6,6,6,6,6,6,6}, {7,7,7,7,7,7,7,7}};
    const int e = RS & 15, f = op & 63;
    V s = v[RD], t, d = {};
    for (int i = 0; i < 8; i++) t.e[i] = v[RT].e[pick[e][i]];
    auto wrap = [](int64_t x) { return int64_t(uint64_t(x) << 16) >> 16; };
    auto high = [&](int i) { int64_t x = acc[i] >> 16; return uint16_t(x < -32768 ? -32768 : x > 32767 ? 32767 : x); };
    auto low = [&](int i) { int64_t x = acc[i] >> 16; return uint16_t(x < -32768 ? 0 : x > 32767 ? 0xffff : acc[i]); };
    auto keep = [&](int i, uint16_t x) { acc[i] = (acc[i] & ~0xffffll) | x; return x; };
    uint8_t ncol = 0, ncoh = 0, nccl = 0;
    for (int i = 0; i < 8; i++) {
        const int32_t ss = int16_t(s.e[i]), ts = int16_t(t.e[i]);
        const uint32_t su = s.e[i], tu = t.e[i];
        switch (f) {
        case 0x00: acc[i] = int64_t(ss) * ts * 2 + 0x8000; d.e[i] = high(i); break;
        case 0x04: acc[i] = su * tu >> 16; d.e[i] = low(i); break;
        case 0x05: acc[i] = int64_t(ss) * tu; d.e[i] = high(i); break;
        case 0x06: acc[i] = int64_t(su) * ts; d.e[i] = low(i); break;
        case 0x07: acc[i] = int64_t(ss) * ts * 65536; d.e[i] = high(i); break;
        case 0x08: acc[i] = wrap(acc[i] + int64_t(ss) * ts * 2); d.e[i] = high(i); break;
        case 0x0c: acc[i] = wrap(acc[i] + (su * tu >> 16)); d.e[i] = low(i); break;
        case 0x0d: acc[i] = wrap(acc[i] + int64_t(ss) * tu); d.e[i] = high(i); break;
        case 0x0e: acc[i] = wrap(acc[i] + int64_t(su) * ts); d.e[i] = low(i); break;
        case 0x0f: acc[i] = wrap(acc[i] + int64_t(ss) * ts * 65536); d.e[i] = high(i); break;
        case 0x10: case 0x11: {
            int c = vcol >> i & 1, x = f == 0x10 ? ss + ts + c : ss - ts - c;
            keep(i, x); d.e[i] = x < -32768 ? 0x8000 : x > 32767 ? 0x7fff : x; break;
        }
        case 0x14: { uint32_t x = su + tu; ncol |= (x >> 16) << i; d.e[i] = keep(i, x); break; }
        case 0x15: { uint32_t x = su - tu; ncol |= (x >> 16 & 1) << i; ncoh |= (x != 0) << i; d.e[i] = keep(i, x); break; }
        case 0x1d: d.e[i] = e == 8 ? acc[i] >> 32 : e == 9 ? acc[i] >> 16 : e == 10 ? acc[i] : 0; break;
        case 0x20: case 0x23: case 0x21: case 0x22: {
            bool lo = vcol >> i & 1, hi = vcoh >> i & 1, c;
            if (f == 0x20) c = ss < ts || (ss == ts && lo && hi);
            else if (f == 0x23) c = ss > ts || (ss == ts && !(lo && hi));
            else if (f == 0x21) c = !hi && su == tu;
            else c = hi || su != tu;
            nccl |= c << i; d.e[i] = keep(i, c ? su : tu); break;
        }
        case 0x27: d.e[i] = keep(i, vccl >> i & 1 ? su : tu); break;
        case 0x28: d.e[i] = keep(i, su & tu); break;
        case 0x29: d.e[i] = keep(i, ~(su & tu)); break;
        case 0x2a: d.e[i] = keep(i, su | tu); break;
        case 0x2b: d.e[i] = keep(i, ~(su | tu)); break;
        case 0x2c: d.e[i] = keep(i, su ^ tu); break;
        case 0x2d: d.e[i] = keep(i, ~(su ^ tu)); break;
        case 0x33: d.e[i] = i == int(RD & 7) ? tu : v[VD].e[i]; keep(i, tu); break;
        case 0x37: return;
        default: return fail("unknown vector instruction", op);
        }
    }
    if (f >= 0x10 && f <= 0x15) vcol = ncol, vcoh = ncoh;
    if (f >= 0x20 && f <= 0x23) vccl = nccl, vcch = vcol = vcoh = 0;
    if (f == 0x27) vcol = vcoh = 0;
    v[VD] = d;
}
