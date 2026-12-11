/*
 * of_rtc_prescale2.c -- rtc_prescale (0x6000022C) below 16, on the chip's RTL (sim/run_gl_sim.sh with RTL=1,
 * SMALL_SW=1, a chip with the second sensing peripheral).
 *
 * The RTC tick of both peripherals is divided from the clock by the first peripheral's rtc_prescale. Below 16
 * the second peripheral's RTC was not reliable and its alarm stopped (board rule T5). The divider now takes a
 * value under 16 as 16; the register still reads what was written. For 16, 1 and 0 in turn, both peripherals
 * polling with an alarm every 3 ticks and the second's two converters enabled, the program:
 *   1. writes rtc_prescale and reads it back (the value written);
 *   2. counts the first RTC's ticks over a fixed wait: at 1 and 0 the count must be the one at 16 (the tick
 *      is no faster), within a quarter;
 *   3. the same on the second peripheral's RTC (RTCDR, 0x60001200): it must advance, at that same rate;
 *   4. clears the second peripheral's FIFO, waits and reads its status: a sample must be there (its alarm
 *      came and started a conversion).
 * On the logic without the floor, 2 fails at 1 and 0 (the tick is 16 and 32 times faster) and 4 fails (no alarm).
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
#include "uart_stdout.h"

#define SENS  0x60000000u
#define SENS2 0x60001000u
#define R(off)  (*(volatile uint32_t *)(SENS + (off)))
#define R2(off) (*(volatile uint32_t *)(SENS2 + (off)))

static void ps(const char *s) { while (*s) UartPutc((unsigned char)*s++); }

static void pd(uint32_t v)
{
    char b[11];
    int n = 0;
    do { b[n++] = (char)('0' + v % 10u); v /= 10u; } while (v);
    while (n) UartPutc((unsigned char)b[--n]);
}

static int failures;

static void check(int ok, const char *what)
{
    if (!ok) { failures++; ps("FAIL "); ps(what); ps("\n"); }
}

static void spin(uint32_t n)
{
    volatile uint32_t i;
    for (i = 0; i < n; i++) ;
}

static const uint32_t prescales[3] = {16u, 1u, 0u};

int main(void)
{
    uint32_t k, p, a, b, d1[3], d2[3], st;

    UartStdOutInit();
    ps("of_rtc_prescale2: start\n");
    R(0x224) = 3u;                                  /* both: an alarm every 3 ticks; polling is on at reset */
    R2(0x224) = 3u;
    R2(0x11C) = 3u;                                 /* the second peripheral's converters (off at reset) */
    check(R2(0x120) == 2u, "the second peripheral is there (adc_inst_num reads 2)");

    for (k = 0; k < 3u; k++) {
        p = prescales[k];
        R(0x22C) = p;
        ps("prescale "); pd(p); ps("\n");
        check(R(0x22C) == p, "prescale reads what was written");
        spin(100u);
        a = R(0x200); spin(400u); b = R(0x200); d1[k] = b - a;
        a = R2(0x200); spin(400u); b = R2(0x200); d2[k] = b - a;
        ps(" ticks in the wait: first RTC "); pd(d1[k]); ps(", second RTC "); pd(d2[k]); ps("\n");
        check(d1[k] != 0u, "the first RTC advances");
        check(d2[k] != 0u, "the second RTC advances");
        if (k != 0u) {
            check(d1[k] <= d1[0] + d1[0] / 4u + 2u && d1[k] + d1[0] / 4u + 2u >= d1[0],
                  "the first RTC's tick is the one at 16");
            check(d2[k] <= d2[0] + d2[0] / 4u + 2u && d2[k] + d2[0] / 4u + 2u >= d2[0],
                  "the second RTC's tick is the one at 16");
        }
        R2(0x220) = 1u;                             /* the second's FIFO cleared: what arrives now is this prescale's */
        spin(1200u);
        st = R2(0x004);
        ps(" second peripheral's status after the wait "); pd(st); ps("\n");
        check((st & 3u) != 0u, "the second peripheral's alarm came (a sample is in its FIFO)");
    }
    R(0x22C) = 5000000u;                            /* the reset value back (rule T5) */
    R(0x228) = 0u; R2(0x228) = 0u;

    if (failures == 0) ps("** TEST PASSED **\n");
    else { ps("failures: "); pd((uint32_t)failures); ps("\n** TEST FAILED **\n"); }
    UartEndSimulation();
    return 0;
}
