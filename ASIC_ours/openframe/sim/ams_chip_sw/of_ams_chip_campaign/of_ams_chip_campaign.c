/*
 * of_ams_chip_campaign.c -- a sample campaign for the mixed-signal chip runs (../../run_ams_chip.sh, scenario
 * "campaign" of ../../ams_chip_prep.py): hundreds of conversions of every converter, varied, each one printed
 * on UART2 and checked by ../../ams_chip_check.py against the voltages its conversion sampled.
 *
 * The program tells the bench which phase it is in on P0[5:2] (header pins: a test fixture, nothing of the
 * user's board), and the bench changes the sensors at each phase and, in the stepped phases, after each
 * trigger's first conversion. Samples are kept in the expansion RAM and printed in blocks, 16 a line:
 *     G<phase> m<the converters on, hex> <8 hex digits a sample: converter i in [8i+7:8i]> ...
 * Other lines: "S<phase> clkdiv <c> samplediv <s> mask <m>" when a setting changes, "T a <0x130> b <0x134>"
 * after a calibration, "Z <sample>" the zero, "D <lane> <mean x 256>" a dithered mean, "F status <0x004>"
 * the FIFO's state after a late read, "B<n>" at each boot.
 *
 * Segment A (OFAC_G_SEG 1): phase 1, a staircase across the whole range on all four converters (pair 0 up,
 * pair 1 down, OFAC_G_K points, in four blocks with the dividers changed between them under the wait rule);
 * phase 2, seeded random differential inputs and common modes (the bench's seed); phase 3, a sine on each
 * pair sampled by the RTC's alarm (polling), for a fit.
 * Segment B (OFAC_G_SEG 2): phase 4, different sensors on the two pairs at once (a moving driver on pair 0, a
 * ratiometric 10 kohm divider on pair 1); phase 5, a 1 Mohm sensor on pair 1 sampled every 200 us by the alarm;
 * phase 6, the trim dither (sw/sensing_adc.h) on a slow sensor a quarter code off a code centre; phase 7, the
 * FIFO read late (its overflow flag) and then on time; phase 8, a calibration in the middle through the zero
 * switches, converters disabled and enabled; then a reset by the program (a system reset request) and, on
 * the second boot (the RTC's count, which a system reset keeps, is past 100), phase 9: everything again from
 * reset, a few samples.
 * Segment C (OFAC_G_SEG 3): the staircase only (for the runs with extracted macros or delays).
 */
#include <stdint.h>
#include "../../../sw/board_uart.h"
#include "../../../sw/sensing_adc.h"

#ifndef OFAC_G_SEG
#define OFAC_G_SEG 1
#endif
#ifndef OFAC_G_K
#define OFAC_G_K 64u            /* staircase points a converter */
#endif
#ifndef OFAC_G_R
#define OFAC_G_R 32u            /* random points */
#endif
#ifndef OFAC_G_SIN
#define OFAC_G_SIN 40u          /* sine samples */
#endif

#define BASE        0x60000000u
#define REG(o)      (*(volatile uint32_t *)(BASE + (o)))
#define R_STATUS    0x004u
#define R_SAMPLE    0x00Cu
#define R_TRIGGER   0x108u
#define R_CAL       0x10Cu
#define R_CLKDIV    0x110u
#define R_SAMPDIV   0x114u
#define R_INST_EN   0x11Cu
#define R_TRIMA     0x130u
#define R_TRIMB     0x134u
#define R_FIFOCLR   0x220u
#define R_ALARMOFF  0x224u
#define R_RTCCTRL   0x228u
#define R_PRESCALE  0x22Cu
#define BUF         ((volatile uint32_t *)0x80000000u)   /* the expansion RAM: 128 samples */
#define R_TIME      0x200u      /* the RTC's seconds: kept through a system reset (its own power-on reset) */
#define TIMEOUT     400000u

static uint32_t mask = 0xFu;

static void hx(uint32_t v, int n)       /* n hex digits */
{
    while (n--) board_uart_putc("0123456789ABCDEF"[(v >> (4 * n)) & 15u]);
}

static void dec(uint32_t v)             /* decimal without a division */
{
    static const uint32_t p10[5] = {10000u, 1000u, 100u, 10u, 1u};
    uint32_t i, d, lead = 1;
    for (i = 0; i < 5u; i++) {
        for (d = 0; v >= p10[i]; d++) v -= p10[i];
        if (d || !lead || i == 4u) { board_uart_putc((char)('0' + d)); lead = 0; }
    }
}

static void phase(uint32_t p)           /* P0[5:2]: the bench's cue */
{
    CMSDK_GPIO0->DATAOUT = (CMSDK_GPIO0->DATAOUT & ~0x3Cu) | ((p & 15u) << 2);
}

static void zsw(int closed)
{
    if (closed) CMSDK_GPIO0->DATAOUT = CMSDK_GPIO0->DATAOUT | 3u;
    else        CMSDK_GPIO0->DATAOUT = CMSDK_GPIO0->DATAOUT & ~3u;
}

/* status idle, then the converters' second conversion (or calibration) waited out (sw/README.md, build 7) */
static void stopped(int cal)
{
    uint32_t c = REG(R_CLKDIV) & 0xFFu, s = REG(R_SAMPDIV) & 0xFFu, n = 0;
    while ((REG(R_STATUS) & 0x0Cu) && ++n < TIMEOUT) ;
    if (c == 0u) c = 4u;
    if (s == 0u) s = c;
    for (n = (cal ? 82u * s + 4u * c : 2u * s + 20u * c) / 2u + 1u; n; n--) (void)REG(R_STATUS);
}

static void spin(uint32_t n) { while (n--) (void)REG(R_STATUS); }   /* n APB reads: at least 2n clock cycles */

static void ticks(uint32_t t)           /* RTC seconds */
{
    uint32_t t0 = REG(R_TIME), n = 0;
    while ((REG(R_TIME) - t0) < t + 1u && ++n < 40u * TIMEOUT) ;
}

/* T4: polling off, the converters stopped; then the settings */
static void set(uint32_t ph, uint32_t c, uint32_t s, uint32_t m)
{
    REG(R_RTCCTRL) = 0u;
    stopped(0);
    REG(R_CLKDIV) = c; REG(R_SAMPDIV) = s; REG(R_INST_EN) = m; mask = m;
    REG(R_FIFOCLR) = 1u;
    board_uart_putc('S'); dec(ph); board_uart_puts(" clkdiv "); dec(c); board_uart_puts(" samplediv "); dec(s);
    board_uart_puts(" mask "); hx(m, 1); board_uart_putc('\n');
}

static uint32_t take(void)              /* F7 */
{
    uint32_t n = 0;
    while ((REG(R_STATUS) & 0x3u) == 0u) if (++n >= TIMEOUT) { board_uart_puts("E timeout\n"); return 0u; }
    return REG(R_SAMPLE);
}

static void dump(uint32_t ph, uint32_t n)   /* the block: 16 samples a line */
{
    uint32_t i;
    for (i = 0; i < n; i++) {
        if ((i & 15u) == 0u) { if (i) board_uart_putc('\n'); board_uart_putc('G'); dec(ph); board_uart_puts(" m"); hx(mask, 1); }
        board_uart_putc(' '); hx(BUF[i], 8);
    }
    board_uart_putc('\n');
}

/* n manual triggers, wait between them (the bench steps the inputs after each trigger's first conversion) */
static void manual(uint32_t ph, uint32_t n, uint32_t wait)
{
    uint32_t i;
    for (i = 0; i < n; i++) {
        REG(R_TRIGGER) = 1u;
        BUF[i] = take();
        stopped(0);
        spin(wait);
    }
    dump(ph, n);
}

/* n samples by the RTC's alarm: prescale p (RTC second = 2p clock cycles), period q seconds */
static void polled(uint32_t ph, uint32_t n, uint32_t p, uint32_t q)
{
    uint32_t i;
    REG(R_PRESCALE) = p; REG(R_ALARMOFF) = q; REG(R_FIFOCLR) = 1u; REG(R_RTCCTRL) = 1u;
    for (i = 0; i < n; i++) BUF[i] = take();
    REG(R_RTCCTRL) = 0u;
    stopped(0);
    dump(ph, n);
}

static void calibrate(uint32_t ph)
{
    uint32_t v;
    zsw(1);
    REG(R_CAL) = mask; REG(R_TRIGGER) = 1u;
    (void)take();
    REG(R_CAL) = 0u;
    stopped(1);
    board_uart_puts("T a "); hx(REG(R_TRIMA), 8); board_uart_puts(" b "); hx(REG(R_TRIMB), 8); board_uart_putc('\n');
    REG(R_TRIGGER) = 1u; v = take(); stopped(0);
    board_uart_puts("Z m"); hx(mask, 1); board_uart_putc(' '); hx(v, 8); board_uart_putc('\n');
    zsw(0);
    (void)ph;
}

int main(void)
{
    uint32_t k, st;
    int32_t m8[4];

    board_uart_init();
    CMSDK_GPIO0->DATAOUT = 0u;
    CMSDK_GPIO0->OUTENABLESET = 0x3Fu;      /* zero switches P0[1:0], phase P0[5:2] */
    phase(0);
    if (REG(R_TIME) > 100u) {
        /* the second boot (segment B ran the RTC at 1 ms a second): from reset, everything again */
        board_uart_puts("B2\n");
        set(9, 4u, 8u, 0xFu);
        REG(R_PRESCALE) = 5000u;
        phase(9);
        manual(9, 8u, 400u);
        board_uart_puts("END\n");
        for (;;) ;
    }
    board_uart_puts("B1 seg "); dec(OFAC_G_SEG); board_uart_putc('\n');
    set(0, 4u, 8u, 0xFu);
    REG(R_PRESCALE) = 5000u;

#if OFAC_G_SEG == 1 || OFAC_G_SEG == 3
    /* phase 1: the staircase, the dividers changed between its four blocks (T2, T3, T4: at least 400 ns) */
    phase(1);
    manual(1, OFAC_G_K / 4u, 400u);
    set(1, 8u, 4u, 0xFu);
    manual(1, OFAC_G_K / 4u, 400u);
    set(1, 16u, 16u, 0xFu);
    manual(1, OFAC_G_K / 4u, 400u);
    set(1, 5u, 0u, 0xFu);
    manual(1, OFAC_G_K / 4u, 400u);
#endif
#if OFAC_G_SEG == 1
    /* phase 2: random points (the bench's seeded generator, a new point after each trigger's first conversion) */
    set(2, 4u, 8u, 0xFu);
    phase(2);
    manual(2, OFAC_G_R / 2u, 400u);
    set(2, 6u, 6u, 0xFu);
    manual(2, OFAC_G_R / 2u, 400u);
    /* phase 3: a sine on each pair, sampled by the RTC's alarm every 400 us (prescale 1000, period 2) */
    set(3, 4u, 8u, 0xFu);
    phase(3);
    polled(3, OFAC_G_SIN, 1000u, 2u);
#endif
#if OFAC_G_SEG == 2
    /* phase 4: a moving driver on pair 0, a 10 kohm ratiometric divider on pair 1, at once */
    phase(4);
    ticks(50u);                         /* A2: the divider's network and VINN's bias settle */
    manual(4, 16u, 400u);
    /* phase 5: a 1 Mohm sensor on pair 1 (at the voltage its pin holds), sampled every 200 us by the alarm */
    phase(5);
    polled(5, 16u, 1000u, 1u);
    REG(R_PRESCALE) = 5000u;
    /* phase 6: the trim dither on a slow sensor (pair 1 a quarter code off a code centre): 17 points */
    phase(6);
    ticks(50u);
    set(6, 4u, 8u, 0xAu);
    for (k = 0; k < 2u; k++) {
        (void)sensing_adc_dither_mean(BASE, 0xAu, 8u, SENSING_ADC_CENTRE_BAL, m8);
        stopped(0);
        board_uart_puts("D 1 "); hx((uint32_t)m8[1], 8); board_uart_puts(" 3 "); hx((uint32_t)m8[3], 8); board_uart_putc('\n');
    }
    manual(6, 4u, 400u);
    /* phase 7: the FIFO read late (polling every 200 us, nothing read for 40 periods), then on time */
    phase(7);
    set(7, 4u, 8u, 0xFu);
    REG(R_PRESCALE) = 1000u; REG(R_ALARMOFF) = 2u; REG(R_FIFOCLR) = 1u; REG(R_RTCCTRL) = 1u;
    ticks(40u);
    REG(R_RTCCTRL) = 0u;
    stopped(0);
    st = REG(R_STATUS);
    board_uart_puts("F status "); hx(st, 8); board_uart_putc('\n');
    for (k = 0; k < 128u && (REG(R_STATUS) & 3u); k++) BUF[k] = REG(R_SAMPLE);
    dump(7, k);
    polled(7, 8u, 1000u, 2u);
    REG(R_PRESCALE) = 5000u;
    /* phase 8: both pairs single-ended with VINN's bias; a calibration through the zero switches; samples;
     * converters disabled and enabled between blocks */
    phase(8);
    ticks(50u);
    set(8, 4u, 8u, 0xFu);
    calibrate(8);
    ticks(50u);
    manual(8, 8u, 400u);
    set(8, 4u, 8u, 0xAu);
    manual(8, 8u, 400u);
    set(8, 4u, 8u, 0x5u);
    manual(8, 8u, 400u);
    set(8, 8u, 8u, 0xFu);
    manual(8, 8u, 400u);
    /* the second boot: a system reset request */
    board_uart_puts("R\n");
    board_uart_flush();
    NVIC_SystemReset();
#endif
    phase(0);
    board_uart_puts("END\n");
    for (;;) ;
}
