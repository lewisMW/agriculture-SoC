/*
 * openframe_xip2k.ld -- openframe_xip.ld for a chip whose expansion memories are 2 kbyte each (config.tcl's
 * of_expram_2k 1): code, constants and the initial values of data read from the flash through the flash read block
 * (flash address A = bus address 0x70000000 + A; the image from 0x2010, behind mkflashimg.py --xip's header), data,
 * bss and the code that is to run fast (section .ramfunc, below) in expansion RAM L (0x80000000, 2 kbyte), the
 * stack in expansion RAM H (0x90000000, 2 kbyte). Everything else as openframe_xip.ld: who starts it, NO
 * INTERRUPTS, no heap.
 *
 * Code read from the flash is slow (about 64 clock cycles a word in sequence, about 130 after a jump); a function
 * in .ramfunc runs from expansion RAM at the speed of the instruction memory once the program has copied it there
 * (the startup code does not: see .ramfunc below; ../sw/README.md).
 *
 * On a chip with 512 byte expansion memories use openframe_xip.ld (each region repeats its 512 bytes, so a
 * program linked here works there only while its data, bss and .ramfunc end below 0x80000200 and its stack stays
 * above 0x90000600). A program linked with openframe_xip.ld runs unchanged on both chips.
 *
 * Use: LINKER_SCRIPT=<this file> (sim/run_gl_sim.sh: XIP_TEST=<program> with OF_LD=<this file>).
 */
MEMORY
{
    FLASH (rx)  : ORIGIN = 0x70002010, LENGTH = 0xDFF0   /* the flash from 0x2010 to 64 kbyte, through the read block */
    RAM   (rwx) : ORIGIN = 0x80000000, LENGTH = 0x800    /* expansion RAM L, 2 kbyte: data, bss, .ramfunc */
    STK   (rw)  : ORIGIN = 0x90000000, LENGTH = 0x800    /* expansion RAM H, 2 kbyte: the stack */
}
/* a program written for this script can ask for it (and for the expansion RAMs, as openframe_expram.ld's do) */
__of_xip_ld = 1;
__of_expram_ld = 1;
/* and for 2 kbyte expansion memories */
__of_expram2k_ld = 1;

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

    /* code to be run from expansion RAM: functions put in section .ramfunc (e.g.
     * __attribute__((section(".ramfunc"), noinline))), linked to run at their place in expansion RAM L and stored
     * after the initialised data. NOT copied by the startup code: the program copies __ramfunc_load__ ..
     * + (__ramfunc_end__ - __ramfunc_start__) to __ramfunc_start__ (whole words) before it calls one. */
    .ramfunc : AT (__etext + (__data_end__ - __data_start__))
    {
        . = ALIGN(4);
        __ramfunc_start__ = .;
        *(.ramfunc*)
        . = ALIGN(4);
        __ramfunc_end__ = .;
    } > RAM
    __ramfunc_load__ = LOADADDR(.ramfunc);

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

    ASSERT(__etext + (__data_end__ - __data_start__) + (__ramfunc_end__ - __ramfunc_start__) <= ORIGIN(FLASH) + LENGTH(FLASH),
           "the program (code, constants and initialised data) does not fit the flash region of this script")
    ASSERT(__end__ <= ORIGIN(RAM) + LENGTH(RAM), "data, bss and .ramfunc do not fit expansion RAM L (2 kbyte)")
}
