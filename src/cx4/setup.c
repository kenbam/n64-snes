// Part of n64-snes, a fork of sodium64. GNU GPL version 3 or later.
// Finds games with a Cx4 and puts its memory into the core's memory map
#include "../upper/jobs.h"
#include "cx4.h"
#include "memory.h"

#define ROM ((const uint8_t *)0x80200000)
#define RAM ((uint8_t *)CX4_RAM)

extern uint32_t memory_map[0x800];
extern uint32_t *const cx4_place;
extern const uint32_t cx4_jump[2];

static struct cx4 chip;
extern uint32_t cx4_most;
uint32_t cx4_wrong, cx4_first;   // From cx4_run_both

void cx4_written(uint32_t address, uint32_t value)
{
	uint32_t before = ticks(), count = cx4_write(&chip, address, value);
	COUNT(120, 1);
	COUNT(121, count);
	COUNT(122, ticks() - before);
	KEEP_COUNT(123, chip.unknown);
	KEEP_COUNT(124, cx4_wrong);
	KEEP_COUNT(125, cx4_first);
	KEEP_COUNT(126, cx4_most);
}

void cx4_setup(void)
{
	// The start of the game is only here if all of it was copied. The entry shows that, see src/rom_memory.S
	if ((memory_map[4] >> 6) != (PHYSICAL(ROM) >> 12)) return;
	if (ROM[0x7FD6] != 0xF3 || ROM[0x7FBF] != 0x10) return;
	cx4_init(&chip, ROM, (0x400u << (ROM[0x7FD7] & 0xF)) - 1, RAM);
	for (uint32_t i = 0; i < 0x2000 / 4; i++) ((uint32_t *)RAM)[i] = 0;
	for (uint32_t bank = 0; bank < 0x100; bank++)
		if (!(bank & 0x40)) memory_map[bank << 3 | 3] = PHYSICAL(RAM) >> 6 | 0x1B;     // Cached, valid, global, not writable
	for (int i = 0; i < 2; i++) *(volatile uint32_t *)UNCACHED(cx4_place + i) = cx4_jump[i];
	__asm__ volatile("cache 0x10, 0(%0)" : : "r"(cx4_place));                            // It lies in one cache line
	__asm__ volatile("cache 0x11, 0(%0)" : : "r"(cx4_place));
}
