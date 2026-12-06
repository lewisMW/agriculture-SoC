/*
 * sensing_poll_pause_test.c - pausing and resuming autonomous polling
 * (rtc_ctrl bit 0, 0x228).
 *
 * rtc_control_2's rules (see its header): while polling is paused the RTC
 * keeps counting and the armed alarm still fires in the PL031 (STATUS[5]
 * shows it), but no conversion starts. On resume:
 *   - if the alarm fired while paused, it is serviced at once (one sample) and
 *     the next alarm is armed from the time of resuming;
 *   - if it had not fired yet, the original target stands: resuming does not
 *     move the next sample.
 *
 *   1. Long pause: period 2. Right after a sample, pause for 7 s. No sample
 *      arrives and the alarm is pending. Resuming gives a sample in the same
 *      second, and the next ones 2 s apart from there.
 *   2. Short pause: period 5. Right after a sample at time T, pause for 2 s,
 *      resume. No alarm is pending, and the next sample comes at T + 5, as if
 *      there had been no pause.
 *   3. Toggling: period 1, rtc_ctrl written 0 then 1 two hundred times in a
 *      row. Polling still runs afterwards, a sample every second, with no
 *      sample dropped.
 *
 * Tick: one RTC second is 500 clock cycles (sensing_timing.h). Times are
 * recorded first and printed afterwards. Ends with "** TEST PASSED **".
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
#include "../sensing_timing.h"

int main(void)
{
    uint32_t ts = 0, tp, tr, t1 = 0, t2 = 0, t3 = 0, i, pend1, empty1, pend2, early2, got;
    uint32_t tt[4] = { 0, 0, 0, 0 }, ng, ok_gap, dropped = 0;

    UartStdOutInit();
    sp_str("sensing_poll_pause_test: start\n");

    /* 1: long pause, the alarm fires while paused */
    st_setup(2u);
    sensing_clear_fifo();
    got = st_wait_sample(4u, &ts);
    st_drain();
    sensing_polling_disable();
    tp = st_now();
    st_wait_until(tp + 7u, 8u);
    sensing_wait_adc_idle();
    empty1 = sensing_fifo_empty();
    pend1  = sensing_rtc_intr();
    sensing_polling_enable();
    tr = st_now();
    got = st_wait_sample(2u, &t1) && got;
    st_drain();
    got = st_wait_sample(3u, &t2) && got;
    st_drain();
    got = st_wait_sample(3u, &t3) && got;
    st_drain();
    /* Read the sticky drop flag before printing: polling goes on while the
     * results print, and on the FPGA printing takes long enough to fill the
     * FIFO. Each timed section starts with the FIFO cleared. */
    dropped |= sensing_sample_dropped();
    sp_str("  long pause: paused at "); sp_dec(tp); sp_str(", resumed at "); sp_dec(tr);
    sp_str(", samples at "); sp_dec(t1); sp_ch(' '); sp_dec(t2); sp_ch(' '); sp_dec(t3); sp_nl();
    SC_CHECK(empty1, "no sample while paused");
    SC_CHECK(pend1, "the alarm fired while paused (STATUS[5])");
    SC_CHECK(got && t1 == tr, "resuming services the pending alarm at once");
    SC_CHECK(got && t2 - t1 == 2u && t3 - t2 == 2u, "then a sample every 2 s, counted from the resume");

    /* 2: short pause, before the alarm is due */
    st_setup(5u);
    sensing_clear_fifo();
    got = st_wait_sample(7u, &ts);
    st_drain();
    got = st_wait_sample(6u, &ts) && got;    /* a sample at T, on the 5 s period */
    st_drain();
    sensing_polling_disable();
    tp = st_now();
    st_wait_until(tp + 2u, 3u);
    pend2  = sensing_rtc_intr();
    early2 = !sensing_fifo_empty();
    sensing_polling_enable();
    tr = st_now();
    got = st_wait_sample(5u, &t1) && got;
    st_drain();
    dropped |= sensing_sample_dropped();
    sp_str("  short pause: sample at "); sp_dec(ts); sp_str(", paused "); sp_dec(tp);
    sp_str("-"); sp_dec(tr); sp_str(", next sample at "); sp_dec(t1); sp_nl();
    SC_CHECK(!pend2 && !early2, "short pause: no alarm and no sample before the target");
    SC_CHECK(got && t1 - ts == 5u, "short pause: next sample still 5 s after the last one");

    /* 3: rapid toggling */
    st_setup(1u);
    sensing_clear_fifo();
    st_wait_sample(3u, &ts);
    st_drain();
    for (i = 0; i < 200u; i++) { sensing_polling_disable(); sensing_polling_enable(); }
    /* the loop takes a few RTC seconds: start counting from a fresh sample */
    st_drain();
    st_wait_sample(3u, &ts);
    st_drain();
    ng = 0;
    for (i = 0; i < 4u; i++) {
        if (!st_wait_sample(3u, &tt[i])) break;
        st_drain();
        ng++;
    }
    dropped |= sensing_sample_dropped();
    ok_gap = (ng == 4u);
    for (i = 1; i < ng; i++) if (tt[i] - tt[i - 1] != 1u) ok_gap = 0;
    st_print_list("after toggling, samples at", tt, ng);
    SC_CHECK(ok_gap, "after 200 pause/resume pairs: a sample every second");
    SC_CHECK(!dropped, "no sample dropped");

    st_restore();
    sc_finish("sensing_poll_pause_test");
    return 0;
}
