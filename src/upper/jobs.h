// Part of n64-snes, a fork of sodium64. GNU GPL version 3 or later.
// Jobs for the RSP behind the graphics: color math, then the sound. Only with 8 MB of memory.
#pragma once
#include <stdint.h>

typedef volatile uint32_t reg;
#define SP_MEM_ADDR  (*(reg *)0xA4040000)
#define SP_DRAM_ADDR (*(reg *)0xA4040004)
#define SP_RD_LEN    (*(reg *)0xA4040008)
#define SP_WR_LEN    (*(reg *)0xA404000C)
#define SP_STATUS    (*(reg *)0xA4040010)
#define SP_DMA_FULL  (*(reg *)0xA4040014)
#define SP_DMA_BUSY  (*(reg *)0xA4040018)
#define SP_PC        (*(reg *)0xA4080000)
#define DP_START     (*(reg *)0xA4100000)
#define DP_END       (*(reg *)0xA4100004)
#define DP_STATUS    (*(reg *)0xA410000C)
#define MI_MODE      (*(reg *)0xA4300000)
#define MI_MASK      (*(reg *)0xA430000C)
#define DMEM(a)      (*(reg *)(0xA4000000u + (a)))
#define UNCACHED(a)  ((uint32_t)(a) | 0x20000000u)
#define PHYSICAL(a)  ((uint32_t)(a) & 0x1FFFFFFFu)

// What is in the memory above the copy of the game:
//   80700000 the sound, see src/sound/core.c      80770000 color math, see src/math/color_math.c
//   80600000 to 80742000: CX4_CODE and CX4_RAM, in games with that chip
//      807C0000 the lab block
//   80742000 GRAPHICS_DATA
//   80748000 registers and stacks of src/upper.S
//   80750000 code, see src/upper/memory.ld
#define GRAPHICS_DATA 0x80742000u       // The graphics program's data memory while another job runs

// The graphics program loads its vector constants from here when it starts, and later writes over some of them
#define CONSTANTS 0xF70

enum { IDLE, GRAPHICS, COMBINING, PLAYING };
extern volatile uint32_t job_phase;     // src/ppu.S waits for IDLE before it touches RSP memory
extern uint32_t job_restored;           // The graphics program starts from the top

// Moves bytes between the RSP's memory and main memory. store: to main memory
void job_transfer(uint32_t to, uint32_t dram, uint32_t bytes, int store);
// Loads and starts a job's program, with its data between from and end, and 48 bytes of words behind that. The program
// raises the RSP's interrupt with break
void job_start(uint32_t phase, const uint8_t *text, const uint8_t *data, uint32_t from, uint32_t end, uint32_t words);

// Counters in the lab block, for lab builds: see docs/lab-builds.md
#ifdef SODIUM64_LAB
#define COUNTERS ((reg *)0xA07C0240)
#define FREE(i) _Static_assert((i) < 16 || (i) >= 112, "src/lab.S uses this part of the block")
#define COUNT(i, n) do { FREE(i); COUNTERS[i] += (n); } while (0)
#define KEEP_COUNT(i, n) do { FREE(i); COUNTERS[i] = (n); } while (0)
#define MOST(i, n) do { FREE(i); if ((n) > COUNTERS[i]) COUNTERS[i] = (n); } while (0)
#else
#define COUNT(i, n) ((void)(n))
#define KEEP_COUNT(i, n) ((void)(n))
#define MOST(i, n) ((void)(n))
#endif
static inline uint32_t ticks(void) { uint32_t t; __asm__ volatile("mfc0 %0, $9" : "=r"(t)); return t; }
