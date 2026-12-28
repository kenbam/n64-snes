/*
    Part of n64-snes, a fork of sodium64. GNU GPL version 3 or later.

    Connects src/mosaic/mode7.c, in the upper memory. See src/upper.S
*/

#include "../defines.h"
#include "../upper/bridge.inc"

.section upper.mosaic, "awx", @progbits
.set noreorder
.set noat

    CHANGE hook_mosaic, 1
    jal mosaic_upper

.align 5
mosaic_upper: // t5: queue, t9: end of the last section. Changes t0 to t2
    move t0, t5
    move t1, t9
    CALL mosaic_mode7
