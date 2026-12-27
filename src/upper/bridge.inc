/*
    Part of n64-snes, a fork of sodium64. GNU GPL version 3 or later.

    For assembly code in the upper memory: changes to the core, and calls of C code. See src/upper.S
*/

// The instructions behind this replace those at a place in the core
.macro CHANGE place, count
    .pushsection upper.changes, "aw", @progbits
    .word \place, 9f, \count
    .popsection
9:
.endm

.macro CALL name // Arguments in t0 and t1. Keeps all other registers but $1 and t2
    lui $1, %hi(call_function)
    lui t2, %hi(\name)
    addiu t2, t2, %lo(\name)
    j call
    sw t2, %lo(call_function)($1)
.endm
