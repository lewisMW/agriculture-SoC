/*
 * openframe_ffram.ld -- openframe.ld for a program that must not depend on a DFFRAM block, on a chip built with
 * the memory wrapper's flip-flop windows (../rtl/sl_sram_dffram.v: OF_HARDEN_IMEM_FF 2048 or 4096 and
 * OF_HARDEN_DMEM_FF 512 or 1024): its code, constants and initialised data in the instruction memory's lower
 * 2 kbyte (0x000-0x7FF), and its data, bss and stack in the upper 512 bytes of the data memory
 * (0x30000200-0x300003FF), the stack growing down from the top. All of that is flip-flops, and so is the boot
 * ROM's own stack (the top of the data memory): the ROM copies such a program from the flash, checks it and starts
 * it, and the program runs, with every DFFRAM block of the chip dead. (The ROM reads word 0 of the data memory once,
 * for the host's skip word; a dead block there reads as "no skip word" and the ROM goes on to the flash.)
 *
 * On a chip whose instruction and data memories are all flip-flops (4096 and 1024) openframe.ld is as safe and
 * leaves more room; this script still runs there.
 *
 * Use: LINKER_SCRIPT=<this file> in the test program's make variables (sim/run_gl_sim.sh: OF_LD=<this file>).
 * Same startup code and C library as openframe.ld; there is no heap to speak of. STACK is what is kept free for
 * the stack: the link fails if data and bss leave less of the 512 bytes. sim/of_mem_harden_mon.sv prints how far
 * down a program's stack came in a simulation of the chip's RTL (the data memory's written words, as ranges).
 */
MEMORY
{
    FLASH (rx)  : ORIGIN = 0x00000000, LENGTH = 0x800    /* the instruction memory's lower half, at 0 once REMAP is cleared */
    RAM   (rwx) : ORIGIN = 0x30000200, LENGTH = 0x200    /* the data memory's upper half */
}
STACK = 0x100;
/* a program written for this script can ask for it: it refers to this symbol, so linking it with another script fails */
__of_ffram_ld = 1;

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

    __StackTop   = ORIGIN(RAM) + LENGTH(RAM);
    __StackLimit = __StackTop - STACK;
    __HeapBase   = __end__;
    __HeapLimit  = __StackLimit;
    PROVIDE(__stack = __StackTop);

    ASSERT(__etext + (__data_end__ - __data_start__) <= ORIGIN(FLASH) + LENGTH(FLASH),
           "the program (code, constants and initialised data) does not fit the instruction memory's lower 2 kbyte")
    ASSERT(__StackLimit >= __end__, "data and bss leave too little of the data memory's upper 512 bytes for the stack")
}
