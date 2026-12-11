/*
 * of_firstday.c -- the first day's sequence on build 17m, step by step as BOARD.md prescribes it, as one
 * program to keep as the template for a sensing program. One line a step on UART2 (38,400 baud, F3):
 *   1  adc_inst_en = 0b1010 FIRST (U1: converters 1 and 3, the thick-oxide switch)
 *   2  polling paused on both peripherals, the converters stopped (F1, T4); rtc_prescale written, at every
 *      start (on 17m it survives a warm reset: a program before this one may have changed it; from build 18
 *      every system reset puts it back to 5,000,000 and a program that wants another value writes it again
 *      after each reset, which is what this write is: the program never resets the chip itself)
 *   3  converters 1 and 3 calibrated ONCE with their inputs held equal (C1-C3 and "Calibrating the first
 *      peripheral's converters 1 and 3"): adc_clkdiv 32, the pair's changeover switch at the bias, 0.3 s,
 *      sensing_calibrate(0xA); each code checked against the end stops 0 and 31 (C3)
 *   4  adc_clkdiv kept at 32 (A5: VINN 1.30 V and a sensor down to 0 V); the reset trim (16) put back
 *      through the override (the single-ended rule, C4)
 *   5  polling started (sensing_init(period, 0), after the switch is back and 80 ms: C2's wait for a source of
 *      up to 100 kohm), the interrupt on;
 *      three samples read in the interrupt handler; lanes 0 and 2 must read 0
 *   6  converters 1 and 3 reset through the helper (F4) with the override on (it keeps the trim), then the
 *      override off and the helper again: the reset trim by F4's route, checked by the helper
 *   7  the second peripheral: both converters on, calibrated with their on-chip zeros (C1) as the end-stop check,
 *      then the reset trim (16) put back through the override (C1: lifted and single-ended lanes keep it); a zero
 *      taken with and without the lift, one conversion each with and without the lift (quarter), zero subtracted
 * and the verdict "firstday ok" or "firstday FAIL <bits of the steps>".
 * The changeover switch of steps 3 and 5 is the board's (section 3's circuit, A7). THIS PROGRAM DOES NOT DRIVE
 * IT and prints no prompt: on a board, either add the write to the GPIO that drives the switch where the
 * comments of steps 3 and 5 say, or hold the pair at the bias for the whole run (step 5's samples are then the
 * zero, near code 128). The waits (0.3 s, 80 ms) are BOARD.md's for section 3's network. OF_FIRSTDAY_SIM: the
 * simulation's build (no waits, a fast RTC tick, the lines on the stream port, ends the simulation); run it with
 * every converter's inputs held equal (XADD='+sar_macro_mode=2 +sar_macro_vdc=0 +sar_macro_vcm=1.3').
 * IN A SIMULATION ALWAYS BUILD IT WITH OF_FIRSTDAY_SIM. Without it this is the board's program: its lines
 * come on UART2 and its waits are real (step 3 reads the status register 1,500,000 times before it calibrates;
 * step 5 waits three RTC seconds of 10,000,000 clock cycles each). The bench (sim/run_gl_sim.sh: 10 million
 * clock cycles in such a run) ends it after the line of step 2 with "no end of test", on the logic of build
 * 17m and of build 18 alike (run on both, 11 Dec): that is the bench's limit, not a failure of the chip. With
 * sim/run_gl_sim.sh:
 *   SW_DEFS=OF_FIRSTDAY_SIM XRUN_OPTS='+sar_macro_mode=2 +sar_macro_vdc=0 +sar_macro_vcm=1.3' SMALL_SW=1 RTL=1
 *   MAKE_ARGS=PROJ_SW_DIR=<this tree>/ASIC_ours/openframe/sw/testcodes sim/run_gl_sim.sh - <run directory> of_firstday
 * (RTL: "firstday ok" and "** TEST PASSED **" after 10.4 ms of simulated time, half a minute; at gate level give
 * the netlist's directory in place of "-" and leave RTL=1 out).
 */
#ifdef CORTEX_M0
#include "CMSDK_CM0.h"
#include "core_cm0.h"
#endif
#ifdef CORTEX_M0PLUS
#include "CMSDK_CM0plus.h"
#include "core_cm0plus.h"
#endif
#include <stdint.h>
#ifdef OF_FIRSTDAY_SIM
#include "uart_stdout.h"
#define PUTC(c) UartPutc((unsigned char)(c))
#define OF_FIRSTDAY_RTC_PRESCALE 1000u          /* 0.2 ms RTC "seconds" (never below 16: T5) */
#define WAIT_MS(n) ((void)0)
#else
#include "../../board_uart.h"
#define PUTC(c) board_uart_putc((char)(c))
#define OF_FIRSTDAY_RTC_PRESCALE 5000000u       /* the reset value: 1 s at 10 MHz */
#define WAIT_MS(n) wait_ms(n)
#endif
#include "../../../../../nanosoc/system/testcodes/sensing_ip.h"
#include "../../../../../nanosoc/system/testcodes/sensing_driver.h"
#include "../../sensing_adc.h"

#define S1 0x60000000u
#define S2 SENSING_ADC_2ND_BASE
#ifndef OF_FIRSTDAY_PERIOD_S
#define OF_FIRSTDAY_PERIOD_S 1u
#endif

static uint32_t bad;
static volatile uint32_t got, smp[3];

static void ps(const char *s) { while (*s) PUTC(*s++); }
static void ph(uint32_t v) { int i; for (i = 28; i >= 0; i -= 4) PUTC("0123456789ABCDEF"[(v >> i) & 15u]); }
static void step(uint32_t n, const char *t, uint32_t v, int ok)
{
    ps("step "); PUTC('0' + n); PUTC(' '); ps(t); PUTC(' '); ph(v); ps(ok ? " ok\n" : " FAIL\n");
    if (!ok) bad |= 1u << n;
}
#ifndef OF_FIRSTDAY_SIM
static void wait_ms(uint32_t ms)                /* at least ms: each status read is 2 clocks or more at 10 MHz */
{
    uint32_t n;
    for (n = ms * 5000u; n; n--) (void)SENSING_IP_REGS->status_reg;
}
#endif
/* trims of converters 1 and 3 at 0x130 / 0x134 are 15 / 16 (the reset trim, or the override putting it back) */
static int trims_reset13(void)
{
    uint32_t a = SENSING_IP_REGS->adc_trima, b = SENSING_IP_REGS->adc_trimb;
    return SENSING_TRIM_LANE(a, 1) == 15u && SENSING_TRIM_LANE(b, 1) == 16u &&
           SENSING_TRIM_LANE(a, 3) == 15u && SENSING_TRIM_LANE(b, 3) == 16u;
}

/* The sensing interrupt (IRQ 11, a level while the FIFO holds a sample): every sample read here. */
void EXP0_Handler(void)
{
    while (GET_FIFO_STATUS(SENSING_IP_REGS->status_reg) != STATUS_FIFO_EMPTY) {
        uint32_t w = SENSING_IP_REGS->measurement_low;
        if (got < 3u) smp[got] = w;
        got++;
    }
}

int main(void)
{
    uint32_t r, i, w, z0, z1, c0, c1;

    /* 1: the converters the board uses, before anything converts (U1) */
    SENSING_IP_REGS->adc_inst_en = SENSING_INST_THICK;
    /* 2: polling paused on both, the converters stopped, the RTC tick set */
    SENSING_ADC_REG(S1, SENSING_ADC_R_RTC_CTRL) = 0u;
    SENSING_ADC_REG(S2, SENSING_ADC_R_RTC_CTRL) = 0u;
    (void)sensing_adc_quiet(S1);
    (void)sensing_adc_quiet(S2);
    SENSING_IP_REGS->rtc_prescale = OF_FIRSTDAY_RTC_PRESCALE;
#ifdef OF_FIRSTDAY_SIM
    UartStdOutInit();
#else
    board_uart_init();
#endif
    ps("\nof_firstday\n");
    step(1, "inst_en", SENSING_IP_REGS->adc_inst_en, SENSING_IP_REGS->adc_inst_en == 0xAu);
    step(2, "status", SENSING_IP_REGS->status_reg | (SENSING_IP_REGS->rtc_ctrl << 16),
         (SENSING_IP_REGS->status_reg & STATUS_ADC_MASK) == 0u && SENSING_IP_REGS->rtc_ctrl == 0u);

    /* 3: one calibration of 1 and 3, inputs equal (throw the pair's switch to the bias now), at adc_clkdiv 32 */
    SENSING_IP_REGS->adc_clkdiv = 32u;
    WAIT_MS(300u);                              /* 0.3 s at the bias: the divider's node recovers (BOARD.md, "How") */
    r = sensing_calibrate(SENSING_INST_THICK);  /* returns with the converters stopped: throw the switch back */
    w = SENSING_IP_REGS->adc_trimb;
    step(3, "cal13 trimb", w, r == 0u && !SENSING_TRIM_AT_END(SENSING_TRIM_LANE(w, 1)) &&
                              !SENSING_TRIM_AT_END(SENSING_TRIM_LANE(w, 3)) && SENSING_IP_REGS->adc_cal == 0u);

    /* 4: the reset trim back through the override (converters stopped: T4); adc_clkdiv stays 32 (A5) */
    SENSING_IP_REGS->adc_trima_ovr = SENSING_TRIM_TO_LANE(31u - SENSING_TRIM_RESET, 1) | SENSING_TRIM_TO_LANE(31u - SENSING_TRIM_RESET, 3);
    SENSING_IP_REGS->adc_trimb_ovr = SENSING_TRIM_TO_LANE(SENSING_TRIM_RESET, 1) | SENSING_TRIM_TO_LANE(SENSING_TRIM_RESET, 3);
    SENSING_IP_REGS->adc_trim_ovr |= SENSING_INST_THICK;
    step(4, "ovr trima", SENSING_IP_REGS->adc_trima, trims_reset13());

    /* 5: polling on, three samples in the interrupt handler (throw the switch back to the sensor now; then C2's
     * 7 x (source + 11 kohm) x 100 nF: 80 ms covers a source of up to 100 kohm) */
    WAIT_MS(80u);
    SENSING_IP_REGS->fifo_clear = 1u;
    SENSING_IP_REGS->irq_enable = SENSING_IRQ_SAMPLE_READY;
    NVIC_ClearPendingIRQ((IRQn_Type)SENSING_IRQn);
    NVIC_EnableIRQ((IRQn_Type)SENSING_IRQn);
    (void)sensing_init(OF_FIRSTDAY_PERIOD_S, 0u);
    for (;;) {
        __disable_irq();
        if (got < 3u) __WFI();
        __enable_irq();
        if (got >= 3u) break;
    }
    SENSING_IP_REGS->irq_enable = 0u;
    NVIC_DisableIRQ((IRQn_Type)SENSING_IRQn);
    (void)sensing_adc_quiet(S1);
    for (r = 0u, i = 0u; i < 3u; i++) {
        ps("sample 0x"); ph(smp[i]); PUTC('\n');
        if ((smp[i] & 0x00FF00FFu) != 0u || (smp[i] & 0x0000FF00u) == 0u || (smp[i] & 0xFF000000u) == 0u) r |= 1u << i;
    }
    step(5, "irq samples", got, r == 0u);

    /* 6: converters 1 and 3 reset through the helper (F4): override on (kept, not checked), then off (checked).
     * F4's own check (31 / 0 while held) does not work with the override on: the read-back shows the override */
    sensing_adc_inst_reset_hold(S1, SENSING_INST_THICK);
    w = SENSING_IP_REGS->adc_trima; i = SENSING_IP_REGS->adc_trimb;
    sensing_adc_inst_reset_release(S1, SENSING_INST_THICK);
    ps("held, override on: 0x130 "); ph(w); ps(" 0x134 "); ph(i); PUTC('\n');
    r = sensing_adc_inst_reset(S1, SENSING_INST_THICK);
    w = trims_reset13();
    SENSING_IP_REGS->adc_trim_ovr &= ~SENSING_INST_THICK;
    r |= sensing_adc_inst_reset(S1, SENSING_INST_THICK) << 4;
    step(6, "inst_reset", r, r == 0u && w && trims_reset13());

    /* 7: the second peripheral: both converters, the on-chip zeros, with and without the lift */
    sensing_adc_select(S2, 0x3u);
    SENSING_ADC_REG(S2, SENSING_ADC_R_AUX) = SENSING_ADC_AUX_ZERO0 | SENSING_ADC_AUX_ZERO1;
    SENSING_ADC_REG(S2, SENSING_ADC_R_CAL) = 0x3u;
    r = (uint32_t)sensing_adc_convert(S2, &w);  /* one calibration trigger; returns when the second one ended */
    SENSING_ADC_REG(S2, SENSING_ADC_R_CAL) = 0u;
    r |= (uint32_t)sensing_adc_convert(S2, &w); /* the conversion C2 discards (with the zero still on) */
    w = SENSING_ADC_REG(S2, SENSING_ADC_TRIM_B_OFFSET);
    step(7, "2nd cal trimb", w, r == 0u && !SENSING_TRIM_AT_END(SENSING_TRIM_LANE(w, 0)) &&
                                  !SENSING_TRIM_AT_END(SENSING_TRIM_LANE(w, 1)));
    /* the reset trim (16) back through the override before the zeros and conversions (C1: a lifted lane, and a
     * single-ended one, keeps the reset trim; the calibration above is the end-stop check only) */
    sensing_adc_trim_override(S2, 0u, 31u - SENSING_TRIM_RESET, SENSING_TRIM_RESET);
    sensing_adc_trim_override(S2, 1u, 31u - SENSING_TRIM_RESET, SENSING_TRIM_RESET);
    r |= (uint32_t)sensing_adc_convert(S2, &z0);           /* zero, no lift */
    SENSING_ADC_REG(S2, SENSING_ADC_R_AUX) = 0u;
    r |= (uint32_t)sensing_adc_convert(S2, &c0);           /* conversion, no lift */
    SENSING_ADC_REG(S2, SENSING_ADC_R_AUX) = SENSING_ADC_AUX_ZERO0 | SENSING_ADC_AUX_ZERO1 |
                                             SENSING_ADC_AUX_LIFT0(1) | SENSING_ADC_AUX_LIFT1(1);
    r |= (uint32_t)sensing_adc_convert(S2, &z1);           /* zero, with the lift (quarter) */
    SENSING_ADC_REG(S2, SENSING_ADC_R_AUX) = SENSING_ADC_AUX_LIFT0(1) | SENSING_ADC_AUX_LIFT1(1);
    r |= (uint32_t)sensing_adc_convert(S2, &c1);           /* conversion, with the lift */
    SENSING_ADC_REG(S2, SENSING_ADC_R_AUX) = 0u;
    ps("sample2 0x"); ph(z0); ps(" 0x"); ph(c0); ps(" 0x"); ph(z1); ps(" 0x"); ph(c1); PUTC('\n');
    ps("2nd c-z nolift "); ph((uint32_t)((int32_t)(c0 & 0xFFu) - (int32_t)(z0 & 0xFFu))); PUTC(' ');
    ph((uint32_t)((int32_t)((c0 >> 8) & 0xFFu) - (int32_t)((z0 >> 8) & 0xFFu)));
    ps(" lift "); ph((uint32_t)((int32_t)(c1 & 0xFFu) - (int32_t)(z1 & 0xFFu))); PUTC(' ');
    ph((uint32_t)((int32_t)((c1 >> 8) & 0xFFu) - (int32_t)((z1 >> 8) & 0xFFu))); PUTC('\n');
    step(8, "2nd conv", r, r == 0u && (z0 & 0xFFFFu) && (c0 & 0xFFFFu) && (z1 & 0xFFFFu) && (c1 & 0xFFFFu));

    ps(bad ? "firstday FAIL " : "firstday ok"); if (bad) ph(bad); PUTC('\n');
#ifdef OF_FIRSTDAY_SIM
    ps(bad ? "** TEST FAILED **\n" : "** TEST PASSED **\n");
    UartEndSimulation();
#else
    board_uart_flush();
#endif
    for (;;) __WFI();
}
