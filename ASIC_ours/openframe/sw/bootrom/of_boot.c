/*
 * of_boot.c -- boot ROM of nanosoc in the OpenFrame wrapper.
 *
 * At reset the ROM is at address 0 (REMAP). This program
 *   1. sets up the two character channels as the SoC Labs boot loader does (the
 *      stream port USRT2, which is the host link; UART2's transmitter on P1[5]
 *      when the mode strap P1[7] is high), UART2 at 38,400 baud for OF_CLK_HZ.
 *      Messages go to the stream port and, when UART2 is on, to UART2 too (the
 *      board's USB serial port). The stream port stops taking characters when
 *      no host is connected: a character that has waited STREAM_WAIT polls is
 *      dropped, and the stream port is then left alone, so that the chip
 *      starts on its own;
 *   2. copies a program from the board's SPI flash into the instruction memory,
 *      if the flash holds one (the header below) and nothing says not to;
 *   3. clears REMAP, which puts the instruction memory at address 0, and starts
 *      the program there, as the SoC Labs boot loader does. Before that it
 *      waits until UART2 has sent the last line: a program that sets UART2 up
 *      again in its first instructions would cut it.
 *
 * The flash is the development board's (GPIO 39-42), read through port
 * pins: P1[8] CSB, P1[9] CLK, P1[10] IO0 (to the flash), P1[11] IO1 (from it).
 * P1[13]/P1[14] (GPIO 36, 37) are driven high while the flash is read, but on
 * the development board they are NOT the flash's IO2/IO3: they reach only the
 * header pins J10.5 and J10.4 (BOARD.md, section 2), which read high during the
 * ROM's flash reads. (The names FL_IO2 / FL_IO3 below are from a board that
 * wires a flash's write-protect and hold there: high keeps both inactive.)
 * Plain SPI, mode 0, commands 0xAB (wake from power-down) and 0x03 (read).
 *
 * Flash contents, from address 0, words little-endian (mkflashimg.py):
 *   +0   0x434F534E  ("NSOC")
 *   +4   n           image length in bytes: a multiple of 4, 8 .. OF_IMEM_BYTES
 *   +8   sum         the CRC-32 of the image's n bytes (the one zlib, PNG and
 *                    Ethernet use; see crc32_word below)
 *   +12  ~n          the length again, inverted
 *   +16  the image: what goes to 0x20000000 (vector table first)
 *
 * The copy is skipped
 *   - after a reset that a debugger or the program asked for with SYSRESETREQ
 *     and nothing else (SYSCON RSTINFO is exactly 1): the instruction memory
 *     still holds its program, which a debugger may just have loaded;
 *   - when the first word of the data memory, 0x30000000, is OF_BOOT_SKIP:
 *     a host that uploads a program over the host link resets the system with
 *     ADP's reset bit, which RSTINFO does not record. It writes that word as
 *     well, before it sets the reset bit, so that its program is the one that
 *     starts. The ROM writes 0 there whenever it finds the word, used or
 *     not: it counts for the one reset after which it is found, and the next
 *     reset by the pin or by FLASH_PROG reads the flash again even if the
 *     program never wrote to that address. Memory powers up with arbitrary
 *     contents, which match this word once in four thousand million times.
 * After a reset by the watchdog or by lockup (RSTINFO bit 1 or 2) the program
 * is copied again, whatever else is set: the instruction memory is RAM, the
 * program may have damaged its own image (a write through a null pointer
 * lands on the vector table), and restarting that image would fail the same
 * way for ever. The skip word does not count then either.
 *
 * RSTINFO (nanosoc_sysctrl.v) is cleared by the power-on reset only (the reset
 * pin and FLASH_PROG are that reset too), sets a bit for every cause since,
 * and clears the bits written as 1. The ROM clears the watchdog and lockup
 * bits once it has read them: left set, they would make every later reset
 * look like a watchdog's, and a debugger's program would be replaced by the
 * flash's. The program therefore never sees those two bits; the ROM says
 * which it found. Bit 0 (SYSRESETREQ) is left alone: programs read it, and
 * set or not it only ever keeps the instruction memory as it is.
 *
 * What the instruction memory holds is started only if its first two words
 * look like a vector table (vectors_ok below): a stack pointer in the data
 * memory's address range and a Thumb entry address inside the instruction
 * memory. That holds where the copy is skipped (the two cases above: a table
 * that fails is not started but replaced from the flash, if the flash has a
 * program) and where the flash has no image (a blank flash reads all ones):
 * the memory may then hold a program that a host or a debugger loaded, or,
 * after power-on, nothing at all.
 *
 * The copy itself keeps to that rule. From its first write until it has
 * succeeded, word 0 of the instruction memory is 0, which is no stack
 * pointer: a copy that a reset interrupts, or one whose sum turns out wrong,
 * leaves a memory that no later reset can start, whatever the reset's kind.
 * The sum is checked twice: over the words as they come from the flash, and,
 * when that is right, over the words read back from the instruction memory
 * once all are written and the last of them has left what stands in front
 * of the memory (set_word0 below: a read of the word written last is not
 * answered by the memory). A memory that did not take the program is found
 * here, not by the program. Only then is word 0 written, moved on to the
 * memory in the same way and compared with what the memory returns; if that
 * differs, word 0 is made 0 again, in the memory too.
 *
 * The flash is read up to FLASH_TRIES times, TRY_WAIT apart (20 ms at
 * 10 MHz: a flash that is still busy with the last page written to it
 * answers nothing, which looks like no image), until a copy succeeds. A wrong
 * sum prints "flash: BAD SUM" or "memory: BAD SUM" each time.
 *
 * A flash that says it is busy (built with OF_BUSY_WAIT only, which the
 * Makefile sets with OF_XIP; without it this file compiles to the image it
 * was before). A node that writes its own flash can be reset in the middle
 * of a sector erase, which takes up to 0.4 s: at the next start the flash is
 * still busy, the three looks above (40 ms) find nothing, and the ROM would
 * stop with nobody there to press reset. So in each of the two waits between
 * the looks the ROM first asks the flash for its status (command 0x05, which
 * a busy part does answer). Only if the part answers busy does it wait
 * longer: BUSY_WAIT (200,000 clock cycles, 20 ms at 10 MHz) and ask again,
 * at most BUSY_ASKS (25) times in one wait: 5,000,000 clock cycles, 0.5 s at
 * 10 MHz, plus the questions themselves (about 1,000 cycles each); in the
 * two waits together 10,000,000 cycles, 1 s. When the part stops saying busy
 * the next look follows at once. If it still says busy after a wait's last
 * question the ROM prints "flash: busy" and goes on to the next look; a part
 * that is busy for ever gets that line twice and then the usual verdict.
 * "Busy" is the status byte read twice in one command, both the same, the
 * write-in-progress bit (bit 0) set, and not all ones. A part that answers
 * nothing (no flash, a floating data line at 0 or at 1) or two different
 * bytes is not busy and gets the three looks and no more; the question takes
 * the place of the first BUSY_COST turns of the wait it is asked in, so
 * that such a board reaches the ROM's verdict no later than it did.
 * (With OF_BUSY_WAIT the deepest stack is the question itself: 64 bytes for
 * main, 8 for the wait, 24 for the question, 20 for the shift: 116 bytes,
 * from 0x3000038C, against the 100 named below.)
 *
 * With nothing to start, the ROM stops: it clears REMAP, so that the
 * instruction memory is at address 0 as it is when a program runs, and prints
 * the reason again every STOP_WAIT (0.12 s at 10 MHz), so that a terminal
 * opened later shows it too:
 *   "flash: BAD SUM, stopped"    an image whose sum was wrong each time
 *   "memory: BAD SUM, stopped"   the memory did not hold what was written
 *   "flash: no image, memory: no program, stopped"
 * To go on from there: a debugger halts the processor, loads a program at
 * address 0 and resets with SYSRESETREQ; a host loads one over the host link
 * at 0x20000000, writes the skip word and sets ADP's reset bit.
 *
 * The stack is the top of the data memory's first kilobyte (of_boot.ld): at
 * most 100 bytes, 0x3000039C to 0x300003FF, are overwritten at every reset
 * (the deepest path is the one that stops: 64 bytes for main, 16 for stop,
 * 20 for say). Of the rest of the data memory the ROM reads the first word,
 * and writes it only to clear the skip word.
 *
 * A program run straight from the flash (built with OF_XIP only: a chip with
 * the flash read block, rtl/of_xip_flash.v; without OF_XIP this file compiles
 * to the image it was before). Where the ROM would stop, it first looks for a
 * second program in the flash, at 0x2000, behind a header like the one above
 * with the first word 0x5049584E ("NXIP") and any length that is a multiple
 * of 4 (mkflashimg.py --xip). It hands the flash's pads to the read block
 * (0x58495001 to 0x78000000), through which the flash is memory at 0x70000000,
 * checks the header and the CRC-32 of the whole program as read there, prints
 * "flash: in place" and starts it where it stands: stack pointer and entry
 * from its first two words, at 0x70002010. Nothing is copied, so this needs no
 * instruction memory: it is what a chip whose instruction memory does not
 * hold a program ("memory: BAD SUM") still does. REMAP stays set: address 0
 * remains this ROM, whose vectors stop in a loop, so such a program uses no
 * interrupts (sw/openframe_xip.ld). With no good program there, the pads are
 * taken back and the ROM stops as described above; if there is a header but
 * the program's sum is wrong, as read through the block, it first says so
 * once: "flash: BAD SUM at 0x2000". (With OF_XIP the stop
 * path's stack is 8 bytes deeper than the figure below: 108 bytes, from
 * 0x30000394.)
 *
 * No C library, no initialised data: see of_boot.ld and of_boot_start.c.
 */
#include <stdint.h>
#ifdef CORTEX_M0
#include "CMSDK_CM0.h"
#endif
#ifdef CORTEX_M0PLUS
#include "CMSDK_CM0plus.h"
#endif

#ifndef OF_CLK_HZ
#define OF_CLK_HZ 10000000u         /* the development board's oscillator */
#endif
#ifndef OF_IMEM_BYTES
#define OF_IMEM_BYTES 4096u         /* size of the instruction memory */
#endif
#define OF_BOOT_MAGIC 0x434F534Eu
#define OF_BOOT_SKIP  0x50494B53u   /* "SKIP" */
#define IMEM_BASE     0x20000000u
#define DMEM_BASE     0x30000000u
/* SYSCON RSTINFO: why the system was reset, since the last power-on reset */
#define RST_SYSRESETREQ 1u          /* the program or a debugger asked */
#define RST_WATCHDOG    2u
#define RST_LOCKUP      4u          /* only when the program enabled it (RESETOP) */

/* ---------------------------------------------------------------- messages */
#define CH_STREAM   1u          /* the stream port takes characters */
#define CH_UART2    2u          /* UART2 is on */
#define STREAM_WAIT 20000u      /* polls of a full transmitter before giving it up */
#define FLASH_TRIES 3u          /* reads of the flash before giving it up */
/* waits, in turns of pause()'s four-cycle loop */
#define WAKE_WAIT   100u        /* the flash's wake-up time: 40 us at 10 MHz (it needs 3) */
#define TRY_WAIT    50000u      /* between two reads of the flash: 20 ms at 10 MHz */
#define STOP_WAIT   300000u     /* between two stop messages: 0.12 s at 10 MHz */
#ifdef OF_BUSY_WAIT
#define BUSY_WAIT   50000u      /* between two questions to a busy flash: 200,000 cycles, 20 ms at 10 MHz */
#define BUSY_ASKS   25u         /* questions in one wait before a busy flash is given up: 0.5 s at 10 MHz */
#define BUSY_COST   240u        /* what one question takes, in turns: taken off the wait after it */
#endif
/* 25 of UART2's bit times, which are OF_CLK_HZ / 38400 clock cycles each: two
 * characters, the bit that may pass before the first one starts, and four to
 * spare. It is a number of clock cycles, as UART2's divider is: right at any
 * clock frequency, for the OF_CLK_HZ this ROM is built with. */
#define UART2_WAIT  (25u * (OF_CLK_HZ / 38400u) / 4u)

/* n turns of a four-cycle loop; n is not 0 */
static void __attribute__((naked, noinline)) pause(uint32_t n __attribute__((unused)))
{
    __asm volatile ("1: sub  r0, #1\n"         /* the 16-bit SUBS: it sets the flags */
                    "   bne  1b\n"
                    "   bx   lr\n");
}

/* returns the channels in use (no variables outside the stack: nothing has
 * initialised memory, and the data memory's first word is not this program's) */
static uint32_t stdio_init(void)
{
    uint32_t ch = CH_STREAM;

    if (CMSDK_GPIO1->DATA & 0x80u) {            /* strap high: FT1248 + UART2 */
        CMSDK_UART2->CTRL    = 0;
        CMSDK_UART2->BAUDDIV = OF_CLK_HZ / 38400u;
        CMSDK_UART2->CTRL    = CMSDK_UART_CTRL_TXEN_Msk;
        CMSDK_GPIO1->ALTFUNCSET = (1u << 5);    /* P1[5] is UART2's TXD */
        if ((CMSDK_UART2->STATE & 1u) == 0) CMSDK_UART2->DATA = '~';
        ch |= CH_UART2;
    } else {
        CMSDK_UART1->CTRL = 0;                  /* HOSTIO4 */
    }
    CMSDK_USRT2->CTRL    = 0;
    CMSDK_USRT2->CTRL    = CMSDK_UART_CTRL_TXEN_Msk | CMSDK_UART_CTRL_RXEN_Msk;
    CMSDK_USRT2->BAUDDIV = 0xF0;
    if ((CMSDK_USRT2->STATE & 1u) == 0) CMSDK_USRT2->DATA = '#';
    return ch;
}

/* one character to a transmitter (UART2 or the stream port: the data register
 * is the first word, the state register the second, bit 0 of it "full");
 * 0 if it stayed full for STREAM_WAIT polls */
static uint32_t put(volatile uint32_t *tx, uint32_t c)
{
    uint32_t n;

    for (n = 0; tx[1] & 1u; n++)
        if (n == STREAM_WAIT) return 0;
    tx[0] = c;
    return 1;
}

/* One string to the channels in use; returns them, without a channel that
 * stalled. The stream port stalls when no host is taking characters. UART2
 * empties by itself (a character is 2,600 clock cycles, some 300 polls): the
 * limit there only makes sure that nothing in the ROM can wait for ever. */
static uint32_t say(uint32_t ch, const char *s)
{
    uint32_t c;

    while ((c = (unsigned char)*s++) != 0) {
        if ((ch & CH_UART2)  && !put((volatile uint32_t *)CMSDK_UART2, c)) ch &= ~CH_UART2;
        if ((ch & CH_STREAM) && !put((volatile uint32_t *)CMSDK_USRT2, c)) ch &= ~CH_STREAM;
    }
    return ch;
}

#ifdef OF_XIP
/* -------------------------------------------- a program run from the flash */
#define XIP_CTRL  (*(volatile uint32_t *)0x78000000u)   /* the flash read block's hand-over bit */
#define XIP_ON    0x58495001u
#define XIP_OFF   0x58495000u
#define XIP_HDR   ((volatile uint32_t *)0x70002000u)     /* flash address 0x2000 */
#define XIP_MAGIC 0x5049584Eu
#define XIP_MAX   0x00FFDFF0u                            /* to the end of the read block's 16 Mbyte */

static uint32_t crc32_word(uint32_t crc, uint32_t w);

/* stack pointer and entry from the two words at v */
static void __attribute__((naked, noreturn)) start_at(volatile uint32_t *v __attribute__((unused)))
{
    __asm volatile ("ldr  r1, [r0]\n"
                    "mov  sp, r1\n"
                    "ldr  r1, [r0, #4]\n"
                    "bx   r1\n");
}

/* Starts the program the flash holds at 0x2000, if it holds one that is whole;
 * returns, with the pads the port's again, if not. */
static void xip_run(uint32_t ch)
{
    volatile uint32_t *h = XIP_HDR;
    uint32_t n, crc, i;

    XIP_CTRL = XIP_ON;
    n = h[1];
    if (h[0] == XIP_MAGIC && h[3] == ~n && n >= 8u && n <= XIP_MAX && (n & 3u) == 0) {
        crc = ~0u;
        for (i = 0; i < n / 4u; i++) crc = crc32_word(crc, h[4u + i]);
        if (crc == ~h[2]) {
            ch = say(ch, "flash: in place\n");
            if (ch & CH_UART2) pause(UART2_WAIT);
            start_at(h + 4);
        }
        (void)say(ch, "flash: BAD SUM at 0x2000\n");     /* a header, and not the program it describes */
    }
    XIP_CTRL = XIP_OFF;
}
#endif

/* The end: the same line for ever, on every channel that was in use at the
 * start (a host may have connected since), with a pause in between. Debug
 * access and the host link's memory access go on working meanwhile, and the
 * instruction memory is at address 0, as it is when a program runs: that is
 * where a debugger loads a program linked for address 0. (This code runs at
 * the ROM's own address, 0x10000000, and does not depend on REMAP.) */
static void __attribute__((noreturn)) stop(uint32_t ch, const char *s)
{
#ifdef OF_XIP
    xip_run(ch);                /* does not return if the flash holds a program to run in place */
#endif
    CMSDK_SYSCON->REMAP = 0;
    for (;;) {
        (void)say(ch, s);
        pause(STOP_WAIT);
    }
}

/* ------------------------------------------------------------------- flash */
#define FL_CSB  (1u << 8)
#define FL_CLK  (1u << 9)
#define FL_DI   (1u << 10)      /* IO0, to the flash */
#define FL_DO   (1u << 11)      /* IO1, from the flash */
#define FL_IO2  (1u << 13)
#define FL_IO3  (1u << 14)
#define FL_OUTS (FL_CSB | FL_CLK | FL_DI | FL_IO2 | FL_IO3)
/* write the port-1 output bits that m selects (bits 15:8), and no others */
#define P1_SET(m, v) (CMSDK_GPIO1->UB_MASKED[(m) >> 8] = (v))

/* Shift n bits out (most significant first) and n bits in. Each bit: clock low
 * with the data bit (the flash puts its next bit out on this edge), clock high
 * (the flash takes ours), then read the flash's bit, which by then has been
 * stable for long enough to have come through the port's input synchroniser. */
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

static uint32_t fl_word(void) { return __builtin_bswap32(fl_shift(0, 32)); }

static void fl_deselect(void) { P1_SET(FL_CSB | FL_CLK, FL_CSB); }
static void fl_select(void)   { P1_SET(FL_CSB | FL_CLK, 0u); }

/* The image's sum is the CRC-32 that zlib, PNG and Ethernet use (polynomial
 * 0xEDB88320, least significant bit first, start and final value inverted),
 * over the image's bytes in the flash's order: one little-endian word at a
 * time here. crc is the running value, not inverted; the result is the same.
 * In C: crc ^= w; 32 times: crc = (crc & 1) ? (crc >> 1) ^ 0xEDB88320 : crc >> 1.
 * Written out, because it runs 32 times for every word copied and again for
 * every word read back: 7 or 8 cycles a bit, 250 a word (the flash takes 1,144
 * a word). The mnemonics are the 16-bit ones that set the flags. */
static uint32_t __attribute__((naked, noinline)) crc32_word(uint32_t crc __attribute__((unused)),
                                                             uint32_t w __attribute__((unused)))
{
    __asm volatile ("   eor  r0, r1\n"
                    "   ldr  r1, 3f\n"
                    "   mov  r2, #32\n"
                    "1: lsr  r0, r0, #1\n"
                    "   bcc  2f\n"
                    "   eor  r0, r1\n"
                    "2: sub  r2, #1\n"
                    "   bne  1b\n"
                    "   bx   lr\n"
                    "   .align 2\n"
                    "3: .word 0xEDB88320\n");
}

/* Word 0 of the instruction memory, put where the memory itself has it.
 * What stands in front of the memory keeps the word written last and answers
 * a read of that word with what it kept, not with what the memory took (seen
 * in simulation: a bit of word 0 that the memory could not hold read back
 * right; so did a wrong bit in the last word copied). A write to another word
 * moves the kept word on. So: write word 0, then write word 1 with what word 1
 * holds. After that the memory has word 0, a read of word 0 comes from the
 * memory, and what is kept is word 1 as the memory has it. Whatever was kept
 * before the call (the last word of a copy) is in the memory too. */
static void set_word0(uint32_t w)
{
    volatile uint32_t *dst = (volatile uint32_t *)IMEM_BASE;

    dst[0] = w;
    dst[1] = dst[1];
}

/*  1: a program was copied, and the memory holds it
 *  0: no image in the flash; the instruction memory was not touched
 * -1: an image whose sum is wrong as read from the flash
 * -2: the sum was right from the flash and is wrong from the memory
 * From the first word written until the result is 1, word 0 of the instruction
 * memory (the stack pointer of the vector table) is 0: whatever interrupts or
 * ends the copy, what the memory then holds fails vectors_ok() and cannot be
 * started, neither now nor after a reset that would keep the memory. */
static int flash_load(void)
{
    volatile uint32_t *dst = (volatile uint32_t *)IMEM_BASE;
    uint32_t n, sum, w, w0 = 0, crc, i;
    int r = 0;

    P1_SET(FL_OUTS, FL_CSB | FL_IO2 | FL_IO3);  /* levels first, then drive */
    CMSDK_GPIO1->OUTENABLESET = FL_OUTS;

    fl_select(); (void)fl_shift(0xABu, 8); fl_deselect();   /* wake the flash */
    pause(WAKE_WAIT);

    fl_select();
    (void)fl_shift(0x03000000u, 32);                        /* read from address 0 */
    w   = fl_word();
    n   = fl_word();
    sum = ~fl_word();
    if (w == OF_BOOT_MAGIC && fl_word() == ~n && n >= 8u && n <= OF_IMEM_BYTES && (n & 3u) == 0) {
        n /= 4u;
        crc = ~0u;
        for (i = 0; i < n; i++) {
            w = fl_word();
            crc = crc32_word(crc, w);
            if (i == 0) { w0 = w; w = 0; }
            dst[i] = w;
        }
        r = -1;
        if (crc == sum) {
            /* the same sum over what the memory now holds, once every word has
             * been written (a write that landed on another address shows too)
             * and the last of them has reached the memory */
            set_word0(0);
            crc = crc32_word(~0u, w0);
            for (i = 1; i < n; i++) crc = crc32_word(crc, dst[i]);
            r = -2;
            if (crc == sum) {
                set_word0(w0);
                if (dst[0] == w0) r = 1;        /* from the memory: see set_word0 */
                else set_word0(0);
            }
        }
    }
    fl_deselect();
    CMSDK_GPIO1->OUTENABLECLR = FL_OUTS;                        /* the pins are inputs again */
    return r;
}

#ifdef OF_BUSY_WAIT
/* Does the flash say that it is in the middle of an erase or a program? Its
 * status register, read twice in one command (a part repeats it for as long
 * as it is clocked): busy is both bytes the same, bit 0 (write in progress)
 * set, and not all ones. A data line that floats reads 0x0000 or 0xFFFF. */
static uint32_t flash_busy(void)
{
    uint32_t s;

    P1_SET(FL_OUTS, FL_CSB | FL_IO2 | FL_IO3);  /* levels first, then drive */
    CMSDK_GPIO1->OUTENABLESET = FL_OUTS;
    fl_select();
    s = fl_shift(0x050000u, 24) & 0xFFFFu;
    fl_deselect();
    CMSDK_GPIO1->OUTENABLECLR = FL_OUTS;
    return (s & 1u) != 0 && s != 0xFFFFu && (s >> 8) == (s & 0xFFu);
}

/* The wait between two looks at the flash (in place of pause(n) there): first
 * ask the flash whether it is busy. If it does not say so, this is the wait it
 * always was: n turns, the question included. If it does, wait BUSY_WAIT and
 * ask again, BUSY_ASKS times at most, and return as soon as it no longer says
 * so (the next look follows at once); after the last question print "flash:
 * busy" and return. The line goes to UART2 if its transmitter is on, and to
 * the stream port, which is given up as in say() if no host takes it.
 * (noclone: the call in main() is then the call of pause() it replaces, with
 * the same argument, and main()'s code differs in that one target only.) */
static void __attribute__((noinline, noclone)) flash_wait(uint32_t n)
{
    uint32_t b;

    if (!flash_busy()) {
        pause(n - BUSY_COST);
        return;
    }
    for (b = BUSY_ASKS; ; ) {
        pause(BUSY_WAIT);
        if (!flash_busy()) return;
        if (--b == 0) break;
    }
    (void)say(CH_STREAM | ((CMSDK_UART2->CTRL & CMSDK_UART_CTRL_TXEN_Msk) ? CH_UART2 : 0u), "flash: busy\n");
}
#endif

/* ------------------------------------------------------------------- start */
/* Do the first two words of the instruction memory look like a vector table?
 * The stack pointer: a multiple of 4 in the data memory's address range (the
 * whole range the memory answers in, 0x30000000 to 0x3FFFFFFF: the SoC Labs
 * linker script puts the stack above the 1 kbyte that is there, and such a
 * program runs because addresses wrap). The entry: odd (Thumb) and below
 * OF_IMEM_BYTES, at the instruction memory's address 0 or 0x20000000.
 * Erased, cleared or random memory fails this; so does a table whose first
 * word a stray write has replaced with anything but such an address. */
static uint32_t vectors_ok(void)
{
    uint32_t sp = ((volatile uint32_t *)IMEM_BASE)[0];
    uint32_t pc = ((volatile uint32_t *)IMEM_BASE)[1] & ~IMEM_BASE;

    return (sp & 0xF0000003u) == DMEM_BASE && (pc & 1u) != 0 && pc < OF_IMEM_BYTES;
}

/* the program's stack pointer and entry point are its first two words */
static void __attribute__((naked, noreturn)) start_program(void)
{
    __asm volatile ("movs r0, #0\n"
                    "ldr  r1, [r0]\n"
                    "mov  sp, r1\n"
                    "ldr  r1, [r0, #4]\n"
                    "bx   r1\n");
}

int main(void)
{
    uint32_t ch, ch0, rst, skip, t, bad = 0;
    int r = 0;

    ch0 = stdio_init();
    ch = say(ch0, "\nnanosoc OpenFrame boot\n");

    if (CMSDK_SYSCON->REMAP == 0) {             /* not running as the boot ROM */
        (void)say(ch, "!REMAP!\n\004");         /* the last character ends a simulation */
        for (;;) ;
    }

    /* The host's skip word counts for the reset after which it is found, whatever
     * that reset was and whatever comes of it: left in place it would make some
     * later reset skip the flash. */
    skip = (*(volatile uint32_t *)DMEM_BASE == OF_BOOT_SKIP);
    if (skip) *(volatile uint32_t *)DMEM_BASE = 0;

    rst = CMSDK_SYSCON->RSTINFO;
    if (rst & (RST_WATCHDOG | RST_LOCKUP)) {
        CMSDK_SYSCON->RSTINFO = rst & (RST_WATCHDOG | RST_LOCKUP);  /* write 1 to clear */
        if (rst & RST_WATCHDOG) ch = say(ch, "reset: watchdog\n");
        if (rst & RST_LOCKUP)   ch = say(ch, "reset: lockup\n");
    }

    if (rst == RST_SYSRESETREQ && vectors_ok())
        ch = say(ch, "flash: skipped, warm reset\n");
    else if (rst == 0 && skip && vectors_ok())
        ch = say(ch, "flash: skipped, host\n");
    else {
        for (t = FLASH_TRIES; ; ) {
            r = flash_load();
            if (r < 0) {
                bad |= (uint32_t)-r;
                ch = say(ch, r == -1 ? "flash: BAD SUM\n" : "memory: BAD SUM\n");
            }
            if (r > 0 || --t == 0) break;
#ifdef OF_BUSY_WAIT
            flash_wait(TRY_WAIT);               /* a flash that says it is busy is waited for */
#else
            pause(TRY_WAIT);                    /* a flash that is busy answers nothing */
#endif
        }
        if (r > 0) ch = say(ch, "flash: loaded\n");
        else if (bad & 2u) stop(ch0, "memory: BAD SUM, stopped\n");
        else if (bad) stop(ch0, "flash: BAD SUM, stopped\n");
        else {
            ch = say(ch, "flash: no image\n");
            if (!vectors_ok()) stop(ch0, "flash: no image, memory: no program, stopped\n");
        }
    }

    ch = say(ch, "REMAP->IMEM0\n");
    if (ch & CH_UART2) pause(UART2_WAIT);       /* its last two characters are still going out */
    CMSDK_SYSCON->REMAP = 0;
    __asm volatile ("dsb\nisb\n");
    start_program();
}
