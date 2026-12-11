/*
 * of_irq_reentry.c -- is the sensing interrupt's routine entered a SECOND time when it reads one sample and
 * returns at once? On the chip's RTL with the real processor and bus bridge (sim/run_gl_sim.sh, RTL=1, SMALL_SW=1).
 *
 * The interrupt (processor interrupt 11, EXP0_Handler) is a registered level, high while the FIFO holds a
 * sample (irq_enable bit 0); it falls about three clock cycles after the read that empties the FIFO. The
 * processor takes a level interrupt again if the line is still high when the routine returns (board rule F7).
 * This program has the shortest routine there can be: one read of the sample register and the return,
 *     ldr r3, [r0, #12] ; bx lr
 * (r0 holds the peripheral's base while the program waits, so the routine needs no instruction to load it).
 * With ONE sample in the FIFO the interrupt is enabled and the program waits. Afterwards:
 *   - the FIFO is empty: the routine ran and took the sample;
 *   - status bit 7 (the last read of the sample register found the FIFO empty) is 0: the routine read ONCE.
 *     If it had been entered again, its second read would have found the FIFO empty and set bit 7.
 * Four tries with irq_enable = 1 and four with 3 (the FIFO-full enable as well), at different waits before.
 * Ends with "** TEST PASSED **" (never entered a second time) or "** TEST FAILED **" (entered again: the
 * count of tries is printed). Needs a chip with status bit 7.
 * Control (SW_DEFS=OF_IRQ_REENTRY_CONTROL): the routine reads the sample register TWICE, which is what a second
 * entry would do: the program must then end with "** TEST FAILED **" and 8 tries "ENTERED AGAIN".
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
#define SENSING_IRQ 11

static void ps(const char *s) { while (*s) UartPutc((unsigned char)*s++); }

static void ph(uint32_t v)
{
    int i;
    ps("0x");
    for (i = 28; i >= 0; i -= 4) UartPutc((unsigned char)"0123456789ABCDEF"[(v >> i) & 15u]);
}

static void spin(uint32_t n)
{
    volatile uint32_t i;
    for (i = 0; i < n; i++) ;
}

/* The routine: one read of the sample register, then the return. r0 is the base (arm_and_wait below). */
void EXP0_Handler(void) __attribute__((naked));
void EXP0_Handler(void)
{
    __asm volatile(".syntax unified\n"
                   "ldr r3, [r0, #12]\n"
#ifdef OF_IRQ_REENTRY_CONTROL
                   "ldr r3, [r0, #12]\n"
#endif
                   "bx lr\n");
}

/* Writes irq_enable (base + 0x118) = en and waits n loops, r0 = base throughout. */
void arm_and_wait(uint32_t base, uint32_t n, uint32_t en) __attribute__((naked, noinline));
void arm_and_wait(uint32_t base, uint32_t n, uint32_t en)
{
    __asm volatile(".syntax unified\n"
                   "movs r3, #0x8C\n"
                   "lsls r3, r3, #1\n"              /* 0x118 */
                   "str r2, [r0, r3]\n"
                   "1: subs r1, r1, #1\n"
                   "bne 1b\n"
                   "bx lr\n");
}

int main(void)
{
    uint32_t k, st, i, again = 0, notrun = 0;

    UartStdOutInit();
    ps("of_irq_reentry: start\n");
    R(0x228) = 0u;                                  /* polling off */
    R(0x118) = 0u;
    for (i = 0; i < 4000u && (R(0x004) & 0x0Cu) != 0u; i++) ;
    spin(100u);
    R(0x220) = 1u;
    NVIC_ClearPendingIRQ((IRQn_Type)SENSING_IRQ);
    NVIC_EnableIRQ((IRQn_Type)SENSING_IRQ);

    for (k = 0; k < 8u; k++) {
        R(0x220) = 1u;                              /* flags and FIFO clean */
        R(0x108) = 1u;                              /* one sample */
        for (i = 0; i < 4000u && (R(0x004) & 0x03u) == 0u; i++) ;
        for (i = 0; i < 4000u && (R(0x004) & 0x0Cu) != 0u; i++) ;
        spin(100u + k);
        st = R(0x004);
        if ((st & 0x03u) != 1u) { ps("FAIL no single sample before the try, status "); ph(st); ps("\n"); notrun++; }
        arm_and_wait(SENS, 40u, (k < 4u) ? 1u : 3u);
        R(0x118) = 0u;
        st = R(0x004);
        ps("try "); ph(k); ps(" status after "); ph(st); ps("\n");
        if ((st & 0x03u) != 0u) { ps("FAIL the routine did not take the sample\n"); notrun++; }
        if ((st & 0x80u) != 0u) { ps("ENTERED AGAIN: a second read found the FIFO empty\n"); again++; }
    }
    NVIC_DisableIRQ((IRQn_Type)SENSING_IRQ);
    ps("tries 8, entered again "); ph(again); ps(", not run "); ph(notrun); ps("\n");
    if (again == 0u && notrun == 0u) ps("** TEST PASSED **\n");
    else ps("** TEST FAILED **\n");
    UartEndSimulation();
    return 0;
}
