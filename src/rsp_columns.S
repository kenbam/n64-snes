/*
    Part of n64-snes, a fork of sodium64. GNU GPL version 3 or later.

    The renderer with a background part that draws a layer in runs of columns, each
    with its own scroll position. Only that part, the 1000 bytes from draw_bg on, is
    loaded, over the one of rsp_main.S. See columns.S.
*/

#define COLUMNS
#include "rsp_main.S"
