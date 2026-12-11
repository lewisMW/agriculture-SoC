/*
 * of_status_flags.c -- the two status flags of the sensing peripherals, on the chip's RTL (sim/run_gl_sim.sh with
 * RTL=1, SMALL_SW=1, a chip with the second sensing peripheral).
 *
 *   status (0x004) bit 7: the last read of the sample register (0x00C) found the FIFO empty (the 0 it returned is
 *                         no sample). Changed only by a read of 0x00C, by a FIFO clear (0x220) and by reset.
 *   status (0x004) bit 8: the last trigger was not taken (it came while a capture was under way and was
 *                         dropped). Set by a dropped trigger, cleared by a taken one, by a FIFO clear and by reset.
 * A read of the status register changes neither. On each peripheral, with polling off, the program provokes each
 * flag and each way of clearing it. Ends with "** TEST PASSED **" or "** TEST FAILED **".
 * (A chip without the flags, build 17m, reads 0 in both bits: there this program fails.)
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

#define RB(base, off) (*(volatile uint32_t *)((base) + (off)))
#define ST_EMPTY_RD  0x080u
#define ST_TRIG_DROP 0x100u

static void ps(const char *s) { while (*s) UartPutc((unsigned char)*s++); }

static void ph(uint32_t v)
{
    int i;
    ps("0x");
    for (i = 28; i >= 0; i -= 4) UartPutc((unsigned char)"0123456789ABCDEF"[(v >> i) & 15u]);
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

/* the capture under way has ended and its hidden second conversion too (status idle, then a wait) */
static void settle(uint32_t base)
{
    uint32_t i;
    for (i = 0; i < 4000u && (RB(base, 0x004) & 0x0Cu) != 0u; i++) ;
    spin(100u);
}

static void wait_sample(uint32_t base)
{
    uint32_t i;
    for (i = 0; i < 4000u && (RB(base, 0x004) & 0x03u) == 0u; i++) ;
}

static void flags(uint32_t base, const char *name, int second)
{
    uint32_t st, v;

    ps(name); ps("\n");
    RB(base, 0x228) = 0u;                           /* polling off: every trigger is this program's */
    settle(base);
    RB(base, 0x220) = 1u;
    st = RB(base, 0x004);
    check((st >> 7) == 0u, "bits 31:7 read 0 after a FIFO clear");

    v = RB(base, 0x00C);
    st = RB(base, 0x004);
    ps(" empty read: data "); ph(v); ps(" status "); ph(st); ps("\n");
    check(v == 0u && (st & ST_EMPTY_RD) != 0u, "a read of the empty FIFO returns 0 and sets bit 7");
    check((RB(base, 0x004) & ST_EMPTY_RD) != 0u, "a status read leaves bit 7");

    RB(base, 0x108) = 1u;
    st = RB(base, 0x004);
    check((st & ST_TRIG_DROP) == 0u, "a trigger that is taken leaves bit 8 at 0");
    wait_sample(base);
    st = RB(base, 0x004);
    check((st & 0x03u) == 1u && (st & ST_EMPTY_RD) != 0u, "a sample arriving leaves bit 7");
    v = RB(base, 0x00C);
    st = RB(base, 0x004);
    ps(second ? " sample2 " : " sample "); ph(v); ps(" status "); ph(st); ps("\n");   /* (the bench checks the word) */
    check((st & ST_EMPTY_RD) == 0u, "the read that takes the sample clears bit 7");
    settle(base);

    RB(base, 0x108) = 1u;
    RB(base, 0x108) = 1u;                           /* during the capture: dropped */
    st = RB(base, 0x004);
    ps(" two triggers: status "); ph(st); ps("\n");
    check((st & ST_TRIG_DROP) != 0u, "a trigger during a capture sets bit 8");
    check((RB(base, 0x004) & ST_TRIG_DROP) != 0u, "a status read leaves bit 8");
    wait_sample(base);
    settle(base);
    (void)RB(base, 0x00C);
    st = RB(base, 0x004);
    check((st & ST_EMPTY_RD) == 0u && (st & 0x03u) == 0u, "the two triggers brought one sample");
    (void)RB(base, 0x00C);
    st = RB(base, 0x004);
    check((st & ST_EMPTY_RD) != 0u, "the next read finds the FIFO empty (bit 7)");
    check((st & ST_TRIG_DROP) != 0u, "bit 8 stays until a trigger is taken");

    RB(base, 0x108) = 1u;
    st = RB(base, 0x004);
    check((st & ST_TRIG_DROP) == 0u, "the next trigger, taken, clears bit 8");
    RB(base, 0x108) = 1u;                           /* dropped again */
    st = RB(base, 0x004);
    check((st & (ST_TRIG_DROP | ST_EMPTY_RD)) == (ST_TRIG_DROP | ST_EMPTY_RD), "both flags set");
    RB(base, 0x220) = 1u;
    st = RB(base, 0x004);
    ps(" after a FIFO clear: status "); ph(st); ps("\n");
    check((st & (ST_TRIG_DROP | ST_EMPTY_RD)) == 0u, "a FIFO clear clears both flags");
    check((st >> 9) == 0u, "bits 31:9 read 0");
    settle(base);
    RB(base, 0x220) = 1u;
}

int main(void)
{
    UartStdOutInit();
    ps("of_status_flags: start\n");
    flags(0x60000000u, "first peripheral", 0);
    RB(0x60001000u, 0x11C) = 3u;                    /* the second peripheral's converters (off at reset) */
    flags(0x60001000u, "second peripheral", 1);
    if (failures == 0) ps("** TEST PASSED **\n");
    else { ps("failures: "); ph((uint32_t)failures); ps("\n** TEST FAILED **\n"); }
    UartEndSimulation();
    return 0;
}
