// replay.c: runs src/cx4/cx4.c on what the Cx4 did in a reference emulator, and compares registers and memory.
// replay GAME RECORD. A record has the chip's state at each start (S), before each instruction (I), and at each stop (E).
// Build: gcc -O2 -DSTEPS -o replay tools/cx4/replay.c src/cx4/cx4.c
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "../../src/cx4/cx4.h"

struct state { uint32_t page, flags, a, mul_low, mul_high, table, ram, bus, address, pointer; };
struct full { struct state s; uint32_t base, r[16]; uint8_t ram[0xC00]; };
static uint8_t rom[0x400000], ram[0x2000];
static struct cx4 c;
static struct state *steps;
static uint32_t step_count, step_at, wrong_steps, wrong_runs, runs, checked;

static void show(const char *what, const struct state *s)
{
	printf("  %s bank %X pc %02X page %X A %06X NZC %d%d%d mul %X:%08X table %06X ram %06X bus %06X address %06X pointer %06X\n", what, s->page >> 16, s->flags & 0xFF, s->page & 0xFFFF,
		s->a, s->flags >> 16 & 1, s->flags >> 17 & 1, s->flags >> 18 & 1, s->mul_high, s->mul_low, s->table, s->ram, s->bus, s->address, s->pointer);
}

// Not the bus data: here a byte is there at once, on the chip only after the instruction that waits for it
static int differs(const struct state *s, const struct state *o)
{
	return s->page != o->page || ((s->flags ^ o->flags) & 0x700FF) || s->a != o->a || ((s->mul_low ^ o->mul_low) & 0xFFFFFF) || s->ram != o->ram || s->table != o->table
		|| s->address != o->address || s->pointer != o->pointer;
}

static void ours(struct state *o, uint32_t bank, uint32_t pc, uint32_t nz, uint32_t carry)
{
	*o = (struct state){ bank << 16 | c.page, pc | (nz >> 23) << 16 | !nz << 17 | carry << 18, c.r[A], c.r[MUL_LOW], c.r[MUL_HIGH], c.r[TABLE_DATA], c.r[RAM_DATA], c.r[BUS_DATA], c.r[BUS_ADDRESS], c.r[RAM_ADDRESS] };
}

void cx4_step(uint32_t bank, uint32_t pc, uint32_t nz, uint32_t carry)
{
	struct state o;
	if (step_at >= step_count) return;
	struct state *s = &steps[step_at++];
	ours(&o, bank, pc, nz, carry);
	checked++;
	if (differs(s, &o) && wrong_steps++ < 12) { if (step_at > 1) show("before   ", s - 1); show("reference", s); show("ours     ", &o); }
	if (differs(s, &o)) step_at = step_count;
}

int main(int argc, char **argv)
{
	FILE *g = fopen(argv[1], "rb"), *f = fopen(argv[2], "rb");
	uint32_t size = fread(rom, 1, sizeof rom, g);
	struct full from, to; int k, have = 0;
	uint64_t instructions = 0;
	if (argc < 3 || !f) return 2;
	if (size % 1024 == 512) memmove(rom, rom + 512, size -= 512);
	uint32_t room = 0x8000; while (room < size) room *= 2;
	if (size < room) memcpy(rom + size, rom + room / 2, room - size);  // 1 MB and 0.5 MB: the smaller one repeats
	steps = malloc(sizeof *steps * 4000000);
	cx4_init(&c, rom, room - 1, ram);
	while ((k = fgetc(f)) != EOF) {
		if (k == 'I') { if (fread(&steps[step_count++], sizeof *steps, 1, f) != 1 || step_count == 4000000) break; continue; }
		struct full *x = k == 'S' ? &from : &to;
		if (fread(x, sizeof *x, 1, f) != 1) break;
		if (k == 'S') { step_count = step_at = 0; have = 1; continue; }
		if (!have) continue;
		have = 0; runs++;
		memcpy(ram, from.ram, 0xC00);
		for (int i = 0; i < 16; i++) c.r[R0 + i] = from.r[i];
		c.r[A] = from.s.a; c.r[MUL_LOW] = from.s.mul_low & 0xFFFFFF; c.r[MUL_HIGH] = (from.s.mul_low >> 24 | from.s.mul_high << 8) & 0xFFFFFF; c.r[TABLE_DATA] = from.s.table; c.r[RAM_DATA] = from.s.ram;
		c.r[BUS_DATA] = from.s.bus; c.r[BUS_ADDRESS] = from.s.address; c.r[RAM_ADDRESS] = from.s.pointer; c.page = from.s.page & 0xFFFF;
		c.nz = from.s.flags >> 17 & 1 ? 0 : from.s.flags >> 16 & 1 ? 0x800000 : 1; c.carry = from.s.flags >> 18 & 1; c.depth = 0;
		uint32_t before = wrong_steps;
		instructions += cx4_run(&c, from.base, from.s.page >> 16, from.s.flags & 0xFF);
		int registers = 0, bytes = 0, first = -1;
		for (int i = 0; i < 16; i++) registers += c.r[R0 + i] != to.r[i];
		for (int i = 0; i < 0xC00; i++) if (ram[i] != to.ram[i]) { bytes++; if (first < 0) first = i; }
		if (registers || bytes || c.unknown || wrong_steps != before) {
			if (wrong_runs++ < 12) printf("run %u, bank %X pc %02X: %d registers and %d bytes wrong, first %X, unknown instruction %X\n", runs, from.s.page >> 16, from.s.flags & 0xFF, registers, bytes, first, c.unknown);
			c.unknown = 0;
		}
	}
	printf("%u runs, %llu instructions, %u states compared: %u runs wrong\n", runs, (unsigned long long)instructions, checked, wrong_runs);
	return wrong_runs != 0;
}
