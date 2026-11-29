/*
 * sensing_poll_period_test.c - the autonomous poll period is exact.
 *
 * rtc_alarm_offset sets the time between autonomous samples, in RTC seconds.
 * The other tests only check that a sample comes "within offset + 2 s"; this
 * one checks the period itself.
 *
 *   1. For offsets 1, 2, 3 and 6: the RTC times at which samples are seen
 *      differ by exactly the offset, every time (3 gaps each). rtc_control_2
 *      re-arms from the time of the alarm it is servicing, so the period does
 *      not drift.
 *   2. Shortening the period while polling runs: offset 7, a sample, then one
 *      second later offset 2. The new period applies at once (FIX-1: the
 *      offset write re-arms now + 2), so the next sample comes 2 s after the
 *      write, not up to 7 s after the last sample, and the gaps after it are 2.
 *   3. Lengthening it: offset 1, a sample, then offset 5 at once. No sample
 *      may come in the next 4 s; the next one comes 5 s after the write.
 *
 * Tick: one RTC second is 500 clock cycles here (sensing_timing.h). Times are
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

#define N_GAPS 3u

/* Samples at a steady period: the times of N_GAPS + 1 samples, from the first
 * one seen after the call. Returns how many were seen. */
static uint32_t record(uint32_t period, uint32_t *t)
{
    uint32_t i;
    for (i = 0; i <= N_GAPS; i++) {
        if (!st_wait_sample(period + 2u, &t[i])) return i;
        st_drain();
    }
    return i;
}

/* 1 if every gap between consecutive times is `period` */
static int gaps_are(const uint32_t *t, uint32_t n, uint32_t period)
{
    uint32_t i;
    for (i = 1; i < n; i++) if (t[i] - t[i - 1] != period) return 0;
    return n >= 2u;
}

static void gaps_of(const uint32_t *t, uint32_t n, uint32_t *g)
{
    uint32_t i;
    for (i = 1; i < n; i++) g[i - 1] = t[i] - t[i - 1];
}

int main(void)
{
    static const uint32_t offsets[4] = { 1u, 2u, 3u, 6u };
    uint32_t t[4][N_GAPS + 1], n[4], g[N_GAPS + 1];
    uint32_t i, ts = 0, tc, tn = 0, ta[N_GAPS + 1], na, early;
    int got;

    UartStdOutInit();
    sp_str("sensing_poll_period_test: start\n");

    /* 1: steady periods */
    for (i = 0; i < 4u; i++) {
        st_setup(offsets[i]);
        st_wait_sample(offsets[i] + 2u, &ts);   /* the first sample after the re-arm */
        st_drain();
        n[i] = record(offsets[i], t[i]);
    }
    for (i = 0; i < 4u; i++) {
        sp_str("  offset "); sp_dec(offsets[i]);
        gaps_of(t[i], n[i], g);
        st_print_list("s, gaps", g, n[i] ? n[i] - 1u : 0u);
    }
    SC_CHECK(n[0] == N_GAPS + 1u && gaps_are(t[0], n[0], 1u), "offset 1: a sample every 1 s");
    SC_CHECK(n[1] == N_GAPS + 1u && gaps_are(t[1], n[1], 2u), "offset 2: a sample every 2 s");
    SC_CHECK(n[2] == N_GAPS + 1u && gaps_are(t[2], n[2], 3u), "offset 3: a sample every 3 s");
    SC_CHECK(n[3] == N_GAPS + 1u && gaps_are(t[3], n[3], 6u), "offset 6: a sample every 6 s");

    /* 2: shorten 7 -> 2 while polling runs */
    st_setup(7u);
    got = st_wait_sample(9u, &ts);
    st_drain();
    st_wait_until(ts + 1u, 2u);
    SENSING_IP_REGS->rtc_alarm_offset = 2u;
    tc = st_now();
    got = got && st_wait_sample(4u, &tn);
    st_drain();
    na = record(2u, ta);
    sp_str("  7 -> 2: last sample at "); sp_dec(ts); sp_str(", write at "); sp_dec(tc);
    sp_str(", next sample at "); sp_dec(tn); sp_nl();
    gaps_of(ta, na, g);
    st_print_list("then gaps", g, na ? na - 1u : 0u);
    SC_CHECK(got && tn - tc == 2u, "shortened period applies at once: next sample 2 s after the write");
    SC_CHECK(na == N_GAPS + 1u && gaps_are(ta, na, 2u), "then a sample every 2 s");

    /* 3: lengthen 1 -> 5 */
    st_setup(1u);
    st_wait_sample(3u, &ts);
    st_drain();
    got = st_wait_sample(3u, &ts);              /* a sample, then at once the new period */
    SENSING_IP_REGS->rtc_alarm_offset = 5u;
    tc = st_now();
    st_drain();
    early = 0;
    st_wait_until(tc + 4u, 5u);
    if (!sensing_fifo_empty()) early = 1;
    got = got && st_wait_sample(3u, &tn);
    st_drain();
    sp_str("  1 -> 5: write at "); sp_dec(tc); sp_str(", next sample at "); sp_dec(tn);
    sp_str(early ? " (and one before it)\n" : "\n");
    SC_CHECK(!early, "lengthened period: no sample in the 4 s after the write");
    SC_CHECK(got && tn - tc == 5u, "lengthened period: next sample 5 s after the write");

    st_restore();
    sc_finish("sensing_poll_period_test");
    return 0;
}
