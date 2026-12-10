/*
 * SIMULATION ONLY, NOT A BOARD PROGRAM: it prints on the host link's stream port (on the board, with nothing
 * on the header, it stops at its first line), and it converts or calibrates converters 0 and 2, which on 17m
 * breaks BOARD.md U1 (their 1.8 V sampling switch). Copy no sequence from it into a board program.
 *
 * of_adc_dither.c -- the firmware accuracy helpers of ../../sensing_adc.h on the four-converter chip, in
 * simulation: sim/run_adc_dither.sh runs it (RTL, the macros' behavioural model in its external-input mode,
 * driven by sim/of_adc_input_mon.sv from the peripheral's input-select register, amux 0x104, as a board's
 * analog multiplexer would be).
 *
 * The bench's inputs (of_adc_input_mon.sv), every converter alike: channel 0 VINP - VINN = 0.30 LSB, channel 1
 * 0.55 LSB (a quarter of an LSB more), channel 2 zero (the board's zero switch), channel 3 +1.000 V; converter 3
 * has a comparator offset of +45 mV, beyond the trim's range; the model's gain is +1.46 % and its trim moves
 * 2.1 mV a unit (the core's law), as measured on the extracted macros.
 *
 * Checks:
 *  1. a quarter-LSB step: one conversion gives the same code on both sides of it, the mean of 17 dithered
 *     conversions moves by 0.25 code (within 0.09) on every converter;
 *  2. the override registers and the trims are as they were after every dithered read;
 *  3. converter 3's calibration ends at an end stop, and its offset measured against the zero is +45 mV
 *     (within 3 mV); every converter then reads the +1.000 V input within 3.5 mV (a quarter LSB) with its
 *     offset subtracted and the gain taken out, where the same mean without the gain correction is off by
 *     more than 10 mV;
 *  4. the timing helper writes adc_clkdiv 4 / 8 / 16 / 32 for common modes of 700 / 650 / 630 / 600 mV at
 *     10 MHz and reports 500 mV as outside the rule.
 * Ends with "** TEST PASSED **" or "** TEST FAILED **". (Its check texts are short: the program must fit 4 kbyte.)
 * Printed means are x256 (A17 = input A, 17 dithered conversions; Z = zero; K = +1 V).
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

#define BASE ((uintptr_t)SENSING_IP_REGS_BASE)
#define VREF_UV 1800000u

static void channel(uint32_t c)                 /* the bench's input select (a board's mux) */
{
    (void)sensing_adc_wait_idle(BASE);
    SENSING_IP_REGS->amux = c;
}

static uint32_t absdiff(int32_t a, int32_t b) { return (uint32_t)(a > b ? a - b : b - a); }

static void show(const char *what, const int32_t v[4])
{
    uint32_t i;
    sp_str(what);
    for (i = 0; i < 4u; i++) { sp_str(" "); sp_dec((uint32_t)v[i]); }
    sp_nl();
}

int main(void)
{
    uint32_t was, i, s0, s1, sa, sb, se, ra, rb, ok;
    int32_t mA[4], mB[4], m7A[4], m7B[4], mZ[4], mK[4], off[4], uv[4];
    int r;

    UartStdOutInit();
    sp_str("of_adc_dither: start\n");
    sensing_quiesce();
    was = sensing_adc_quiet(BASE);
    SC_CHECK(SENSING_IP_REGS->adc_inst_num == 4u, "4 converters");
    sensing_adc_select(BASE, 0xFu);
    sa = SENSING_IP_REGS->adc_trima_ovr; sb = SENSING_IP_REGS->adc_trimb_ovr; se = SENSING_IP_REGS->adc_trim_ovr;
    ra = SENSING_IP_REGS->adc_trima; rb = SENSING_IP_REGS->adc_trimb;

    /* 1. a quarter-LSB step (means in 1/256 code: 0.25 code = 64) */
    channel(0u);
    SC_CHECK(sensing_adc_convert(BASE, &s0) == 0, "conv A");
    r = sensing_adc_dither_mean(BASE, 0xFu, 8u, SENSING_ADC_CENTRE_BAL, mA);
    SC_CHECK(r == 0, "dither A");
    (void)sensing_adc_dither_mean(BASE, 0xFu, 3u, SENSING_ADC_CENTRE_BAL, m7A);
    channel(1u);
    SC_CHECK(sensing_adc_convert(BASE, &s1) == 0, "conv B");
    r = sensing_adc_dither_mean(BASE, 0xFu, 8u, SENSING_ADC_CENTRE_BAL, mB);
    SC_CHECK(r == 0, "dither B");
    (void)sensing_adc_dither_mean(BASE, 0xFu, 3u, SENSING_ADC_CENTRE_BAL, m7B);
    sp_str_hex_nl("A1 ", s0);
    sp_str_hex_nl("B1 ", s1);
    show("A17", mA);
    show("B17", mB);
    show("A7", m7A);
    show("B7", m7B);
    SC_CHECK(s0 == s1, "1 conv: A, B same code");
    ok = 1;
    for (i = 0; i < 4u; i++) if (absdiff(mB[i] - mA[i], 64) > 24u) ok = 0;
    SC_CHECK(ok, "17-pt mean: +0.25 code");

    /* 2. everything put back */
    SC_CHECK(SENSING_IP_REGS->adc_trima_ovr == sa && SENSING_IP_REGS->adc_trimb_ovr == sb &&
             SENSING_IP_REGS->adc_trim_ovr == se, "override restored");
    SC_CHECK(SENSING_IP_REGS->adc_trima == ra && SENSING_IP_REGS->adc_trimb == rb,
             "trims restored");

    /* 3. calibration at the zero, the digital offset, the gain */
    channel(2u);
    SENSING_IP_REGS->adc_cal = 0xFu;
    SC_CHECK(sensing_adc_convert(BASE, &s0) == 0 && s0 == 0u, "cal at zero");
    SENSING_IP_REGS->adc_cal = 0u;
    (void)sensing_adc_convert(BASE, &s0);                               /* discarded (BOARD.md C2) */
    rb = SENSING_IP_REGS->adc_trimb;
    sp_str_hex_nl("cal trimb ", rb);
    SC_CHECK(SENSING_TRIM_AT_END(SENSING_TRIM_LANE(rb, 3u)) && !SENSING_TRIM_AT_END(SENSING_TRIM_LANE(rb, 1u)),
             "cal end stop: 3 yes, 1 no");
    (void)sensing_adc_dither_mean(BASE, 0xFu, 8u, SENSING_ADC_CENTRE_BAL, mZ);
    for (i = 0; i < 4u; i++) off[i] = sensing_adc_offset_q8(mZ[i]);
    show("Z17", mZ);
    uv[3] = sensing_adc_uv(mZ[3], 0, VREF_UV);
    sp_str("off3 uV "); sp_dec((uint32_t)uv[3]); sp_nl();
    SC_CHECK(absdiff(uv[3], 45000) <= 3000u, "offset 3: 45 mV");
    channel(3u);
    (void)sensing_adc_dither_mean(BASE, 0xFu, 8u, SENSING_ADC_CENTRE_BAL, mK);
    show("K17", mK);
    ok = 1;
    for (i = 0; i < 4u; i++) {
        uv[i] = sensing_adc_uv(mK[i], off[i], VREF_UV);
        if (absdiff(uv[i], 1000000) > 3500u) ok = 0;
    }
    show("K uV", uv);
    SC_CHECK(ok, "1 V within 3.5 mV");
    ok = 1;
    for (i = 0; i < 4u; i++) {
        int32_t naive = ((mK[i] - off[i] - SENSING_ADC_ZERO_Q8) * 14062) / 256;   /* no gain correction */
        if (absdiff(naive, 1000000) < 10000u) ok = 0;
    }
    SC_CHECK(ok, "no gain corr: >10 mV off");

    /* 4. the timing helper (board clock 10 MHz) */
    SC_CHECK(sensing_adc_set_timing(BASE, 700u, 10000u) == 4 && SENSING_IP_REGS->adc_clkdiv == 4u, "cm 700: 4");
    SC_CHECK(sensing_adc_set_timing(BASE, 660u, 10000u) == 8 && SENSING_IP_REGS->adc_clkdiv == 8u, "cm 660: 8");
    SC_CHECK(sensing_adc_set_timing(BASE, 640u, 10000u) == 16 && SENSING_IP_REGS->adc_clkdiv == 16u, "cm 640: 16");
    SC_CHECK(sensing_adc_set_timing(BASE, 620u, 10000u) == 32 && SENSING_IP_REGS->adc_clkdiv == 32u, "cm 620: 32");
    SC_CHECK(sensing_adc_set_timing(BASE, 500u, 10000u) == -1 && SENSING_IP_REGS->adc_clkdiv == 32u &&
             SENSING_IP_REGS->adc_samplediv >= 2u, "cm 500: out of rule");
    (void)sensing_adc_set_timing(BASE, 700u, 10000u);

    sensing_adc_resume(BASE, was);
    sc_finish("of_adc_dither");
    return 0;
}
