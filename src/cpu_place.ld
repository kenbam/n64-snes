/* These instruction cache lines are little used, see try_dp_poll in cpu_control.S. */
ASSERT((try_dp_poll & 0x3FFF) == 0x3700, "try_dp_poll lies in busy instruction cache lines")
/* So are these. In busy ones Pilotwings runs at 87.6 % of full speed instead of 89.6 %. The room ends where the SNES's
   memory begins: a file that is too big moves that. See BEFORE_RAM in the Makefile. */
ASSERT((dsp1_read_pair_dispatch & 0x1FFFFFFF) == 0x6AE3C, "dsp1_read_pair_dispatch left the gap before the SNES's memory")
ASSERT((sram & 0x1FFFFFFF) == 0x6B000, "The files before the SNES's memory don't fit into the gap any more")
