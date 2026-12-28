/* Keep offset_timers after the hot paths without moving the rest of .text. */
SECTIONS {
    .apu_timers : ALIGN(256) { *(.apu_timers) }
    /* Between here and the data are about 1300 free bytes, behind the data are none. */
    .lab_low : { *(.lab_low) }
    fast_sites : ALIGN(4) { __start_fast_sites = .; KEEP(*(fast_sites)) __stop_fast_sites = .; }
    .code_end : { *(.code_end) }
}
INSERT AFTER .text;

/* Not in .sdata: the linker would address it with gp there, and the core uses gp for something else. */
SECTIONS { .lab_once : { *(.lab_once) } } INSERT AFTER .data;
