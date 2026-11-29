/*
 * rtc_realtime_test.c - one RTC second is 2 x rtc_prescale clock cycles.
 *
 * The RTC's 1 Hz tick is divided from the system clock: rtc_prescale (0x22C)
 * is its half period in clock cycles, and its reset value is set for the
 * chip's clock (5,000,000 for 10 MHz; FPGA builds pass 12,500,000 for 25 MHz).
 * The other tests only compare RTC rates with each other; this one times RTC
 * seconds with CMSDK TIMER0, which counts the same clock (PCLK = HCLK), so it
 * checks the divider and the PL031 count against the clock itself:
 *
 *   - rtc_prescale reads its reset value;
 *   - N RTC seconds take N x 2 x prescale cycles of TIMER0, within 1 % (the
 *     RTC is read through the passthrough in a loop, so each end of the
 *     measurement is late by up to one loop round, a few tens of cycles).
 *
 * Simulation (the default build) cannot wait for real seconds: it measures at
 * prescale 250 (8 s) and 1000 (4 s). Built with -DRTC_REALTIME_RESET (as
 * fpga_zybo_z7/host/build_firmware.sh does), it measures 3 s at the reset
 * value instead: on a board with the intended clock those are real seconds,
 * about 3 s of wall-clock time that the host can compare with its own clock.
 *
 * Polling is paused throughout, so no arm cycle stalls an RTC read. Ends with
 * "** TEST PASSED **".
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

/* Loop rounds allowed for one RTC second (2 x prescale cycles): a round takes
 * at least ~10 cycles, so prescale / 2 rounds is 2.5 times as long as needed;
 * the floor covers the small prescale values. */
static uint32_t round_guard(uint32_t prescale) { return prescale / 2u + 10000u; }

static inline uint32_t now(void) { return SENSING_IP_REGS->rtc_dr; }

/* Wait for the RTC to change; 0 if it did not within the guard. */
static int wait_tick(uint32_t guard)
{
    uint32_t t0 = now(), n = 0;
    while (now() == t0) if (++n > guard) return 0;
    return 1;
}

/* TIMER0 cycles taken by `secs` RTC seconds, from one tick to another.
 * Returns 0 if the RTC stopped. */
static uint32_t cycles_for(uint32_t secs, uint32_t prescale)
{
    uint32_t v0, v1, i, g = round_guard(prescale);
    if (!wait_tick(g)) return 0;
    v0 = CMSDK_TIMER0->VALUE;
    for (i = 0; i < secs; i++) if (!wait_tick(g)) return 0;
    v1 = CMSDK_TIMER0->VALUE;
    return v0 - v1;                      /* the timer counts down */
}

static int close_to(uint32_t got, uint32_t want)
{
    uint32_t tol = want / 100u + 64u;
    return got + tol >= want && got <= want + tol;
}

static void measure(uint32_t prescale, uint32_t secs, int write_it, const char *what)
{
    uint32_t c, want = secs * 2u * prescale;
    if (write_it) {
        SENSING_IP_REGS->rtc_prescale = prescale;
        wait_tick(round_guard(prescale));    /* the next tick is already at the new rate */
    }
    c = cycles_for(secs, prescale);
    sp_str("  prescale "); sp_dec(prescale); sp_str(": "); sp_dec(secs); sp_str(" RTC s = ");
    sp_dec(c); sp_str(" cycles (want "); sp_dec(want); sp_str(")\n");
    SC_CHECK(c != 0u, "the RTC counts");
    SC_CHECK(close_to(c, want), what);
}

int main(void)
{
    UartStdOutInit();
    sp_str("rtc_realtime_test: start\n");

    sp_str("  rtc_prescale at reset: "); sp_dec(SENSING_IP_REGS->rtc_prescale); sp_nl();
    SC_CHECK(SENSING_IP_REGS->rtc_prescale == SENSING_RTC_PRESCALE_RESET, "rtc_prescale resets to the value for the real clock");

    sensing_quiesce();                       /* no arm cycles to stall the RTC reads */

    CMSDK_TIMER0->CTRL     = 0u;
    CMSDK_TIMER0->RELOAD   = 0xFFFFFFFFu;
    CMSDK_TIMER0->VALUE    = 0xFFFFFFFFu;
    CMSDK_TIMER0->INTCLEAR = 1u;
    CMSDK_TIMER0->CTRL     = CMSDK_TIMER_CTRL_EN_Msk;   /* free-running, no interrupt */

#ifdef RTC_REALTIME_RESET
    sp_str("  timing 3 RTC seconds at the reset prescale (real seconds on the board)...\n");
    measure(SENSING_RTC_PRESCALE_RESET, 3u, 0, "3 RTC s = 6 x prescale cycles at the reset value");
    sp_str("  done\n");
#else
    measure(250u,  8u, 1, "8 RTC s = 16 x prescale cycles at prescale 250");
    measure(1000u, 4u, 1, "4 RTC s = 8 x prescale cycles at prescale 1000");
#endif

    CMSDK_TIMER0->CTRL = 0u;
    SENSING_IP_REGS->rtc_prescale = SENSING_RTC_PRESCALE_RESET;
    sensing_init(5u, 0);
    sc_finish("rtc_realtime_test");
    return 0;
}
