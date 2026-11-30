/*
 * sensing_cal_poll_test.c - a calibration requested while autonomous polling
 * runs.
 *
 * adc_cal (0x10C) bit 0 makes the conversions that start while it is set run
 * the comparator calibration, which returns 0x00. sensing_cal_test only
 * calibrates on a manual trigger with polling paused; in use, firmware sets
 * adc_cal between two autonomous samples and clears it after the next one.
 *
 * Period 2. Three ordinary samples, then adc_cal = 1 just after a sample (the
 * conversion the SAR ADC runs after a sample, unasked, has already started,
 * so it is unaffected). Checks:
 *   - the next autonomous sample reads 0x00 and arrives on schedule (within
 *     the next period plus one second: a calibration takes 672 cycles);
 *   - with adc_cal cleared again, the samples after it are ordinary ones
 *     (8-bit, not all 0x00) and still 2 s apart, so polling went on;
 *   - no sample was dropped and no conversion timed out (STATUS[6]).
 * The conversion the ADC runs unasked after the calibration also calibrates
 * (adc_cal is still set when it starts), but its result is never written to
 * the FIFO: the next autonomous conversion overwrites it.
 *
 * Tick: one RTC second is 1000 clock cycles here, longer than a calibration.
 * Ends with "** TEST PASSED **".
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
#include "../sensing_check.h"
#define ST_PRESCALE 500u
#include "../sensing_timing.h"

#define PERIOD 2u
#define N_AFTER 4u

int main(void)
{
    uint32_t t_pre[3], s_pre[3], t_cal = 0, s_cal = 0xFFFFFFFFu, t_set = 0;
    uint32_t t_post[N_AFTER], s_post[N_AFTER], n_post = 0, i, got = 1, nonzero = 0, ok8 = 1, ok_gap, dropped, timed_out;

    UartStdOutInit();
    sp_str("sensing_cal_poll_test: start\n");

    st_setup(PERIOD);
    sensing_clear_fifo();
    st_wait_sample(PERIOD + 2u, &t_set);         /* first sample after the re-arm */
    st_drain();

    for (i = 0; i < 3u; i++) {
        if (!st_wait_sample(PERIOD + 2u, &t_pre[i])) { got = 0; s_pre[i] = 0; continue; }
        s_pre[i] = SENSING_IP_REGS->measurement_low;
        st_drain();
    }
    /* just after the last ordinary sample: calibrate the next conversion */
    SENSING_IP_REGS->adc_cal = ADC_CAL_ENABLE;
    t_set = st_now();
    if (st_wait_sample(PERIOD + 2u, &t_cal)) {
        s_cal = SENSING_IP_REGS->measurement_low;
        SENSING_IP_REGS->adc_cal = 0u;
        st_drain();
    } else {
        got = 0;
        SENSING_IP_REGS->adc_cal = 0u;
    }
    for (i = 0; i < N_AFTER; i++) {
        if (!st_wait_sample(PERIOD + 2u, &t_post[i])) break;
        s_post[i] = SENSING_IP_REGS->measurement_low;
        st_drain();
        n_post++;
    }
    /* Read the sticky flags now: polling goes on while the results print, and
     * on the FPGA printing takes long enough to fill the FIFO. */
    dropped   = sensing_sample_dropped();
    timed_out = sensing_adc_timed_out();

    sp_str("  before:"); for (i = 0; i < 3u; i++) { sp_ch(' '); sp_hex(s_pre[i]); } sp_nl();
    sp_str("  adc_cal set at "); sp_dec(t_set); sp_str(", calibration sample "); sp_hex(s_cal);
    sp_str(" at "); sp_dec(t_cal); sp_nl();
    sp_str("  after:"); for (i = 0; i < n_post; i++) { sp_ch(' '); sp_hex(s_post[i]); } sp_nl();
    st_print_list("after, times", t_post, n_post);

    for (i = 0; i < n_post; i++) {
        if (s_post[i] > 0xFFu) ok8 = 0;
        if (s_post[i] != 0u) nonzero++;
    }
    ok_gap = (n_post == N_AFTER);
    for (i = 1; i < n_post; i++) if (t_post[i] - t_post[i - 1] != PERIOD) ok_gap = 0;

    SC_CHECK(got && t_pre[1] - t_pre[0] == PERIOD && t_pre[2] - t_pre[1] == PERIOD, "ordinary samples 2 s apart before");
    SC_CHECK(s_cal == 0u, "the autonomous sample after adc_cal = 1 reads 0x00");
    SC_CHECK(got && t_cal - t_pre[2] <= PERIOD + 1u, "the calibration sample arrives on schedule");
    SC_CHECK(n_post == N_AFTER && ok8 && nonzero > 0u, "ordinary samples again after adc_cal = 0");
    SC_CHECK(ok_gap && t_post[0] - t_cal == PERIOD, "polling goes on, 2 s apart, after the calibration");
    SC_CHECK(!dropped, "no sample dropped");
    SC_CHECK(!timed_out, "no conversion timed out");

    st_restore();
    sc_finish("sensing_cal_poll_test");
    return 0;
}
