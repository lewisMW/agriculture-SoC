/*
 * of_timer_tap.c -- the two timers' external inputs on header pins.
 *
 * Timer 0's and timer 1's external inputs are port 1's inputs 8 and 9 (nanosoc_ss_systemctrl.v). Those port bits
 * drive the board's flash's select and clock (pads 39 and 40), and their INPUTS are taken from pads 30 and 31
 * (port 0 bits 6 and 7, header pins) instead: the wrapper's timer tap. This program counts edges at the timers'
 * external inputs, each timer clocked by its own input (CTRL bit 2), while the bench (sim/of_timer_tap.sv) pulses
 * pad 30 only. It pulls port 0 bit 5 (pad 29; the bench's pull-up holds it high otherwise) low to tell the
 * bench to start, waits, and reports:
 *   TAP t0 <edges> t1 <edges> p1 <port 1 inputs 15:8> p0 <port 0 inputs 7:0> irq <port 1 interrupt status 9:8>
 * and "** TEST PASSED **" only if timer 0 counted the bench's pulses (TAP_PULSES of them), timer 1 nothing, and
 * port 1's rising-edge interrupt flagged bit 8 and not bit 9. On a chip without the tap timer 0 counts nothing:
 * the run must fail (the control); so must a run with the pulses on pad 31 (+OF_TAP_PIN=7: timer 1 counts them).
 */
#include <stdint.h>
#include "uart_stdout.h"

#define R32(a)      (*(volatile uint32_t *)(a))
#define TIMER0      0x40000000u
#define TIMER1      0x40001000u
#define GPIO0       0x40010000u
#define GPIO1       0x40011000u
#define TAP_PULSES  20u

static void ps(const char *s) { while (*s) UartPutc((unsigned char)*s++); }
static void ph(uint32_t v)
{
    int i;
    for (i = 28; i >= 0; i -= 4) UartPutc((unsigned char)"0123456789ABCDEF"[(v >> i) & 15u]);
}
static void pause(uint32_t n) { while (n--) __asm volatile ("nop"); }

static void timer_ext_clock(uint32_t t)
{
    R32(t + 0x00u) = 0u;             /* CTRL: off */
    R32(t + 0x08u) = 0xFFFFFFFFu;    /* RELOAD */
    R32(t + 0x04u) = 0xFFFFFFFFu;    /* VALUE */
    R32(t + 0x00u) = 0x5u;           /* enable, the external input as the clock */
}

int main(void)
{
    uint32_t c0, c1, p1, p0, irq;
    UartStdOutInit();
    ps("of_timer_tap\n");
    timer_ext_clock(TIMER0);
    timer_ext_clock(TIMER1);
    R32(GPIO1 + 0x38u) = 3u << 8;     /* port 1 interrupts on bits 8 and 9: clear, rising edge, enabled */
    R32(GPIO1 + 0x28u) = 3u << 8;     /* INTTYPESET: edge */
    R32(GPIO1 + 0x30u) = 3u << 8;     /* INTPOLSET: rising */
    R32(GPIO1 + 0x20u) = 3u << 8;     /* INTENSET (the processor's interrupt stays disabled in the NVIC) */
    R32(GPIO0 + 0x04u) = R32(GPIO0 + 0x04u) & ~(1u << 5);  /* the bench's start: port 0 bit 5 driven low */
    R32(GPIO0 + 0x10u) = 1u << 5;
    pause(30000);
    c0 = 0xFFFFFFFFu - R32(TIMER0 + 0x04u);
    c1 = 0xFFFFFFFFu - R32(TIMER1 + 0x04u);
    p1 = (R32(GPIO1) >> 8) & 0xFFu;
    p0 = R32(GPIO0) & 0xFFu;
    irq = (R32(GPIO1 + 0x38u) >> 8) & 3u;
    R32(GPIO1 + 0x24u) = 3u << 8;     /* INTENCLR */
    R32(GPIO0 + 0x14u) = 1u << 5;
    ps("TAP t0 "); ph(c0); ps(" t1 "); ph(c1); ps(" p1 "); ph(p1); ps(" p0 "); ph(p0); ps(" irq "); ph(irq); ps("\n");
    if (c0 == TAP_PULSES && c1 == 0u && irq == 1u) ps("** TEST PASSED **\n");
    else                              ps("** TEST FAILED **\n");
    UartEndSimulation();
    return 0;
}
