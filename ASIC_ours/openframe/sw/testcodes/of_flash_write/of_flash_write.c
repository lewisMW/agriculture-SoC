/*
 * of_flash_write.c -- the chip writes the development board's SPI flash itself.
 *
 * A program run from the instruction memory (copied there by the boot ROM) that
 * drives the flash through the same port pins the boot ROM reads it through:
 * P1[8] CSB, P1[9] CLK, P1[10] IO0 (to the flash), P1[11] IO1 (from it),
 * P1[13]/P1[14] IO2/IO3 held high (write-protect and hold are active low).
 * Plain SPI, mode 0, bit by bit (about 0.3 MHz at the board's 10 MHz).
 * It must not run from the flash: the flash read block owns these pins while a
 * program runs there (../../README.md).
 *
 * One line a step on UART2 (sw/board_uart.h), each ending in "ok"; at the first
 * step that goes wrong a line "fw: FAIL <step> <what>" and the program stops there.
 * Steps:
 *   id        wake (0xAB), JEDEC identity (0x9F): EF 40 16, the W25Q32JV
 *   sr        status registers 1-3 (0x05, 0x35, 0x15), printed
 *   unprot    protection cleared as sw/flashprog.py clears it: BP0-2, TB and SEC
 *             (SR1 bits 2-6) and CMP (SR2 bit 6) written 0, then WPS (SR3 bit 2:
 *             the individual block locks, all set at power-up) written 0; each
 *             write after a write enable, each waited for (BUSY), each read
 *             back. REFUSED: SRL (SR2 bit 0, the status registers locked until
 *             the part is power-cycled): the program stops, as the tool does.
 *             Left as found: SRP (SR1 bit 7; with WP# held high it protects
 *             nothing), QE, the security-register locks LB1-3, the drive bits.
 *   erase     the 4 kbyte sector at TEST_ADDR: write enable (WEL read back), 0x20,
 *             BUSY seen on the first status read and waited out (polls counted),
 *             the first page reads 0xFF
 *   nowren    a page program WITHOUT a write enable: the part must ignore it
 *             (not busy, the page still 0xFF)
 *   prog      pattern A programmed into the page (BUSY seen), read back whole
 *   and       pattern B programmed over A with no erase: the page must read
 *             A AND B (bits only go from 1 to 0), and differ from B
 *   protect   BP0-2 set (SR1 0x1C): an erase and a program must be refused (no
 *             BUSY, WEL cleared, the page still A AND B); BP cleared again
 *   erase2    the sector erased again: the page that held A AND B reads 0xFF
 *             (the sector is left erased)
 * then "fw: PASS".
 *
 * TEST_ADDR = 0x3FF000, the W25Q32JV's last 4 kbyte sector. Safe: the boot
 * image stands at 0 (a header and at most 4 kbyte: 0x0000-0x100F), the program
 * run from the flash at 0x2000 (its region ends at 0xFFFF: ../../openframe_xip.ld
 * and the tools refuse a larger one); nothing of ours is above 64 kbyte, and the
 * last sector is the farthest from both.
 *
 * Controls (compile-time, SW_DEFS): OF_FW_NO_WREN leaves out every write enable
 * and the program's own check of WEL: the part must then refuse the erase, and
 * the program must FAIL at it.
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
#define FL_DI   (1u << 10)      /* IO0, to the flash */
#define FL_IO2  (1u << 13)
#define FL_IO3  (1u << 14)
#define FL_OUTS (FL_CSB | FL_CLK | FL_DI | FL_IO2 | FL_IO3)
/* write the port-1 output bits that m selects (bits 15:8), and no others */
#define P1_SET(m, v) (CMSDK_GPIO1->UB_MASKED[(m) >> 8] = (v))

#define TEST_ADDR   0x3FF000u
/* polls of the status register (about 20 us each at 10 MHz) before giving up:
 * a sector erase 0.4 s at most, a page program 3 ms, a status write 15 ms */
#define POLLS_ERASE 40000u
#define POLLS_PROG  1000u
#define POLLS_WSR   2000u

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
static void cmd1(uint32_t c) { sel(); (void)fl_shift(c, 8); desel(); }
static uint32_t status(uint32_t op) { uint32_t s; sel(); (void)fl_shift(op, 8); s = fl_shift(0, 8); desel(); return s; }
static void cmd_addr(uint32_t op, uint32_t a) { (void)fl_shift((op << 24) | (a & 0xFFFFFFu), 32); }

static void __attribute__((noreturn)) fail(const char *s)
{
    board_uart_puts("fw: FAIL "); board_uart_puts(s); board_uart_putc('\n');
    board_uart_flush();
    for (;;) ;
}
static void hex2(uint32_t v) { board_uart_putc("0123456789ABCDEF"[(v >> 4) & 15u]); board_uart_putc("0123456789ABCDEF"[v & 15u]); }
static void ok(void) { board_uart_puts(" ok\n"); }

/* polls while BUSY; 0 if it never ended within the limit */
static uint32_t wait_ready(uint32_t limit, uint32_t *busy_polls)
{
    uint32_t n = 0;
    while (status(0x05) & 1u)
        if (++n >= limit) return 0;
    *busy_polls = n;
    return 1;
}

/* a write enable, its latch read back (unless the control leaves both out) */
static void wren(const char *what)
{
#ifndef OF_FW_NO_WREN
    cmd1(0x06);
    if ((status(0x05) & 2u) == 0) fail(what);
#else
    (void)what;
#endif
}

/* an operation just started: BUSY must show on the first status read, then end */
static uint32_t busy_then_ready(uint32_t limit, const char *never, const char *stuck)
{
    uint32_t n;
    if ((status(0x05) & 1u) == 0) fail(never);
    if (!wait_ready(limit, &n)) fail(stuck);
    return n + 1;
}

static uint32_t pat(uint32_t k, uint32_t i)
{
    uint32_t a = (i ^ 0xA5u) & 0xFFu, b = ((i * 37u + 11u) ^ 0x3Cu) & 0xFFu;
    return k == 0 ? 0xFFu : k == 1 ? a : k == 2 ? b : k == 3 ? (a & b) : 0x00u;   /* 4: all zeros */
}

static void program_page(uint32_t addr, uint32_t k)
{
    uint32_t i;
    sel(); cmd_addr(0x02, addr);
    for (i = 0; i < 256u; i++) (void)fl_shift(pat(k, i), 8);
    desel();
}

/* bytes of the page that differ from pattern k (and, in *vs_b, from pattern 2) */
static uint32_t page_diff(uint32_t addr, uint32_t k, uint32_t *vs_b)
{
    uint32_t i, d = 0, db = 0, v;
    sel(); cmd_addr(0x03, addr);
    for (i = 0; i < 256u; i++) {
        v = fl_shift(0, 8);
        if (v != pat(k, i)) d++;
        if (v != pat(2, i)) db++;
    }
    desel();
    if (vs_b) *vs_b = db;
    return d;
}

static void write_sr(uint32_t op, uint32_t v, const char *what)
{
    wren(what);
    sel(); (void)fl_shift(op, 8); (void)fl_shift(v, 8); desel();
    (void)busy_then_ready(POLLS_WSR, what, what);
}

static void erase_sector(uint32_t addr, const char *what)
{
    wren(what);
    sel(); cmd_addr(0x20, addr); desel();
}

int main(void)
{
    uint32_t id, s1, s2, s3, n, d, db;

    board_uart_init();
    P1_SET(FL_OUTS, FL_CSB | FL_IO2 | FL_IO3);  /* levels first, then drive */
    CMSDK_GPIO1->OUTENABLESET = FL_OUTS;

    cmd1(0xAB);                                 /* out of a deep power-down, if in one */
    for (n = 0; n < 100u; n++) __asm volatile ("nop");
    sel(); (void)fl_shift(0x9F, 8); id = fl_shift(0, 24); desel();
    board_uart_puts("fw: id "); hex2(id >> 16); hex2(id >> 8); hex2(id);
    if (id != 0xEF4016u) fail("id");
    ok();

    s1 = status(0x05); s2 = status(0x35); s3 = status(0x15);
    board_uart_puts("fw: sr "); hex2(s1); board_uart_putc(' '); hex2(s2); board_uart_putc(' '); hex2(s3); ok();
    if (s1 & 1u) {                              /* busy from before: wait it out */
        if (!wait_ready(POLLS_ERASE, &n)) fail("sr busy");
    }

    if (s2 & 0x01u) fail("unprot SRL locked");
    if ((s1 & 0x7Cu) || (s2 & 0x40u)) {
        write_sr(0x01, s1 & ~0x7Cu & 0xFFu, "unprot sr1");
        if (s2 & 0x40u) write_sr(0x31, s2 & ~0x40u & 0xFFu, "unprot sr2");
    }
    if (s3 & 0x04u) write_sr(0x11, s3 & ~0x04u & 0xFFu, "unprot sr3");
    s1 = status(0x05); s2 = status(0x35); s3 = status(0x15);
    if ((s1 & 0x7Cu) || (s2 & 0x40u) || (s3 & 0x04u)) fail("unprot stays");
    board_uart_puts("fw: unprot "); hex2(s1); board_uart_putc(' '); hex2(s2); board_uart_putc(' '); hex2(s3); ok();

    erase_sector(TEST_ADDR, "erase wel");
    n = busy_then_ready(POLLS_ERASE, "erase never busy", "erase busy long");
    if (page_diff(TEST_ADDR, 0, 0)) fail("erase not FF");
    board_uart_puts("fw: erase polls "); board_uart_hex(n); ok();

    sel(); cmd_addr(0x02, TEST_ADDR); for (n = 0; n < 256u; n++) (void)fl_shift(pat(1, n), 8); desel();  /* no WREN */
    if (status(0x05) & 3u) fail("nowren taken");
    if (page_diff(TEST_ADDR, 0, 0)) fail("nowren changed");
    board_uart_puts("fw: nowren ignored"); ok();

    wren("prog wel");
    program_page(TEST_ADDR, 1);
    n = busy_then_ready(POLLS_PROG, "prog never busy", "prog busy long");
    if ((d = page_diff(TEST_ADDR, 1, 0)) != 0) fail("prog readback");
    board_uart_puts("fw: prog polls "); board_uart_hex(n); ok();

    wren("and wel");
    program_page(TEST_ADDR, 2);
    (void)busy_then_ready(POLLS_PROG, "and never busy", "and busy long");
    d = page_diff(TEST_ADDR, 3, &db);
    if (d != 0 || db == 0) fail(d ? "and not AND" : "and is new");
    board_uart_puts("fw: and, differs from new in "); board_uart_hex(db); ok();

    write_sr(0x01, (s1 & ~0x7Cu & 0xFFu) | 0x1Cu, "protect sr1");
    if ((status(0x05) & 0x1Cu) != 0x1Cu) fail("protect BP unset");
    erase_sector(TEST_ADDR, "protect wel");
    if (status(0x05) & 3u) fail("protect erase taken");
    wren("protect wel");
    program_page(TEST_ADDR, 4);                 /* all zeros */
    if (status(0x05) & 3u) fail("protect prog taken");
    if (page_diff(TEST_ADDR, 3, 0)) fail("protect changed");
    write_sr(0x01, s1 & ~0x7Cu & 0xFFu, "protect sr1 clear");
    if (status(0x05) & 0x7Cu) fail("protect BP stays");
    board_uart_puts("fw: protect refused"); ok();

    erase_sector(TEST_ADDR, "erase2 wel");
    (void)busy_then_ready(POLLS_ERASE, "erase2 never busy", "erase2 busy long");
    if (page_diff(TEST_ADDR, 0, 0)) fail("erase2 not FF");
    board_uart_puts("fw: erase2"); ok();

    P1_SET(FL_OUTS, FL_CSB | FL_IO2 | FL_IO3);
    CMSDK_GPIO1->OUTENABLECLR = FL_OUTS;        /* the pins are inputs again */
    board_uart_puts("fw: PASS\n");
    board_uart_flush();
    for (;;) ;
}
