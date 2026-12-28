// Part of n64-snes, a fork of sodium64. GNU GPL version 3 or later.
// The Cx4, the extra chip of Mega Man X2 and X3. Written from the description in fullsnes, see docs/cx4.md
#pragma once
#include <stdint.h>

// Its registers have the numbers that they have in an instruction. All are 24 bits wide. 0x50 to 0x5F are constants
enum { A = 0x00, MUL_HIGH = 0x01, MUL_LOW = 0x02, BUS_DATA = 0x03, TABLE_DATA = 0x08, RAM_DATA = 0x0C, BUS_ADDRESS = 0x13, RAM_ADDRESS = 0x1C, BUS_READ = 0x2E, R0 = 0x60 };

struct cx4 {
	uint32_t r[256];
	uint32_t nz, carry;         // The last result: bit 23 is N, and Z is set when all 24 bits are 0
	uint32_t page, bank;        // Page for far jumps, and the page that runs
	uint32_t depth, stack[16];
	const uint8_t *rom;
	uint32_t rom_mask;
	uint8_t *ram;               // 8 KB: what the SNES sees at $6000 to $7FFF
	uint32_t unknown;           // The first instruction that the description doesn't have, plus 0x10000
};

void cx4_init(struct cx4 *c, const uint8_t *rom, uint32_t rom_mask, uint8_t *ram);
uint32_t cx4_write(struct cx4 *c, uint32_t address, uint32_t value); // After value was stored in ram. Returns the number of instructions or copied bytes
uint32_t cx4_run(struct cx4 *c, uint32_t base, uint32_t bank, uint32_t pc); // Returns the number of instructions
int cx4_run_fast(struct cx4 *c, uint32_t base, uint32_t bank, uint32_t pc); // See translate.c
int cx4_run_both(struct cx4 *c, uint32_t base, uint32_t bank, uint32_t pc);

const uint8_t *cx4_code(struct cx4 *c, uint32_t address);
uint32_t cx4_bus_read(struct cx4 *c, uint32_t address);
extern const uint32_t cx4_table[1024], cx4_constants[16];
