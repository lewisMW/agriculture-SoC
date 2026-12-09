/*
 * openframe_expram2k.ld -- openframe_expram.ld for a chip whose expansion memories are 2 kbyte each (config.tcl's
 * of_expram_2k 1): the program's data, bss and any code it runs from RAM (section .ramfunc, below) in expansion
 * RAM L (0x80000000, 2 kbyte), its stack in expansion RAM H (0x90000000, 2 kbyte, growing down from its top), and
 * its code, constants and initialised data in the instruction memory's lower block only (0x000-0x7FF, 2 kbyte).
 * Everything else as openframe_expram.ld (who starts such a program, the startup code, no heap).
 *
 * On a chip with 512 byte expansion memories a program linked with this script runs only if its data, bss and
 * .ramfunc end below 0x80000200 and its stack stays above 0x90000600 (each region repeats its memory every
 * 512 bytes there): use openframe_expram.ld for such a chip. A program linked with openframe_expram.ld runs
 * unchanged on both chips.
 *
 * Use: LINKER_SCRIPT=<this file> in the test program's make variables (sim/run_gl_sim.sh: OF_LD=<this file>).
 */
MEMORY
{
    FLASH (rx)  : ORIGIN = 0x00000000, LENGTH = 0x800    /* the instruction memory's lower block, at 0 once REMAP is cleared */
    RAM   (rwx) : ORIGIN = 0x80000000, LENGTH = 0x800    /* expansion RAM L, 2 kbyte: data, bss, .ramfunc */
    STK   (rw)  : ORIGIN = 0x90000000, LENGTH = 0x800    /* expansion RAM H, 2 kbyte: the stack */
}
/* a program written for this script can ask for it: it refers to this symbol, so linking it with another script fails */
__of_expram_ld = 1;
/* and for 2 kbyte expansion memories (a program that needs them refers to this one) */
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
           "the program (code, constants and initialised data) does not fit the instruction memory's lower 2 kbyte")
    ASSERT(__end__ <= ORIGIN(RAM) + LENGTH(RAM), "data, bss and .ramfunc do not fit expansion RAM L (2 kbyte)")
}
