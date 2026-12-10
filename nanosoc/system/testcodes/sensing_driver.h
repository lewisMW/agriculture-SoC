#ifndef SENSING_DRIVER_H
#define SENSING_DRIVER_H
/*
 * sensing_driver.h - small firmware driver for the agriculture sensing peripheral.
 *
 * Header-only (all static inline) so no makefile change is needed: the testcode
 * build only compiles $(TESTNAME).c, so a separate .c would never be linked.
 * Unused inlines are dropped by the compiler. printf-free (see sensing_print.h),
 * so it stays within the chip's 4 kbyte instruction memory.
 *
 * Usage:
 *     #include "../sensing_ip.h"
 *     #include "../sensing_driver.h"
 *     sensing_init(5, 0);                 // 5s poll period, no calibration
 *                                         // (1: calibrate converters 1 and 3 once, inputs held equal first)
 *     uint8_t buf[16];
 *     uint32_t n = sensing_fifo_drain(buf, 16);
 *     uint32_t t = sensing_read_time();   // fault-safe live RTC time
 *
 * RTC passthrough (now fault-safe): reads/writes of the RTC region
 * (rtc_dr/rtc_lr/... at 0x200-0x21C) go through rtc_control_2's passthrough. If an
 * access collides with an autonomous arm cycle it is now STALLED (APB wait
 * states, PREADY held low) until the RTC FSM parks, then completes normally -
 * it no longer returns PSLVERR. So an unguarded RTC access can no longer fault
 * or hang the CPU (see pslverr_test). The time helpers below
 * still PAUSE autonomous polling first (rtc_ctrl bit0 = 0) before touching the
 * RTC: this is now DEFENSIVE only, and it also avoids the few-cycle wait-state
 * latency by parking the FSM in WAITING (bus always granted) up front. The
 * caller's polling state is restored afterwards: if polling was paused (e.g.
 * by sensing_quiesce) it stays paused. Wrapper-local registers
 * (status/measurement/trigger/fifo_clear/alarm_offset/adc_cal/rtc_ctrl) never
 * stall and are accessed directly.
 *
 * Production images should also install the HardFault backstop in
 * sensing_fault.h (a controlled reset instead of the weak dead-loop handler) to
 * recover from any OTHER unexpected bus fault.
 */
#include <stdint.h>
#include "sensing_ip.h"

/* Cycles to wait after disabling polling for the RTC FSM to reach WAITING
 * (parked) before a passthrough access. One arm cycle is ~12 PCLK; this is
 * comfortably longer. */
#ifndef SENSING_PARK_SETTLE
#define SENSING_PARK_SETTLE  300u
#endif

static inline void sensing_delay(volatile uint32_t n)
{
    while (n--) { __asm volatile("nop"); }
}

/* ---- configuration ------------------------------------------------------- */

/* The converters REALLY stopped (BOARD.md T4): status [3:2] idle, then the
 * length of a calibration, 82 x s + 4 x c system clocks (c = adc_clkdiv, 4 when
 * it reads 0; s = adc_samplediv, c when it reads 0), counted in reads of the
 * status register (each an APB transfer of 2 clocks or more, so the wait does
 * not depend on the compiler). A trigger runs two conversions (two calibrations
 * with adc_cal set) and status shows only the first. 0, or -1 if status never
 * read idle. The same bound as sensing_adc_wait_quiet(base, 1) in
 * ASIC_ours/openframe/sw/sensing_adc.h. */
static int sensing_wait_stopped(void) __attribute__((noinline, unused));
static int sensing_wait_stopped(void)
{
    uint32_t c = SENSING_IP_REGS->adc_clkdiv & 0xFFu, s = SENSING_IP_REGS->adc_samplediv & 0xFFu, n = 400000u;
    while (SENSING_IP_REGS->status_reg & STATUS_ADC_MASK)
        if (--n == 0u) return -1;
    if (c == 0u) c = 4u;
    if (s == 0u) s = c;
    for (n = 41u * s + 2u * c + 1u; n; n--) (void)SENSING_IP_REGS->status_reg;
    return 0;
}

/* One manual trigger and its sample (popped and dropped), then the converters
 * stopped, on a time-out too. 0, or -1 when no sample came (a time-out,
 * STATUS[6]). */
static int sensing_trigger_drop(void) __attribute__((noinline, unused));
#ifndef SENSING_FIFO_POLLS
#define SENSING_FIFO_POLLS 400000u   /* polls of the FIFO before a trigger is given up (a test may lower it) */
#endif
static int sensing_trigger_drop(void)
{
    uint32_t n = SENSING_FIFO_POLLS;
    SENSING_IP_REGS->adc_trigger = ADC_TRIGGER_ONESHOT;
    while (GET_FIFO_STATUS(SENSING_IP_REGS->status_reg) == STATUS_FIFO_EMPTY)
        if (--n == 0u) { (void)sensing_wait_stopped(); return -1; }   /* even then, wait for the converters to stop (within that wait's own bound) */
    (void)SENSING_IP_REGS->measurement_low;
    return sensing_wait_stopped();
}

/* ONE calibration of the converters in mask (bit i: converter i), BOARD.md
 * C1-C4. The caller must first hold each calibrated pair's two inputs EQUAL
 * (the board's zero switch closed, common mode 0.9-1.3 V: C1; the first
 * peripheral has no switch of its own) and open the switch after the return.
 *   - polling paused, the converters stopped (T4);
 *   - adc_inst_en = mask, FIRST: only these converters run; on 17m converters
 *     0 and 2 (the thin-oxide switch, U1) stay off unless mask names them;
 *     the trim override (0x140) switched off for them (C4: calibrate OR
 *     restore);
 *   - adc_cal = mask (a LEVEL), ONE trigger, its sample dropped, adc_cal = 0
 *     at once (C2), the trigger's second calibration waited out (T4);
 *   - one conversion taken and dropped (C2), the FIFO cleared.
 * Leaves polling paused, adc_inst_en = mask and adc_cal = 0. Returns 0, or bit
 * i for a converter whose code (adc_trimb, 0x134) sits at an end stop, 0 or 31
 * (C3: reject it), or mask on a time-out. A mask with no converter (0) or a bit above 3 is
 * refused: nothing is written and 0xFFFFFFFF is returned. After a reset of the chip or of a converter the
 * calibration is gone: calibrate again or restore the codes (C4). */
static uint32_t sensing_calibrate(uint32_t mask) __attribute__((noinline, unused));
static uint32_t sensing_calibrate(uint32_t mask)
{
    uint32_t code, bad = 0u, i;
    if (mask == 0u || mask > 0x0Fu) return ~0u;  /* no converter of this peripheral: write nothing */
    SENSING_IP_REGS->rtc_ctrl = 0u;
    if (sensing_wait_stopped()) return mask;
    SENSING_IP_REGS->adc_inst_en = mask;
    SENSING_IP_REGS->adc_trim_ovr &= ~mask;     /* their own codes: an override would make the search meaningless */
    SENSING_IP_REGS->fifo_clear  = 1u;
    SENSING_IP_REGS->adc_cal     = mask;
    if (sensing_trigger_drop()) bad = mask;     /* adc_cal still set: the wait covers a second calibration */
    SENSING_IP_REGS->adc_cal     = 0u;
    if (sensing_trigger_drop()) bad = mask;     /* the conversion C2 discards */
    SENSING_IP_REGS->fifo_clear  = 1u;
    code = SENSING_IP_REGS->adc_trimb;
    for (i = 0u; i < 4u; i++)
        if (((mask >> i) & 1u) && SENSING_TRIM_AT_END(SENSING_TRIM_LANE(code, i))) bad |= 1u << i;
    return bad;
}

/* adc_inst_en for sensors on 17m (BOARD.md U1): converters 1 and 3, the
 * thick-oxide switch. sensing_init(period, 1) calibrates these. */
#define SENSING_INST_THICK  0x0Au

/* Set the autonomous poll period (RTC seconds), optionally calibrate once, and
 * switch autonomous polling on. A new period is armed at once (FIX-1): the
 * next sample comes within period_s + 1 RTC seconds of this call, even if a
 * much longer period was armed before. (Before FIX-1 it applied only after the
 * currently armed alarm fired; firmware had to write RTCMR to shorten it.)
 * Period 0 is treated as 1.
 * calibrate: 0 = no calibration (adc_cal written 0, adc_inst_en untouched);
 * 1 = sensing_calibrate(SENSING_INST_THICK): converters 1 and 3 only, and
 * adc_inst_en left at 0b1010; any other value = the mask of converters to
 * calibrate (and leave enabled), as given (above 0xF: refused, 0xFFFFFFFF
 * returned, polling still switched on). Calibration is not a mode:
 * adc_cal is a level and is never left set. Hold the inputs of the pairs being
 * calibrated equal before the call (sensing_calibrate). Returns
 * sensing_calibrate()'s result (0 without a calibration). */
static inline uint32_t sensing_init(uint32_t period_s, uint32_t calibrate)
{
    uint32_t bad = 0u;
    if (calibrate)
        bad = sensing_calibrate(calibrate == 1u ? SENSING_INST_THICK : calibrate);
    SENSING_IP_REGS->rtc_alarm_offset = period_s;
    SENSING_IP_REGS->adc_cal          = 0u;
    SENSING_IP_REGS->rtc_ctrl         = RTC_CTRL_POLL_ENABLE;
    return bad;
}

/* Pause / resume autonomous RTC-driven sampling (Task A, rtc_ctrl @0x228).
 * While paused the RTC counter keeps running and passthrough reads are safe. */
static inline void sensing_polling_disable(void) { SENSING_IP_REGS->rtc_ctrl = 0u; }
static inline void sensing_polling_enable(void)  { SENSING_IP_REGS->rtc_ctrl = RTC_CTRL_POLL_ENABLE; }

/* ---- RTC time (fault-safe via pause/resume) ------------------------------ */

/* Pause polling and let the RTC FSM park; returns the previous rtc_ctrl value
 * for sensing_rtc_unpark(). */
static inline uint32_t sensing_rtc_park(void)
{
    uint32_t prev = SENSING_IP_REGS->rtc_ctrl & RTC_CTRL_POLL_ENABLE;
    sensing_polling_disable();
    sensing_delay(SENSING_PARK_SETTLE);
    return prev;
}

/* Restore the polling state saved by sensing_rtc_park(). */
static inline void sensing_rtc_unpark(uint32_t prev) { SENSING_IP_REGS->rtc_ctrl = prev; }

/* Read the live RTC timestamp. Leaves autonomous polling as it found it. */
static inline uint32_t sensing_read_time(void)
{
    uint32_t t, prev = sensing_rtc_park();
    t = SENSING_IP_REGS->rtc_dr;
    sensing_rtc_unpark(prev);
    return t;
}

/* Load a known RTC time (RTCLR). Also resets the counter's reference. Leaves
 * autonomous polling as it found it. A time loaded before the RTC's first tick
 * after power-on (up to 1 s at the reset prescale) reads back from rtc_dr only
 * after that tick (review round 3, CV2-6); once the RTC ticks it shows at once.
 * Write it ONCE: on the second peripheral a second RTCLR write within six ticks
 * is held back and a system reset in that time drops it (RTL3-3). */
static inline void sensing_set_time(uint32_t v)
{
    uint32_t prev = sensing_rtc_park();
    SENSING_IP_REGS->rtc_lr = v;
    sensing_rtc_unpark(prev);
}

/* ---- sampling ------------------------------------------------------------ */

static inline void sensing_trigger_oneshot(void) { SENSING_IP_REGS->adc_trigger = ADC_TRIGGER_ONESHOT; }
static inline void sensing_clear_fifo(void)       { SENSING_IP_REGS->fifo_clear  = 1u; }

/* ---- status -------------------------------------------------------------- */

static inline uint32_t sensing_status(void)   { return SENSING_IP_REGS->status_reg; }
static inline int sensing_fifo_empty(void)    { return GET_FIFO_STATUS(sensing_status()) == STATUS_FIFO_EMPTY; }
static inline int sensing_fifo_full(void)     { return GET_FIFO_STATUS(sensing_status()) == STATUS_FIFO_FULL; }
static inline int sensing_sample_dropped(void){ return (sensing_status() & STATUS_FIFO_DROP_MASK) != 0; }
static inline int sensing_rtc_intr(void)      { return (sensing_status() & STATUS_RTC_INTR_MASK) != 0; }
/* STATUS[6] (FIX-2): the last conversion timed out (dead ADC); no sample was
 * written. Sticky until the next sample is written. */
static inline int sensing_adc_timed_out(void) { return (sensing_status() & STATUS_ADC_TIMEOUT_MASK) != 0; }

/* Wait until the ADC is idle (STATUS[3:2] != running). Bounded by the
 * hardware: the sampling FSM gives up on a conversion after its timeout
 * (FIX-2, 85680 PCLK at the default parameters) and drops adc_en. */
static inline void sensing_wait_adc_idle(void)
{
    while (GET_ADC_STATUS(sensing_status()) == STATUS_ADC_RUNNING) { }
}

/* Results of sensing_trigger_wait(). */
#define SENSING_SAMPLE_OK       1   /* a sample was written to the FIFO */
#define SENSING_SAMPLE_TIMEOUT  0   /* the conversion timed out (STATUS[6]); no sample */
#define SENSING_SAMPLE_DROPPED (-1) /* the FIFO was full; no conversion was started */

/* Manual one-shot conversion, waited to completion. Returns SENSING_SAMPLE_OK,
 * SENSING_SAMPLE_TIMEOUT or SENSING_SAMPLE_DROPPED. A trigger that finds the
 * FIFO full starts no conversion and writes no sample; the FIFO-drop flag
 * (STATUS[4]) then reads 1 (it is set when a trigger finds the FIFO full and
 * cleared when one finds room, so it always describes the latest trigger), and
 * is checked first. Otherwise STATUS[6] tells a timed-out conversion from a
 * written sample (a written sample clears it). Pause autonomous polling first
 * (sensing_quiesce) if an autonomous trigger must not land in between. The
 * settle lets the trigger reach the ADC. */
static inline int sensing_trigger_wait(void)
{
    sensing_trigger_oneshot();
    sensing_delay(SENSING_PARK_SETTLE);
    sensing_wait_adc_idle();
    if (sensing_sample_dropped()) return SENSING_SAMPLE_DROPPED;
    return sensing_adc_timed_out() ? SENSING_SAMPLE_TIMEOUT : SENSING_SAMPLE_OK;
}

/* Stop autonomous sampling and wait out any conversion already in flight, so
 * a following clear/count sees no stray sample. Pausing only blocks NEW alarms;
 * a conversion started just before it still completes and pushes a sample.
 * The settle lets a trigger already in the FSM pipeline reach the ADC first. */
static inline void sensing_quiesce(void)
{
    sensing_polling_disable();
    sensing_delay(SENSING_PARK_SETTLE);
    sensing_wait_adc_idle();
}

/* ---- draining ------------------------------------------------------------ */

/* Pop up to `max` samples into `buf` (buf may be NULL to just discard). Each
 * measurement_low read pops one FIFO entry. Returns the count popped. */
static inline uint32_t sensing_fifo_drain(uint8_t *buf, uint32_t max)
{
    uint32_t n = 0;
    while (n < max && !sensing_fifo_empty()) {
        uint32_t s = SENSING_IP_REGS->measurement_low;
        if (buf) buf[n] = (uint8_t)s;
        n++;
    }
    return n;
}

/* Bounded poll until a sample is available. Returns 1 on data, 0 on timeout.
 * (To sleep instead: the peripheral's interrupt is wired, interrupt 11
 * (SENSING_IRQn; the second peripheral's is 12), enabled by irq_enable 0x118;
 * of_logger sleeps on it with WFI.) */
static inline int sensing_wait_sample(uint32_t timeout_polls)
{
    while (timeout_polls--) {
        if (!sensing_fifo_empty()) return 1;
    }
    return 0;
}

#endif /* SENSING_DRIVER_H */
