/*
 * openframe_xip.ld -- for a program that runs straight from the board's flash (execute in place), on a chip whose
 * instruction memory does not work, or for a program larger than that memory. Code, constants and the initial
 * values of data are read from the flash through the flash read block (rtl/of_xip_flash.v, the chip's
 * OF_HARDEN_XIP): flash address A is bus address 0x70000000 + A. The program's image stands in the flash from
 * 0x2010, behind a 16-byte header at 0x2000 (mkflashimg.py --xip; the ordinary image for the instruction memory
 * keeps the flash's first 8 kbyte). Data and bss are in expansion RAM L (0x80000000, 512 bytes), the stack in
 * expansion RAM H (0x90000000, 512 bytes), as in openframe_expram.ld: nothing is in the instruction memory or
 * the data memory.
 *
 * Who starts it: the boot ROM, where it would otherwise stop (no program it can start from the instruction
 * memory: sw/bootrom/of_boot.c), or a debug probe (../BOARD.md). Either way the processor's vectors stay the boot
 * ROM's (address 0 is the ROM), so SUCH A PROGRAM USES NO INTERRUPTS: it polls. The image's own vector table is
 * there for its first two words only, the stack pointer and the entry.
 *
 * Use: LINKER_SCRIPT=<this file> (sim/run_gl_sim.sh: XIP_TEST=<program>, or FLASH=xip). Same startup code and C
 * library as openframe.ld; there is no heap. Code is slow: a word from the flash takes about 64 clock cycles in
 * sequence and about 130 after a jump.
 */
MEMORY
{
    FLASH (rx)  : ORIGIN = 0x70002010, LENGTH = 0xDFF0   /* the flash from 0x2010 to 64 kbyte, through the read block */
    RAM   (rwx) : ORIGIN = 0x80000000, LENGTH = 0x200    /* expansion RAM L: data and bss */
    STK   (rw)  : ORIGIN = 0x90000000, LENGTH = 0x200    /* expansion RAM H: the stack */
}
/* a program written for this script can ask for it (and for the expansion RAMs, as openframe_expram.ld's do) */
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

    __StackTop   = ORIGIN(STK) + LENGTH(STK);
    __StackLimit = ORIGIN(STK);
    __HeapBase   = __end__;
    __HeapLimit  = ORIGIN(RAM) + LENGTH(RAM);
    PROVIDE(__stack = __StackTop);

    ASSERT(__etext + (__data_end__ - __data_start__) <= ORIGIN(FLASH) + LENGTH(FLASH),
           "the program (code, constants and initialised data) does not fit the flash region of this script")
    ASSERT(__end__ <= ORIGIN(RAM) + LENGTH(RAM), "data and bss do not fit expansion RAM L (512 bytes)")
}
