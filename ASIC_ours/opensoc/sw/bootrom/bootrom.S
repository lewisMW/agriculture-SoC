/*
 * bootrom.S -- the boot ROM of the open SoC (opensoc), at 0x0000_0000.
 *
 * 1. Set up the UART (115200 baud from the board's 10 MHz clock) and print
 *    a banner.
 * 2. Turn the board's LED on (GPIO bit 22).
 * 3. Try the board's SPI flash: wake it from deep power-down (ABh), read a
 *    16-byte header and a program with the plain read command (03h) from
 *    flash address 0, copy the program to RAM at 0x2000_0000, check the
 *    header's magic word and the program's checksum, and jump to
 *    0x2000_0000. Header (little-endian words):
 *      +0  magic      0x434F534F ("OSOC")
 *      +4  length     program length in bytes: 4 .. RAM_MAX, a multiple of 4
 *      +8  checksum   sum of the program's 32-bit words, modulo 2^32
 *      +12 reserved   0
 *    then the program itself (sw/bootrom/mkflashimg.py makes such an image).
 * 4. Without a valid image (no flash, erased flash, a flash still busy or
 *    asleep, bad header, bad checksum) print why, and try again: three
 *    attempts in all, about 20 ms apart (a fixed count: the ROM cannot loop
 *    for ever here). After the third, print "waiting for debugger" and wait
 *    in a loop for the debugger.
 *
 * RAM_MAX is the RAM size of the build: 8192 (four DFFRAM blocks), or 4096
 * when assembled with -DRAM_MAX_BYTES=4096 for the OPENSOC_RAM_2BLK build
 * (the Makefile makes both images; the ROM module holds both and the define
 * picks one).
 *
 * Traps go to 0x0000_0004 (mtvec at reset): print "trap" and wait for the
 * debugger as well.
 *
 * The ROM uses no RAM and no stack (the program goes wherever RAM is): the
 * subroutines are leaves or keep their return address in a register, as
 * noted on each.
 */

    .equ UART_BASE,  0x40000000
    .equ GPIO_BASE,  0x40002000
    .equ SPI_BASE,   0x40003000
    .equ RAM_BASE,   0x20000000
#ifndef RAM_MAX_BYTES
#define RAM_MAX_BYTES 8192
#endif
    .equ RAM_MAX,    RAM_MAX_BYTES  /* the RAM of this build */

    /* uart_mini and spi_mini (libfpga) register offsets */
    .equ R_CSR,   0
    .equ R_DIV,   4
    .equ R_FSTAT, 8
    .equ R_TX,    12
    .equ R_RX,    16
    .equ FSTAT_TXFULL_BIT,  8
    .equ FSTAT_RXEMPTY_BIT, 25
    .equ UART_CSR_BUSY_BIT, 1
    /* UART divider: 10 MHz / (8 x 10.875) = 114943 baud (-0.2 %); int << 4 | frac */
    .equ UART_DIV_VAL, (10 << 4) | 14
    /* SPI CSR: read_en (bit 4), chip select under software control (csauto,
       bit 9, clear), cs (bit 8) = the CSB level; mode 0 */
    .equ SPI_CSR_DESEL, (1 << 4) | (1 << 8)
    .equ SPI_CSR_SEL,   (1 << 4)

    .equ GPIO_OUT, 0
    .equ GPIO_OE,  4
    .equ LED_MASK, (1 << 22)

    .equ FLASH_MAGIC, 0x434F534F
    .equ FLASH_TRIES, 3
    .equ FLASH_WAIT,  100000    /* loops of 2+ cycles: 20 ms or more at 10 MHz */

    .section .text.vectors, "ax"
    .option push
    .option norvc               /* two 4-byte jumps: reset at 0x0, trap at 0x4 */
    .globl _reset
_reset:
    j       _start
_trap_entry:
    j       _trap
    .option pop

    .text
_start:
    li      s0, UART_BASE
    li      s1, SPI_BASE

    /* UART: divider, then enable */
    li      t0, UART_DIV_VAL
    sw      t0, R_DIV(s0)
    li      t0, 1
    sw      t0, R_CSR(s0)

    la      a0, msg_banner
    jal     ra, puts

    /* LED on */
    li      t0, GPIO_BASE
    lw      t1, GPIO_OUT(t0)
    li      t2, LED_MASK
    or      t1, t1, t2
    sw      t1, GPIO_OUT(t0)
    lw      t1, GPIO_OE(t0)
    or      t1, t1, t2
    sw      t1, GPIO_OE(t0)

    /* ---- flash ---------------------------------------------------------- */
    /* Up to FLASH_TRIES attempts, FLASH_WAIT apart: a flash that is still busy
       with the last page or sector written to it (FLASH_PROG released early),
       or one left in deep power-down, answers nothing to a read, and one read
       can go wrong; each looks like a bad image once. */
    li      s6, FLASH_TRIES
flash_try:
    li      t0, SPI_CSR_DESEL   /* software chip select, deselected */
    sw      t0, R_CSR(s1)
    li      t0, SPI_CSR_SEL     /* release from deep power-down (ABh), a no-op otherwise */
    sw      t0, R_CSR(s1)
    li      a0, 0xAB
    jal     ra, spi_xfer
    li      t0, SPI_CSR_DESEL
    sw      t0, R_CSR(s1)
    li      t0, 100             /* tRES1, 3 us at most: 100 loops of 2+ cycles */
1:  addi    t0, t0, -1
    bnez    t0, 1b
    li      t0, SPI_CSR_SEL     /* select */
    sw      t0, R_CSR(s1)
    li      a0, 0x03            /* read from address 0 */
    jal     ra, spi_xfer
    li      a0, 0
    jal     ra, spi_xfer
    li      a0, 0
    jal     ra, spi_xfer
    li      a0, 0
    jal     ra, spi_xfer

    jal     ra, spi_word        /* magic */
    li      t0, FLASH_MAGIC
    la      a1, msg_noimage
    bne     a0, t0, flash_fail
    jal     ra, spi_word        /* length */
    mv      s3, a0
    jal     ra, spi_word        /* checksum */
    mv      s5, a0
    jal     ra, spi_word        /* reserved */

    la      a1, msg_badlen      /* 4 <= length <= RAM_MAX, multiple of 4 */
    andi    t0, s3, 3
    bnez    t0, flash_fail
    beqz    s3, flash_fail
    li      t0, RAM_MAX
    bltu    t0, s3, flash_fail

    li      s2, RAM_BASE        /* copy: s2 destination, s3 bytes left, s4 sum */
    li      s4, 0
copy_loop:
    jal     ra, spi_word
    sw      a0, 0(s2)
    add     s4, s4, a0
    addi    s2, s2, 4
    addi    s3, s3, -4
    bnez    s3, copy_loop

    li      t0, SPI_CSR_DESEL
    sw      t0, R_CSR(s1)
    la      a1, msg_badsum
    bne     s4, s5, flash_fail_desel

    la      a0, msg_boot
    jal     ra, puts
    jal     ra, uart_drain
    fence.i
    li      t0, RAM_BASE
    jr      t0

flash_fail:                     /* a1: the reason */
    li      t0, SPI_CSR_DESEL
    sw      t0, R_CSR(s1)
flash_fail_desel:
    la      a0, msg_flash
    jal     ra, puts
    mv      a0, a1
    jal     ra, puts
    addi    s6, s6, -1          /* another try, after FLASH_WAIT */
    beqz    s6, debug_wait
    li      t0, FLASH_WAIT
1:  addi    t0, t0, -1
    bnez    t0, 1b
    j       flash_try
debug_wait:
    la      a0, msg_wait
    jal     ra, puts
wait_loop:
    j       wait_loop

_trap:
    li      s0, UART_BASE
    li      t0, UART_DIV_VAL
    sw      t0, R_DIV(s0)
    li      t0, 1
    sw      t0, R_CSR(s0)
    la      a0, msg_trap
    jal     ra, puts
    j       debug_wait

/* ---- subroutines -------------------------------------------------------- */

/* putc: send a0 (a byte) on the UART at s0. Leaf; uses t0. */
putc:
    lw      t0, R_FSTAT(s0)
    srli    t0, t0, FSTAT_TXFULL_BIT
    andi    t0, t0, 1
    bnez    t0, putc
    sw      a0, R_TX(s0)
    ret

/* puts: send the zero-terminated string at a0. Calls putc; keeps ra in t2,
   uses t1. */
puts:
    mv      t2, ra
    mv      t1, a0
1:
    lbu     a0, 0(t1)
    beqz    a0, 2f
    jal     ra, putc
    addi    t1, t1, 1
    j       1b
2:
    mv      ra, t2
    ret

/* uart_drain: wait until the UART has sent everything. Leaf; uses t0. */
uart_drain:
    lw      t0, R_CSR(s0)
    srli    t0, t0, UART_CSR_BUSY_BIT
    andi    t0, t0, 1
    bnez    t0, uart_drain
    ret

/* spi_xfer: send the byte a0 on the SPI controller at s1 and return the byte
   received meanwhile in a0. Leaf; uses t0. */
spi_xfer:
    sw      a0, R_TX(s1)
1:
    lw      t0, R_FSTAT(s1)
    srli    t0, t0, FSTAT_RXEMPTY_BIT
    andi    t0, t0, 1
    bnez    t0, 1b
    lw      a0, R_RX(s1)
    andi    a0, a0, 0xff
    ret

/* spi_word: read four bytes from the flash, the first the least significant,
   and return them as a word in a0. Calls spi_xfer; keeps ra in t4, uses t3
   and t5. */
spi_word:
    mv      t4, ra
    li      t3, 0
    li      t5, 0
1:
    li      a0, 0
    jal     ra, spi_xfer
    sll     a0, a0, t5
    or      t3, t3, a0
    addi    t5, t5, 8
    li      a0, 32
    bne     t5, a0, 1b
    mv      a0, t3
    mv      ra, t4
    ret

    .section .rodata
msg_banner:   .asciz "\r\nopensoc boot rom\r\n"
msg_flash:    .asciz "flash: "
msg_noimage:  .asciz "no image\r\n"
msg_badlen:   .asciz "bad length\r\n"
msg_badsum:   .asciz "bad checksum\r\n"
msg_boot:     .asciz "flash: booting\r\n"
msg_wait:     .asciz "waiting for debugger\r\n"
msg_trap:     .asciz "\r\ntrap\r\n"
