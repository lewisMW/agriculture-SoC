/*
 * SIMULATION ONLY, NOT A BOARD PROGRAM: it prints on the host link's stream port (on the board, with nothing
 * on the header, it stops at its first line), and it converts or calibrates converters 0 and 2, which on 17m
 * breaks BOARD.md U1 (their 1.8 V sampling switch). Copy no sequence from it into a board program.
 *
 * of_adc_clkdiv.c -- the ADC clock divider at run-time settings other than the reset values: sim/run_adc_clkdiv.sh
 * runs it (RTL, the routed netlist at unit delay, and with the netlist's delays).
 *
 * With polling off and the ADC idle, for each pair (adc_clkdiv 0x110, adc_samplediv 0x114) = (4, 8) the reset
 * pair, (16, 0) (0: the sampling as long as the conversion's half period), (32, 32), (5, 9), (2, 2) and (255, 255)
 * the slowest: write the two registers, read them back, trigger once and print the sample word ("sample 0x...":
 * sim/adc_lane_check.py holds every lane against the code its converter's model reports). The bench gives every
 * converter the same DC input (the model's dc mode), so every setting's word must be the reset pair's: checked
 * here. (2, 2) is below the macros' 400 ns half period at the board's 10 MHz: the logic must run cleanly there, a
 * real macro would not convert right (said in the output). The sar_clk half period each setting gives is measured
 * by the glitch monitor (sim/adc_glitch_mon.sv, +glitch_conv_log) and judged by the runner. Each setting is
 * written when the converters have really stopped (wait_stopped(): status idle is not enough).
 * Built with -DOF_ADC_CLKDIV_SHORT (the runs with delays): (4, 8), (16, 0), (5, 9), (2, 2); the two longest, (32, 32)
 * and (255, 255), are left to the runs without delays (a run with delays simulates about 1 us of chip time a second).
 * On a chip with the second sensing peripheral (a header that knows it) its divider is set to OTHER values than the
 * first's at the same time, (5, 9) against the first's (16, 8): each converts, "sample2 0x..." is printed, and the
 * monitor shows each peripheral's clock following its own registers.
 * Ends with "** TEST PASSED **" or "** TEST FAILED **".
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
#define R(b, off) SENSING_ADC_REG(b, off)

#ifdef OF_ADC_CLKDIV_SHORT
static const uint8_t cd_set[] = {4u, 16u, 5u, 2u};
static const uint8_t sd_set[] = {8u, 0u, 9u, 2u};
#define NSET 4u
#else
static const uint8_t cd_set[] = {4u, 16u, 32u, 5u, 2u, 255u};
static const uint8_t sd_set[] = {8u, 0u, 32u, 9u, 2u, 255u};
#define NSET 6u
#endif

/* The converters really stopped: status[3:2] reads 0 while the second conversion the logic starts at the end of
 * a trigger still runs, and a divider written then changes that run's clock. So: status idle, then a bounded
 * wait from the two divider registers, a conversion's length (2 x s' + 20 x c PCLK cycles, s' = adc_samplediv
 * or adc_clkdiv when it is 0; this program never calibrates; each status read takes 2 PCLK cycles at least). */
static void wait_stopped(uintptr_t base)
{
    uint32_t cd = R(base, SENSING_ADC_R_CLKDIV) & 0xFFu, sd = R(base, SENSING_ADC_R_SAMPLEDIV) & 0xFFu, n;
    if (cd == 0u) cd = 4u;
    if (sd == 0u) sd = cd;
    n = (2u * sd + 20u * cd) / 2u + 4u;
    (void)sensing_adc_wait_idle(base);
    while (n--) (void)R(base, SENSING_ADC_R_STATUS);
}

static void setting(uintptr_t base, uint32_t cd, uint32_t sd)
{
    wait_stopped(base);
    R(base, SENSING_ADC_R_CLKDIV) = cd;
    R(base, SENSING_ADC_R_SAMPLEDIV) = sd;
}

int main(void)
{
    uint32_t was, k, s, s0 = 0, bad = 0, rb = 0, diff = 0;

    UartStdOutInit();
    sp_str("of_adc_clkdiv: start\n");
    sensing_quiesce();
    was = sensing_adc_quiet(BASE);
    for (k = 0; k < NSET; k++) {
        setting(BASE, cd_set[k], sd_set[k]);
        if ((R(BASE, SENSING_ADC_R_CLKDIV) & 0xFFu) != cd_set[k] || (R(BASE, SENSING_ADC_R_SAMPLEDIV) & 0xFFu) != sd_set[k]) rb++;
        sp_str("clkdiv "); sp_dec(cd_set[k]); sp_str(" samplediv "); sp_dec(sd_set[k]);
        if (cd_set[k] < 4u) sp_str(" (below 400 ns at 10 MHz: logic only)");
        sp_nl();
        if (sensing_adc_convert(BASE, &s) != 0) bad++;
        sp_str_hex_nl("sample ", s);
        if (k == 0) s0 = s;
        else if (s != s0) diff++;
    }
    SC_CHECK(rb == 0u, "registers read back");
    SC_CHECK(bad == 0u, "every setting converted");
    SC_CHECK(diff == 0u, "same word at every setting");
#ifdef SENSING_ADC_2ND_BASE
    if (sensing_adc_2nd_present()) {                      /* the second peripheral: its own divider */
        uint32_t was2 = sensing_adc_quiet(SENSING_ADC_2ND_BASE), s2 = 0;
        sensing_adc_select(SENSING_ADC_2ND_BASE, 0x3u);
        setting(BASE, 16u, 8u);
        setting(SENSING_ADC_2ND_BASE, 5u, 9u);
        sp_str("clkdiv 16 samplediv 8, second 5 9\n");
        bad = 0;
        if (sensing_adc_convert(BASE, &s) != 0) bad++;
        if (sensing_adc_convert(SENSING_ADC_2ND_BASE, &s2) != 0) bad++;
        sp_str_hex_nl("sample ", s);
        sp_str_hex_nl("sample2 ", s2);
        SC_CHECK(bad == 0u && (R(SENSING_ADC_2ND_BASE, SENSING_ADC_R_CLKDIV) & 0xFFu) == 5u
                 && (R(BASE, SENSING_ADC_R_CLKDIV) & 0xFFu) == 16u, "two dividers apart");
        setting(SENSING_ADC_2ND_BASE, 4u, 8u);
        sensing_adc_select(SENSING_ADC_2ND_BASE, 0u);
        sensing_adc_resume(SENSING_ADC_2ND_BASE, was2);
    }
#endif
    setting(BASE, 4u, 8u);                                /* the reset values again */
    sensing_adc_resume(BASE, was);
    sc_finish("of_adc_clkdiv");
    return 0;
}
