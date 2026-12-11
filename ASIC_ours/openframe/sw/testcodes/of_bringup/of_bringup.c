/*
 * of_bringup.c -- the first program to run on a new chip (17m) on the development board: what it is, whether
 * its converters answer, and a blinking LED. Prints on UART2, the board's USB serial port, 38,400 baud 8N1
 * (../../board_uart.h); nothing on the board but the USB cable is needed. About 2 kbyte; built for the real
 * memories (../../openframe.ld). Load it at 0 by SWD after the boot ROM's "stopped", or put it in the flash.
 *
 *   1. adc_inst_en (0x6000011C) = 0b1010 is its FIRST write (BOARD.md U1): only the thick-oxide converters 1 and
 *      3 of the first sensing peripheral ever sample. It comes before polling is paused because it is the oxide
 *      rule: written while the reset state's polling might convert, it does the logic no harm (converters 1 and
 *      3 stay active, so no conversion times out). Then polling is paused on both peripherals (T4).
 *   2. Prints the identity: the processor's CPUID (0xE000ED00), the boot ROM's first two words (its stack
 *      pointer and entry: which mask ROM this is), each peripheral's adc_inst_num (17m: 4 and 2) and status.
 *   3. One manual conversion on the first peripheral (converters 1 and 3; lanes 0 and 2 read 0) and one on the
 *      second (its converters 0 and 1, enabled first: they reset off), printed as the sample words and as codes:
 *          sample 0x<word>   sample2 0x<word>
 *          adc 1h=<code> 3h=<code> 4=<code> 5=<code>
 *      Codes are 0-255, mid-scale 128 for equal inputs; a converter whose inputs float reads anything. No
 *      calibration (it needs the inputs held equal: BOARD.md C1-C4).
 *   4. Blinks the LED (pad 43, P1[15], active low) about once a second, for ever, and prints "led" with what the
 *      pin reads back the first time.
 *   Ends with "bringup ok" or "bringup FAIL <bits>" (bit 0: an identity value, 1: no sample from the first, 2:
 *   lanes 0 / 2 not 0, 3: no sample from the second, 4: the LED pin did not follow).
 * OF_BRINGUP_SIM (simulation only, SW_DEFS=OF_BRINGUP_SIM): blinks four times quickly, then prints the verdict on
 * the host link's stream port, as the test programs do, and ends the simulation.
 * IN A SIMULATION ALWAYS BUILD IT WITH OF_BRINGUP_SIM. Without it this is the board's program: it blinks for ever
 * (a count of 1,000,000 between two changes of the LED), nothing ends the simulation, and the bench
 * (sim/run_gl_sim.sh) stops it at its time limit with "no end of test" and no verdict, on any logic: that is the
 * bench's limit, not a failure of the chip. The program uses neither the RTC nor rtc_prescale. With
 * sim/run_gl_sim.sh:
 *   SW_DEFS=OF_BRINGUP_SIM SMALL_SW=1 RTL=1 MAKE_ARGS=PROJ_SW_DIR=<this tree>/ASIC_ours/openframe/sw/testcodes
 *   sim/run_gl_sim.sh - <run directory> of_bringup
 * (RTL: "bringup ok" on UART2 and "** TEST PASSED **" after 16.1 ms of simulated time, under a minute).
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
#include "../../board_uart.h"
#include "../../sensing_adc.h"
#ifdef OF_BRINGUP_SIM
#include "uart_stdout.h"
#endif

#define S1 0x60000000u
#define S2 SENSING_ADC_2ND_BASE
#define R32(a) (*(volatile uint32_t *)(a))
#define LED (1u << 15)                                  /* P1[15], pad 43, active low */

static void say(const char *t, uint32_t v) { board_uart_puts(t); board_uart_hex(v); }

int main(void)
{
    uint32_t w1 = 0, w2 = 0, bad = 0, i, led;
    SENSING_ADC_REG(S1, SENSING_ADC_R_INST_EN) = 0xAu;  /* FIRST: converters 1 and 3 only (U1) */
    SENSING_ADC_REG(S1, SENSING_ADC_R_RTC_CTRL) = 0u;    /* polling paused on both (T4) */
    SENSING_ADC_REG(S2, SENSING_ADC_R_RTC_CTRL) = 0u;
    board_uart_init();
    board_uart_puts("\nof_bringup\n");
    say("cpuid ", R32(0xE000ED00u)); say(" rom ", R32(0x10000000u)); say(" ", R32(0x10000004u)); board_uart_puts("\n");
    say("n1 ", SENSING_ADC_REG(S1, SENSING_ADC_R_INST_NUM)); say(" n2 ", SENSING_ADC_REG(S2, SENSING_ADC_R_INST_NUM));
    say(" st1 ", SENSING_ADC_REG(S1, SENSING_ADC_R_STATUS)); say(" st2 ", SENSING_ADC_REG(S2, SENSING_ADC_R_STATUS));
    board_uart_puts("\n");
    if (SENSING_ADC_REG(S1, SENSING_ADC_R_INST_NUM) != 4u || SENSING_ADC_REG(S2, SENSING_ADC_R_INST_NUM) != 2u) bad |= 1u;
    (void)sensing_adc_quiet(S1);
    (void)sensing_adc_quiet(S2);
    sensing_adc_select(S2, 0x3u);
    if (sensing_adc_convert(S1, &w1)) bad |= 2u;
    if ((w1 & 0x00FF00FFu) != 0u) bad |= 4u;
    if (sensing_adc_convert(S2, &w2)) bad |= 8u;
    say("sample ", w1); say(" sample2 ", w2); board_uart_puts("\n");
    board_uart_puts("adc 1h="); board_uart_dec((w1 >> 8) & 0xFFu); board_uart_puts(" 3h="); board_uart_dec(w1 >> 24);
    board_uart_puts(" 4="); board_uart_dec(w2 & 0xFFu); board_uart_puts(" 5="); board_uart_dec((w2 >> 8) & 0xFFu);
    board_uart_puts("\n");
    CMSDK_GPIO1->UB_MASKED[LED >> 8] = LED;             /* LED off (high), then driven */
    CMSDK_GPIO1->OUTENABLESET = LED;
    for (i = 0; ; i++) {
        CMSDK_GPIO1->UB_MASKED[LED >> 8] = (i & 1u) ? LED : 0u;
        led = CMSDK_GPIO1->DATA & LED;
        if (i < 2u) {
            if (led != ((i & 1u) ? LED : 0u)) bad |= 16u;
            say("led ", led);
            board_uart_puts("\n");
        }
        if (i == 1u) {
            board_uart_puts(bad ? "bringup FAIL " : "bringup ok");
            if (bad) board_uart_hex(bad);
            board_uart_puts("\n");
            board_uart_flush();
        }
#ifdef OF_BRINGUP_SIM
        if (i == 3u) {
            UartStdOutInit();
            { const char *m = bad ? "** TEST FAILED **\n" : "** TEST PASSED **\n"; while (*m) UartPutc((unsigned char)*m++); }
            UartEndSimulation();
        }
        { volatile uint32_t d = 200u; while (d--) ; }
#else
        { volatile uint32_t d = 1000000u; while (d--) ; }  /* about half a second at 10 MHz (-Os) */
#endif
    }
}
