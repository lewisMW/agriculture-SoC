/*
 * of_memfull.c -- every word AND EVERY BYTE LANE of the chip's five memory blocks, the instruction memory's
 * included (review round 9, MB-2): of_memcheck cannot test the instruction-memory block its own image sits in,
 * and every program test before this one wrote whole words only, so a byte write-select stuck on or off passed.
 *
 * For each word, with the old value saved first and put back after (so the program, its vectors, its data and
 * its stack survive), a march over the block (P = 0xCC33AA55, a different byte in each lane):
 *     up: write 0;  up: read 0, then the bytes of P one lane at a time, 0 to 3, the word read after each;
 *     down: read P, write ~P;  up: read ~P, write 0;  down: read 0
 * Every bit goes 0 -> 1 -> 0 or 0 -> 0 -> 1 -> 0, neighbouring bits differ, and a byte write that is lost, or
 * that also lands in another lane, shows at the read after it.
 * The test routine is a leaf that uses registers only. For the instruction memory and the data memory it runs
 * FROM EXPANSION RAM L (copied there first; the processor fetches nothing from the block under test), with
 * interrupts off, in chunks of 128 words saved to expansion RAM H (for the data memory with the stack moved to
 * the top of RAM H as well). The expansion RAMs are tested first, from
 * the instruction memory, before anything is put in them.
 * One line a block: "mf <block> ok" or "mf <block> FAIL <code>", code = element << 28 | lane << 16 | word in
 * the chunk, then "chunk <n>". OF_MEMFULL_BLOCKS (default 0xF): 1 RAM L, 2 RAM H, 4 instruction memory,
 * 8 data memory. Prints on UART2 (38,400 baud); OF_MEMFULL_SIM: on the stream port, and ends the simulation.
 * Size: about 1.7 kbyte, openframe.ld. Started as any program (flash, debug probe, or preloaded).
 * While a chunk of the instruction memory (the vector table is in its first chunk) or of the data memory (the
 * stack) is under test, a HardFault or an NMI would be fatal: interrupts are off, but PRIMASK masks neither.
 */
#include <stdint.h>
#ifdef CORTEX_M0
#include "CMSDK_CM0.h"
#include "core_cm0.h"
#endif
#ifdef OF_MEMFULL_SIM
#include "uart_stdout.h"
#define PUTC(c) UartPutc((unsigned char)(c))
#else
#include "../../board_uart.h"
#define PUTC(c) board_uart_putc((char)(c))
#endif
#ifndef OF_MEMFULL_BLOCKS
#define OF_MEMFULL_BLOCKS 0xFu
#endif
#define IM 0x20000000u                          /* the instruction memory, 4 kbyte (also at 0 once REMAP is 0) */
#define DM 0x30000000u                          /* the data memory, 1 kbyte */
#define XL 0x80000000u                          /* expansion RAM L, 2 kbyte */
#define XH 0x90000000u                          /* expansion RAM H, 2 kbyte */
#define CH 128u                                 /* words a chunk */
#define MF_P 0xCC33AA55u                        /* a different byte in each lane: a byte written into the wrong
                                                   lane shows; with its complement every bit is 0 and 1 */

typedef uint32_t (*mt_fn)(volatile uint32_t *, uint32_t, volatile uint32_t *);

static uint32_t __attribute__((noinline, aligned(4))) mt(volatile uint32_t *p, uint32_t n, volatile uint32_t *sv)
{
    uint32_t i, k, e, r = 0u;
    for (i = 0u; i < n; i++) sv[i] = p[i];
    for (i = 0u; i < n; i++) p[i] = 0u;
    for (i = 0u; i < n; i++) {                              /* up: r0, then byte k = its own value, read */
        if (p[i] != 0u) { r = 0x10000000u | i; goto out; }
        for (e = 0u, k = 0u; k < 4u; k++) {
            ((volatile uint8_t *)&p[i])[k] = (uint8_t)(MF_P >> (8u * k)); e |= MF_P & (0xFFu << (8u * k));
            if (p[i] != e) { r = 0x20000000u | (k << 16) | i; goto out; }
        }
    }
    for (i = n; i-- > 0u; ) {                               /* down: r P, w ~P */
        if (p[i] != MF_P) { r = 0x30000000u | i; goto out; }
        p[i] = ~MF_P;
    }
    for (i = 0u; i < n; i++) {                              /* up: r ~P, w 0 */
        if (p[i] != ~MF_P) { r = 0x40000000u | i; goto out; }
        p[i] = 0u;
    }
    for (i = n; i-- > 0u; )                                 /* down: r 0 */
        if (p[i] != 0u) { r = 0x50000000u | i; goto out; }
out:
    for (i = 0u; i < n; i++) p[i] = sv[i];
    return r;
}

/* f(p, n, sv) run with the stack pointer at XH + 0x800 (the top of RAM H, above the chunk buffer), for the
 * data memory, which holds the program's stack: the routine may keep values on its stack (the compiler's
 * choice), and those would be overwritten by the march. of_memfull_f: the routine to call. */
mt_fn of_memfull_f __attribute__((used));   /* global: the assembly below names it */
static uint32_t __attribute__((naked, noinline)) on_xh_stack(volatile uint32_t *p, uint32_t n, volatile uint32_t *sv)
{
    __asm volatile(
        "push {r4, r5, r6, lr}\n"
        "mov  r4, sp\n"
        "ldr  r5, =0x90000800\n"
        "mov  sp, r5\n"
        "push {r4, r5}\n"
        "ldr  r5, =of_memfull_f\n"
        "ldr  r5, [r5]\n"
        "blx  r5\n"
        "pop  {r4, r5}\n"
        "mov  sp, r4\n"
        "pop  {r4, r5, r6, pc}\n"
        ".ltorg\n");
}

static void ps(const char *s) { while (*s) PUTC(*s++); }
static void ph(uint32_t v) { int i; for (i = 28; i >= 0; i -= 4) PUTC("0123456789ABCDEF"[(v >> i) & 15u]); }
static uint32_t bad;

/* the block at a, w words, in chunks, by the routine f; one line */
static void block(const char *name, uint32_t a, uint32_t w, mt_fn f, uint32_t sv, uint32_t bit)
{
    uint32_t c, r = 0u;
    for (c = 0u; c < w / CH && r == 0u; c++) {
        __disable_irq();
        r = f((volatile uint32_t *)(a + 4u * CH * c), CH, (volatile uint32_t *)sv);
        __enable_irq();
    }
    ps("mf "); ps(name);
    if (r) { ps(" FAIL "); ph(r); ps(" chunk "); ph(c - 1u); bad |= bit; } else ps(" ok");
    PUTC('\n');
}

int main(void)
{
    uint32_t i, src;
    mt_fn ram;
#ifdef OF_MEMFULL_SIM
    UartStdOutInit();
#else
    board_uart_init();
#endif
    ps("of_memfull\n");
    if (OF_MEMFULL_BLOCKS & 1u) block("xl", XL, 512u, mt, XH, 1u);
    if (OF_MEMFULL_BLOCKS & 2u) block("xh", XH, 512u, mt, XL, 2u);
    /* the routine into RAM L (its word alignment kept: its constants are read relative to the pc) */
    src = (uint32_t)mt & ~3u;
    for (i = 0u; i < CH; i++) ((volatile uint32_t *)XL)[i] = ((volatile uint32_t *)src)[i];
    ram = (mt_fn)(XL + ((uint32_t)mt & 3u));    /* bit 0 (thumb) comes with it */
    if (OF_MEMFULL_BLOCKS & 4u) block("im", IM, 1024u, ram, XH, 4u);
    of_memfull_f = ram;
    if (OF_MEMFULL_BLOCKS & 8u) block("dm", DM, 256u, on_xh_stack, XH, 8u);
    ps(bad ? "memfull FAIL " : "memfull ok"); if (bad) ph(bad); PUTC('\n');
#ifdef OF_MEMFULL_SIM
    ps(bad ? "** TEST FAILED **\n" : "** TEST PASSED **\n");
    UartEndSimulation();
#else
    board_uart_flush();
#endif
    for (;;) ;
}
