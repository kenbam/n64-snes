/*
    Part of n64-snes, a fork of sodium64. GNU GPL version 3 or later.

    The renderer with a last step that makes the main screen black inside or outside
    of the color window. Only the 1000 bytes from draw_bg on are loaded, over the
    ones of rsp_main.S, by a token behind the last layer.
*/

#define BLACK
#include "rsp_main.S"
