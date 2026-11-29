#ifndef SENSING_TIMING_H
#define SENSING_TIMING_H
/*
 * sensing_timing.h - RTC-second timing helpers for the tests that check when
 * autonomous samples arrive (sensing_poll_period_test, sensing_wfi_poll_test,
 * sensing_poll_pause_test, sensing_cal_poll_test). printf-free.
 *
 * Tick. These tests set rtc_prescale to ST_PRESCALE (250 unless the test
 * defines it first): one RTC second is then 500 clock cycles. An ordinary
 * sample reaches the FIFO about 150 cycles after the alarm (at the reset
 * adc_clkdiv 4 / adc_samplediv 8: a 96-cycle conversion plus synchronisers and
 * the sampling FSM), and the conversion the SAR ADC runs after it unasked (see
 * sensing_stress_test) is over long before the next alarm. So a sample lands
 * in the same RTC second as the alarm that started it, and the RTC times at
 * which firmware sees samples differ by exactly the poll period. (The usual
 * simulation tick, SENSING_RTC_PRESCALE_FAST = 50, makes a second 100 cycles,
 * shorter than a sample.) A calibration takes 672 cycles, so
 * sensing_cal_poll_test uses 500 (1000 cycles a second).
 *
 * Output. On the FPGA, stdout goes over the debug link and one character takes
 * far longer than an RTC second at this tick, so nothing may be printed while
 * a time is being measured: the tests record times in arrays and print them
 * afterwards.
 *
 * Every wait is bounded by RTC seconds and by a loop count, so a dead RTC or a
 * missing sample fails a check instead of hanging.
 */
#include <stdint.h>
#include "sensing_ip.h"
#include "sensing_driver.h"
#include "sensing_print.h"

#ifndef ST_PRESCALE
#define ST_PRESCALE 250u
#endif
/* Loop iterations allowed per RTC second waited: a loop iteration is at least
 * ~10 clock cycles, so this is far more than a second needs. */
#define ST_GUARD_PER_S 2000u

/* Raw RTCDR read through the passthrough (stalls during an arm cycle, never
 * faults). */
static inline uint32_t st_now(void) { return SENSING_IP_REGS->rtc_dr; }

/* Select the test tick, set the poll period and turn polling on. The offset
 * write re-arms at once (now + period), so the first sample comes within
 * period + 1 seconds. */
static inline void st_setup(uint32_t period_s)
{
    SENSING_IP_REGS->rtc_prescale = ST_PRESCALE;
    sensing_init(period_s, 0);
}

/* Wait for the RTC to tick; returns the new time (or the old one if it did not
 * tick within the guard). */
static inline uint32_t st_next_tick(void)
{
    uint32_t t0 = st_now(), t = t0, guard = 0;
    while (t == t0 && ++guard < 2u * ST_GUARD_PER_S) t = st_now();
    return t;
}

/* Wait until the RTC reads at least `target` (at most `max_s` seconds). */
static inline void st_wait_until(uint32_t target, uint32_t max_s)
{
    uint32_t guard = 0, lim = (max_s + 1u) * ST_GUARD_PER_S;
    while ((int32_t)(st_now() - target) < 0 && ++guard < lim) { }
}

/* Wait for a sample in the FIFO for at most `max_s` RTC seconds. Returns 1
 * and the RTC time at which it was seen in *t_seen, or 0 on timeout. */
static inline int st_wait_sample(uint32_t max_s, uint32_t *t_seen)
{
    uint32_t t0 = st_now(), t = t0, guard = 0, lim = (max_s + 1u) * ST_GUARD_PER_S;
    while (sensing_fifo_empty()) {
        t = st_now();
        if (t - t0 > max_s || ++guard > lim) return 0;
    }
    *t_seen = st_now();
    return 1;
}

/* Pop every sample in the FIFO; returns how many. */
static inline uint32_t st_drain(void) { return sensing_fifo_drain(0, 16u); }

/* Print "<label>: a b c ...\n" for n values. */
static inline void st_print_list(const char *label, const uint32_t *v, uint32_t n)
{
    uint32_t i;
    sp_str("  "); sp_str(label); sp_str(":");
    for (i = 0; i < n; i++) { sp_ch(' '); sp_dec(v[i]); }
    sp_nl();
}

/* Put the peripheral back as the other tests expect: default period, the
 * reset tick for the real clock, polling on, FIFO empty. */
static inline void st_restore(void)
{
    SENSING_IP_REGS->irq_enable       = 0u;
    SENSING_IP_REGS->adc_cal          = 0u;
    SENSING_IP_REGS->rtc_alarm_offset = 5u;
    SENSING_IP_REGS->rtc_prescale     = SENSING_RTC_PRESCALE_RESET;
    sensing_polling_enable();
    sensing_clear_fifo();
}

#endif /* SENSING_TIMING_H */
