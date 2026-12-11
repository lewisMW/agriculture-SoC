#ifndef BOARD_UART_H
#define BOARD_UART_H
/*
 * board_uart.h -- printing for a program that runs on the development board on
 * its own: UART2, which the board wires to its USB serial port (transmit on
 * GPIO 6, port pin P1[5]; 38,400 baud, 8 bits, no parity).
 *
 * Why not UartStdOutInit() and UartPutc(), the SoC Labs retarget code that the
 * test programs print through? They are for a simulation with a host on the
 * host link. UartStdOutInit() sets UART2's divider for a 240 MHz clock and
 * turns the stream port's transmitter on; UartPutc() then sends each character
 * to the stream port, which is the host link, and waits while it is full. With
 * no host on the header pins no character ever leaves the stream port (it
 * still holds one of the boot ROM's): the program waits for ever in its first
 * UartPutc(), and nothing reaches UART2.
 * sim/run_board_sim.sh runs a program as the board would and shows both cases.
 *
 *   board_uart_init()    the stream port off (transmitter and receiver);
 *                        UART2's divider for BOARD_CLK_HZ and BOARD_UART_BAUD,
 *                        its transmitter on; P1[5] handed to UART2's TXD.
 *                        What the boot ROM is still sending is let out first.
 *   board_uart_putc(c)   one character. Waits while UART2's one-character
 *                        buffer is full; a UART always empties.
 *   board_uart_puts(s)   a string as it is (no newline is added)
 *   board_uart_dec(v)    unsigned decimal
 *   board_uart_hex(v)    0x and eight digits
 *   board_uart_flush()   returns when the last character has left the pin:
 *                        before a reset, or before changing the divider
 *
 * No printf and nothing from the C library but the division.
 * Header-only, as the sensing driver is: the test programs' makefile compiles
 * one source file.
 *
 * The board's clock is 10 MHz. For another clock or rate define BOARD_CLK_HZ
 * or BOARD_UART_BAUD before the include (the boot ROM's own messages stay at
 * 38,400 baud for the clock it was built for).
 *
 * The mode strap (GPIO 11; GPIO 33 on a chip with the second sensing
 * peripheral) must be high, which it is with nothing on its header pin. With the strap low GPIO 6 is a host-link pin: the program still
 * runs, and what it prints goes nowhere.
 *
 * sensing_print.h prints through this file when SENSING_PRINT_BOARD_UART is
 * defined and this file is included first. testcodes/of_logger is an example.
 */
#include <stdint.h>
#ifdef CORTEX_M0
#include "CMSDK_CM0.h"
#endif
#ifdef CORTEX_M0PLUS
#include "CMSDK_CM0plus.h"
#endif

#ifndef BOARD_CLK_HZ
#define BOARD_CLK_HZ    10000000u   /* the development board's oscillator */
#endif
#ifndef BOARD_UART_BAUD
#define BOARD_UART_BAUD 38400u      /* the rate of the boot ROM's messages */
#endif
/* system-clock cycles a bit, to the nearest: 260 */
#define BOARD_UART_DIV  ((BOARD_CLK_HZ + BOARD_UART_BAUD / 2u) / BOARD_UART_BAUD)
#if ((BOARD_CLK_HZ + BOARD_UART_BAUD / 2u) / BOARD_UART_BAUD) < 16u
#error "board_uart.h: BOARD_CLK_HZ / BOARD_UART_BAUD must be at least 16"
#endif

/* Returns when UART2 has sent all it was given: its buffer is empty, and the
 * character in its shift register has had its time (the loop is at least four
 * clock cycles a turn: twelve bit times or more). */
static inline void board_uart_flush(void)
{
    volatile uint32_t n;

    if ((CMSDK_UART2->CTRL & CMSDK_UART_CTRL_TXEN_Msk) == 0u) return;
    while (CMSDK_UART2->STATE & CMSDK_UART_STATE_TXBF_Msk) ;
    for (n = 3u * CMSDK_UART2->BAUDDIV; n != 0u; n--) ;
}

static inline void board_uart_init(void)
{
    /* The stream port is the host link. With its transmitter on and no host,
     * a character written to it stays there and UartPutc() never returns. */
    CMSDK_USRT2->CTRL = 0u;

    /* The end of the boot ROM's last line is still on its way out of UART2:
     * changing the divider now would cut it short (UartStdOutInit() does). */
    board_uart_flush();
    CMSDK_UART2->CTRL    = 0u;
    CMSDK_UART2->BAUDDIV = BOARD_UART_DIV;
    CMSDK_UART2->CTRL    = CMSDK_UART_CTRL_TXEN_Msk;
    CMSDK_GPIO1->ALTFUNCSET = (1u << 5);        /* P1[5] is UART2's TXD */
}

static inline void board_uart_putc(char c)
{
    while (CMSDK_UART2->STATE & CMSDK_UART_STATE_TXBF_Msk) ;
    CMSDK_UART2->DATA = (unsigned char)c;
}

static inline void board_uart_puts(const char *s)
{
    while (*s) board_uart_putc(*s++);
}

static inline void board_uart_dec(uint32_t v)
{
    char b[10];
    int  i = 0;

    do { b[i++] = (char)('0' + v % 10u); v /= 10u; } while (v != 0u);
    while (i--) board_uart_putc(b[i]);
}

static inline void board_uart_hex(uint32_t v)
{
    int i;

    board_uart_puts("0x");
    for (i = 28; i >= 0; i -= 4) board_uart_putc("0123456789ABCDEF"[(v >> i) & 15u]);
}

#endif /* BOARD_UART_H */
