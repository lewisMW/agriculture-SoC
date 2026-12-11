/*
 * of_ramfunc.h -- run chosen functions from expansion RAM (code fetched at the speed of RAM, not of the flash).
 *
 * For a program linked with openframe_xip2k.ld (code in the flash, read through the flash read block, about 64
 * clock cycles a word) or openframe_expram2k.ld: a function marked OF_RAMFUNC is linked to run in expansion RAM L
 * (0x80000000) and stored in the program's image after its initialised data; the startup code does NOT copy it.
 * Call of_ramfunc_copy() once, before the first call of such a function: it copies the whole .ramfunc section from
 * where it is stored (through the read block, for a program in the flash) to expansion RAM, word by word, and
 * returns the number of words copied. A call to an OF_RAMFUNC function before the copy runs whatever is in the RAM.
 *
 * Keep such a function a leaf (no calls into the flash, no library helpers such as division) or it waits on the
 * flash again. It may not be called from an interrupt (a program run from the flash uses none: openframe_xip.ld).
 * The section shares expansion RAM L with the program's data and bss (the linker script checks the sum fits).
 * Example (sw/testcodes/of_ramfunc_xip):
 *     OF_RAMFUNC uint32_t fast_sum(const uint32_t *p, uint32_t n) { ... }
 *     ...  of_ramfunc_copy();  s = fast_sum(buf, 64);
 */
#ifndef OF_RAMFUNC_H
#define OF_RAMFUNC_H
#include <stdint.h>

#define OF_RAMFUNC __attribute__((section(".ramfunc"), noinline))

/* the linker script's symbols (openframe_xip2k.ld, openframe_expram2k.ld) */
extern char __ramfunc_start__, __ramfunc_end__, __ramfunc_load__;

static inline uint32_t of_ramfunc_copy(void)
{
    const volatile uint32_t *src = (const volatile uint32_t *)&__ramfunc_load__;
    volatile uint32_t *dst = (volatile uint32_t *)&__ramfunc_start__;
    uint32_t n = ((uint32_t)&__ramfunc_end__ - (uint32_t)&__ramfunc_start__) / 4u;
    uint32_t i;
    for (i = 0; i < n; i++) dst[i] = src[i];
    return n;
}

#endif
