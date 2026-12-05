/* memtest.c -- RAM test through the bus, for simulation: word, halfword and
 * byte writes and reads over the RAM above the program (0x2000_0800 up to the
 * end of the RAM: blocks 1-3, or block 1 in the two-block build), a store
 * followed at once by a load of the same and of another address (the RAM
 * controller's write-then-read case), and the bytes of a word written one by
 * one. Prints "MEMTEST PASS" or "MEMTEST FAIL <addr> <got> <expected>". */
#include "opensoc.h"

#ifndef RAM_END
#define RAM_END 0x20002000u
#endif
#define LO 0x20000800u

static void fail(uint32_t a, uint32_t got, uint32_t exp) {
    uart_puts("MEMTEST FAIL ");
    uart_puthex(a, 8); uart_putc(' ');
    uart_puthex(got, 8); uart_putc(' ');
    uart_puthex(exp, 8); uart_puts("\r\n");
    for (;;) ;
}

static uint32_t pat(uint32_t a) { return (a * 0x9E3779B1u) ^ (a >> 7); }

int main(void) {
    uint32_t end = RAM_END;
    uart_puts("memtest\r\n");
    /* words: write all, read all */
    for (uint32_t a = LO; a < end; a += 4) REG32(a) = pat(a);
    for (uint32_t a = LO; a < end; a += 4) if (REG32(a) != pat(a)) fail(a, REG32(a), pat(a));
    /* halfwords and bytes into words, read back as words */
    for (uint32_t a = LO; a < LO + 256; a += 4) {
        *(volatile uint16_t *)(a + 2) = 0xBEEF;
        *(volatile uint8_t *)(a + 0) = 0x11;
        *(volatile uint8_t *)(a + 1) = 0x22;
        uint32_t exp = 0xBEEF2211u;
        if (REG32(a) != exp) fail(a, REG32(a), exp);
        if (*(volatile uint8_t *)(a + 3) != 0xBE) fail(a + 3, *(volatile uint8_t *)(a + 3), 0xBE);
        if (*(volatile uint16_t *)(a + 0) != 0x2211) fail(a, *(volatile uint16_t *)(a + 0), 0x2211);
    }
    /* store then load at once: same address, and the next block's address */
    for (uint32_t a = LO; a + 0x800 < end; a += 0x104) {
        volatile uint32_t *p = (volatile uint32_t *)a;
        volatile uint32_t *q = (volatile uint32_t *)(a + 0x800);
        uint32_t qv = *q;
        *p = a ^ 0x5A5A5A5Au;
        uint32_t v1 = *p;
        *p = ~a;
        uint32_t v2 = *q;
        if (v1 != (a ^ 0x5A5A5A5Au)) fail(a, v1, a ^ 0x5A5A5A5Au);
        if (v2 != qv) fail(a + 0x800, v2, qv);
        if (*p != ~a) fail(a, *p, ~a);
    }
    uart_puts("MEMTEST PASS\r\n");
    while (UART_CSR & 2u) ;
    for (;;) ;
}
