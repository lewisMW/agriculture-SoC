/*
 * of_ams_chip_window.c -- the shortest program that still calibrates through the zero switch and converts, for the
 * runs with the layout's delays (../../run_ams_chip.sh, scenario "window"), where every simulated millisecond costs
 * minutes and the serial port's characters (260 us each) dominate: it prints two short lines.
 * F1 (polling off, the converters stopped, converters 1 and 2 on, the FIFO cleared, the reset dividers); converter
 * 1's calibration through pair 0's zero switch (P0[0]) with the second calibration waited out (sw/README.md,
 * build 7); then ONE trigger with the switch still closed: converter 1 converts the zero, converter 2 the sensor on
 * pair 1 (its own switch stays open); the line
 *     s0 t=0 c1=<code> c2=<code> b=<0x134, the trims>
 * and "END". ../../ams_chip_check.py checks converter 1 against 127.5 (its pins are joined) and converter 2
 * against its pair's voltages.
 */
#include <stdint.h>
#include "../../../sw/board_uart.h"

#define BASE        0x60000000u
#define REG(o)      (*(volatile uint32_t *)(BASE + (o)))

static void hx(uint32_t v, int n) { while (n--) board_uart_putc("0123456789ABCDEF"[(v >> (4 * n)) & 15u]); }
static void d3(uint32_t v)                 /* 0..255 without a division */
{
    uint32_t h = 0, t = 0;
    while (v >= 100u) { v -= 100u; h++; }
    while (v >= 10u) { v -= 10u; t++; }
    if (h) board_uart_putc((char)('0' + h));
    if (h || t) board_uart_putc((char)('0' + t));
    board_uart_putc((char)('0' + v));
}
static void stopped(int cal)
{
    uint32_t c = REG(0x110u) & 0xFFu, s = REG(0x114u) & 0xFFu, n = 0;
    while ((REG(0x004u) & 0x0Cu) && ++n < 400000u) ;
    if (c == 0u) c = 4u;
    if (s == 0u) s = c;
    for (n = (cal ? 82u * s + 4u * c : 2u * s + 20u * c) / 2u + 1u; n; n--) (void)REG(0x004u);
}
static uint32_t take(void)
{
    uint32_t n = 0;
    while ((REG(0x004u) & 3u) == 0u && ++n < 400000u) ;
    return REG(0x00Cu);
}

int main(void)
{
    uint32_t v;
    board_uart_init();
    CMSDK_GPIO0->DATAOUT = 0u;
    CMSDK_GPIO0->OUTENABLESET = 0x3Fu;
    REG(0x228u) = 0u;                       /* polling off */
    stopped(0);
    REG(0x11Cu) = 0x6u;                     /* converters 1 and 2 */
    REG(0x220u) = 1u;
    CMSDK_GPIO0->DATAOUT = 1u;              /* pair 0's zero switch closed (A7, C1) */
    REG(0x10Cu) = 0x2u; REG(0x108u) = 1u;   /* converter 1 calibrates (C2) */
    (void)take();
    REG(0x10Cu) = 0u;
    stopped(1);                             /* the second calibration waited out */
    REG(0x108u) = 1u;
    v = take();
    stopped(0);
    CMSDK_GPIO0->DATAOUT = 0u;
    board_uart_puts("s0 t=0 c1="); d3((v >> 8) & 0xFFu); board_uart_puts(" c2="); d3((v >> 16) & 0xFFu);
    board_uart_puts(" b="); hx(REG(0x134u), 8); board_uart_puts("\nEND\n");
    for (;;) ;
}
