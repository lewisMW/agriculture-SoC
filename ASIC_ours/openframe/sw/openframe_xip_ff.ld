/*
 * openframe_xip_ff.ld -- openframe_xip.ld for a chip on which no pre-hardened memory block works: the program
 * runs straight from the board's flash (code and constants at 0x70002010, flash address 0x2010, through the flash
 * read block), and its data, bss and stack are all in the flip-flop part of the data memory, its top 256 bytes
 * (0x30000300 to 0x300003FF: there with the memory wrapper's OF_HARDEN_DMEM_FF at 256 or more,
 * ../rtl/sl_sram_dffram.v). Data and bss from the bottom of that window, the stack down from its top; STACK is
 * what is kept free for the stack, and the link fails if data and bss leave less.
 * The boot ROM's own stack is in the same 256 bytes (its top 108): the ROM has finished with it when it starts
 * the program. Nothing is in the instruction memory, the DFFRAM part of the data memory or the expansion RAMs.
 *
 * Use and limits as openframe_xip.ld (no interrupts; LINKER_SCRIPT=<this file>; sim/run_gl_sim.sh: XIP_LD=<this
 * file> with XIP_TEST, OF_LD=<this file> with FLASH=xip).
 */
MEMORY
{
    FLASH (rx)  : ORIGIN = 0x70002010, LENGTH = 0xDFF0   /* the flash from 0x2010 to 64 kbyte, through the read block */
    RAM   (rwx) : ORIGIN = 0x30000300, LENGTH = 0x100    /* the data memory's top 256 bytes: flip-flops */
}
STACK = 0xA0;
/* a program written for the expansion-RAM scripts refers to this symbol; here it only says "not the DFFRAM blocks" */
__of_xip_ld = 1;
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

    __StackTop   = ORIGIN(RAM) + LENGTH(RAM);
    __StackLimit = __StackTop - STACK;
    __HeapBase   = __end__;
    __HeapLimit  = __StackLimit;
    PROVIDE(__stack = __StackTop);

    ASSERT(__etext + (__data_end__ - __data_start__) <= ORIGIN(FLASH) + LENGTH(FLASH),
           "the program (code, constants and initialised data) does not fit the flash region of this script")
    ASSERT(__end__ <= __StackLimit, "data and bss leave less than STACK bytes of the data memory's flip-flop window for the stack")
}
