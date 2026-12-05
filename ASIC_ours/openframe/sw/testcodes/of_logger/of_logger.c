/*
 * of_logger.c -- a sensor node on the development board: the program in the
 * board's flash, nothing connected but the USB cable.
 *
 * Once the boot ROM has copied it from the flash, the program
 *   1. sets up printing on UART2, the board's USB serial port, at 38,400 baud
 *      (../../board_uart.h), and prints one line to say it is there, with the
 *      sensing peripheral's status register;
 *   2. has the sensing peripheral take a sample by itself every
 *      OF_LOGGER_PERIOD_S seconds of its RTC, and turns its interrupt on;
 *   3. sleeps. Each time the interrupt wakes it, it reads every sample out of
 *      the FIFO and prints a line for each:
 *          t=<the RTC's seconds> adc=<the code, 0 to 255>
 *
 * Calibration is not used. Nothing here is for simulation only: the RTC's tick
 * stays at its reset value, a second from the board's 10 MHz clock. A simulation
 * cannot wait for seconds, so ../of_logger_sim is this file built with
 * OF_LOGGER_RTC_PRESCALE defined, and ../of_logger_hostlink is the same again
 * printing the way the test programs do, which on the board prints nothing:
 * sim/run_board_sim.sh runs the first to pass and the second to fail.
 *
 * Defines:
 *   OF_LOGGER_PERIOD_S      RTC seconds between samples (default 10)
 *   OF_LOGGER_RTC_PRESCALE  simulation only: written to rtc_prescale, system-
 *                           clock cycles in half an RTC "second"
 *   OF_LOGGER_HOSTLINK      print through UartStdOutInit() and UartPutc(),
 *                           the host link's stream port, and not on UART2
 *
 * Build it for the real memories, 4 kbyte and 1 kbyte (../../openframe.ld):
 * sim/run_board_sim.sh does. It is about 1.7 kbyte.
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

static volatile uint32_t woken;         /* set by the handler: the FIFO holds a sample */

/* The sensing interrupt, the processor's interrupt 11. It is a level, high
 * while the FIFO holds a sample. The handler turns it off at the peripheral
 * and leaves the reading and the printing, which take milliseconds, to main(). */
void EXP0_Handler(void)
{
    SENSING_IP_REGS->irq_enable = 0u;
    woken = 1u;
}

int main(void)
{
    uint32_t code;

#ifdef OF_LOGGER_HOSTLINK
    UartStdOutInit();
    sp_str("of_logger\n");
#else
    board_uart_init();
    board_uart_puts("of_logger: a sample every "); board_uart_dec(OF_LOGGER_PERIOD_S);
    board_uart_puts(" s, status "); board_uart_hex(sensing_status()); board_uart_putc('\n');
#endif

#ifdef OF_LOGGER_RTC_PRESCALE
    SENSING_IP_REGS->rtc_prescale = OF_LOGGER_RTC_PRESCALE;
#endif
    sensing_init(OF_LOGGER_PERIOD_S, 0);        /* the period; no calibration; sampling on */
    sensing_clear_fifo();                       /* samples from before this program started */
    SENSING_IP_REGS->irq_enable = SENSING_IRQ_SAMPLE_READY;
    NVIC_ClearPendingIRQ((IRQn_Type)SENSING_IRQn);
    NVIC_EnableIRQ((IRQn_Type)SENSING_IRQn);

    for (;;) {
        /* Sleep until the handler has run. The test and the WFI are made with
         * interrupts masked, so an interrupt that comes between the two still
         * ends the sleep; the handler itself runs when they are let in again. */
        __disable_irq();
        if (!woken) __WFI();
        __enable_irq();
        if (!woken) continue;
        woken = 0u;

        while (!sensing_fifo_empty()) {
            code = SENSING_IP_REGS->measurement_low & 0xFFu;    /* the read takes it out of the FIFO */
            sp_str("t="); sp_dec(sensing_read_time()); sp_str(" adc="); sp_dec(code); sp_nl();
        }
        /* a sample that came in since the last look interrupts at once */
        SENSING_IP_REGS->irq_enable = SENSING_IRQ_SAMPLE_READY;
    }
}
