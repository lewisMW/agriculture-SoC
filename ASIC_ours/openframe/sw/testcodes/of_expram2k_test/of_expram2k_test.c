/*
 * of_expram2k_test.c -- every word of both expansion memories of a chip built with 2 kbyte expansion memories
 * (Cadence/scripts/config.tcl's of_expram_2k 1: one DFFRAM512x32 in each region), and a check that the two
 * regions really hold 2 kbyte each.
 *
 *   expansion RAM L at 0x80000000, 512 words;
 *   expansion RAM H at 0x90000000, 512 words.
 * The program's own data and stack are in the data memory (../../openframe.ld; build with SMALL_SW=1), so the two
 * memories are tested whole.
 *
 * Per memory:
 *   1. ALIASING: a word that names its own address is written to every word, all of them first, then every word is
 *      read back. Where the memory is smaller than 2 kbyte the region repeats it (each region decodes only the
 *      address bits its memory has), so the later writes land on the earlier words: the read-back finds another
 *      word's address in them, and the program says which size the memory then has ("repeats every <n> bytes").
 *      On a chip with 512 byte expansion memories this test therefore FAILS: it is its own negative control.
 *   2. Every word with a pattern and its inverse, the inverse written one byte lane at a time, read back down.
 *   3. Halfwords, each read straight back, then every word.
 *   4. A write and at once a read of the word before it and of the word itself (the read after a write).
 *   5. Both regions alternately, word by word (the two blocks never mix up their data).
 * -DOF_X2K_QUICK (SW_DEFS=OF_X2K_QUICK) leaves out passes 2-4, for runs with the memories as gate netlists, which
 * are slow: every word of both memories is still written and read back (1 and 5).
 * Prints through UartPutc only. Ends with "** TEST PASSED **" or "** TEST FAILED **".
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

#define WORDS 512u                 /* 2 kbyte */

static void ps(const char *s) { while (*s) UartPutc((unsigned char)*s++); }

static void ph(uint32_t v)
{
    int i;
    ps("0x");
    for (i = 28; i >= 0; i -= 4) UartPutc((unsigned char)"0123456789ABCDEF"[(v >> i) & 15u]);
}

/* a different word for every address and seed, without a multiply */
static uint32_t pat(uint32_t a, uint32_t seed)
{
    uint32_t v = a ^ seed;
    v ^= v << 13; v ^= v >> 17; v ^= v << 5;
    return v;
}

static int failures;

static void bad(const char *what, uint32_t addr, uint32_t got, uint32_t want)
{
    failures++;
    if (failures <= 8) {
        ps("FAIL "); ps(what); ps(" at "); ph(addr); ps(": read "); ph(got); ps(", expected "); ph(want); ps("\n");
    }
}

/* the word that names address a: its address in the upper half, its complement's low half below */
static uint32_t tag(uint32_t a) { return (a << 16) ^ (~a & 0xFFFFu) ^ 0x5A000000u; }

static void alias_check(const char *name, uint32_t base)
{
    volatile uint32_t *w = (volatile uint32_t *)base;
    uint32_t i, r, k, rep = 0;
    int before = failures;

    for (i = 0; i < WORDS; i++) w[i] = tag(base + 4u * i);
    for (i = 0; i < WORDS; i++) {
        r = w[i];
        if (r != tag(base + 4u * i)) {
            /* whose tag is it? the word written k bytes further on: the memory repeats every k bytes (the
             * smallest such k over the whole region is its size) */
            k = (((r >> 16) ^ 0x5A00u) - ((base + 4u * i) & 0xFFFFu)) & 0xFFFFu;
            if ((r & 0xFFFFu) == (~((base + 4u * i) + k) & 0xFFFFu) && k != 0u && (rep == 0u || k < rep)) rep = k;
            bad("alias", base + 4u * i, r, tag(base + 4u * i));
        }
    }
    ps(name);
    if (failures == before) ps(": 512 words, each its own: ok\n");
    else if (rep) { ps(": FAILED: the region repeats every "); ph(rep); ps(" bytes: the memory is not 2 kbyte\n"); }
    else ps(": FAILED\n");
}

static void region(const char *name, uint32_t base)
{
    volatile uint32_t *w  = (volatile uint32_t *)base;
    volatile uint16_t *h  = (volatile uint16_t *)base;
    volatile uint8_t  *b  = (volatile uint8_t  *)base;
    uint32_t i, x, r;
    int before = failures;

    /* 2: words up; the inverse one byte lane at a time (lanes 3, 1, 0, 2); read back down */
    for (i = 0; i < WORDS; i++) w[i] = pat(base + 4u * i, 0x1234ABCDu);
    for (i = 0; i < WORDS; i++) {
        x = pat(base + 4u * i, 0x1234ABCDu); r = w[i];
        if (r != x) bad("word", base + 4u * i, r, x);
    }
    for (i = 0; i < WORDS; i++) {
        x = ~pat(base + 4u * i, 0x1234ABCDu);
        b[4u * i + 3u] = (uint8_t)(x >> 24);
        b[4u * i + 1u] = (uint8_t)(x >> 8);
        b[4u * i + 0u] = (uint8_t)x;
        b[4u * i + 2u] = (uint8_t)(x >> 16);
    }
    for (i = WORDS; i-- > 0u; ) {
        x = ~pat(base + 4u * i, 0x1234ABCDu); r = w[i];
        if (r != x) bad("bytes", base + 4u * i, r, x);
    }
    /* 3: halfwords (upper, then lower), each read straight back, then as words */
    for (i = 0; i < WORDS; i++) {
        x = pat(base + 4u * i, 0x0F1E2D3Cu);
        h[2u * i + 1u] = (uint16_t)(x >> 16);
        r = h[2u * i + 1u];
        if (r != (x >> 16)) bad("halfword", base + 4u * i + 2u, r, x >> 16);
        h[2u * i] = (uint16_t)x;
    }
    for (i = 0; i < WORDS; i++) {
        x = pat(base + 4u * i, 0x0F1E2D3Cu); r = w[i];
        if (r != x) bad("halves", base + 4u * i, r, x);
    }
    /* 4: a write, then at once a read of the word before it and of the word itself */
    for (i = 1; i < WORDS; i++) {
        x = pat(base + 4u * i, 0x55AA33CCu);
        w[i] = x;
        r = w[i - 1u];
        if (i > 1u && r != pat(base + 4u * (i - 1u), 0x55AA33CCu)) bad("neighbour", base + 4u * (i - 1u), r, pat(base + 4u * (i - 1u), 0x55AA33CCu));
        r = w[i];
        if (r != x) bad("same word", base + 4u * i, r, x);
    }
    ps(name); ps((failures == before) ? ": patterns, bytes, halfwords, read after write over 512 words: ok\n" : ": FAILED\n");
}

/* 5: both regions word by word, each with the other's pattern complemented */
static void both(void)
{
    volatile uint32_t *l = (volatile uint32_t *)0x80000000u;
    volatile uint32_t *hh = (volatile uint32_t *)0x90000000u;
    uint32_t i, x, r;
    int before = failures;
    for (i = 0; i < WORDS; i++) { x = pat(4u * i, 0x600DF00Du); l[i] = x; hh[i] = ~x; }
    for (i = 0; i < WORDS; i++) {
        x = pat(4u * i, 0x600DF00Du);
        r = l[i];  if (r != x)  bad("L beside H", 0x80000000u + 4u * i, r, x);
        r = hh[i]; if (r != ~x) bad("H beside L", 0x90000000u + 4u * i, r, ~x);
    }
    ps((failures == before) ? "L and H word by word: ok\n" : "L and H word by word: FAILED\n");
}

int main(void)
{
    UartStdOutInit();
    ps("of_expram2k_test: start\n");
    alias_check("expram_l 0x80000000", 0x80000000u);
    alias_check("expram_h 0x90000000", 0x90000000u);
#ifndef OF_X2K_QUICK
    region("expram_l 0x80000000", 0x80000000u);
    region("expram_h 0x90000000", 0x90000000u);
#else
    ps("OF_X2K_QUICK: the pattern passes left out\n");
#endif
    both();
    if (failures == 0) ps("** TEST PASSED **\n");
    else { ps("failures: "); ph((uint32_t)failures); ps("\n** TEST FAILED **\n"); }
    UartEndSimulation();
    return 0;
}
