/*
 * SIMULATION ONLY, NOT A BOARD PROGRAM: it prints on the host link's stream port (on the board, with nothing
 * on the header, it stops at its first line), and it converts or calibrates converters 0 and 2, which on 17m
 * breaks BOARD.md U1 (their 1.8 V sampling switch). Copy no sequence from it into a board program.
 *
 * of_adc_quiet.c -- "idle by the status bits" is not "the converters have stopped": sim/run_adc_quiet.sh runs it
 * on the chip's RTL, the macros' models with equal inputs (dc 0) and a comparator offset, so that a calibration
 * ends on a code other than the reset 16.
 *
 * A calibration trigger runs TWO calibrations (the state machine holds the converters' enable until it has seen
 * the first result); status[3:2] reads 0 as soon as the first has pushed its sample, while the second searches
 * the trims again from the start. For each sensing peripheral the chip has: adc_cal = all its lanes, one trigger
 * through sensing_adc_convert() (sensing_adc.h: it returns when the second run has ended), adc_cal = 0, then
 * adc_trimb (0x134) read 32 times at once and once more long after: every one of the 32 must be that last value,
 * the calibration's result. Printed: "<peripheral> trimb 0x... first read 0x... reads not the result <n>".
 * Built with -DOF_ADC_QUIET_OLD (the control): the trigger is waited for the old way (status idle only), and the
 * run must FAIL: reads taken then show the second calibration's trial codes.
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

#ifdef OF_ADC_QUIET_OLD
static int convert_old(uintptr_t base, uint32_t *sample)       /* sensing_adc_convert() as it was */
{
    uint32_t n = 0;
    R(base, SENSING_ADC_R_TRIGGER) = 1u;
    while ((R(base, SENSING_ADC_R_STATUS) & 0x03u) == 0u)
        if (++n >= SENSING_ADC_TIMEOUT) return -1;
    *sample = R(base, SENSING_ADC_R_SAMPLE);
    return sensing_adc_wait_idle(base);
}
#endif

static uint32_t calibrate_and_read(uintptr_t base, uint32_t lanes, const char *tag)
{
    uint32_t s, v[32], fin, k, bad = 0;
    R(base, SENSING_ADC_R_CAL) = lanes;
#ifdef OF_ADC_QUIET_OLD
    if (convert_old(base, &s) != 0) bad = 99u;
#else
    if (sensing_adc_convert(base, &s) != 0) bad = 99u;
#endif
    R(base, SENSING_ADC_R_CAL) = 0u;
    for (k = 0; k < 32u; k++) v[k] = R(base, SENSING_ADC_TRIM_B_OFFSET);
    for (k = 0; k < 4000u; k++) (void)R(base, SENSING_ADC_R_STATUS);    /* long after any second run */
    fin = R(base, SENSING_ADC_TRIM_B_OFFSET);
    for (k = 0; k < 32u; k++) if (v[k] != fin) bad++;
    sp_str(tag); sp_str_hex_nl(" trimb ", fin);
    sp_str_hex_nl("  first read ", v[0]);
    sp_str("  reads not the result "); sp_dec(bad); sp_nl();
    return bad;
}

int main(void)
{
    uint32_t was, was2 = 0, n1, n2 = 0;

    UartStdOutInit();
    sp_str("of_adc_quiet: start\n");
    sensing_quiesce();
    was = sensing_adc_quiet(BASE);
    n1 = calibrate_and_read(BASE, 0x0Fu, "1st");
    SC_CHECK(n1 == 0u, "1st: trims after a calibration are its result");
    if (sensing_adc_2nd_present()) {
        was2 = sensing_adc_quiet(SENSING_ADC_2ND_BASE);
        sensing_adc_select(SENSING_ADC_2ND_BASE, 0x3u);
        n2 = calibrate_and_read(SENSING_ADC_2ND_BASE, 0x3u, "2nd");
        SC_CHECK(n2 == 0u, "2nd: trims after a calibration are its result");
        sensing_adc_select(SENSING_ADC_2ND_BASE, 0u);
        sensing_adc_resume(SENSING_ADC_2ND_BASE, was2);
    }
    sensing_adc_resume(BASE, was);
    sc_finish("of_adc_quiet");
    return 0;
}
