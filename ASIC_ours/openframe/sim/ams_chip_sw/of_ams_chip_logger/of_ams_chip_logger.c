/*
 * of_ams_chip_logger.c -- a sensor logger that starts the converters the way ../../../BOARD.md says (F1, with the
 * calibration through the board's zero switches, C1-C3 and A7), for the mixed-signal chip runs
 * (../../run_ams_chip.sh: the converters at transistor level, the board's networks and the sensors as
 * electrical models at the pads). The boot ROM copies it from the board's flash, as on the board.
 *
 * What it does, in the order of BOARD.md F1 and of section 4's steps 6 to 10:
 *   1. UART2 (../../../sw/board_uart.h) and a first line with its settings; the zero switches' GPIO pins (P0[0]
 *      for pair 0, P0[1] for pair 1) driven low: the switches open.
 *   2. Polling off (rtc_ctrl, 0x228, = 0), the ADC idle (status 0x004 bits [3:2] = 0, then the bound below);
 *      the converters of OFAC_MASK on (adc_inst_en, 0x11C; U1: 0b1010); the FIFO cleared (0x220);
 *      adc_clkdiv / adc_samplediv (0x110 / 0x114; T2, T3, A5); the RTC's prescaler (0x22C; T5: at least 16).
 *   3. With OFAC_CAL: the calibration with the zero switches (step 8, C1, C2): the pairs' switches closed
 *      through their GPIO, OFAC_ZSW_WAIT RTC ticks of waiting (0: none, as step 8 has it), adc_cal = the
 *      converters in use, one trigger, the sample awaited (F7: status [1:0] before the read) and read,
 *      adc_cal cleared; then the converters' SECOND calibration waited out (sw/README.md, "Status idle is not
 *      the converters stopped": build 7's firmware adds this wait by hand, adc_wait_stopped() below) unless
 *      OFAC_EARLY_OPEN, the control that opens the switches as soon as the status bits read idle; the trims
 *      read (0x130 / 0x134) and checked against the end stops (C3, F2); the zero converted once with the
 *      switches still closed (step 8: "Convert the zero: 127 to 129"; it is also C2's discarded conversion);
 *      the switches opened only then, and OFAC_SETTLE RTC ticks of waiting for the inputs' networks to come
 *      back (A2: several times R x 100 nF; VINN's bias of A5 is 66.7 kohm: 6.7 ms a time constant).
 *   4. The RTC's timed polling (rtc_alarm_off 0x224 = OFAC_PERIOD, rtc_ctrl = 1), and OFAC_N samples, each
 *      taken from the FIFO as F7 says and printed as
 *          s<k> t=<the RTC's seconds> c<i>=<code> ...        (the converters of OFAC_MASK)
 *      then polling off and a last line, "ams_chip: end".
 * The lines' form is not the logger's ("t=<n> adc ..."), so ../../board_value_check.py leaves them to
 * ../../ams_chip_check.py, which compares every printed code with the sensor's voltage at the instant
 * its conversion sampled.
 *
 * Defines (the variants are one-line files beside this one, as ../of_logger_sim_all is):
 *   OFAC_MASK        converters on (default 0xA: 1 and 3, U1)
 *   OFAC_CAL         1: calibrate through the zero switches (default 1)
 *   OFAC_ZSW_WAIT    RTC ticks between closing the switches and the calibration's trigger (default 0)
 *   OFAC_EARLY_OPEN  1: open the switches as soon as the calibration's status reads idle (a control)
 *   OFAC_SETTLE      RTC ticks after the switches open, before the first sample (default 50)
 *   OFAC_CLKDIV, OFAC_SAMPLEDIV   adc_clkdiv, adc_samplediv (default 4, 8: the reset values)
 *   OFAC_PRESCALE    rtc_prescale (default 5000: an RTC "second" is 1 ms at 10 MHz; simulation only)
 *   OFAC_PERIOD      RTC seconds between samples (default 15)
 *   OFAC_N           samples printed (default 6)
 *   OFAC_P2          the second sensing peripheral too (a chip with it): its converters on, its register 0x100 (the
 *                    zero and lift bits) OFAC_P2_AUX for the samples; with OFAC_P2_ZAUX first one conversion with
 *                    0x100 = OFAC_P2_ZAUX (the zero with the lifts: BOARD.md, a lifted lane keeps the reset trim and
 *                    subtracts a zero taken with the same lift), printed "zl c4=.. c5=.."; then after every sample of
 *                    the first peripheral one manual trigger of the second, printed "q<k> t=<s> c4=<code> c5=<code>"
 *   OFAC_TINY        no first line (a shorter program and run: the runs with the layout's delays)
 *   OFAC_RESTORE_B   (with OFAC_CAL 0) BOARD.md C4's other way: the calibration's codes stored once (trimb, a byte a
 *                    converter, e.g. 0x0F0F0F0F) restored through the override at boot: adc_trima_ovr = 31 - code,
 *                    adc_trimb_ovr = code, then the converters' bits in adc_trim_ovr (0x138-0x140)
 */
#include <stdint.h>
#include "../../../sw/board_uart.h"

#ifndef OFAC_MASK
#define OFAC_MASK 0xAu
#endif
#ifndef OFAC_CAL
#define OFAC_CAL 1
#endif
#ifndef OFAC_ZSW_WAIT
#define OFAC_ZSW_WAIT 0u
#endif
#ifndef OFAC_EARLY_OPEN
#define OFAC_EARLY_OPEN 0
#endif
#ifndef OFAC_SETTLE
#define OFAC_SETTLE 50u
#endif
#ifndef OFAC_CLKDIV
#define OFAC_CLKDIV 4u
#endif
#ifndef OFAC_SAMPLEDIV
#define OFAC_SAMPLEDIV 8u
#endif
#ifndef OFAC_PRESCALE
#define OFAC_PRESCALE 5000u
#endif
#ifndef OFAC_PERIOD
#define OFAC_PERIOD 15u
#endif
#ifndef OFAC_N
#define OFAC_N 6u
#endif

/* the sensing peripheral (agriculture_soc_main/Wrapper/adc_apb_wrapper_rev1.v's register map) */
#define BASE        0x60000000u
#define REG(o)      (*(volatile uint32_t *)(BASE + (o)))
#define R_STATUS    0x004u      /* [1:0] FIFO (0 empty), [3:2] ADC (0 idle) */
#define R_SAMPLE    0x00Cu      /* one sample, converter i in [8i+7:8i]; reading pops the FIFO */
#define R_TRIGGER   0x108u
#define R_CAL       0x10Cu
#define R_CLKDIV    0x110u
#define R_SAMPDIV   0x114u
#define R_INST_EN   0x11Cu
#define R_TRIMA     0x130u
#define R_TRIMB     0x134u
#define R_TRIMA_OVR 0x138u
#define R_TRIMB_OVR 0x13Cu
#define R_TRIM_OVR  0x140u
#define R_TIME      0x200u      /* the RTC's seconds */
#define R_FIFOCLR   0x220u
#define R_ALARMOFF  0x224u
#define R_RTCCTRL   0x228u
#define R_PRESCALE  0x22Cu
#define ZSW_PINS    0x3u        /* P0[0]: pair 0's zero switch, P0[1]: pair 1's (BOARD.md A7) */
#define TIMEOUT     400000u
#define B2          0x60001000u  /* the second sensing peripheral */
#define REG2(o)     (*(volatile uint32_t *)(B2 + (o)))

static uint32_t fails;

/* a decimal number without a division (the C library's would add about 270 bytes to the image, and every byte of
 * the image is 42 us of the boot ROM's copy from the flash: simulation time at gate level) */
static void put_dec(uint32_t v)
{
    static const uint32_t p10[5] = {10000u, 1000u, 100u, 10u, 1u};
    uint32_t i, d, lead = 1;
    for (i = 0; i < 5u; i++) {
        for (d = 0; v >= p10[i]; d++) v -= p10[i];
        if (d || !lead || i == 4u) { board_uart_putc((char)('0' + d)); lead = 0; }
    }
}

/* status bits [3:2] = 0, then the converters' second conversion (cal 0) or calibration (cal 1) waited out:
 * sw/README.md's adc_wait_stopped() for build 7 (the bound in status reads, each at least 2 PCLK cycles) */
static void adc_wait_stopped(int cal)
{
    uint32_t c = REG(R_CLKDIV) & 0xFFu, s = REG(R_SAMPDIV) & 0xFFu, n = 0;
    while ((REG(R_STATUS) & 0x0Cu) && ++n < TIMEOUT) ;
    if (c == 0u) c = 4u;
    if (s == 0u) s = c;
    for (n = (cal ? 82u * s + 4u * c : 2u * s + 20u * c) / 2u + 1u; n; n--) (void)REG(R_STATUS);
}

/* RTC ticks (one RTC "second" at OFAC_PRESCALE) */
static void wait_ticks(uint32_t t)
{
    uint32_t t0 = REG(R_TIME), n = 0;
    while ((REG(R_TIME) - t0) < t + 1u && ++n < 40u * TIMEOUT) ;
}

/* F7: one sample, read only once status says the FIFO holds one; 0 and a line when none comes */
static int take(uint32_t *v)
{
    uint32_t n = 0;
    while ((REG(R_STATUS) & 0x3u) == 0u)
        if (++n >= TIMEOUT) { board_uart_puts("ams_chip: no sample, timed out\n"); fails++; return 0; }
    *v = REG(R_SAMPLE);
    return 1;
}

#ifdef OFAC_P2
static void stopped2(void)
{
    uint32_t n = 0;
    while ((REG2(R_STATUS) & 0x0Cu) && ++n < TIMEOUT) ;
    for (n = (2u * 8u + 20u * 4u) / 2u + 1u; n; n--) (void)REG2(R_STATUS);   /* the reset dividers, 4 and 8 */
}
static uint32_t conv2(void)                 /* one manual trigger of the second peripheral, F7 */
{
    uint32_t n = 0, v;
    REG2(R_TRIGGER) = 1u;
    while ((REG2(R_STATUS) & 0x3u) == 0u)
        if (++n >= TIMEOUT) { board_uart_puts("ams_chip: no sample 2\n"); fails++; return 0u; }
    v = REG2(R_SAMPLE);
    stopped2();
    return v;
}
static void put2(uint32_t v)
{
    board_uart_puts(" c4="); put_dec(v & 0xFFu); board_uart_puts(" c5="); put_dec((v >> 8) & 0xFFu);
}
#endif

static void put_lanes(uint32_t v)
{
    uint32_t i;
    for (i = 0; i < 4u; i++) {
        if (!(OFAC_MASK & (1u << i))) continue;
        board_uart_puts(" c"); put_dec(i); board_uart_putc('=');
        put_dec((v >> (8u * i)) & 0xFFu);
    }
}

static void zsw(int closed)
{
    if (closed) CMSDK_GPIO0->DATAOUT = CMSDK_GPIO0->DATAOUT | ZSW_PINS;
    else        CMSDK_GPIO0->DATAOUT = CMSDK_GPIO0->DATAOUT & ~ZSW_PINS;
}

int main(void)
{
    uint32_t v, k, a, b, i;

    board_uart_init();
    zsw(0);
    CMSDK_GPIO0->OUTENABLESET = ZSW_PINS;
#ifndef OFAC_TINY
    board_uart_puts("ams_chip: mask "); board_uart_hex(OFAC_MASK);
    board_uart_puts(" cal "); put_dec(OFAC_CAL);
    board_uart_puts(" clkdiv "); put_dec(OFAC_CLKDIV);
    board_uart_puts(" samplediv "); put_dec(OFAC_SAMPLEDIV);
    board_uart_puts(" period "); put_dec(OFAC_PERIOD);
    board_uart_puts(" early "); put_dec(OFAC_EARLY_OPEN);
    board_uart_putc('\n');
#endif

    /* F1: polling off, the ADC idle, the converters in use, the FIFO empty, the dividers */
    REG(R_RTCCTRL) = 0u;
    adc_wait_stopped(0);
    REG(R_INST_EN) = OFAC_MASK;
    REG(R_FIFOCLR) = 1u;
    REG(R_CLKDIV)  = OFAC_CLKDIV;
    REG(R_SAMPDIV) = OFAC_SAMPLEDIV;
    REG(R_PRESCALE) = OFAC_PRESCALE;
#ifdef OFAC_P2
    /* the second peripheral (F1 for it too): polling off, its converters on, the FIFO empty, the zero / lift bits
     * written with it idle (a lift changed during a sampling is not taken: the macro's contract) */
    REG2(R_RTCCTRL) = 0u;
    stopped2();
    REG2(R_INST_EN) = 0x3u;
    REG2(R_FIFOCLR) = 1u;
#ifdef OFAC_P2_ZAUX
    REG2(0x100u) = OFAC_P2_ZAUX;
    v = conv2();
    board_uart_puts("zl"); put2(v); board_uart_putc('\n');
#endif
    REG2(0x100u) = OFAC_P2_AUX;
#endif
#ifdef OFAC_RESTORE_B
    /* C4: the stored codes through the override, with the ADC idle (T4) */
    REG(R_TRIMA_OVR) = 0x1F1F1F1Fu - (OFAC_RESTORE_B);
    REG(R_TRIMB_OVR) = (OFAC_RESTORE_B);
    REG(R_TRIM_OVR)  = OFAC_MASK;
    board_uart_puts("restored a "); board_uart_hex(REG(R_TRIMA)); board_uart_puts(" b "); board_uart_hex(REG(R_TRIMB));
    board_uart_putc('\n');
#endif

#if OFAC_CAL
    /* step 8, C1, C2: the pairs joined by their zero switches, a calibration, the zero converted once */
    zsw(1);
    if (OFAC_ZSW_WAIT) wait_ticks(OFAC_ZSW_WAIT);
    REG(R_CAL) = OFAC_MASK;
    REG(R_TRIGGER) = 1u;
    if (take(&v)) { board_uart_puts("cal sample"); put_lanes(v); board_uart_putc('\n'); }
    REG(R_CAL) = 0u;
#if OFAC_EARLY_OPEN
    while (REG(R_STATUS) & 0x0Cu) ;
    zsw(0);                         /* the control: the switches opened as soon as the status bits read idle */
#endif
    adc_wait_stopped(1);
    a = REG(R_TRIMA); b = REG(R_TRIMB);
    board_uart_puts("trim a "); board_uart_hex(a); board_uart_puts(" b "); board_uart_hex(b);
    for (i = 0; i < 4u; i++)
        if ((OFAC_MASK & (1u << i)) && (((b >> (8u * i)) & 0x1Fu) == 0u || ((b >> (8u * i)) & 0x1Fu) == 31u)) {
            board_uart_puts(" END-STOP c"); put_dec(i); fails++;
        }
    board_uart_putc('\n');
    REG(R_TRIGGER) = 1u;
    if (take(&v)) { board_uart_puts("zero"); put_lanes(v); board_uart_putc('\n'); }
    adc_wait_stopped(0);
    zsw(0);
    wait_ticks(OFAC_SETTLE);
#endif

    /* the RTC's timed polling (U4) */
    REG(R_FIFOCLR)  = 1u;
    REG(R_ALARMOFF) = OFAC_PERIOD;
    REG(R_RTCCTRL)  = 1u;
    for (k = 0; k < OFAC_N; k++) {
        if (!take(&v)) break;
        board_uart_putc('s'); put_dec(k); board_uart_puts(" t="); put_dec(REG(R_TIME));
        put_lanes(v); board_uart_putc('\n');
#ifdef OFAC_P2
        v = conv2();
        board_uart_putc('q'); put_dec(k); board_uart_puts(" t=0"); put2(v); board_uart_putc('\n');
#endif
    }
    REG(R_RTCCTRL) = 0u;
    board_uart_puts("ams_chip: end, "); put_dec(fails); board_uart_puts(" faults\n");
    for (;;) ;
}
