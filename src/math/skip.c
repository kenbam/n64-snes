// Part of n64-snes, a fork of sodium64. GNU GPL version 3 or later.
// Shows every second picture only, while pictures with color math take longer than the N64 has for them. The game and its
// sound run at full speed then. Each picture is shown for as long as the frames that it stands for.
//
// What a frame needs is measured in every picture, also while pictures are skipped: the CPU's part (the game and the
// work for the renderer) and the RSP's (the picture and what has to follow it). The longer one decides.
//
// Something that blinks every frame would always be there or never. So now and then two frames are left out in a row,
// and the other half of the frames is shown. That happens often while the number of sprites goes up and down every frame.
#include "../upper/jobs.h"

#define MS(x) ((int32_t)((x) * 46875))
#define LATE MS(16.6)                   // One picture at 60 Hz
#define EASY MS(15.2)
#define SPIKE MS(25)                    // A game that loads something must not count as a slow scene
#define SWITCH 15                       // Pictures until the other half of the frames is shown
#define SWITCH_BLINKING 2
#define CALM 45                         // Pictures in a row below EASY until all are shown again

extern volatile uint8_t skipped_set, skip_emulate;  // The menu's own setting goes first
extern uint32_t math_frame, job_idle;
extern const uint8_t oam[544];           // In pairs of bytes, the second one first
extern void math_prepare(uint32_t queue);

int32_t skip_times[4];                  // For each framebuffer: how many more VIs its picture stays
uint32_t skip_extra, skip_pending, skip_asked;

static uint32_t on, next, began, submitted, handed, work, guests, prepare, calm, without, since;
static int32_t load, behind, blinking;

// Called for every frame. Do sprites come and go every other time?
static void look_for_blinking(void) {
    static int32_t last, change;
    int32_t shown = 0;
    for (const uint8_t *y = oam; y < oam + 512; y += 4) shown += *y < 224;
    const int32_t now = shown - last;
    if (now && now == -change) blinking += blinking < 12;
    else blinking -= blinking < 2 ? blinking : 2;    // A number that only changes a lot stays low
    change = now;
    last = shown;
}

// A frame of the game is done. Returns whether its picture is skipped
uint32_t skip_submit(void) {
    const uint32_t now = ticks(), menu = skipped_set >> 2;
    uint32_t skip = next != 0;
    work += now - began;
    guests++;
    began = submitted = now;
    next -= skip;
    skip_asked = 0;
    if (on) look_for_blinking();
    if (menu) skip = skip_emulate < menu ? skip_emulate + 1u : 0;
    return skip;
}

// The frame could start now if a framebuffer is free
void skip_look(uint32_t queue) {
    const uint32_t now = ticks();
    const int32_t waited = (int32_t)(job_idle - submitted) > 0;    // The CPU was done before the RSP
    if (waited) behind = now - job_idle;
    const int32_t cpu = work / guests + (waited ? (uint32_t)behind : now - submitted) + prepare;
    const int32_t rsp = job_idle - handed + behind + prepare;
    int32_t need = cpu > rsp ? cpu : rsp;
    if (need > SPIKE) need = SPIKE;
    load += (need - load) / 8;
    work = guests = 0;

    without = math_frame ? 0 : without + 1;
    if (skipped_set) on = 0;
    else if (!on) {
        on = !without && load > LATE;
        calm = 0;
    } else {
        calm = load < EASY ? calm + 1 : 0;
        if (calm == CALM || without == 4) on = 0;
    }
    next = on;
    if (on && ++since >= (blinking > 6 ? SWITCH_BLINKING : SWITCH)) {
        next = 2;
        since = 0;
    }
    skip_pending = on;                  // One finished picture may wait then, not two: each is shown twice as long
    skip_extra = on ? next * 4 : skipped_set;
    skip_times[DMEM(0xC00 + queue) >> 17 & 3] = 1 + next;
    KEEP_COUNT(115, load);
    COUNT(116, on);
}

void skip_render(uint32_t queue) {
    const uint32_t start = ticks();
    math_prepare(queue);
    handed = began = ticks();
    prepare = handed - start;
}
