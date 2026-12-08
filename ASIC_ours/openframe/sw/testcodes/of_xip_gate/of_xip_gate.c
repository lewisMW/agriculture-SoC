/*
 * of_xip_gate.c -- can the processor fetch instructions from the expansion regions?
 *
 * A program run straight from the board's flash needs the processor to take instruction fetches from the bus
 * slot where the flash window is to be: the expansion region of the sensing peripheral (0x60000000). This test
 * answers that with what the chip has today:
 *   1. two instructions (adds r0, #0x5A; bx lr) written into expansion RAM L (0x80000000) and called;
 *   2. the same two instructions written into a 32-bit register of the sensing peripheral itself (rtc_prescale,
 *      0x6000022C, saved and restored) and called there: a fetch through the very slot the flash window would
 *      share;
 *   3. how far that slot reaches: the register read again at its address plus 64 kbyte, 1 Mbyte, 16 Mbyte,
 *      128 Mbyte and 256 Mbyte. Where the slot is still selected the register answers (the peripheral decodes 16
 *      address bits); elsewhere the bus answers with an error, which the fault handler below counts and skips.
 *      (On a chip with the flash read block, OF_HARDEN_XIP, the last one, 0x7000022C, is the block's window
 *      and reads 0 while its hand-over is off: printed, not judged.)
 *   4. the control: a call to 0xA0000000, in the address range from which the processor never executes. It must
 *      NOT execute: that the test can tell is what makes 1 and 2 mean something.
 * A fetch that the bus or the processor refuses ends in the same handler, which returns to the caller: the call
 * then returns its argument unchanged and the fault count says why.
 *
 * Prints through UartPutc only. "** TEST PASSED **" when the two calls returned the sum without a fault and the
 * control did not.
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

volatile uint32_t of_xip_gate_faults;

/* A bus error on a data read: skip the (16-bit) instruction. On a fetch: return to the caller. */
void HardFault_Handler(void) __attribute__((naked));
void HardFault_Handler(void)
{
    __asm volatile(
        ".syntax unified\n"
        "mov  r0, sp\n"
        "ldr  r1, [r0, #24]\n"      /* the stacked return address */
        "lsrs r2, r1, #29\n"
        "cmp  r2, #3\n"             /* 0x60000000 and above: it was a fetch */
        "blo  1f\n"
        "ldr  r1, [r0, #20]\n"      /* the stacked link register */
        "subs r1, #1\n"
        "b    2f\n"
        "1: adds r1, #2\n"
        "2: str  r1, [r0, #24]\n"
        "ldr  r2, =of_xip_gate_faults\n"
        "ldr  r3, [r2]\n"
        "adds r3, #1\n"
        "str  r3, [r2]\n"
        "bx   lr\n"
        ".ltorg\n");
}

static void ps(const char *s) { while (*s) UartPutc((unsigned char)*s++); }

static void ph(uint32_t v)
{
    int i;
    ps("0x");
    for (i = 28; i >= 0; i -= 4) UartPutc((unsigned char)"0123456789ABCDEF"[(v >> i) & 15u]);
}

typedef uint32_t (*fn_t)(uint32_t);
#define CODE 0x4770305Au                    /* adds r0, #0x5A ; bx lr */

static __attribute__((noinline)) uint32_t rd(uint32_t a) { return *(volatile uint32_t *)a; }

static int call_at(const char *name, uint32_t addr, uint32_t arg)
{
    uint32_t before = of_xip_gate_faults, r;
    r = ((fn_t)(addr | 1u))(arg);
    ps(name); ps(": call "); ph(addr); ps(" returned "); ph(r); ps(", faults "); ph(of_xip_gate_faults - before);
    if (r == arg + 0x5Au && of_xip_gate_faults == before) { ps(": executed\n"); return 0; }
    ps(": NOT executed\n");
    return 1;
}

int main(void)
{
    static const uint32_t off[] = { 0x00010000u, 0x00100000u, 0x01000000u, 0x08000000u, 0x10000000u };
    volatile uint32_t *ram = (volatile uint32_t *)0x80000000u;
    volatile uint32_t *reg = (volatile uint32_t *)0x6000022Cu;
    uint32_t save, back, before, v;
    unsigned i;
    int bad = 0;

    UartStdOutInit();
    ps("of_xip_gate\n");

    ram[0] = CODE;
    bad += call_at("expansion RAM L", 0x80000000u, 0x100u);

    save = *reg;
    *reg = CODE;
    back = *reg;
    ps("sensing rtc_prescale was "); ph(save); ps(", holds "); ph(back); ps("\n");
    bad += call_at("sensing register", 0x6000022Cu, 0x200u);

    for (i = 0; i < sizeof off / sizeof off[0]; i++) {
        before = of_xip_gate_faults;
        v = rd(0x6000022Cu + off[i]);
        ps("read "); ph(0x6000022Cu + off[i]); ps(": ");
        if (of_xip_gate_faults != before) ps("bus error\n");
        else { ph(v); ps((v == CODE) ? " (the register: slot selected)\n" : "\n"); }
    }
    *reg = save;

    if (call_at("control, no-execute range", 0xA0000000u, 0x300u) == 0) {
        ps("the control executed: this test cannot tell\n");
        bad++;
    }

    ps(bad ? "** TEST FAILED **\n" : "** TEST PASSED **\n");
    UartEndSimulation();
    return 0;
}
