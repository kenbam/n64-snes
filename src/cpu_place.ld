/* These instruction cache lines are little used, see try_dp_poll in cpu_control.S. */
ASSERT((try_dp_poll & 0x3FFF) == 0x3700, "try_dp_poll lies in busy instruction cache lines")
