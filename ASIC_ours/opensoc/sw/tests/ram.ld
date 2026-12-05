/* ram.ld -- test programs run from RAM at 0x2000_0000, entirely inside the
   first DFFRAM block: code and data up to 0x2000_0700, the stack below
   0x2000_0800. The RAM above 0x2000_0800 (blocks 1-3, or block 1 in the
   two-block build) is left to the tests. */
OUTPUT_ARCH(riscv)
ENTRY(_start)
MEMORY { RAM (rwx) : ORIGIN = 0x20000000, LENGTH = 0x700 }
SECTIONS
{
    .text : { KEEP(*(.text.start)) *(.text .text.*) *(.rodata .rodata.* .srodata .srodata.*) } > RAM
    .data : { *(.data .data.* .sdata .sdata.*) . = ALIGN(4); } > RAM
    .bss (NOLOAD) : { __bss_start = .; *(.bss .bss.* .sbss .sbss.* COMMON) . = ALIGN(4); __bss_end = .; } > RAM
    __stack_top = 0x20000800;
    /DISCARD/ : { *(.comment .riscv.attributes) }
}
