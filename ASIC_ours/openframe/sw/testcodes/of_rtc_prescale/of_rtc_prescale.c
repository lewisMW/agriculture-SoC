/*
 * of_rtc_prescale.c -- the sensing peripheral's RTC read at a small rtc_prescale (0x22C), on the chip's RTL
 * (sim/run_gl_sim.sh with RTL=1, and the bench's bus watchdog sim/of_rtc_wd_mon.sv as a second top module).
 *
 * The tick divider toggles CLK1HZ every rtc_prescale clock cycles (0 and 1: every cycle). For 16, 2, 1 and 0 in
 * turn, with autonomous polling on and the alarm every 3 ticks (so the RTC's state machine re-arms all the time
 * and the program's reads collide with its arm cycles), the program:
 *   1. writes rtc_prescale and reads it back;
 *   2. reads the time register RTCDR (0x200) eight times: the values must never go down and must advance;
 *   3. reads every other register of the RTC region once (0x204-0x21C) and the wrapper's 0x224/0x228/0x22C:
 *      RTCCR (0x20C) bit 0 must be 1, 0x224 must read 3, 0x228 1;
 *   4. clears the FIFO, waits, and reads RTCDR and the status again: the time must have advanced and a sample
 *      must be in the FIFO (the alarm, or the state machine's missed-alarm watchdog, started a conversion).
 * A read that never completes stalls the processor; the bench's watchdog then ends the run with
 * "[RTCWD] BUS HUNG" (the program cannot see it). The bench also counts, per prescale value, the alarms (the
 * PL031's interrupt), the watchdog services and the stalls; this program prints what it read.
 * Ends with "** TEST PASSED **" or "** TEST FAILED **". Build small (SMALL_SW=1).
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

#define SENS 0x60000000u
#define R(off) (*(volatile uint32_t *)(SENS + (off)))

static void ps(const char *s) { while (*s) UartPutc((unsigned char)*s++); }

static void ph(uint32_t v)
{
    int i;
    ps("0x");
    for (i = 28; i >= 0; i -= 4) UartPutc((unsigned char)"0123456789ABCDEF"[(v >> i) & 15u]);
}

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

static const uint32_t prescales[4] = {16u, 2u, 1u, 0u};

int main(void)
{
    uint32_t k, i, p, t[8], up, dn, v, t1, st;

    UartStdOutInit();
    ps("of_rtc_prescale: start\n");
    R(0x224) = 3u;                                  /* alarm every 3 ticks; polling stays on (reset value) */
    check(R(0x228) == 1u, "polling on at start");

    for (k = 0; k < 4u; k++) {
        p = prescales[k];
        R(0x22C) = p;
        ps("prescale "); pd(p); ps("\n");
        check(R(0x22C) == p, "prescale read back");
        spin(40u);
        up = 0; dn = 0;
        for (i = 0; i < 8u; i++) { t[i] = R(0x200); spin(8u); }
        for (i = 1; i < 8u; i++) { if (t[i] < t[i - 1u]) dn++; if (t[i] > t[i - 1u]) up++; }
        ps(" RTCDR"); for (i = 0; i < 8u; i++) { ps(" "); pd(t[i]); } ps("\n");
        check(dn == 0u, "RTCDR never goes down");
        check(t[7] > t[0], "RTCDR advances");
        ps(" RTCMR "); ph(R(0x204)); ps(" RTCLR "); ph(R(0x208)); ps(" RTCCR "); ph(v = R(0x20C)); ps("\n");
        check((v & 1u) == 1u, "RTCCR start = 1");
        ps(" RTCIMSC "); ph(R(0x210)); ps(" RTCRIS "); ph(R(0x214)); ps(" RTCMIS "); ph(R(0x218));
        ps(" 0x21C "); ph(R(0x21C)); ps("\n");
        ps(" alarm_off "); pd(v = R(0x224)); check(v == 3u, "alarm offset reads 3");
        ps(" rtc_ctrl "); pd(v = R(0x228)); check(v == 1u, "polling still on");
        ps(" status "); ph(R(0x004)); ps("\n");
        R(0x220) = 1u;                              /* FIFO cleared: what arrives now comes from this prescale */
        spin(600u);
        t1 = R(0x200);
        st = R(0x004);
        ps(" after the wait: RTCDR "); pd(t1); ps(" status "); ph(st); ps("\n");
        check(t1 > t[7], "RTCDR advances after the wait");
        check((st & 3u) != 0u, "a sample arrived (alarm or watchdog)");
    }
    R(0x22C) = 16u;                                 /* back to a value the divider is meant for */
    spin(40u);
    t[0] = R(0x200); spin(200u); t[1] = R(0x200);
    ps("prescale 16 again: RTCDR "); pd(t[0]); ps(" "); pd(t[1]); ps("\n");
    check(t[1] > t[0], "RTCDR advances at 16 again");

    if (failures == 0) ps("** TEST PASSED **\n");
    else { ps("failures: "); pd((uint32_t)failures); ps("\n** TEST FAILED **\n"); }
    UartEndSimulation();
    return 0;
}
