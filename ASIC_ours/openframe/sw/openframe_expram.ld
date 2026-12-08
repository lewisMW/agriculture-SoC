/*
 * openframe_expram.ld -- openframe.ld for a chip whose data memory does not work: the program's data and bss in
 * expansion RAM L (0x80000000, 512 bytes), its stack in expansion RAM H (0x90000000, 512 bytes, growing down from
 * its top), and its code, constants and initialised data in the instruction memory's lower block only
 * (0x000-0x7FF, 2 kbyte), so that it runs with the upper block dead as well.
 *
 * The boot ROM cannot start such a program on such a chip (the ROM's own stack is in the data memory): a debug
 * probe starts it, without the ROM (../BOARD.md, "A chip whose memories do not work"; ./README.md): load the image at
 * 0, write 0 to REMAP (0x4001F000), set SP and PC from the image's first two words, resume.
 *
 * Use: LINKER_SCRIPT=<this file> in the test program's make variables (sim/run_gl_sim.sh: OF_LD=<this file>).
 * Same startup code and C library as openframe.ld; there is no heap.
 */
MEMORY
{
    FLASH (rx)  : ORIGIN = 0x00000000, LENGTH = 0x800    /* the instruction memory's lower block, at 0 once REMAP is cleared */
    RAM   (rwx) : ORIGIN = 0x80000000, LENGTH = 0x200    /* expansion RAM L: data and bss */
    STK   (rw)  : ORIGIN = 0x90000000, LENGTH = 0x200    /* expansion RAM H: the stack */
}
/* a program written for this script can ask for it: it refers to this symbol, so linking it with another script fails */
__of_expram_ld = 1;

/* the C library's system-call stubs (_exit, _sbrk, ...) come from libnosys */
GROUP(libgcc.a libc.a libm.a libnosys.a)

ENTRY(Reset_Handler)

SECTIONS
{
    .text :
    {
        KEEP(*(.isr_vector))
        *(.text*)
        KEEP(*(.init))
        KEEP(*(.fini))
        *crtbegin.o(.ctors)
        *crtbegin?.o(.ctors)
        *(EXCLUDE_FILE(*crtend?.o *crtend.o) .ctors)
        *(SORT(.ctors.*))
        *(.ctors)
        *crtbegin.o(.dtors)
        *crtbegin?.o(.dtors)
        *(EXCLUDE_FILE(*crtend?.o *crtend.o) .dtors)
        *(SORT(.dtors.*))
        *(.dtors)
        *(.rodata*)
        KEEP(*(.eh_frame*))
    } > FLASH

    .ARM.extab : { *(.ARM.extab* .gnu.linkonce.armextab.*) } > FLASH
    __exidx_start = .;
    .ARM.exidx : { *(.ARM.exidx* .gnu.linkonce.armexidx.*) } > FLASH
    __exidx_end = .;

    . = ALIGN(4);
    __etext = .;

    .data : AT (__etext)
    {
        __data_start__ = .;
        *(vtable)
        *(.data*)
        . = ALIGN(4);
        PROVIDE_HIDDEN (__preinit_array_start = .);
        KEEP(*(.preinit_array))
        PROVIDE_HIDDEN (__preinit_array_end = .);
        . = ALIGN(4);
        PROVIDE_HIDDEN (__init_array_start = .);
        KEEP(*(SORT(.init_array.*)))
        KEEP(*(.init_array))
        PROVIDE_HIDDEN (__init_array_end = .);
        . = ALIGN(4);
        PROVIDE_HIDDEN (__fini_array_start = .);
        KEEP(*(SORT(.fini_array.*)))
        KEEP(*(.fini_array))
        PROVIDE_HIDDEN (__fini_array_end = .);
        KEEP(*(.jcr*))
        . = ALIGN(4);
        __data_end__ = .;
    } > RAM

    .bss :
    {
        . = ALIGN(4);
        __bss_start__ = .;
        *(.bss*)
        *(COMMON)
        . = ALIGN(4);
        __bss_end__ = .;
    } > RAM

    __end__ = .;
    PROVIDE(end = .);

    /* the startup file's space reservations: not wanted (see above) */
    /DISCARD/ : { *(.stack*) *(.heap*) }

    __StackTop   = ORIGIN(STK) + LENGTH(STK);
    __StackLimit = ORIGIN(STK);
    __HeapBase   = __end__;
    __HeapLimit  = ORIGIN(RAM) + LENGTH(RAM);
    PROVIDE(__stack = __StackTop);

    ASSERT(__etext + (__data_end__ - __data_start__) <= ORIGIN(FLASH) + LENGTH(FLASH),
           "the program (code, constants and initialised data) does not fit the instruction memory's lower 2 kbyte")
    ASSERT(__end__ <= ORIGIN(RAM) + LENGTH(RAM), "data and bss do not fit expansion RAM L (512 bytes)")
}
