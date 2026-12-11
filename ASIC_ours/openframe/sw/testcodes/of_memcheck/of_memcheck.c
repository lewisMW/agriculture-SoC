/*
 * of_memcheck.c -- a test of every word of the chip's memories that a program
 * can test without destroying itself: the two expansion RAMs (0x80000000 and
 * 0x90000000, 512 words each: the whole 2 kbyte of 17m's; on a chip with
 * 512-byte RAMs define OF_MEMCHECK_X_WORDS=128), the whole data memory (0x30000000, 256 words,
 * this program's own data and stack included), and the instruction memory's
 * words above this program's image (0x20000000 + the image's end to 0x20000FFF:
 * see below). Build it small: sim/run_gl_sim.sh SMALL_SW=1 MAKE_ARGS=PROJ_SW_DIR=<the
 * directory that holds this one's> (sw/testcodes; on build 7's branch sim/testcodes,
 * which no stage of the build reads).
 *
 * What it looks for, and how (each a step of region() below, every word of the
 * region; a word's address is its pattern, so a word that answers for another
 * shows the other's address):
 *   1  every word written with its own address, four at a time with STM (four
 *      writes on the bus back to back; every region is a multiple of 4 words);
 *   2  upwards: each word read and compared, then written with its complement
 *      (a read straight after the write of the word before: a late or early
 *      address shows here);
 *   3  downwards: each word read (complement), then written with its address;
 *   4  every word read back four at a time with LDM (reads back to back);
 *   5  two words half the region apart written back to back, for every pair,
 *      then every word read;
 *   6  each word given a known content, then each byte lane written alone
 *      (byte stores), the word read after each, then the two halfwords: a dead,
 *      exchanged or always-on byte enable;
 *   7  each word written and, in the same four instructions, read back, then
 *      its two neighbours read (one already rewritten, one not): a write that
 *      lands on another word, a read that returns the word just written;
 *   8  (expansion RAMs) reads that alternate between the two RAMs back to back,
 *      and reads with idle cycles between them: a block whose read data is
 *      taken a cycle late, or only while it holds its word.
 * The data memory is tested whole: its 1 kbyte is first copied to the top of
 * the instruction memory (0x20000C00, tested by then), the stack is moved to
 * the top of the second expansion RAM (tested by then; no global variable is
 * used in that time), the data memory is tested, copied back, and the stack
 * moved back. The ROM's skip word (the data memory's first word) is tested
 * like the others and left as it was.
 * The instruction memory: this program is about 2.7 kbyte, so its image fills
 * the lower block and reaches into the upper one: a flash boot copies it there
 * and the boot ROM checks its sum as read back from the memory (both blocks, the
 * boundary at 0x800 included); here the image is checked by a sum taken before
 * and after the test of the words above it (step 10), so that a write into an
 * upper word that lands in the image (an address bit stuck, two exchanged, a
 * block select that picks the wrong block) is seen, if the program survives it.
 * Back-to-back accesses across the boundary of the two blocks (step 9): the four
 * words 0x7F8 to 0x807 read one by one, read by one LDM, written back unchanged
 * by one STM, and read again.
 *
 * What it cannot see: a fault inside the words of its own image (the boot ROM's
 * sum covers them when the program comes from the flash, and a fault there
 * stops the program in most cases); the timing of an access that this program
 * does not make; a memory that works now and fails later.
 *
 * OF_MEMCHECK_SHORT (of_memcheck_short), for runs with the netlist's delays
 * (15 to 20 minutes of wall time a simulated millisecond on a loaded machine):
 * every step 1 to 9, but on the first and the last 4 words of each region only
 * (step 8 on the first 4 words of each expansion RAM), and no step 10 (the
 * image's sum: 650 word reads that test no access pattern of their own). About
 * 30,000 clock cycles in place of 690,000 (the full test with 128-word expansion
 * RAMs; the 512 words of 17m's add more). What it leaves out is the words
 * between: their address decoding and their cells, which the full test checks
 * at RTL and at unit delay; every kind of access the full test makes, in every
 * block, at both ends of every region, is in it.
 *
 * Prints through UartPutc only, one line per region: "mc_<region>: ok" or
 * "mc_<region>: FAIL <step> <address> <read> <expected> <failures>" (hex; the
 * first failure; step 0: not tested), regions xl, xh (the expansion RAMs), x2
 * (step 8), im (the instruction memory), dm (the data memory); then
 * "** TEST PASSED **" or "** TEST FAILED **".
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

#define IMEM_ALIAS 0x20000000u
#define IMEM_BYTES 0x1000u
#define DMEM_BASE  0x30000000u
#define DMEM_WORDS 256u
#define XL_BASE    0x80000000u
#define XH_BASE    0x90000000u
#ifndef OF_MEMCHECK_X_WORDS
#define OF_MEMCHECK_X_WORDS 512u   /* 17m: 2 kbyte each (until 11 Dec: 128, a quarter of them) */
#endif
#define X_WORDS    OF_MEMCHECK_X_WORDS
#define SAVE_BASE  0x20000C00u      /* the data memory's copy: the instruction memory's top 1 kbyte */
#define RES_BASE   0x20000BE0u      /* a result written while the data memory is under test */

struct mc_res { uint32_t fails, step, addr, got, exp, cur; };

static void ps(const char *s) { while (*s) UartPutc((unsigned char)*s++); }

static void ph(uint32_t v)
{
    int i;
    UartPutc(' ');
    for (i = 28; i >= 0; i -= 4) UartPutc((unsigned char)"0123456789ABCDEF"[(v >> i) & 15u]);
}

/* (no global variable is used below this line until main: region() runs with the data memory under test) */
static void __attribute__((noinline)) chk(struct mc_res *r, uint32_t a, uint32_t got, uint32_t exp)
{
    if (got != exp && r->fails++ == 0) { r->step = r->cur; r->addr = a; r->got = got; r->exp = exp; }
}

static uint32_t __attribute__((noinline)) pat(uint32_t a)    /* a word unlike the address and its neighbours' */
{
    uint32_t v = a ^ 0x9E3779B9u;
    v ^= v << 13; v ^= v >> 17; v ^= v << 5;
    return v;
}

/* four words written by one STM (four writes on the bus back to back), read back by one LDM */
static void __attribute__((noinline)) st4(uint32_t p, uint32_t a, uint32_t b, uint32_t c, uint32_t d)
{
    register uint32_t r0 __asm__("r0") = p;
    register uint32_t r4 __asm__("r4") = a;
    register uint32_t r5 __asm__("r5") = b;
    register uint32_t r6 __asm__("r6") = c;
    register uint32_t r7 __asm__("r7") = d;
    __asm volatile ("stmia %0!, {r4, r5, r6, r7}" : "+l"(r0) : "l"(r4), "l"(r5), "l"(r6), "l"(r7) : "memory");
}
static void __attribute__((noinline)) ld4(uint32_t p, uint32_t *v)
{
    register uint32_t r0 __asm__("r0") = p;
    register uint32_t r4 __asm__("r4");
    register uint32_t r5 __asm__("r5");
    register uint32_t r6 __asm__("r6");
    register uint32_t r7 __asm__("r7");
    __asm volatile ("ldmia %0!, {r4, r5, r6, r7}" : "+l"(r0), "=l"(r4), "=l"(r5), "=l"(r6), "=l"(r7) : : "memory");
    v[0] = r4; v[1] = r5; v[2] = r6; v[3] = r7;
}

/* every word of [base, base + 4n): steps 1 to 7 (see the top) */
static void __attribute__((noinline)) region(uint32_t base, uint32_t n, struct mc_res *r)
{
    volatile uint32_t *w = (volatile uint32_t *)base;
    uint32_t i, k, x, a, c, v[4];

    /* 1: own address, four at a time; 2: up, read the address, write the complement;
       3: down, read the complement, write the address; 4: read back four at a time */
    r->cur = 1;
    for (i = 0; i < n; i += 4u) { a = base + 4u * i; st4(a, a, a + 4u, a + 8u, a + 12u); }
    r->cur = 2;
    for (i = 0; i < n; i++) { a = base + 4u * i; chk(r, a, w[i], a); w[i] = ~a; }
    r->cur = 3;
    for (i = n; i-- > 0u; ) { a = base + 4u * i; chk(r, a, w[i], ~a); w[i] = a; }
    r->cur = 4;
    for (i = 0; i < n; i += 4u) { a = base + 4u * i; ld4(a, v); for (k = 0; k < 4u; k++) chk(r, a + 4u * k, v[k], a + 4u * k); }
    /* 5: pairs half the region apart, written back to back, then read */
    r->cur = 5;
    for (i = 0; i < n / 2u; i++) {
        uint32_t p = base + 4u * i, q = p + 2u * n, b = pat(q);
        x = pat(p);
        __asm volatile ("str %1, [%0]\n\tstr %3, [%2]" : : "l"(p), "l"(x), "l"(q), "l"(b) : "memory");
    }
    for (i = 0; i < n; i++) { a = base + 4u * i; chk(r, a, w[i], pat(a)); }
    /* 6: byte lanes, then halfwords, in a word of known content */
    r->cur = 6;
    for (i = 0; i < n; i++) {
        a = base + 4u * i;
        c = 0x11223344u ^ (a << 4);
        w[i] = c;
        for (k = 0; k < 4u; k++) {
            ((volatile uint8_t *)a)[k] = (uint8_t)~(c >> (8u * k));
            c ^= 0xFFu << (8u * k);
            chk(r, a, w[i], c);
        }
        for (k = 2; k-- > 0u; ) {
            ((volatile uint16_t *)a)[k] = (uint16_t)((c >> (16u * k)) ^ 0xA55Au);
            c ^= 0xA55Au << (16u * k);
            chk(r, a, w[i], c);
        }
    }
    /* 7: each word written and read back at once, then both neighbours */
    r->cur = 7;
    for (i = 0; i < n; i++) w[i] = base + 4u * i;
    for (i = 1; i + 1u < n; i++) {
        uint32_t y, z, pm, pn;
        a = base + 4u * i; pm = a - 4u; pn = a + 4u; c = pat(a);
        __asm volatile ("str %[c], [%[p]]\n\t"
                        "ldr %[x], [%[p]]\n\t"
                        "ldr %[y], [%[m]]\n\t"
                        "ldr %[z], [%[n]]"
                        : [x] "=&l"(x), [y] "=&l"(y), [z] "=&l"(z)
                        : [c] "l"(c), [p] "l"(a), [m] "l"(pm), [n] "l"(pn) : "memory");
        chk(r, a, x, c);
        chk(r, pm, y, i > 1u ? pat(pm) : pm);
        chk(r, pn, z, pn);
    }
}

#ifdef OF_MEMCHECK_SHORT
/* the short variant: the first and the last 4 words of a region, every step */
static void __attribute__((noinline)) area(uint32_t base, uint32_t n, struct mc_res *r)
{
    region(base, 4u, r);
    region(base + 4u * (n - 4u), 4u, r);
}
#define X_STEP8 4u
#else
#define area region
#define X_STEP8 X_WORDS
#endif

/* step 8: the two expansion RAMs read alternately back to back, and with idle cycles between */
static void __attribute__((noinline)) xlxh(struct mc_res *r)
{
    uint32_t i, p, q, a, b, c, d;

    r->cur = 8;
    for (i = 0; i < 4u * X_STEP8; i += 4u) {
        ((volatile uint32_t *)XL_BASE)[i / 4u] = pat(XL_BASE + i);
        ((volatile uint32_t *)XH_BASE)[i / 4u] = pat(XH_BASE + i);
    }
    for (i = 0; i < 4u * X_STEP8; i += 8u) {
        p = XL_BASE + i; q = XH_BASE + i;
        __asm volatile ("ldr %[a], [%[p]]\n\t"
                        "ldr %[b], [%[q]]\n\t"
                        "ldr %[c], [%[p], #4]\n\t"
                        "ldr %[d], [%[q], #4]"
                        : [a] "=&l"(a), [b] "=&l"(b), [c] "=&l"(c), [d] "=&l"(d) : [p] "l"(p), [q] "l"(q) : "memory");
        chk(r, p, a, pat(p)); chk(r, q, b, pat(q)); chk(r, p + 4u, c, pat(p + 4u)); chk(r, q + 4u, d, pat(q + 4u));
        __asm volatile ("ldr %[a], [%[p]]\n\t"
                        "nop\n\tnop\n\tnop\n\tnop\n\t"
                        "ldr %[b], [%[q], #4]\n\t"
                        "nop\n\tnop\n\tnop\n\tnop\n\t"
                        "ldr %[c], [%[p], #4]"
                        : [a] "=&l"(a), [b] "=&l"(b), [c] "=&l"(c) : [p] "l"(p), [q] "l"(q) : "memory");
        chk(r, p, a, pat(p)); chk(r, q + 4u, b, pat(q + 4u)); chk(r, p + 4u, c, pat(p + 4u));
    }
}

/* a sum of the image as the instruction memory holds it */
static uint32_t __attribute__((noinline, unused)) image_sum(uint32_t end)
{
    uint32_t i, s = 0x12345678u;
    for (i = 0; i < end; i += 4u) s = ((s << 1) | (s >> 31)) ^ *(volatile uint32_t *)(IMEM_ALIAS + i);
    return s;
}

/* the data memory test, run on the second expansion RAM's stack: copy, test, copy back */
static void __attribute__((noinline)) dmem_whole(void)
{
    struct mc_res r;
    uint32_t i;

    r.fails = 0;
    for (i = 0; i < 4u * DMEM_WORDS; i += 4u) *(volatile uint32_t *)(SAVE_BASE + i) = *(volatile uint32_t *)(DMEM_BASE + i);
    area(DMEM_BASE, DMEM_WORDS, &r);
    for (i = 0; i < 4u * DMEM_WORDS; i += 4u) *(volatile uint32_t *)(DMEM_BASE + i) = *(volatile uint32_t *)(SAVE_BASE + i);
    for (i = 0; i < 5u; i++) ((volatile uint32_t *)RES_BASE)[i] = ((uint32_t *)&r)[i];
}

/* call fn with the stack pointer at sp; the old stack pointer is kept in r4 */
static void __attribute__((naked, noinline)) on_stack(void (*fn)(void) __attribute__((unused)), uint32_t sp __attribute__((unused)))
{
    __asm volatile (".syntax unified\n\t"
                    "push {r4, lr}\n\t"
                    "mov  r4, sp\n\t"
                    "mov  sp, r1\n\t"
                    "blx  r0\n\t"
                    "mov  sp, r4\n\t"
                    "pop  {r4, pc}\n\t");
}

/* "mc_<name>: ok", or "mc_<name>: FAIL <step> <address> <read> <expected> <failures>" */
static uint32_t report(const char *name, struct mc_res *r)
{
    ps("mc_"); ps(name);
    if (r->fails == 0) { ps(": ok\n"); return 0; }
    ps(": FAIL"); ph(r->step); ph(r->addr); ph(r->got); ph(r->exp); ph(r->fails); ps("\n");
    return 1;
}

extern char __etext, __data_start__, __data_end__;

int main(void)
{
    struct mc_res r;
    uint32_t end = (uint32_t)&__etext + ((uint32_t)&__data_end__ - (uint32_t)&__data_start__);
    uint32_t lo, s0, bad = 0, v[4], u[4], k, ok2;

    UartStdOutInit();
    ps("of_memcheck\n");
#ifndef OF_MEMCHECK_SHORT
    s0 = image_sum(end);
#else
    s0 = 0; (void)s0;
#endif

    r.fails = 0; area(XL_BASE, X_WORDS, &r); bad += report("xl", &r);
    r.fails = 0; area(XH_BASE, X_WORDS, &r); ok2 = report("xh", &r); bad += ok2;
    r.fails = 0; xlxh(&r); bad += report("x2", &r);

    /* the instruction memory above the image (16-byte aligned, at least 32 bytes clear of it) */
    lo = (end + 47u) & ~15u;
    r.fails = 1; r.step = 0; r.addr = end; r.got = r.exp = 0;
    if (lo <= RES_BASE - IMEM_ALIAS) {
        r.fails = 0;
        area(IMEM_ALIAS + lo, (IMEM_BYTES - lo) / 4u, &r);
        /* across the two blocks, back to back (step 9): 0x7F8, 0x7FC | 0x800, 0x804 read one by
           one, read by one LDM, written back by one STM (the same words: they may be this
           program's own), read one by one again */
        r.cur = 9;
        for (k = 0; k < 4u; k++) u[k] = *(volatile uint32_t *)(IMEM_ALIAS + 0x7F8u + 4u * k);
        ld4(IMEM_ALIAS + 0x7F8u, v);
        st4(IMEM_ALIAS + 0x7F8u, u[0], u[1], u[2], u[3]);
        for (k = 0; k < 4u; k++) {
            chk(&r, IMEM_ALIAS + 0x7F8u + 4u * k, v[k], u[k]);
            chk(&r, IMEM_ALIAS + 0x7F8u + 4u * k, *(volatile uint32_t *)(IMEM_ALIAS + 0x7F8u + 4u * k), u[k]);
        }
#ifndef OF_MEMCHECK_SHORT
        r.cur = 10;                                 /* the image itself, before and after */
        chk(&r, IMEM_ALIAS, image_sum(end), s0);
#endif
    }
    k = report("im", &r); bad += k; ok2 |= k;

    r.fails = 1; r.step = 0; r.addr = 0; r.got = r.exp = 0;
    if (ok2 == 0) {                                 /* the stack in the upper expansion RAM, the copy in the instruction memory */
        on_stack(dmem_whole, XH_BASE + 4u * X_WORDS);
        for (k = 0; k < 5u; k++) ((uint32_t *)&r)[k] = ((volatile uint32_t *)RES_BASE)[k];
    }
    bad += report("dm", &r);

    ps(bad ? "** TEST FAILED **\n" : "** TEST PASSED **\n");
    UartEndSimulation();
    return 0;
}
