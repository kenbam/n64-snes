/*
    Part of n64-snes, a fork of sodium64. GNU GPL version 3 or later.

    The renderer with a background part for modes 5 and 6. Only that part, the 1000
    bytes from draw_bg on, is loaded, over the one of rsp_main.S.
*/

#define HIRES
#include "rsp_main.S"
