/* Keep the executable, initialized data and BSS clear of the Mode 7 arrays. */
/* Only the lower half of the addresses: the upper one differs between symbols from code and from here. */
ASSERT((ABSOLUTE(__data_start) & 0x1FFFFFFF) == 0x10000, "The code reaches into the data")
/* The start code of a lab build (lab_once) may reach into the arrays, it is done and cleared before their first use. */
ASSERT(((DEFINED(lab_once) ? ABSOLUTE(lab_once) : ABSOLUTE(__bss_end)) & 0x1FFFFFFF) <= (ABSOLUTE(m7_rows_start) & 0x1FFFFFFF), "Image overlaps fixed Mode 7 row records")
ASSERT((ABSOLUTE(__bss_end) & 0x1FFFFFFF) <= (ABSOLUTE(m7_rows_end) & 0x1FFFFFFF), "The start code of the lab build does not fit into the Mode 7 arrays")
ASSERT((ABSOLUTE(m7_rows_end) & 0x1FFFFFFF) <= (ABSOLUTE(m7_rows_limit) & 0x1FFFFFFF), "The Mode 7 arrays overlap the colors of the frame")

/* HDMA indexed bases use a shared signed HI16 relocation. Fail closed
   if future layouts split a byte/word field group across that bank. */
ASSERT(((ABSOLUTE(hdma_mode_link) + 0x8000) & 0xFFFF0000) == ((ABSOLUTE(hdma_port_link) + 0x8000) & 0xFFFF0000), "HDMA byte ports split HI16 bank")
ASSERT(((ABSOLUTE(hdma_mode_link) + 0x8000) & 0xFFFF0000) == ((ABSOLUTE(hdma_line_link) + 0x8000) & 0xFFFF0000), "HDMA line counters split HI16 bank")
ASSERT(((ABSOLUTE(hdma_indirect_link) + 0x8000) & 0xFFFF0000) == ((ABSOLUTE(hdma_indirect_link) + 2 + 0x8000) & 0xFFFF0000), "HDMA DAS fields split HI16 bank")
ASSERT(((ABSOLUTE(hdma_indirect_link) + 0x8000) & 0xFFFF0000) == ((ABSOLUTE(hdma_direct_link) + 0x8000) & 0xFFFF0000), "HDMA word pointers split HI16 bank")
ASSERT(((ABSOLUTE(hdma_indirect_link) + 0x8000) & 0xFFFF0000) == ((ABSOLUTE(hdma_direct_link) + 2 + 0x8000) & 0xFFFF0000), "HDMA direct index split HI16 bank")
