// Part of n64-snes, a fork of sodium64. GNU GPL version 3 or later.
#include "cx4.h"

#define MASK 0xFFFFFFu
#define RAM_SIZE 0xC00u
#define LIMIT 2000000u          // A program that never stops would hang the console

#ifdef STEPS
void cx4_step(uint32_t bank, uint32_t pc, uint32_t nz, uint32_t carry); // For tools/cx4/replay.c
#endif

const uint32_t cx4_table[1024] = {
#include "table.inc"
};

const uint32_t cx4_constants[16] = {
	0x000000, 0xFFFFFF, 0x00FF00, 0xFF0000, 0x00FFFF, 0xFFFF00, 0x800000, 0x7FFFFF,
	0x008000, 0x007FFF, 0xFF7FFF, 0xFFFF7F, 0x010000, 0xFEFFFF, 0x000100, 0x00FEFF
};

static uint32_t rom_offset(uint32_t address) { return (address >> 1 & 0x3F8000) | (address & 0x7FFF); }

uint32_t cx4_bus_read(struct cx4 *c, uint32_t address)
{
	uint32_t low = address & 0xFFFF;
	if (low & 0x8000) return c->rom[rom_offset(address) & c->rom_mask];
	if (!(address & 0x400000) && low >= 0x6000 && low < 0x6000 + RAM_SIZE) return c->ram[low - 0x6000];
	return 0;
}

const uint8_t *cx4_code(struct cx4 *c, uint32_t address) { return c->rom + (rom_offset(address) & c->rom_mask); }

static uint32_t read24(const uint8_t *p) { return p[0] | p[1] << 8 | p[2] << 16; }

static inline uint32_t shifted(uint32_t a, uint32_t op)
{
	static const uint8_t by[4] = { 0, 1, 8, 16 };
	return a << by[op >> 8 & 3] & MASK;
}

static inline int32_t extended(uint32_t v) { return (int32_t)(v << 8) >> 8; }

uint32_t cx4_run(struct cx4 *c, uint32_t base, uint32_t bank, uint32_t pc)
{
	uint32_t *r = c->r, nz = c->nz, carry = c->carry, count = 0;
	uint8_t *ram = c->ram;
	const uint8_t *code;
#define ENTER(b) do { bank = (b) & 0x7FFF; code = cx4_code(c, base + bank * 512); } while (0)
#define SET(v) do { r[A] = nz = (v) & MASK; } while (0)
#define SUM(x, y) do { uint32_t s_ = (x) + (y); carry = s_ >> 24; SET(s_); } while (0)
#define LESS(x, y) do { uint32_t s_ = (x) - (y); carry = ~s_ >> 31; nz = s_ & MASK; } while (0)
	ENTER(bank);
	for (; count < LIMIT; count++) {
#ifdef STEPS
		cx4_step(bank, pc, nz, carry);
#endif
		uint32_t op = code[pc * 2] | code[pc * 2 + 1] << 8, low = op & 0xFF, x;
		pc = (pc + 1) & 0xFF;
		switch (op >> 10) {
		case 0x00: case 0x07: break;                                    // nop, end of a bus access
		case 0x02: goto jump;
		case 0x03: if (!nz) goto jump; break;
		case 0x04: if (carry) goto jump; break;
		case 0x05: if (nz & 0x800000) goto jump; break;
		jump:
			if (op & 0x200) ENTER(c->page);
			pc = low;
			break;
		case 0x09:
			switch (op >> 8 & 3) {
			case 1: x = carry; break;
			case 2: x = !nz; break;
			case 3: x = nz >> 23; break;
			default: x = 0; break;                              // Overflow, which no program uses
			}
			if (x == (low & 1)) pc = (pc + 1) & 0xFF;
			break;
		case 0x0A: goto call;
		case 0x0B: if (!nz) goto call; break;
		case 0x0C: if (carry) goto call; break;
		case 0x0D: if (nz & 0x800000) goto call; break;
		call:
			c->stack[c->depth++ & 15] = bank << 8 | pc;
			goto jump;
		case 0x0F:
			x = c->stack[--c->depth & 15];
			ENTER(x >> 8);
			pc = x & 0xFF;
			break;
		case 0x10: r[BUS_ADDRESS] = (r[BUS_ADDRESS] + 1) & MASK; break;
		case 0x12: LESS(r[low], shifted(r[A], op)); break;
		case 0x13: LESS(low, shifted(r[A], op)); break;
		case 0x14: LESS(shifted(r[A], op), r[low]); break;
		case 0x15: LESS(shifted(r[A], op), low); break;
		case 0x16:
			if ((op >> 8 & 3) == 1) SET((int32_t)(int8_t)r[A]);
			else if ((op >> 8 & 3) == 2) SET((int32_t)(int16_t)r[A]);
			else goto unknown;
			break;
		case 0x18: x = low == BUS_READ ? cx4_bus_read(c, r[BUS_ADDRESS]) : r[low]; goto load;
		case 0x19: x = low;
		load:
			switch (op >> 8 & 3) {
			case 0: r[A] = x; break;
			case 1: r[BUS_DATA] = x; break;
			case 2: r[BUS_ADDRESS] = x; break;
			case 3: c->page = x & 0x7FFF; break;
			}
			break;
		case 0x1A: x = r[low]; goto ram_load;
		case 0x1B: x = r[RAM_ADDRESS] + low;
		ram_load:
			x &= 0xFFF;
			x = x < RAM_SIZE ? ram[x] : 0;
			switch (op >> 8 & 3) {
			case 0: r[RAM_DATA] = (r[RAM_DATA] & 0xFFFF00) | x; break;
			case 1: r[RAM_DATA] = (r[RAM_DATA] & 0xFF00FF) | x << 8; break;
			case 2: r[RAM_DATA] = (r[RAM_DATA] & 0x00FFFF) | x << 16; break;
			default: goto unknown;
			}
			break;
		case 0x1C: r[TABLE_DATA] = cx4_table[r[low] & 0x3FF]; break;
		case 0x1D: r[TABLE_DATA] = cx4_table[op & 0x3FF]; break;
		case 0x1E: x = r[low] & 0xFF; goto page;
		case 0x1F: x = low;
		page:
			if (op & 0x100) c->page = (c->page & 0xFF) | (x & 0x7F) << 8;
			else c->page = (c->page & 0x7F00) | x;
			break;
		case 0x20: SUM(shifted(r[A], op), r[low]); break;
		case 0x21: SUM(shifted(r[A], op), low); break;
		case 0x22: LESS(r[low], shifted(r[A], op)); r[A] = nz; break;
		case 0x23: LESS(low, shifted(r[A], op)); r[A] = nz; break;
		case 0x24: LESS(shifted(r[A], op), r[low]); r[A] = nz; break;
		case 0x25: LESS(shifted(r[A], op), low); r[A] = nz; break;
		case 0x26: x = r[low]; goto multiply;
		case 0x27: x = low;
		multiply: {
			int64_t product = (int64_t)extended(r[A]) * extended(x);
			r[MUL_LOW] = (uint32_t)product & MASK;
			r[MUL_HIGH] = (uint32_t)(product >> 24) & MASK;
			break;
		}
		case 0x2A: SET(shifted(r[A], op) ^ r[low]); break;
		case 0x2B: SET(shifted(r[A], op) ^ low); break;
		case 0x2C: SET(shifted(r[A], op) & r[low]); break;
		case 0x2D: SET(shifted(r[A], op) & low); break;
		case 0x2E: SET(shifted(r[A], op) | r[low]); break;
		case 0x2F: SET(shifted(r[A], op) | low); break;
		case 0x30: x = r[low] & 0x1F; SET(r[A] >> x); break;
		case 0x31: x = low & 0x1F; SET(r[A] >> x); break;
		case 0x32: x = r[low] & 0x1F; SET(extended(r[A]) >> x); break;
		case 0x33: x = low & 0x1F; SET(extended(r[A]) >> x); break;
		case 0x34: x = r[low] & 0x1F; goto rotate;
		case 0x35: x = low & 0x1F;
		rotate:
			if (x >= 24) x -= 24;
			SET(r[A] >> x | r[A] << (24 - x));
			break;
		case 0x36: x = r[low] & 0x1F; SET(r[A] << x); break;
		case 0x37: x = low & 0x1F; SET(r[A] << x); break;
		case 0x38:
			if (low < 0x50 || low >= R0) r[low] = r[A];             // Not the constants
			break;
		case 0x3A: x = r[low]; goto ram_store;
		case 0x3B: x = r[RAM_ADDRESS] + low;
		ram_store:
			x &= 0xFFF;
			if (x < RAM_SIZE) ram[x] = r[RAM_DATA] >> (op >> 5 & 0x18);
			break;
		case 0x3C:
			x = r[A];
			r[A] = r[low];
			if (low < 0x50 || low >= R0) r[low] = x;
			break;
		case 0x3F: goto stop;
		default:
		unknown:
			if (!c->unknown) c->unknown = op | 0x10000;
			goto stop;
		}
	}
stop:
	c->nz = nz;
	c->carry = carry;
	c->bank = bank;
	return count;
}

void cx4_init(struct cx4 *c, const uint8_t *rom, uint32_t rom_mask, uint8_t *ram)
{
	for (uint32_t i = 0; i < sizeof *c / 4; i++) ((uint32_t *)c)[i] = 0;
	for (int i = 0; i < 16; i++) c->r[0x50 + i] = cx4_constants[i];
	c->rom = rom;
	c->rom_mask = rom_mask;
	c->ram = ram;
}

// The registers lie in the memory that the SNES sees, so it can read them at once
static uint32_t transfer(struct cx4 *c)
{
	const uint8_t *port = c->ram + 0x1F40;
	uint32_t from = read24(port), length = port[3] | port[4] << 8, to = (port[5] | port[6] << 8) & 0x1FFF;
	for (uint32_t i = 0; i < length; i++, to++) if (to < RAM_SIZE) c->ram[to] = cx4_bus_read(c, from + i);
	return length;
}

uint32_t cx4_write(struct cx4 *c, uint32_t address, uint32_t value)
{
	uint8_t *ram = c->ram;
	address &= 0x1FFF;
	if (address == 0x1F47) return transfer(c);
	if (address != 0x1F4F) return 0;
	for (int i = 0; i < 16; i++) c->r[R0 + i] = read24(ram + 0x1F80 + i * 3);
	c->page = (ram[0x1F4D] | ram[0x1F4E] << 8) & 0x7FFF;
#ifdef CX4_RUN
	uint32_t count = CX4_RUN(c, read24(ram + 0x1F49), c->page, value);
#else
	uint32_t count = cx4_run(c, read24(ram + 0x1F49), c->page, value);
#endif
	for (int i = 0; i < 16; i++) {
		uint8_t *p = ram + 0x1F80 + i * 3;
		uint32_t v = c->r[R0 + i];
		p[0] = v; p[1] = v >> 8; p[2] = v >> 16;
	}
	return count;
}
