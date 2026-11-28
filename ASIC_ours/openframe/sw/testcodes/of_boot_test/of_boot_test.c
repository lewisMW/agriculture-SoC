/*
 * of_boot_test.c -- the boot ROM's choice between the flash and the instruction
 * memory (../../bootrom/of_boot.c), for a simulation that starts this program
 * from the flash (sim/run_gl_sim.sh with FLASH=boot).
 *
 * The program runs several times, each time started by the ROM after a reset
 * of a different kind. It can tell whether the ROM copied it from the flash
 * again: before each reset it changes one word of its own image in the
 * instruction memory (the constant "stamp" below), which a fresh copy undoes.
 *
 *   pass 0  after power-on: fresh from the flash. Changes the stamp, asks for
 *           a system reset (SYSRESETREQ).
 *   pass 1  the stamp must still be changed: the ROM does not copy after a
 *           reset the program (or a debugger) asked for. Lets the watchdog
 *           reset the system.
 *   pass 2  the stamp must be fresh: after a watchdog reset the ROM copies the
 *           program again, and it must have cleared the watchdog's bit in
 *           RSTINFO. Changes the stamp, asks for a system reset.
 *   pass 3  the stamp must still be changed: with the watchdog's bit cleared,
 *           a system reset is an ordinary one again. Then what a write through
 *           a bad pointer can do: overwrites the HardFault vector in the
 *           instruction memory, turns on reset-on-lockup and faults. The
 *           processor locks up and the system is reset.
 *   pass 4  the stamp and the vector must be fresh: after a lockup reset the
 *           ROM copies the program again. Changes the stamp, then what a write
 *           through a null pointer does: overwrites the first word of the
 *           vector table (the initial stack pointer) with 0, and asks for a
 *           system reset.
 *   pass 5  the stamp and that word must be fresh: the ROM does not start a
 *           vector table that cannot be one, even after a reset that would
 *           otherwise keep the image, but copies the program again. (A ROM
 *           that starts it anyway arrives here with the stamp still changed,
 *           if the program gets this far with its stack at 0.)
 *
 * Which pass it is: SYSCON RSTINFO bit 0 is clear only before the first system
 * reset (the ROM leaves that bit alone); after that the pass number is in a
 * word of the expansion memory, which nothing else uses and which is written
 * before it is ever read.
 *
 * Prints through UartPutc only. Ends with "** TEST PASSED **" or
 * "** TEST FAILED **", the lines the testbench scripts look for.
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

#define STAMP_FRESH   0x11111111u
#define STAMP_CHANGED 0x22222222u

/* Part of the image: in the flash, and from there in the instruction memory.
 * Not declared volatile: the compiler would then keep it with the writable data,
 * in the data memory. It is read through a pointer to volatile instead. */
static const uint32_t stamp_word __attribute__((used, section(".rodata.of_stamp"))) = STAMP_FRESH;
#define stamp (*(const volatile uint32_t *)&stamp_word)

/* the instruction memory through its own address, where it can be written */
#define IMEM(addr)  (*(volatile uint32_t *)(0x20000000u + (uint32_t)(addr)))
#define VEC_HARDFAULT 0x0Cu
/* the pass number, kept through the resets */
#define PASS_WORD   (*(volatile uint32_t *)0x80000000u)

#define RST_SYSRESETREQ 1u
#define RST_WATCHDOG    2u
#define RST_LOCKUP      4u

static void ps(const char *s) { while (*s) UartPutc((unsigned char)*s++); }

static void end(int ok)
{
    ps(ok ? "** TEST PASSED **\n" : "** TEST FAILED **\n");
    UartEndSimulation();
    for (;;) ;
}

static void fail(const char *why) { ps("FAIL: "); ps(why); ps("\n"); end(0); }

static void settle(void) { volatile uint32_t i; for (i = 0; i < 2000u; i++) ; }   /* let the last characters out */

static void change_stamp(void)
{
    IMEM(&stamp_word) = STAMP_CHANGED;
    if (stamp != STAMP_CHANGED) fail("the instruction memory did not take the write");
}

int main(void)
{
    uint32_t rst = CMSDK_SYSCON->RSTINFO;
    uint32_t pass = (rst & RST_SYSRESETREQ) ? PASS_WORD : 0u;
    volatile uint32_t i;

    UartStdOutInit();
    ps("of_boot_test: pass "); UartPutc((unsigned char)('0' + (pass & 7u)));
    ps(", RSTINFO ");          UartPutc((unsigned char)('0' + (rst & 7u)));
    ps(stamp == STAMP_FRESH ? ", image fresh\n" : stamp == STAMP_CHANGED ? ", image changed\n" : ", image ?\n");

    if ((uint32_t)&stamp_word >= 0x1000u) fail("the stamp is not in the instruction memory");
    if (stamp != STAMP_FRESH && stamp != STAMP_CHANGED) fail("the stamp is neither value");
    if (rst & (RST_WATCHDOG | RST_LOCKUP)) {
        if (stamp == STAMP_CHANGED) fail("changed image restarted after a watchdog or lockup reset");
        fail("watchdog or lockup bit left set in RSTINFO");
    }

    switch (pass) {
    case 0:
        if (stamp != STAMP_FRESH) fail("not fresh after power-on");
        ps("changing the image; system reset\n");
        PASS_WORD = 1u;
        change_stamp();
        settle();
        NVIC_SystemReset();
        break;
    case 1:
        if (stamp != STAMP_CHANGED) fail("copied again after a system reset");
        ps("image kept; now the watchdog\n");
        PASS_WORD = 2u;
        settle();
        CMSDK_WATCHDOG->LOAD = 20000u;
        CMSDK_WATCHDOG->CTRL = 3u;              /* interrupt (it is the NMI) and reset */
        for (i = 0; i < 200000u; i++) ;
        fail("no watchdog reset");
        break;
    case 2:
        if (stamp != STAMP_FRESH) fail("not copied again after a watchdog reset");
        ps("copied again; changing the image; system reset\n");
        PASS_WORD = 3u;
        change_stamp();
        settle();
        NVIC_SystemReset();
        break;
    case 3:
        if (stamp != STAMP_CHANGED) fail("image not kept by a system reset after a watchdog reset");
        ps("image kept; now a bad HardFault vector and a fault\n");
        PASS_WORD = 4u;
        settle();
        IMEM(VEC_HARDFAULT) = 0u;               /* not a Thumb address: the handler cannot start */
        CMSDK_SYSCON->RESETOP = 1u;             /* reset on lockup */
        __asm volatile (".inst.n 0xde00");      /* an undefined instruction */
        for (i = 0; i < 200000u; i++) ;
        fail("no lockup reset");
        break;
    case 4:
        if (stamp != STAMP_FRESH || (IMEM(VEC_HARDFAULT) & 1u) == 0u)
            fail("not copied again after a lockup reset");
        ps("copied again; now a zero for the stack pointer and a system reset\n");
        PASS_WORD = 5u;
        change_stamp();
        settle();
        IMEM(0) = 0u;
        NVIC_SystemReset();
        break;
    case 5:
        if (stamp != STAMP_FRESH || IMEM(0) == 0u)
            fail("not copied again after a system reset with a bad vector table");
        ps("copied again\n");
        end(1);
        break;
    default:
        fail("pass number");
    }
    for (;;) ;
    return 0;
}
