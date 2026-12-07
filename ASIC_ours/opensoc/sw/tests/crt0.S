/* crt0.S -- start of a test program loaded into RAM by the boot ROM
   (entry at 0x2000_0000). The ROM has already set up the UART. */
    .section .text.start, "ax"
    .globl _start
_start:
    la      sp, __stack_top
    la      a0, __bss_start
    la      a1, __bss_end
1:  bgeu    a0, a1, 2f
    sw      zero, 0(a0)
    addi    a0, a0, 4
    j       1b
2:  call    main
3:  j       3b
