/* Keep the executable, initialized data and BSS clear of the Mode 7 arrays. */
ASSERT(__bss_end <= m7_rows_start, "Image overlaps fixed Mode 7 row records")
ASSERT(m7_rows_end <= m7_rows_limit, "The Mode 7 arrays overlap the colors of the frame")

/* HDMA indexed bases use a shared signed HI16 relocation. Fail closed
   if future layouts split a byte/word field group across that bank. */
ASSERT(((ABSOLUTE(hdma_mode_link) + 0x8000) & 0xFFFF0000) == ((ABSOLUTE(hdma_port_link) + 0x8000) & 0xFFFF0000), "HDMA byte ports split HI16 bank")
ASSERT(((ABSOLUTE(hdma_mode_link) + 0x8000) & 0xFFFF0000) == ((ABSOLUTE(hdma_line_link) + 0x8000) & 0xFFFF0000), "HDMA line counters split HI16 bank")
ASSERT(((ABSOLUTE(hdma_indirect_link) + 0x8000) & 0xFFFF0000) == ((ABSOLUTE(hdma_indirect_link) + 2 + 0x8000) & 0xFFFF0000), "HDMA DAS fields split HI16 bank")
ASSERT(((ABSOLUTE(hdma_indirect_link) + 0x8000) & 0xFFFF0000) == ((ABSOLUTE(hdma_direct_link) + 0x8000) & 0xFFFF0000), "HDMA word pointers split HI16 bank")
ASSERT(((ABSOLUTE(hdma_indirect_link) + 0x8000) & 0xFFFF0000) == ((ABSOLUTE(hdma_direct_link) + 2 + 0x8000) & 0xFFFF0000), "HDMA direct index split HI16 bank")
