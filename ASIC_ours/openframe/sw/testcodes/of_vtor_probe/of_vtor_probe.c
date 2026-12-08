/*
 * of_vtor_probe.c -- can this processor take its vectors from anywhere but address 0?
 *
 * A program run straight from the flash (../../openframe_xip.ld) keeps the boot ROM's vectors, because address 0 is
 * the ROM. Processors of this family that can move the vector table have a register for its address at 0xE000ED08
 * (the "vector table offset register"); on those that cannot, the address holds nothing. This program asks the
 * chip itself, with nothing but bus accesses: it reads that address, writes the address of a table in the flash
 * window (0x70002000) and then all ones, and reads back each time. If nothing sticks, there is no such register
 * and the vectors stay at address 0. A bus error on any of the accesses is caught, counted and reported.
 *
 * Prints through UartPutc. Reports what it found ("VTOR: none" or "VTOR: present, ..."); the test passes either
 * way if it could tell ("** TEST PASSED **"): it is a measurement, and sw/README.md states its result.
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

volatile uint32_t of_vtor_faults;

/* a bus error on a 16-bit load or store: count it and go on with the next instruction */
void HardFault_Handler(void) __attribute__((naked));
void HardFault_Handler(void)
{
    __asm volatile(
        ".syntax unified\n"
        "mov  r0, sp\n"
        "ldr  r1, [r0, #24]\n"
        "adds r1, #2\n"
        "str  r1, [r0, #24]\n"
        "ldr  r2, =of_vtor_faults\n"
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

static __attribute__((noinline)) uint32_t rd(volatile uint32_t *a) { return *a; }
static __attribute__((noinline)) void wr(volatile uint32_t *a, uint32_t v) { *a = v; }

int main(void)
{
    volatile uint32_t *vtor = (volatile uint32_t *)0xE000ED08u;
    volatile uint32_t *cpuid = (volatile uint32_t *)0xE000ED00u;
    uint32_t v0, v1, v2, id;

    UartStdOutInit();
    ps("of_vtor_probe\n");
    id = rd(cpuid);
    ps("the identification register at 0xE000ED00 reads "); ph(id); ps("\n");
    v0 = rd(vtor);
    wr(vtor, 0x70002000u);
    v1 = rd(vtor);
    wr(vtor, 0xFFFFFFFFu);
    v2 = rd(vtor);
    wr(vtor, v0);
    ps("0xE000ED08 reads "); ph(v0); ps("; after writing 0x70002000: "); ph(v1);
    ps("; after writing 0xFFFFFFFF: "); ph(v2); ps("; bus errors: "); ph(of_vtor_faults); ps("\n");
    if (of_vtor_faults != 0u) ps("VTOR: the address answers with a bus error: no register\n");
    else if (v1 == 0u && v2 == 0u) ps("VTOR: none (nothing written there sticks): the vectors are at address 0 only\n");
    else { ps("VTOR: present, writable bits "); ph(v2); ps("\n"); }
    ps("** TEST PASSED **\n");
    UartEndSimulation();
    return 0;
}
