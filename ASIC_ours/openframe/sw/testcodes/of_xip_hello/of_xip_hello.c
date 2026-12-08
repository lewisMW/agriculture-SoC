/*
 * of_xip_hello.c -- a program that runs straight from the board's flash and checks that it does, for the
 * simulations with a host (sim/run_gl_sim.sh FLASH=xip: the flash holds only this program; the boot ROM finds no
 * ordinary image and no program in the memory, says "flash: in place" and starts it where it stands).
 *
 * Linked with ../../openframe_xip.ld (run_gl_sim.sh does that for FLASH=xip). It checks
 *   - that it executes in the flash read block's window (the address of main);
 *   - that the block's hand-over register reads 1 and REMAP is still 1 (address 0 is the boot ROM);
 *   - the CRC-32 of its own image, read as data through the same window while the code that reads it is fetched
 *     from there too, against the sum in its header (mkflashimg.py --xip): every word of the image twice, with a
 *     jump of the flash's read address between any two of them;
 *   - that a write to the window changes nothing.
 * Prints through UartPutc only (the host link). Ends with "** TEST PASSED **" or "** TEST FAILED **".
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

#define XIP_CTRL (*(volatile uint32_t *)0x78000000u)
#define XIP_HDR  ((volatile uint32_t *)0x70002000u)

static void ps(const char *s) { while (*s) UartPutc((unsigned char)*s++); }

static void ph(uint32_t v)
{
    int i;
    ps("0x");
    for (i = 28; i >= 0; i -= 4) UartPutc((unsigned char)"0123456789ABCDEF"[(v >> i) & 15u]);
}

/* The CRC-32 of zlib, one word at a time, four bits a step with a 16-entry table in RAM (filled at the start):
 * a loop fetched from the flash costs some hundreds of clock cycles a turn, so eight turns a word and not 32. */
static uint32_t crc_tab[16];

static void crc32_init(void)
{
    uint32_t i, k, c;
    for (i = 0; i < 16u; i++) {
        c = i;
        for (k = 0; k < 4u; k++) c = (c & 1u) ? (c >> 1) ^ 0xEDB88320u : c >> 1;
        crc_tab[i] = c;
    }
}

static uint32_t crc32_word(uint32_t crc, uint32_t w)
{
    int i;
    crc ^= w;
    for (i = 0; i < 8; i++) crc = (crc >> 4) ^ crc_tab[crc & 15u];
    return crc;
}

int main(void)
{
    volatile uint32_t *h = XIP_HDR;
    uint32_t n, i, crc, w, bad = 0;

    UartStdOutInit();
    ps("of_xip_hello: main at "); ph((uint32_t)&main); ps("\n");
    if (((uint32_t)&main >> 24) != 0x70u) { ps("FAIL: not linked for the flash\n"); bad++; }
    if (XIP_CTRL != 1u) { ps("FAIL: the hand-over register reads "); ph(XIP_CTRL); ps("\n"); bad++; }
    if ((CMSDK_SYSCON->REMAP & 1u) != 1u) { ps("FAIL: REMAP is not 1\n"); bad++; }

    crc32_init();
    n = h[1];
    if (h[0] != 0x5049584Eu || h[3] != ~n || (n & 3u)) { ps("FAIL: no header at flash 0x2000\n"); bad++; n = 0; }
    crc = ~0u;
    for (i = 0; i < n / 4u; i++) crc = crc32_word(crc, h[4u + i]);
    ps("image "); ph(n); ps(" bytes, sum "); ph(~crc); ps(", header "); ph(h[2]); ps("\n");
    if (~crc != h[2]) { ps("FAIL: the image read through the window does not have the header's sum\n"); bad++; }

    w = h[4];
    h[4] = ~w;                                  /* the window is read only */
    if (h[4] != w) { ps("FAIL: a write to the window changed what it reads\n"); bad++; }

    ps(bad ? "** TEST FAILED **\n" : "** TEST PASSED **\n");
    UartEndSimulation();
    return 0;
}
