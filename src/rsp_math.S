/*
    Part of n64-snes, a fork of sodium64. GNU GPL version 3 or later.

    The renderer for frames with color math on layers. It marks the pixels that take
    part, and rsp_combine.S calculates them afterwards. Labels lie where rsp_main.S has
    them, because both load the same parts for backgrounds and Mode 7.
*/

#define MATH
#include "rsp_main.S"
