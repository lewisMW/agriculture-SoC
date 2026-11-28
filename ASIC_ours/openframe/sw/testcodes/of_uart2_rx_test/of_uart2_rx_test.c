/*
 * of_uart2_rx_test.c -- UART2's receiver, in both settings of the mode strap
 * P1[7] (sim/run_uart2_rx.sh runs both).
 *
 * Strap high (FT1248 + UART2, the development board): the receiver listens to
 * its pad, P1[4] (GPIO 5: the board's USB serial port towards the chip). For
 * a simulation of the board's situation: no host on the host link, the
 * program started from the flash. The boot ROM has left UART2 at its own baud
 * rate (260 clocks a bit) with the transmitter on P1[5]. This program turns
 * the receiver on as well, asks for four characters with the line
 * "of_uart2_rx_test: send", and reports what it received. The simulation's
 * monitor (sim/of_uart2_rx_mon.sv) drives the four frames on the pad when it sees
 * that line. Everything is printed on UART2 itself: with no host the stream
 * port, which UartPutc writes to, takes nothing. Ends with the character
 * 0x04, on which the monitor ends the simulation.
 *
 * Strap low (HOSTIO4, the SoC Labs testbench's mode): P1[4] is a host-link
 * data line, and the receiver has what it always had in this mode: 1, or
 * port 1's own output bit 4 when the program drives it. The program
 *   - puts UART2's TXD on port 1's output bit 5 (the alternate function),
 *     sends four characters with the receiver on, and checks that nothing
 *     arrived: the receiver does not hear the transmitter or the pads;
 *   - drives port 1's bit 4 low as an output and checks that the receiver
 *     takes it for a character, as the SoC Labs validation program
 *     uart_tests.c relies on for UART2's receive interrupt. (In this mode the
 *     pad carries the host link, not bit 4, so nothing leaves the chip.)
 * Printed through UartPutc, to the host.
 *
 * Ends with "** TEST PASSED **" or "** TEST FAILED **" either way.
 */
#ifdef CORTEX_M0
#include "CMSDK_CM0.h"
#endif
#ifdef CORTEX_M0PLUS
#include "CMSDK_CM0plus.h"
#endif

#include <stdint.h>
#include "uart_stdout.h"

#define N_RX      4u
#define RX_POLLS  20000u        /* a character: many character times at 260 clocks a bit */
#define U2_DIV    260u          /* clocks a bit, the boot ROM's: sw/bootrom/of_boot.c */
#define ST_TXFULL 1u            /* UART STATE: transmit buffer full */
#define ST_RXFULL 2u            /*             receive buffer full */
#define ST_RXOVR  8u            /*             receive overrun */

/* what the monitor sends: every bit of a frame both ways round */
static const uint8_t expect[N_RX] = { 0x55u, 0xAAu, 0x31u, 0xC3u };

static void u2_putc(uint32_t c) { while (CMSDK_UART2->STATE & ST_TXFULL) ; CMSDK_UART2->DATA = c; }
static void u2_str(const char *s) { while (*s) u2_putc((unsigned char)*s++); }
static void u2_hex(uint32_t v)
{
    u2_putc((unsigned char)"0123456789ABCDEF"[(v >> 4) & 15u]);
    u2_putc((unsigned char)"0123456789ABCDEF"[v & 15u]);
}

static void ps(const char *s) { while (*s) UartPutc((unsigned char)*s++); }

/* strap low: see the top of the file */
static void strap_low(void)
{
    uint32_t i, n, st, ok = 1u;

    UartStdOutInit();
    ps("of_uart2_rx_test: strap low\n");
    CMSDK_UART2->CTRL       = 0;
    CMSDK_UART2->BAUDDIV    = U2_DIV;
    CMSDK_GPIO1->ALTFUNCSET = (1u << 5);
    CMSDK_UART2->CTRL       = CMSDK_UART_CTRL_TXEN_Msk | CMSDK_UART_CTRL_RXEN_Msk;
    for (i = 0; i < N_RX; i++) u2_putc(expect[i]);
    for (i = 0; i < 3000u; i++) (void)CMSDK_UART2->STATE;   /* the last two characters leave */
    st = CMSDK_UART2->STATE;
    if (st & (ST_RXFULL | ST_RXOVR)) { ps("FAIL: UART2 received what it sent\n"); ok = 0; }
    else                               ps("UART2 sent four characters and received none\n");

    CMSDK_GPIO1->DATAOUT      = CMSDK_GPIO1->DATAOUT | (1u << 4);   /* high first, then drive */
    CMSDK_GPIO1->OUTENABLESET = (1u << 4);
    CMSDK_GPIO1->DATAOUT      = CMSDK_GPIO1->DATAOUT & ~(1u << 4);  /* a start bit, and on */
    for (n = 0; n < RX_POLLS && (CMSDK_UART2->STATE & ST_RXFULL) == 0; n++) ;
    CMSDK_GPIO1->DATAOUT      = CMSDK_GPIO1->DATAOUT | (1u << 4);
    CMSDK_GPIO1->OUTENABLECLR = (1u << 4);
    if (n == RX_POLLS) { ps("FAIL: port 1's output bit 4 does not reach UART2's receiver\n"); ok = 0; }
    else                 ps("port 1's output bit 4 low reached UART2's receiver\n");

    ps(ok ? "** TEST PASSED **\n" : "** TEST FAILED **\n");
    UartEndSimulation();
    for (;;) ;
}

int main(void)
{
    uint32_t i, n, got = 0, bad = 0, ovr;
    uint8_t  rx[N_RX];

    if ((CMSDK_GPIO1->DATA & 0x80u) == 0) strap_low();

    CMSDK_USRT2->CTRL = 0;      /* no host: leave the stream port alone */
    CMSDK_UART2->CTRL = CMSDK_UART_CTRL_TXEN_Msk | CMSDK_UART_CTRL_RXEN_Msk;

    u2_str("of_uart2_rx_test: send\n");
    for (i = 0; i < N_RX; i++) {
        for (n = 0; n < RX_POLLS && (CMSDK_UART2->STATE & ST_RXFULL) == 0; n++) ;
        if (n == RX_POLLS) break;
        rx[i] = (uint8_t)CMSDK_UART2->DATA;
        got++;
    }
    ovr = CMSDK_UART2->STATE & ST_RXOVR;

    u2_str("received:");
    for (i = 0; i < got; i++) {
        u2_putc(' ');
        u2_hex(rx[i]);
        if (rx[i] != expect[i]) bad++;
    }
    if (got == 0) u2_str(" nothing");
    if (ovr) u2_str(" (overrun)");
    u2_putc('\n');

    if (got == N_RX && bad == 0 && !ovr) u2_str("** TEST PASSED **\n");
    else                                 u2_str("** TEST FAILED **\n");
    u2_putc(4u);
    for (;;) ;
}
