/* This code lies in the upper 4 MB, because the image has no room for it. The Makefile has it
   loaded lower, where a machine with 4 MB has memory too. See src/upper.S */
PHDRS
{
    upper PT_LOAD;
}
SECTIONS
{
    .upper 0x80750000 : AT(0x80240000)
    {
        KEEP(*(upper.setup))
        KEEP(*(upper.changes))
        LONG(0)
        /* The core's busiest code should not share lines of the instruction cache with this */
        . = ALIGN(16);
        . = . + UPPER_SHIFT;
        KEEP(*(upper.*))
        . = ALIGN(16);
        __upper_end = .;
    } :upper
}
ASSERT(SIZEOF(.upper) <= 0x20000, "The code for the upper memory is too big")
