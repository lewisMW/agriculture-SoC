/*
 * sensing_wfi_poll_test.c - the low-power flow, end to end.
 *
 * The way the chip is meant to run: the CPU sleeps in WFI; the RTC alarm starts
 * a conversion on its own, the sample goes into the FIFO, the sensing
 * interrupt (irq_enable bit 0, the processor's interrupt 11) wakes the CPU, the
 * handler reads the sample, and the CPU goes back to sleep. No timer and no
 * polling loop: sensing_sleep_poll_test wakes on TIMER0 (it predates the
 * sensing interrupt) and sensing_irq_test starts its conversions by hand.
 *
 * Poll period 2 s, 8 wakes. Checks:
 *   - every wake came from the sensing interrupt and its handler found exactly
 *     one sample (one interrupt per autonomous sample, none lost or doubled);
 *   - the wakes are exactly 2 RTC seconds apart (the RTC times the handler
 *     read);
 *   - the CPU really slept: the main loop went round once per wake, not
 *     spinning (a WFI that returns at once would show up as many loops);
 *   - after the interrupt is disabled, samples still arrive but no further
 *     interrupt runs, and nothing is left pending.
 *
 * Tick: one RTC second is 500 clock cycles (sensing_timing.h). Times are
 * recorded in the handler and printed afterwards. Ends with "** TEST PASSED **".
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

#define PERIOD  2u
#define N_WAKES 8u

static volatile uint32_t irq_count;
static volatile uint32_t irq_samples[N_WAKES];   /* samples the handler read, per interrupt */
static volatile uint32_t irq_time[N_WAKES];      /* RTC time the handler read */

/* Read out every sample (that drops the level interrupt) and note the time. */
void EXP0_Handler(void)
{
    uint32_t k = irq_count, n = 0;
    while (!sensing_fifo_empty()) { (void)SENSING_IP_REGS->measurement_low; n++; }
    if (k < N_WAKES) { irq_samples[k] = n; irq_time[k] = st_now(); }
    irq_count = k + 1u;
}

int main(void)
{
    uint32_t i, loops = 0, guard, ok_one = 1, ok_gap = 1, before, t_end = 0;
    uint32_t times[N_WAKES], counts[N_WAKES], gaps[N_WAKES];

    UartStdOutInit();
    sp_str("sensing_wfi_poll_test: start\n");

    SENSING_IP_REGS->irq_enable = 0u;
    st_setup(PERIOD);
    sensing_clear_fifo();
    NVIC_ClearPendingIRQ((IRQn_Type)SENSING_IRQn);
    NVIC_EnableIRQ((IRQn_Type)SENSING_IRQn);
    SENSING_IP_REGS->irq_enable = SENSING_IRQ_SAMPLE_READY;

    /* Sleep until N_WAKES interrupts have run. The check and the WFI are made
     * with interrupts masked, so an interrupt between them still wakes the
     * CPU (it runs once interrupts are unmasked). The guard bounds the loop
     * if WFI ever returns without an interrupt. */
    guard = 0;
    __disable_irq();
    while (irq_count < N_WAKES && ++guard < 1000u) {
        __WFI();
        __enable_irq();
        loops++;
        __disable_irq();
    }
    __enable_irq();

    /* interrupt off: samples keep coming, the handler does not run */
    SENSING_IP_REGS->irq_enable = 0u;
    before = irq_count;
    sensing_clear_fifo();
    {
        uint32_t t0 = st_now();
        st_wait_until(t0 + 2u * PERIOD + 1u, 2u * PERIOD + 2u);
        t_end = st_now() - t0;
    }

    for (i = 0; i < N_WAKES; i++) { times[i] = irq_time[i]; counts[i] = irq_samples[i]; }
    for (i = 1; i < N_WAKES; i++) gaps[i - 1] = times[i] - times[i - 1];
    sp_str("  wakes "); sp_dec(irq_count); sp_str(", main-loop rounds "); sp_dec(loops); sp_nl();
    st_print_list("samples per interrupt", counts, N_WAKES);
    st_print_list("gaps (s)", gaps, N_WAKES - 1u);

    for (i = 0; i < N_WAKES; i++) if (counts[i] != 1u) ok_one = 0;
    for (i = 0; i + 1u < N_WAKES; i++) if (gaps[i] != PERIOD) ok_gap = 0;

    SC_CHECK(before == N_WAKES, "8 wakes from the sensing interrupt");
    SC_CHECK(ok_one, "each interrupt found exactly one sample");
    SC_CHECK(ok_gap, "interrupts exactly 2 RTC seconds apart");
    SC_CHECK(loops <= N_WAKES + 1u, "the CPU slept between interrupts (one main-loop round per wake)");
    SC_CHECK(irq_count == before, "no interrupt once irq_enable is 0");
    SC_CHECK(t_end >= 2u * PERIOD + 1u && !sensing_fifo_empty(), "samples still arrive with the interrupt off");
    SC_CHECK(NVIC_GetPendingIRQ((IRQn_Type)SENSING_IRQn) == 0u, "the interrupt is not left pending");

    NVIC_DisableIRQ((IRQn_Type)SENSING_IRQn);
    st_restore();
    sc_finish("sensing_wfi_poll_test");
    return 0;
}
