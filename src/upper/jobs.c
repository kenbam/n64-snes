// Part of n64-snes, a fork of sodium64. GNU GPL version 3 or later.
// Jobs for the RSP behind the graphics: color math, then the sound. Only with 8 MB of memory.
//
// The graphics program raises the RSP's interrupt when a picture is done. If there is another job, the handler keeps the
// program's data memory, and loads and starts the job. After the last one it puts the graphics program back.
#include "jobs.h"

extern const uint8_t rsp_main_text_start[], rsp_main_data_start[];

volatile uint32_t job_phase;
uint32_t job_restored, job_idle;         // When the last job was done
uint32_t job_kept;                      // GRAPHICS_DATA is in use
uint32_t job_plain;                     // Nothing follows this picture, and nobody measures it. See src/upper.S

#ifndef OLD_MATH
extern const uint8_t rsp_combine_text_start[], rsp_combine_data_start[];
extern uint8_t math_list[];             // See src/math/color_math.c
extern uint32_t math_records, math_loaded, math_screen;
extern int math_continue(void);
#endif
#ifndef OLD_SOUND
extern volatile uint32_t sound_waiting; // See src/sound/core.c
extern void sound_begin(void), sound_ended(void);
#endif

void job_transfer(uint32_t to, uint32_t dram, uint32_t bytes, int store) {
    while (SP_DMA_FULL) {}
    SP_MEM_ADDR = to;
    SP_DRAM_ADDR = PHYSICAL(dram);
    if (store) SP_WR_LEN = bytes - 1;
    else SP_RD_LEN = bytes - 1;
}

void job_start(uint32_t phase, const uint8_t *text, const uint8_t *data, uint32_t from, uint32_t end, uint32_t words) {
    while (DP_STATUS & 0x40) {}         // the RDP reads its last commands from the RSP's data memory
    job_phase = phase;
    if (!job_kept) job_transfer(0, GRAPHICS_DATA, 4096, 1);
    job_kept = 1;
    job_transfer(0x1000, (uint32_t)text, 4096, 0);
    job_transfer(from, (uint32_t)data + from, end - from, 0);
    job_transfer(end, words, 48, 0);
    while (SP_DMA_BUSY) {}
    SP_PC = 0;
    SP_STATUS = 0x100 | 0x8 | 0x4 | 0x1;        // interrupt at break; clear interrupt, broke and halt
}

static void restore(void) {
    job_transfer(0x1000, (uint32_t)rsp_main_text_start, 4096, 0);
    job_transfer(0, GRAPHICS_DATA, CONSTANTS, 0);
    job_transfer(CONSTANTS, (uint32_t)rsp_main_data_start + CONSTANTS, 4096 - CONSTANTS, 0);
    while (SP_DMA_BUSY) {}
    SP_PC = 0;
    SP_STATUS = 0x80 | 0x4;                     // no interrupt at break; clear broke
    job_restored = 1;
    job_kept = 0;
#ifndef OLD_MATH
    math_loaded = 0;
#endif
    job_phase = IDLE;
}

void jobs_interrupt(void) {
    const uint32_t phase = job_phase;
    SP_STATUS = 0x8;                            // clear interrupt
#ifndef OLD_MATH
    static uint32_t began;
    if (phase == COMBINING) {
        MI_MODE = 0x800;                        // clear the RDP's interrupt
        const uint32_t took = ticks() - began;
        COUNT(112, 1);
        COUNT(113, took);
        MOST(114, took);
    }
    if (phase == GRAPHICS && math_records) {
        if (math_continue()) return;
        began = ticks();
        math_records = 0;
        static uint32_t to_rsp[12] __attribute__((aligned(16)));
        ((reg *)UNCACHED(to_rsp))[0] = PHYSICAL(math_list);
        ((reg *)UNCACHED(to_rsp))[1] = math_screen;
        job_start(COMBINING, rsp_combine_text_start, rsp_combine_data_start, 0xE80, 0xF68, (uint32_t)to_rsp);
        return;
    }
#endif
#ifndef OLD_SOUND
    if (phase == PLAYING) {
        job_idle = ticks();
        restore();
        sound_ended();
        return;
    }
    if (sound_waiting) {
        sound_begin();
        return;
    }
#endif
    job_idle = ticks();
    if (job_kept) restore();
    else job_phase = IDLE;
}

void jobs_start(void) { MI_MASK = 0x2; }        // RSP interrupt on
