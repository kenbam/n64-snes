/* Keep the executable, initialized data and BSS clear of the Mode 7 arrays. */
ASSERT(__bss_end <= m7_rows_start, "Image overlaps fixed Mode 7 row records")
ASSERT(m7_rows_end <= m7_rows_limit, "The Mode 7 arrays overlap the colors of the frame")
