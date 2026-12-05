/* bootrom.ld -- the boot ROM: 4 kbyte window at 0x0000_0000, code and
   constants only (the ROM uses no RAM). The table implemented in the ROM
   module is as long as the image, rounded up (mkrom.py). */
OUTPUT_ARCH(riscv)
ENTRY(_reset)
MEMORY
{
    ROM (rx) : ORIGIN = 0x00000000, LENGTH = 4K
}
SECTIONS
{
    .text : {
        KEEP(*(.text.vectors))
        *(.text .text.*)
        *(.rodata .rodata.*)
        . = ALIGN(4);
    } > ROM
    /DISCARD/ : { *(.data .data.* .bss .bss.* .sdata .sbss .comment .riscv.attributes) }
}
