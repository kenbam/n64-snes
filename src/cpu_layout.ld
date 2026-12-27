/* Keep offset_timers after the hot paths without moving the rest of .text. */
SECTIONS {
    .apu_timers : ALIGN(256) { *(.apu_timers) }
}
INSERT AFTER .text;
