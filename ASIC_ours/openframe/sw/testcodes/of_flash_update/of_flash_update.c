/*
 * of_flash_update.c -- a program that REPLACES ITS OWN BOOT IMAGE in the board's
 * flash, by the rules of ../../../BOARD.md row F6, and is then started again by
 * the boot ROM from the new image.
 *
 * Generation 1 (the image the bench puts in the flash):
 *   - reads the flash's header at 0 (sw/mkflashimg.py's: "NSOC", n, CRC-32, ~n)
 *     and checks it against itself;
 *   - makes the new image: its own n bytes as the instruction memory holds them
 *     (the boot ROM copied them there and checked them), with one word changed:
 *     the constant `generation`, 1 -> 2; and the new image's CRC-32;
 *   - F6: (1) makes the OLD header invalid first (programs its first word to 0:
 *     bits only go 1 -> 0, no erase needed); (2) erases the 4 kbyte sectors the
 *     image covers (feeding no watchdog: none is running in this program); (3)
 *     programs every page of the new image but the first; (4) programs the first
 *     page, which holds the NEW header, LAST; reads the whole image back and
 *     checks its CRC-32 as the ROM will; waits until the flash is not busy;
 *   - makes word 0 of the instruction memory 0 (so that the ROM, after a reset
 *     the program asked for, does not restart this copy: of_boot.c starts the
 *     memory's program after a reset request only while its vectors look
 *     right), then requests a system reset (AIRCR SYSRESETREQ).
 * Generation 2 (the new image, which the ROM loaded after that reset): says so
 * and ends with "fu: PASS".
 * One line a step on UART2 (sw/board_uart.h); "fu: FAIL ..." and a stop at the
 * first step that goes wrong. The flash's write steps are those of
 * ../of_flash_write (the same pins, commands and checks).
 *
 * The control OF_FU_RESET_MIDWAY (SW_DEFS): the reset is requested in the
 * middle, after the erase and half of the pages, with the header gone and the
 * image half written, and with word 0 of the instruction memory made 0, which
 * is the state a power loss there leaves (the memory holds nothing the ROM
 * accepts). The ROM then finds no image; with a second program at flash 0x2000
 * (a chip with the flash read block) it runs that one ("flash: in place"),
 * without one it stops ("flash: no image, memory: no program, stopped").
 */
#ifdef CORTEX_M0
#include "CMSDK_CM0.h"
#endif
#ifdef CORTEX_M0PLUS
#include "CMSDK_CM0plus.h"
#endif
#include <stdint.h>
#include "../../board_uart.h"

#define FL_CSB  (1u << 8)
#define FL_CLK  (1u << 9)
#define FL_DI   (1u << 10)
#define FL_IO2  (1u << 13)
#define FL_IO3  (1u << 14)
#define FL_OUTS (FL_CSB | FL_CLK | FL_DI | FL_IO2 | FL_IO3)
#define P1_SET(m, v) (CMSDK_GPIO1->UB_MASKED[(m) >> 8] = (v))
#define MAGIC   0x434F534Eu             /* "NSOC" */
#define IMEM    ((volatile uint32_t *)0x20000000u)
#define AIRCR   (*(volatile uint32_t *)0xE000ED0Cu)

/* the word the new image changes: in the program's constants, read through a
 * volatile pointer so that the compiler keeps it as a word in the image */
static const uint32_t generation __attribute__((used, aligned(4))) = 1u;

static uint32_t fl_shift(uint32_t out, uint32_t n)
{
    uint32_t in = 0;
    while (n--) {
        P1_SET(FL_CLK | FL_DI, ((out >> n) & 1u) ? FL_DI : 0u);
        P1_SET(FL_CLK, FL_CLK);
        __asm volatile ("nop");
        in = (in << 1) | ((CMSDK_GPIO1->DATA >> 11) & 1u);
    }
    return in;
}
static void sel(void)   { P1_SET(FL_CSB | FL_CLK, 0u); }
static void desel(void) { P1_SET(FL_CSB | FL_CLK, FL_CSB); }
static uint32_t status(void) { uint32_t s; sel(); (void)fl_shift(0x05, 8); s = fl_shift(0, 8); desel(); return s; }
static void cmd_addr(uint32_t op, uint32_t a) { (void)fl_shift((op << 24) | (a & 0xFFFFFFu), 32); }
static uint32_t rd_word(void) { return __builtin_bswap32(fl_shift(0, 32)); }

static void __attribute__((noreturn)) fail(const char *s)
{
    board_uart_puts("fu: FAIL "); board_uart_puts(s); board_uart_putc('\n');
    board_uart_flush();
    for (;;) ;
}

static void wren(void)
{
    sel(); (void)fl_shift(0x06, 8); desel();
    if ((status() & 2u) == 0) fail("WEL not set");
}
static void wait_ready(uint32_t limit)
{
    uint32_t n = 0;
    while (status() & 1u)
        if (++n >= limit) fail("busy too long");
}

static uint32_t crc32_word(uint32_t crc, uint32_t w)
{
    int k;
    crc ^= w;
    for (k = 0; k < 32; k++) crc = (crc & 1u) ? (crc >> 1) ^ 0xEDB88320u : crc >> 1;
    return crc;
}

static uint32_t n_img, gen_off, sum_new;

/* byte f of the NEW flash contents (header + image), f < 16 + n_img */
static uint32_t new_byte(uint32_t f)
{
    uint32_t w, k;
    if (f < 16u) {
        k = f >> 2;
        w = k == 0 ? MAGIC : k == 1 ? n_img : k == 2 ? sum_new : ~n_img;
    } else {
        k = (f - 16u) >> 2;
        w = (k * 4u == gen_off) ? 2u : IMEM[k];
    }
    return (w >> (8u * (f & 3u))) & 0xFFu;
}

static void program_page(uint32_t page)
{
    uint32_t f = page * 256u, end = f + 256u;
    if (end > 16u + n_img) end = 16u + n_img;
    wren();
    sel(); cmd_addr(0x02, f);
    for (; f < end; f++) (void)fl_shift(new_byte(f), 8);
    desel();
    wait_ready(1000u);
}

int main(void)
{
    uint32_t i, crc, w, magic, n, sum, ninv, pages, half;
    volatile const uint32_t *g = &generation;

    board_uart_init();
    if (*g == 2u) {
        board_uart_puts("fu: generation 2, the NEW image\n");
        board_uart_puts("fu: PASS\n");
        board_uart_flush();
        for (;;) ;
    }
    board_uart_puts("fu: generation 1\n");
    P1_SET(FL_OUTS, FL_CSB | FL_IO2 | FL_IO3);
    CMSDK_GPIO1->OUTENABLESET = FL_OUTS;
    sel(); (void)fl_shift(0xAB, 8); desel();
    for (i = 0; i < 100u; i++) __asm volatile ("nop");

    sel(); cmd_addr(0x03, 0); magic = rd_word(); n = rd_word(); sum = rd_word(); ninv = rd_word(); desel();
    if (magic != MAGIC || ninv != ~n || n < 8u || n > 4096u || (n & 3u)) fail("old header");
    gen_off = (uint32_t)g;                      /* linked at 0: the word's offset in the image */
    if (gen_off >= n || (gen_off & 3u)) fail("generation word not in the image");
    n_img = n;
    crc = ~0u;
    for (i = 0; i < n / 4u; i++) crc = crc32_word(crc, IMEM[i]);
    if (~crc != sum) fail("the memory's image is not the flash's");
    crc = ~0u;
    for (i = 0; i < n / 4u; i++) crc = crc32_word(crc, (i * 4u == gen_off) ? 2u : IMEM[i]);
    sum_new = ~crc;
    board_uart_puts("fu: old header ok, new image made\n");

    /* F6 (1): the old header invalid first */
    wren();
    sel(); cmd_addr(0x02, 0); (void)fl_shift(0, 32); desel();
    wait_ready(1000u);
    sel(); cmd_addr(0x03, 0); w = rd_word(); desel();
    if (w == MAGIC) fail("old header still valid");
    board_uart_puts("fu: old header invalid\n");

    /* (2) erase the sectors the new image covers */
    for (i = 0; i < 16u + n; i += 4096u) {
        wren();
        sel(); cmd_addr(0x20, i); desel();
        wait_ready(40000u);
    }
    /* (3) every page but the first; (4) the first, with the header, last */
    pages = (16u + n + 255u) / 256u;
    half = 1u + (pages - 1u) / 2u;
    for (i = 1; i < pages; i++) {
#ifdef OF_FU_RESET_MIDWAY
        if (i == half) {
            board_uart_puts("fu: reset requested MIDWAY\n");
            board_uart_flush();
            IMEM[0] = 0u; IMEM[1] = IMEM[1];    /* word 0 out of the memory too (of_boot.c set_word0) */
            AIRCR = 0x05FA0004u;
            for (;;) ;
        }
#endif
        program_page(i);
    }
    (void)half;
    program_page(0);
    /* read back as the ROM will: header, then the image's CRC-32 */
    sel(); cmd_addr(0x03, 0); magic = rd_word(); w = rd_word(); sum = rd_word(); ninv = rd_word();
    crc = ~0u;
    for (i = 0; i < n / 4u; i++) crc = crc32_word(crc, rd_word());
    desel();
    if (magic != MAGIC || w != n || ninv != ~n || sum != sum_new || ~crc != sum_new) fail("new image read back");
    wait_ready(40000u);
    board_uart_puts("fu: new image written, header last\n");

    P1_SET(FL_OUTS, FL_CSB | FL_IO2 | FL_IO3);
    CMSDK_GPIO1->OUTENABLECLR = FL_OUTS;
    board_uart_puts("fu: reset requested\n");
    board_uart_flush();
    IMEM[0] = 0u; IMEM[1] = IMEM[1];
    AIRCR = 0x05FA0004u;
    for (;;) ;
}
