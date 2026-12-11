/*
 * SIMULATION ONLY, NOT A BOARD PROGRAM: it prints on the host link's stream port (on the board, with nothing
 * on the header, it stops at its first line), and it converts or calibrates converters 0 and 2, which on 17m
 * breaks BOARD.md U1 (their 1.8 V sampling switch). Copy no sequence from it into a board program.
 *
 * of_adc2nd_test.c -- the second sensing peripheral beside the first, on the chip (sim/run_adc2nd.sh runs it
 * on the RTL; it needs a chip built with OF_HARDEN_ADC2ND).
 *
 * Checks:
 *  1. the second peripheral is there, 0x1000 above the first, with its reset values: 2 converters, none
 *     enabled; the first still reads 4 converters, all enabled;
 *  2. the two have registers of their own (adc_clkdiv written in one, read in both);
 *  3. each converts on its own trigger and the other stores nothing: six sample words from each, printed as
 *     "sample 0x..." (first) and "sample2 0x..." (second) for sim/adc_lane_check.py, which holds every lane
 *     against the code its converter's model reports; here only: no lane at a rail, the second's upper
 *     lanes 0;
 *  4. the interrupt lines (read as pending bits; neither is enabled at the processor): the first's sample
 *     makes interrupt 11 pend, the second's makes interrupt 12 pend (also printed, "irq2 pend 1"); whether
 *     12 was already pending after the first's sample alone is printed as "irq2 before 0" (expected) or 1;
 *  5. each peripheral samples on its own RTC's alarm: with the RTC tick made fast (the first peripheral's
 *     rtc_prescale: the tick of both) and both alarms every 8 ticks, four samples of the second arrive
 *     with no trigger, printed as "sample2 0x...", the last three 8 ticks of its own RTC apart (7 to 9 as
 *     read here, printed as "dt"; the first comes at once if an alarm was held, so the first gap is not
 *     judged), and the first has stored samples of its own meanwhile (one is printed as "sample 0x...").
 *  6. the control bits of the improved macros (register 0x100 of the second peripheral): a conversion with
 *     converter 0's zero bit set is printed as "zero2 0x...", one with converter 1's lift at 11 (after one
 *     discarded) as "lift2 0x...", one with converter 1's zero (bit 10) and converter 0's lift at 10 (bits
 *     [3:2]) as "zl2 0x..." (the third bit of each converter on sar_macro_zg; plain storage on other builds),
 *     one with all bits 0 again as "plain2 0x...". Judged here: they arrive, no lane 1 at a rail where it is
 *     not a zero. What the words must be depends on the macros of the build: sim/run_adc2nd.sh judges that (a
 *     zero reads mid-scale on sar_macro_z and sar_macro_zg).
 *  7. the dither of sensing_adc.h on the second peripheral's two lanes (h = 2, about the reset code), printed as
 *     "dither2 <clipped>": judged here, no clipping and the override registers put back; the trims each macro got
 *     at its samplings are judged by sim/run_adc2nd.sh by the macro's comparator (on comparator_bin, sar_macro_zg2:
 *     the code stepped by one, the two pins complementary; on the team's comparator: units, two codes a step).
 * Ends with "** TEST PASSED **" or "** TEST FAILED **". (The check texts are short: the program must fit
 * 4 kbyte.)
 *
 * THE SHORT PROGRAM (built with -DOF_ADC2ND_QUICK: sim/run_gl_sim.sh SW_DEFS=OF_ADC2ND_QUICK), for runs with
 * the netlist's delays, where a clock cycle costs seconds and a printed character about 560 cycles: ONE
 * trigger of each peripheral with every converter enabled, the two words printed as the full program prints
 * them ("sample 0x...", "sample2 0x...": sim/adc_lane_check.py holds every lane against its converter's own
 * code, as for the full program), both interrupt lines seen pending, each after its own peripheral's sample
 * (checks 3 and 4 above, once), and nothing else: no start line, no register test, no RTC alarm, no control
 * bits. The full program stays the test at unit delay; this one is what the timing-annotated runs can afford.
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
#define SENSING_COUNT_FAULTS
#include "../../../../../nanosoc/system/testcodes/sensing_check.h"
#include "../../sensing_adc.h"

#define BASE   ((uintptr_t)SENSING_IP_REGS_BASE)
#define BASE2  ((uintptr_t)SENSING_ADC_2ND_BASE)
#define R(b, off) SENSING_ADC_REG(b, off)
#define R_IRQEN  0x118u
#define R_RTCDR  0x200u                                  /* the RTC's time, in ticks */
#define R_ALARM  0x224u                                  /* polling period, in ticks */
#define R_PRESC  0x22Cu                                  /* first peripheral only: clock cycles per half tick */
#define NVIC_PEND (*(volatile uint32_t *)0xE000E200u)   /* interrupt set-pending register: reads the pending lines */
#define NVIC_CLRP (*(volatile uint32_t *)0xE000E280u)

static uint32_t rails(uint32_t s, uint32_t lanes)        /* lanes of s that sit at 0x00 or 0xFF */
{
    uint32_t i, n = 0;
    for (i = 0; i < lanes; i++) {
        uint32_t c = (s >> (8u * i)) & 0xFFu;
        if (c == 0u || c == 0xFFu) n++;
    }
    return n;
}

static void fire(uintptr_t base)                         /* one trigger; returns with its sample in the FIFO */
{
    uint32_t n = 0;
    R(base, SENSING_ADC_R_TRIGGER) = 1u;
    while ((R(base, SENSING_ADC_R_STATUS) & 0x3u) == 0u && ++n < SENSING_ADC_TIMEOUT) ;
    (void)sensing_adc_wait_idle(base);
}

int main(void)
{
    uint32_t was, was2, i, s, s2, bad = 0, cross = 0, d1, d2, n, presc, al1, tt[4], ss[4];

    UartStdOutInit();
#ifdef OF_ADC2ND_QUICK
    /* the short program: see the header. s, s2: the two words; d1, d2: the pending lines after each sample */
    sensing_quiesce();
    SC_CHECK(sensing_adc_2nd_present(), "2nd there");
    was = sensing_adc_quiet(BASE);
    was2 = sensing_adc_quiet(BASE2);
    sensing_adc_select(BASE2, 0x3u);
    NVIC_CLRP = (1u << 11) | (1u << 12);
    R(BASE, R_IRQEN) = 1u;
    fire(BASE);
    d1 = NVIC_PEND;
    R(BASE, R_IRQEN) = 0u;
    if (R(BASE2, SENSING_ADC_R_STATUS) & 0x3u) cross++;          /* nothing stored in the second */
    s = R(BASE, SENSING_ADC_R_SAMPLE);
    R(BASE2, R_IRQEN) = 1u;
    fire(BASE2);
    d2 = NVIC_PEND;
    R(BASE2, R_IRQEN) = 0u;
    if (R(BASE, SENSING_ADC_R_STATUS) & 0x3u) cross++;           /* nothing more stored in the first */
    s2 = R(BASE2, SENSING_ADC_R_SAMPLE);
    R(BASE, SENSING_ADC_R_FIFO_CLEAR) = 1u; R(BASE2, SENSING_ADC_R_FIFO_CLEAR) = 1u;
    NVIC_CLRP = (1u << 11) | (1u << 12);
    sp_str_hex_nl("sample ", s);
    sp_str_hex_nl("sample2 ", s2);
    SC_CHECK(rails(s, 4u) == 0u && rails(s2, 2u) == 0u && (s2 >> 16) == 0u, "2 samples, no rail");
    SC_CHECK(cross == 0u, "triggers apart");
    SC_CHECK((d1 >> 11) & 1u, "irq1 pends");
    SC_CHECK((d2 >> 12) & 1u, "irq2 pends");
    sensing_adc_select(BASE2, 0u);
    sensing_adc_resume(BASE2, was2);
    sensing_adc_resume(BASE, was);
    (void)i; (void)bad; (void)n; (void)presc; (void)al1; (void)tt; (void)ss;
    sc_finish("of_adc2nd_test");
    return 0;
#else
    sp_str("of_adc2nd_test: start\n");
    sensing_quiesce();

    /* 1. there, with its reset values (read before anything is written to it) */
    SC_CHECK(sensing_adc_2nd_present() && R(BASE2, SENSING_ADC_R_INST_NUM) == 2u, "2nd: 2 converters");
    SC_CHECK(R(BASE2, SENSING_ADC_R_INST_EN) == 0u, "2nd: none enabled at reset");
    SC_CHECK(R(BASE, SENSING_ADC_R_INST_NUM) == 4u && R(BASE, SENSING_ADC_R_INST_EN) == 0xFu, "1st: 4, all enabled");
    was = sensing_adc_quiet(BASE);
    was2 = sensing_adc_quiet(BASE2);

    /* 2. registers of their own */
    d1 = R(BASE, SENSING_ADC_R_CLKDIV); d2 = R(BASE2, SENSING_ADC_R_CLKDIV);
    R(BASE2, SENSING_ADC_R_CLKDIV) = d2 + 2u;
    SC_CHECK(d1 == d2 && R(BASE, SENSING_ADC_R_CLKDIV) == d1 && R(BASE2, SENSING_ADC_R_CLKDIV) == d2 + 2u, "clkdiv apart");
    R(BASE2, SENSING_ADC_R_CLKDIV) = d2;

    /* 3. each on its own trigger */
    sensing_adc_select(BASE2, 0x3u);
    for (i = 0; i < 6u; i++) {
        if (sensing_adc_convert(BASE, &s) != 0) bad++;
        if (R(BASE2, SENSING_ADC_R_STATUS) & 0x3u) cross++;          /* nothing stored in the second */
        if (sensing_adc_convert(BASE2, &s2) != 0) bad++;
        if (R(BASE, SENSING_ADC_R_STATUS) & 0x3u) cross++;           /* nothing stored in the first */
        sp_str_hex_nl("sample ", s);
        sp_str_hex_nl("sample2 ", s2);
        if (rails(s, 4u) || rails(s2, 2u) || (s2 >> 16)) bad++;
    }
    SC_CHECK(bad == 0u, "12 samples, no rail");
    SC_CHECK(cross == 0u, "triggers apart");

    /* 4. the interrupt lines at the processor (not enabled there: only the pending bits are read) */
    NVIC_CLRP = (1u << 11) | (1u << 12);
    R(BASE, R_IRQEN) = 1u;
    fire(BASE);
    s = NVIC_PEND;
    R(BASE, R_IRQEN) = 0u;
    R(BASE2, R_IRQEN) = 1u;
    fire(BASE2);
    s2 = NVIC_PEND;
    R(BASE2, R_IRQEN) = 0u;
    R(BASE, SENSING_ADC_R_FIFO_CLEAR) = 1u; R(BASE2, SENSING_ADC_R_FIFO_CLEAR) = 1u;
    NVIC_CLRP = (1u << 11) | (1u << 12);
    SC_CHECK((s >> 11) & 1u, "irq1 pends");
    sp_str("irq2 pend "); sp_dec((s2 >> 12) & 1u); sp_nl();
    sp_str("irq2 before "); sp_dec((s >> 12) & 1u); sp_nl();    /* with only the first's sample: expected 0 */
    SC_CHECK((s2 >> 12) & 1u, "irq2 pends");

    /* 5. its own alarm: a fast tick (64 clock cycles a half tick), a sample every 8 ticks, no trigger */
    presc = R(BASE, R_PRESC);
    al1 = R(BASE, R_ALARM);
    R(BASE, R_PRESC) = 64u;
    R(BASE, R_ALARM) = 8u;
    R(BASE2, R_ALARM) = 8u;
    R(BASE, SENSING_ADC_R_RTC_CTRL) = 1u;
    R(BASE2, SENSING_ADC_R_RTC_CTRL) = 1u;
    bad = 0;
    for (i = 0; i < 4u; i++) {                                /* nothing printed in here: a line on the UART */
        n = 0;                                                /* takes longer than the period */
        while ((R(BASE2, SENSING_ADC_R_STATUS) & 0x3u) == 0u && ++n < SENSING_ADC_TIMEOUT) ;
        tt[i] = R(BASE2, R_RTCDR);
        ss[i] = R(BASE2, SENSING_ADC_R_SAMPLE);
        if (n >= SENSING_ADC_TIMEOUT) bad++;
    }
    R(BASE2, SENSING_ADC_R_RTC_CTRL) = 0u;
    R(BASE, SENSING_ADC_R_RTC_CTRL) = 0u;
    (void)sensing_adc_wait_idle(BASE2);
    (void)sensing_adc_wait_idle(BASE);
    for (i = 0; i < 4u; i++) {
        sp_str_hex_nl("sample2 ", ss[i]);
        if (rails(ss[i], 2u)) bad++;
        if (i) { sp_str("dt "); sp_dec(tt[i] - tt[i - 1u]); sp_nl(); }
        if (i >= 2u && (tt[i] - tt[i - 1u] < 7u || tt[i] - tt[i - 1u] > 9u)) bad++;
    }
    s = 0u;
    n = R(BASE, SENSING_ADC_R_STATUS) & 0x3u;                 /* the first's own polled samples */
    if (n) { s = R(BASE, SENSING_ADC_R_SAMPLE); sp_str_hex_nl("sample ", s); }
    R(BASE2, SENSING_ADC_R_FIFO_CLEAR) = 1u; R(BASE, SENSING_ADC_R_FIFO_CLEAR) = 1u;
    R(BASE2, R_ALARM) = 5u;
    R(BASE, R_ALARM) = al1;
    R(BASE, R_PRESC) = presc;
    SC_CHECK(bad == 0u, "2nd: 4 polled, 8 ticks apart");
    SC_CHECK(n != 0u && rails(s, 4u) == 0u, "1st polled on its own RTC");

    /* 6. the improved macros' control bits: written, then a conversion at once */
    bad = 0;
    R(BASE2, SENSING_ADC_R_AUX) = SENSING_ADC_AUX_ZERO0;
    if (sensing_adc_convert(BASE2, &s2) != 0 || rails(s2 >> 8, 1u)) bad++;
    sp_str_hex_nl("zero2 ", s2);
    R(BASE2, SENSING_ADC_R_AUX) = SENSING_ADC_AUX_LIFT1(3u);
    if (sensing_adc_convert(BASE2, &s2) != 0) bad++;            /* one discarded after a change of the lift */
    if (sensing_adc_convert(BASE2, &s2) != 0 || rails(s2, 2u)) bad++;
    sp_str_hex_nl("lift2 ", s2);
    R(BASE2, SENSING_ADC_R_AUX) = SENSING_ADC_AUX_ZERO1 | SENSING_ADC_AUX_LIFT0(2u);
    if (sensing_adc_convert(BASE2, &s2) != 0 || rails(s2, 1u)) bad++;
    sp_str_hex_nl("zl2 ", s2);
    R(BASE2, SENSING_ADC_R_AUX) = 0u;
    if (sensing_adc_convert(BASE2, &s2) != 0 || rails(s2, 2u)) bad++;
    sp_str_hex_nl("plain2 ", s2);
    SC_CHECK(bad == 0u, "aux bits: 5 conversions");

    /* 7. the dither (sensing_adc.h) on the second peripheral, both lanes, h = 2 about the reset code: on a lane
     *    of sensing_adc_bin_lanes() (comparator_bin) the code steps by one with the two pins complementary.
     *    of_adc2nd_aux_mon.sv prints each converter's trims at its samplings and run_adc2nd.sh judges the
     *    sequence by the macro's comparator; here: no clipping, the override registers put back */
    d1 = R(BASE2, SENSING_ADC_TRIM_A_OVR_OFFSET); d2 = R(BASE2, SENSING_ADC_TRIM_B_OVR_OFFSET);
    presc = R(BASE2, SENSING_ADC_TRIM_OVR_EN_OFFSET);
    n = (uint32_t)sensing_adc_dither_mean(BASE2, 0x3u, 2u, SENSING_ADC_CENTRE_BAL, (int32_t *)tt);
    sp_str("dither2 "); sp_dec(n); sp_nl();
    SC_CHECK(n == 0u && R(BASE2, SENSING_ADC_TRIM_A_OVR_OFFSET) == d1 && R(BASE2, SENSING_ADC_TRIM_B_OVR_OFFSET) == d2
             && R(BASE2, SENSING_ADC_TRIM_OVR_EN_OFFSET) == presc, "2nd dither, put back");

    /* as found: the second's converters off again, polling as it was */
    sensing_adc_select(BASE2, 0u);
    sensing_adc_resume(BASE2, was2);
    sensing_adc_resume(BASE, was);
    sc_finish("of_adc2nd_test");
    return 0;
#endif
}
