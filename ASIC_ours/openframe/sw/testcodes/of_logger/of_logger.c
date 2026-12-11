/*
 * of_logger.c -- a sensor node on the development board: the program in the
 * board's flash, nothing connected but the USB cable.
 *
 * Once the boot ROM has copied it from the flash, the program
 *   1. FIRST pauses polling on both sensing peripherals, waits until the
 *      converters have stopped (status idle and then T4's wait), switches on
 *      the converters of its mode (adc_inst_en) and clears the FIFO
 *      (../../../BOARD.md rules F1, T4, U1): the thick-oxide ones only
 *      (0b1010; the logging mode), or all four when built with
 *      OF_LOGGER_ALL_CONVERTERS (the campaign that compares the two switch
 *      kinds on one signal: only inside U1's envelope, both pins of each pair
 *      at or below 1.30 V at this period); the second peripheral's converters
 *      stay off (their reset value) and its polling stays paused;
 *   2. writes rtc_prescale (BOARD.md T5, F8): on build 17m the register is
 *      reset only at power-on, so a program that ran before a warm, watchdog
 *      or debugger reset may have left it changed (several test programs do).
 *      Polling is on at every reset, so after such a reset the converters, all
 *      four, convert while the boot ROM runs, until the FIFO is full, before
 *      this program starts; it stops them at its first instruction and drops
 *      those samples, but only power-on, or the program that changed the
 *      register writing it back before a reset, prevents them. From build 18
 *      every system reset puts the register back to 5,000,000 (the RTC's time
 *      still survives), so that cannot happen there, and a program that wants
 *      another value writes it again after each reset: this write, made at
 *      every start, is right for both builds;
 *   3. sets up printing on UART2, the board's USB serial port, at 38,400 baud
 *      (../../board_uart.h), and prints one line to say it is there, with its
 *      mode and the sensing peripheral's status register, and one line naming
 *      each converter's kind: on this chip converter i sits in byte lane i of a
 *      sample, the even ones are sar_macro (the 1.8 V sampling switch), the
 *      odd ones sar_macro_hv (the thick-oxide switch);
 *   4. has the sensing peripheral take a sample by itself every
 *      OF_LOGGER_PERIOD_S seconds of its RTC, and turns its interrupt on;
 *   5. sleeps. Each time the interrupt wakes it, it reads every sample out of
 *      the FIFO (status read before each sample: F7) and prints a line for
 *      each, with the code (0 to 255) of every converter that is on, named by
 *      its number and 'h' for the thick-oxide kind:
 *          t=<the RTC's seconds> adc 1h=<code> 3h=<code>
 *          t=<the RTC's seconds> adc 0=<code> 1h=<code> 2=<code> 3h=<code>
 *      The codes are RAW: the reset trim (16), no calibration, no zero
 *      subtracted. For volts subtract a zero taken with the pair's inputs
 *      joined at the bias (U5) and use U2's formula.
 *   6. also wakes on the processor's SysTick timer (every 1.68 s at 10 MHz)
 *      and at every wake looks at status bits 4 and 6 (each says what the
 *      LATEST trigger did): a trigger that found the FIFO full prints
 *      "! dropped" (a drop followed by a trigger that found room is not
 *      seen); a conversion that timed out (a converter that stopped, no
 *      sample) prints "! timeout: reset" and holds adc_inst_rst for its
 *      converters (F4), once each time the bit comes (it stays set until a
 *      sample is written: a converter that the reset does not cure gives that
 *      one line and then no line at all). Without that wake a stopped
 *      converter left it asleep for ever.
 *
 * Calibration is not used. Not done here: F10's drive of the floating pads (a
 * cost in current) and a watchdog. Nothing here is for simulation only: the RTC's
 * tick is written to its reset value, a second from the board's 10 MHz clock. A simulation
 * cannot wait for seconds, so ../of_logger_sim is this file built with
 * OF_LOGGER_RTC_PRESCALE defined, and ../of_logger_hostlink is the same again
 * printing the way the test programs do, which on the board prints nothing:
 * sim/run_board_sim.sh runs the first to pass and the second to fail.
 *
 * Defines:
 *   OF_LOGGER_PERIOD_S      RTC seconds between samples (default 10)
 *   OF_LOGGER_RTC_PRESCALE  written to rtc_prescale, system-clock cycles in
 *                           half an RTC "second" (default 5,000,000, the reset
 *                           value; another value is for simulation only)
 *   OF_LOGGER_HOSTLINK      print through UartStdOutInit() and UartPutc(),
 *                           the host link's stream port, and not on UART2
 *   OF_LOGGER_ALL_CONVERTERS  all converters on (the comparison campaign);
 *                           without it, the thick-oxide ones only
 *   OF_LOGGER_POLL          no interrupt and no sleep: the program looks at the
 *                           FIFO in a loop. For a program run straight from the
 *                           flash (../of_logger_xip), whose interrupt vectors
 *                           are the boot ROM's (it looks at status bits 4 and 6
 *                           in that loop, and uses no SysTick)
 *
 * Build it for the real memories, 4 kbyte and 1 kbyte (../../openframe.ld):
 * sim/run_board_sim.sh does. It is 2,040 bytes, under the instruction
 * memory's lower 2 kbyte. For a chip whose data
 * memory does not work, ../of_logger_expram is this file linked for the
 * expansion RAMs and started by a debug probe.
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
#ifdef OF_LOGGER_HOSTLINK
#include "uart_stdout.h"
#else
#include "../../board_uart.h"
#define SENSING_PRINT_BOARD_UART        /* sp_str() and the rest print on UART2 */
#endif
#include "../../../../../nanosoc/system/testcodes/sensing_ip.h"
#include "../../../../../nanosoc/system/testcodes/sensing_driver.h"
#include "../../../../../nanosoc/system/testcodes/sensing_print.h"

#ifndef OF_LOGGER_PERIOD_S
#define OF_LOGGER_PERIOD_S 10u
#endif
#ifndef OF_LOGGER_RTC_PRESCALE
#define OF_LOGGER_RTC_PRESCALE SENSING_RTC_PRESCALE_RESET  /* 5,000,000: an RTC second from 10 MHz */
#endif
/* The SysTick wake-up, processor clocks (24 bits): two RTC seconds, at most 1.68 s at 10 MHz */
#if (4u * OF_LOGGER_RTC_PRESCALE) < 0x1000000u
#define OF_LOGGER_WAKE (4u * OF_LOGGER_RTC_PRESCALE - 1u)
#else
#define OF_LOGGER_WAKE 0xFFFFFFu
#endif
#define OF_LOGGER_REG(a) (*(volatile uint32_t *)(a))
#define OF_LOGGER_2ND_RTC_CTRL 0x60001228u      /* the second peripheral's rtc_ctrl */
#define OF_LOGGER_SYST_CSR     0xE000E010u      /* SysTick (ARMv6-M): control, reload, current value */
#define OF_LOGGER_SYST_RVR     0xE000E014u
#define OF_LOGGER_SYST_CVR     0xE000E018u

#ifndef OF_LOGGER_EXIT
/* The logger never returns from main(): this replaces the C library's exit(), which drops exit and the library's
 * 96-byte reentrancy block, about 150 bytes. That keeps the program under 2 kbyte, so that it also runs on a chip
 * whose instruction memory's upper block does not work (../../../BOARD.md, "A chip whose memories do not work").
 * ../of_logger_expram has its own (OF_LOGGER_EXIT). */
void exit(int code)
{
    (void)code;
    for (;;)
        ;
}
#endif

static volatile uint32_t woken;         /* set by the handler: the FIFO holds a sample */
static uint32_t n_adc;                  /* the number of converters (adc_inst_num), 1 to 4 */
static uint32_t on_mask;                /* the converters switched on (adc_inst_en) */

/* converter i is the thick-oxide kind (sar_macro_hv) when i is odd */
#define OF_LOGGER_ADC_HV(i) (((i) & 1u) != 0u)

/* The sensing interrupt, the processor's interrupt 11. It is a level, high
 * while the FIFO holds a sample. The handler turns it off at the peripheral
 * and leaves the reading and the printing, which take milliseconds, to main(). */
void EXP0_Handler(void)
{
    SENSING_IP_REGS->irq_enable = 0u;
    woken = 1u;
}

#ifndef OF_LOGGER_POLL
/* SysTick: it only ends the sleep, so that main() looks at the status bits
 * even when no sample comes. */
void SysTick_Handler(void)
{
}
#endif

/* n reads of the status register: 2 clocks and more each */
static void __attribute__((noinline)) of_logger_reads(uint32_t n)
{
    while (n--) (void)SENSING_IP_REGS->status_reg;
}

/* Polling paused and the converters STOPPED (T4): status idle, then 2 x s + 20 x c
 * clocks (96 at the reset dividers, which this program keeps): 100 reads. */
static void __attribute__((noinline)) of_logger_stop(void)
{
    SENSING_IP_REGS->rtc_ctrl = 0u;
    while (SENSING_IP_REGS->status_reg & STATUS_ADC_MASK) ;
    of_logger_reads(100u);
}

int main(void)
{
    uint32_t sample, i, st, prev = 0u;

    /* First (BOARD.md F1, T4, U1): polling paused on both peripherals and the
     * converters stopped, then adc_inst_en and the FIFO cleared. After a warm
     * reset with a small rtc_prescale (build 17m: the reset leaves it) polling
     * may already be converting with every converter on (adc_inst_en's reset
     * value 0xF). */
    OF_LOGGER_REG(OF_LOGGER_2ND_RTC_CTRL) = 0u;
    of_logger_stop();
    n_adc = SENSING_IP_REGS->adc_inst_num;
    if ((n_adc < 1u) || (n_adc > 4u)) n_adc = 1u;
#ifdef OF_LOGGER_ALL_CONVERTERS
    on_mask = (1u << n_adc) - 1u;
#else
    on_mask = 0xAu & ((1u << n_adc) - 1u);      /* the thick-oxide converters */
    if (on_mask == 0u) on_mask = 1u;            /* a build with one converter */
#endif
    SENSING_IP_REGS->adc_inst_en = on_mask;
    sensing_clear_fifo();                       /* samples from before this program started */
    /* 17m: reset by power-on only; from build 18: by every system reset. Written every time (T5, F8) */
    SENSING_IP_REGS->rtc_prescale = OF_LOGGER_RTC_PRESCALE;
#ifdef OF_LOGGER_HOSTLINK
    UartStdOutInit();
    sp_str("of_logger\n");
#else
    board_uart_init();
    board_uart_puts("of_logger: a sample every "); board_uart_dec(OF_LOGGER_PERIOD_S);
#ifdef OF_LOGGER_ALL_CONVERTERS
    board_uart_puts(" s, all converters, adc_inst_en ");
#else
    board_uart_puts(" s, logging, adc_inst_en ");
#endif
    board_uart_hex(on_mask);
    board_uart_puts(", status "); board_uart_hex(sensing_status()); board_uart_putc('\n');
#endif
    sp_str("converters:");
    for (i = 0; i < n_adc; i++) {
        sp_str(" "); sp_dec(i); sp_str(OF_LOGGER_ADC_HV(i) ? "h=sar_macro_hv" : "=sar_macro");
    }
    sp_str(" (h: thick-oxide; raw codes)\n");

    sensing_init(OF_LOGGER_PERIOD_S, 0);        /* the period; no calibration; polling on */
#ifndef OF_LOGGER_POLL
    SENSING_IP_REGS->irq_enable = SENSING_IRQ_SAMPLE_READY;
    NVIC_ClearPendingIRQ((IRQn_Type)SENSING_IRQn);
    NVIC_EnableIRQ((IRQn_Type)SENSING_IRQn);
    OF_LOGGER_REG(OF_LOGGER_SYST_RVR) = OF_LOGGER_WAKE;
    OF_LOGGER_REG(OF_LOGGER_SYST_CVR) = 0u;
    OF_LOGGER_REG(OF_LOGGER_SYST_CSR) = 7u;     /* the processor's clock, its exception, on */
#endif

    for (;;) {
#ifndef OF_LOGGER_POLL
        /* Sleep until the handler or SysTick has run. The test and the WFI are
         * made with interrupts masked, so an interrupt that comes between the
         * two still ends the sleep; the handler itself runs when they are let
         * in again. */
        __disable_irq();
        if (!woken) __WFI();
        __enable_irq();
        woken = 0u;
#endif
        /* status bit 4: the latest trigger found the FIFO full; bit 6: the latest
         * conversion timed out, no sample (F4: hold adc_inst_rst, then go on) */
        /* (each acted on when it comes: bit 6 stays set until a sample is written) */
        st = sensing_status();
        i = st & ~prev;
        prev = st;
        if (i & STATUS_FIFO_DROP_MASK) sp_str("! dropped\n");
        if (i & STATUS_ADC_TIMEOUT_MASK) {
            sp_str("! timeout: reset\n");
            of_logger_stop();
            SENSING_IP_REGS->adc_inst_rst = on_mask;
            of_logger_reads(300u);              /* held 600 clocks and more (F4: 516) */
            SENSING_IP_REGS->adc_inst_rst = 0u;
            SENSING_IP_REGS->rtc_ctrl = RTC_CTRL_POLL_ENABLE;
        }

        while (!sensing_fifo_empty()) {
            sample = SENSING_IP_REGS->measurement_low;          /* the read takes it out of the FIFO */
            sp_str("t="); sp_dec(sensing_read_time()); sp_str(" adc");
            for (i = 0; i < n_adc; i++) {
                if (!(on_mask & (1u << i))) continue;
                sp_str(" "); sp_dec(i); sp_str(OF_LOGGER_ADC_HV(i) ? "h=" : "=");
                sp_dec(SENSING_SAMPLE_LANE(sample, i));
            }
            sp_nl();
        }
#ifndef OF_LOGGER_POLL
        /* a sample that came in since the last look interrupts at once */
        SENSING_IP_REGS->irq_enable = SENSING_IRQ_SAMPLE_READY;
#endif
    }
}
