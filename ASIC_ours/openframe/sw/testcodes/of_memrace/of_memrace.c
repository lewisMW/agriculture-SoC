/*
 * of_memrace.c -- the memory blocks' input hold race (write data and address against the block's own late internal
 * clock), as a bring-up test and a bench test. A block's write latches close at the rising edge after a write,
 * whatever the next cycle does; if its data-in pins change too soon after that edge, the latches that close last
 * take the next value. of_memfull (a march: the same data in each element) and of_memcheck (addresses as data, four
 * words at a time by STM / LDM) exercise the 1->0 direction at every bit (a write followed by an idle cycle, data-in
 * 0) but the 0->1 direction at a few low bits only. This test makes every data-in bit change both ways in the cycle
 * after a write, and the address pins change between back-to-back reads.
 *
 * Each 512-word DFFRAM block (2 kbyte) is tested with four complement pairs (P, ~P) for P = 0x00000000, 0x55555555,
 * 0x33333333, 0x0F0F0F0F, each in both phases, eight passes a block. A pass (mr_pass, assembly):
 *   1. burst write: the stack pointer is moved to the top of the block and PUSH {r0-r7} (r0, r2, r4, r6 = P; r1, r3,
 *      r5, r7 = ~P) writes eight words on eight consecutive clock edges, every data bit changing between consecutive
 *      writes; 64 bursts from the top down cover the block. The last word of a burst is followed by an idle cycle
 *      (data-in 0), not by a write;
 *   2. burst read: POP {r0-r7} reads eight words on consecutive edges and compares each with what was written: the
 *      first wrong word, its expected and its read value;
 *   3. count: every word read again with single loads: a wrong word is mostly wrong data stored (a write-side race),
 *      but after a single read the address pins move to the word written last (the bus bridge keeps it, see set_word0
 *      in the boot ROM), so a read-side race can return that word here too. The count also catches a write race that a
 *      read race hides: both hang on the block's clock trunk, and a burst read that returns word k+1 for address k
 *      gives back exactly the value a write race stored in word k when the data repeat every second word;
 *   4. steps 1 to 3 again over words 4-507, the bursts moved by four words, so that the words a burst ended on are
 *      now followed by a write of their complement: every word but 511 sees, in one phase or the other, both a 0->1 and
 *      a 1->0 change of every data-in bit in the cycle after its write;
 *   5. address check (mr_addr): every word written with its own address, read back by POP {r0-r6} bursts: a late
 *      output register that takes another word shows whatever address bits changed (with P / ~P data only a change of
 *      address bit 0 would show);
 *   6. corners: word i and word 511-i written by two stores (P to one, ~P to the other), then read back in the same
 *      pairs (the two stores, and the two loads, are not on consecutive edges: an idle cycle lies between).
 * Between back-to-back reads (steps 2, 4 and 5) every address bit changes both ways except bit 8, which only rises
 * (word 255 to 256). The word written last is answered from the bus bridge's copy: the count after the next sweep
 * checks it from the memory. With complement pairs a write race reads as inverted bits; the release's timing puts
 * the latest-clocked latches in the 16-word slice at byte offset 0x3C0-0x3FF (words 240-255) of each block.
 *
 * Blocks (OF_MEMRACE_BLOCKS, default 0xF): 1 expansion RAM L, 2 expansion RAM H (tested from the instruction
 * memory), 4 the instruction memory's lower block, 8 its upper block. The instruction memory's blocks are tested by
 * a copy of the routines run from expansion RAM L, each block first copied to expansion RAM H, then put back from
 * RAM H by single stores, interrupts off. They are skipped ("mr il skip") when RAM L or RAM H failed or the copy of
 * the routines in RAM L reads back wrong. A fault or an NMI while the lower block is under test is fatal (the vector
 * table is overwritten): a lock-up until a reset. RAM L and RAM H are left holding test data. The image is about 2.3
 * kbyte: its tail (constants, start-up data) lies in the upper block, which is saved and put back with it.
 * OF_MEMRACE_QUICK: one pair (0x00000000 / 0xFFFFFFFF) in both phases, steps 1 to 5 (no corners). One line a block:
 * "mr <block> ok", "mr <block> skip" or "mr <block> FAIL <n> first <address> exp <e> got <g>", n = words wrong on
 * single reads summed over the counts, plus failing address-check bursts, plus failing burst / corner reads (one a
 * pass each); the first failure is the burst read's, else the address check's (exp = the address, got not kept),
 * else the corners'; then "memrace ok" or "memrace FAIL <mask>". Prints on UART2 (38,400 baud); OF_MEMRACE_SIM: on
 * the stream port, and ends the simulation. openframe.ld. The stack stays in the data memory (flip-flops, not a
 * DFFRAM block). On a board: at 1.8 V, then with vccd1 raised (at most 1.95 V), cooled if possible, ten runs a
 * setting (sw/README.md).
 */
#include <stdint.h>
#ifdef CORTEX_M0
#include "CMSDK_CM0.h"
#include "core_cm0.h"
#endif
#ifdef OF_MEMRACE_SIM
#include "uart_stdout.h"
#define PUTC(c) UartPutc((unsigned char)(c))
#else
#include "../../board_uart.h"
#define PUTC(c) board_uart_putc((char)(c))
#endif
#ifndef OF_MEMRACE_BLOCKS
#define OF_MEMRACE_BLOCKS 0xFu
#endif
#define IM 0x20000000u                          /* the instruction memory: lower block, upper block at +0x800 */
#define XL 0x80000000u                          /* expansion RAM L, 2 kbyte */
#define XH 0x90000000u                          /* expansion RAM H, 2 kbyte */
#define BB 2048u                                /* bytes a block */

/* mr_res: [0] first wrong word of the burst read, [1] read, [2] expected, [3] words wrong on single reads,
 * [4] first wrong word of the corner test, [5] read, [6] expected */
volatile uint32_t mr_res[8] __attribute__((used));
typedef uint32_t (*mr_fn)(uint32_t base, uint32_t nbytes, uint32_t pa, uint32_t pb);
extern uint32_t mr_pass(uint32_t base, uint32_t nbytes, uint32_t pa, uint32_t pb);
extern uint32_t mr_passq(uint32_t base, uint32_t nbytes, uint32_t pa, uint32_t pb);
extern uint32_t mr_im(uint32_t base, uint32_t nbytes, uint32_t pa, uint32_t pb);
#ifdef OF_MEMRACE_QUICK
#define MR_PASS "mr_passq"                      /* the pass the blocks get: short, or in full */
#define MR_PASS_C mr_passq
#else
#define MR_PASS "mr_pass"
#define MR_PASS_C mr_pass
#endif
extern const uint32_t mr_code_start[], mr_code_end[];

/* The routines, one position-independent block (copied to RAM L to test the instruction memory). Leaf code
 * apart from calls inside the block; no stack use while the stack pointer is in the block under test. */
__asm__(
"   .syntax unified\n"
"   .thumb\n"
"   .section .text.mr_code,\"ax\",%progbits\n"
"   .align 2\n"
"   .global mr_code_start, mr_code_end, mr_pass, mr_passq, mr_im\n"
"mr_code_start:\n"
/* mr_core(base, nbytes, pa, pb): burst write, burst read; r0 = first wrong word or 0; mr_res[0-2] keep the
 * first failure of the block's pass */
"   .thumb_func\n"
"mr_core:\n"
"   push {r4-r7, lr}\n"
"   mov  r4, r8\n   mov  r5, r9\n   mov  r6, r10\n   mov  r7, r11\n"
"   push {r4-r7}\n"
"   mov  r12, sp\n"                     /* the real stack pointer */
"   mov  r8, r2\n   mov  r9, r3\n"      /* P, ~P */
"   mov  r10, r0\n"                     /* base */
"   adds r1, r0, r1\n   mov  r11, r1\n" /* top */
"   mov  r0, r8\n   mov  r2, r8\n   mov  r4, r8\n   mov  r6, r8\n"
"   mov  r1, r9\n   mov  r3, r9\n   mov  r5, r9\n   mov  r7, r9\n"
"   mov  sp, r11\n"
"1: push {r0-r7}\n"                     /* eight writes in eight consecutive cycles */
"   cmp  sp, r10\n"
"   bne  1b\n"
"2: pop  {r0-r7}\n"                     /* eight reads in eight consecutive cycles */
"   cmp  r0, r8\n   bne  20f\n"
"   cmp  r1, r9\n   bne  21f\n"
"   cmp  r2, r8\n   bne  22f\n"
"   cmp  r3, r9\n   bne  23f\n"
"   cmp  r4, r8\n   bne  24f\n"
"   cmp  r5, r9\n   bne  25f\n"
"   cmp  r6, r8\n   bne  26f\n"
"   cmp  r7, r9\n   bne  27f\n"
"   cmp  sp, r11\n"
"   bne  2b\n"
"   movs r0, #0\n"
"   b    9f\n"
"20: mov r1, r0\n  movs r2, #0\n   b 8f\n"
"21: movs r2, #4\n  b 8f\n"
"22: mov r1, r2\n  movs r2, #8\n   b 8f\n"
"23: mov r1, r3\n  movs r2, #12\n  b 8f\n"
"24: mov r1, r4\n  movs r2, #16\n  b 8f\n"
"25: mov r1, r5\n  movs r2, #20\n  b 8f\n"
"26: mov r1, r6\n  movs r2, #24\n  b 8f\n"
"27: mov r1, r7\n  movs r2, #28\n  b 8f\n"
"8: mov  r0, sp\n"
"   subs r0, #32\n"
"   adds r0, r0, r2\n"                  /* the wrong word's address */
"   movs r3, #4\n"
"   tst  r2, r3\n"
"   mov  r3, r8\n"
"   beq  7f\n"
"   mov  r3, r9\n"
"7: ldr  r4, =mr_res\n"
"   ldr  r5, [r4]\n"
"   cmp  r5, #0\n"
"   bne  9f\n"                          /* an earlier failure of this pass is kept */
"   str  r0, [r4]\n   str  r1, [r4, #4]\n   str  r3, [r4, #8]\n"
"9: mov  sp, r12\n"
"   pop  {r4-r7}\n"
"   mov  r8, r4\n   mov  r9, r5\n   mov  r10, r6\n   mov  r11, r7\n"
"   pop  {r4-r7, pc}\n"
/* mr_count(base, nbytes, pa, pb): words wrong on single reads (pa at even words, pb at odd words), added to
 * mr_res[3] */
"   .thumb_func\n"
"mr_count:\n"
"   push {r4-r6, lr}\n"
"   adds r1, r0, r1\n"
"   movs r4, #0\n"
"   movs r6, #4\n"
"1: ldr  r5, [r0]\n"
"   tst  r0, r6\n"
"   beq  2f\n"
"   cmp  r5, r3\n"
"   b    3f\n"
"2: cmp  r5, r2\n"
"3: beq  4f\n"
"   adds r4, #1\n"
"4: adds r0, #4\n"
"   cmp  r0, r1\n"
"   bne  1b\n"
"   ldr  r5, =mr_res\n"
"   ldr  r0, [r5, #12]\n"
"   adds r0, r0, r4\n"
"   str  r0, [r5, #12]\n"
"   pop  {r4-r6, pc}\n"
/* mr_corner(base, nbytes, pa, pb): word i = pa, word n-1-i = pb, stored back to back; read back in pairs */
"   .thumb_func\n"
"mr_corner:\n"
"   push {r4-r7, lr}\n"
"   mov  r7, r0\n"
"   adds r4, r0, r1\n   subs r4, #4\n"
"1: str  r2, [r0]\n"
"   str  r3, [r4]\n"
"   adds r0, #4\n   subs r4, #4\n"
"   cmp  r0, r4\n"
"   blo  1b\n"
"   mov  r0, r7\n"
"   adds r4, r0, r1\n   subs r4, #4\n"
"2: ldr  r5, [r0]\n"
"   ldr  r6, [r4]\n"
"   cmp  r5, r2\n   bne  5f\n"
"   cmp  r6, r3\n   bne  6f\n"
"   adds r0, #4\n   subs r4, #4\n"
"   cmp  r0, r4\n"
"   blo  2b\n"
"   movs r0, #0\n"
"   pop  {r4-r7, pc}\n"
"6: mov  r0, r4\n   mov  r5, r6\n   mov  r2, r3\n"
"5: ldr  r4, =mr_res\n"
"   str  r0, [r4, #16]\n   str  r5, [r4, #20]\n   str  r2, [r4, #24]\n"
"   pop  {r4-r7, pc}\n"
/* mr_addr(base, nbytes): the read side's address check: every word written with its own address (single stores),
 * then read back by POP {r0-r6} (seven reads on consecutive edges; the seven-word stride puts the burst ends at every
 * offset) and compared: a late output register that takes another word shows whichever address bits changed.
 * Failing bursts counted in mr_res[7]; the first one's word in mr_res[0] (exp = that address, got not kept) */
"   .thumb_func\n"
"mr_addr:\n"
"   push {r4-r7, lr}\n"
"   mov  r4, r8\n"
"   push {r4}\n"
"   adds r1, r0, r1\n"
"   mov  r2, r0\n"
"1: str  r2, [r2]\n"
"   adds r2, #4\n"
"   cmp  r2, r1\n"
"   bne  1b\n"
"   subs r1, #28\n"
"   mov  r8, r1\n"                      /* the last burst's first word */
"   mov  r12, sp\n"
"   mov  sp, r0\n"
"2: mov  r7, sp\n"
"   pop  {r0-r6}\n"
"   cmp  r0, r7\n   bne  8f\n   adds r7, #4\n"
"   cmp  r1, r7\n   bne  8f\n   adds r7, #4\n"
"   cmp  r2, r7\n   bne  8f\n   adds r7, #4\n"
"   cmp  r3, r7\n   bne  8f\n   adds r7, #4\n"
"   cmp  r4, r7\n   bne  8f\n   adds r7, #4\n"
"   cmp  r5, r7\n   bne  8f\n   adds r7, #4\n"
"   cmp  r6, r7\n   bne  8f\n"
"3: mov  r7, sp\n"
"   cmp  r7, r8\n"
"   bls  2b\n"
"   mov  sp, r12\n"
"   pop  {r4}\n"
"   mov  r8, r4\n"
"   pop  {r4-r7, pc}\n"
"8: ldr  r1, =mr_res\n"
"   ldr  r0, [r1, #28]\n   adds r0, #1\n   str  r0, [r1, #28]\n"
"   ldr  r0, [r1]\n"
"   cmp  r0, #0\n"
"   bne  3b\n"
"   str  r7, [r1]\n   str  r7, [r1, #8]\n"
"   b    3b\n"
/* mr_passq(base, nbytes, pa, pb): the short pass (OF_MEMRACE_QUICK): core and count over the block, then core
 * and count over words 4-507 (bursts moved by four words), then the address check; r0 = first failure of the
 * burst reads or 0. The
 * count is never skipped: when the read side races too (both sides hang on the same clock trunk), a burst read
 * returns word k+1 for address k and can hide a write race that stored word k+1's value in word k */
"   .thumb_func\n"
"mr_passq:\n"
"   push {r4-r7, lr}\n"
"   mov  r4, r0\n   mov  r5, r1\n   mov  r6, r2\n   mov  r7, r3\n"
"   bl   mr_core\n"
"   push {r0}\n"
"   mov  r0, r4\n   mov  r1, r5\n   mov  r2, r6\n   mov  r3, r7\n"
"   bl   mr_count\n"
"   movs r0, #16\n   adds r0, r4, r0\n" /* base + 4 words */
"   movs r1, #32\n   subs r1, r5, r1\n" /* nbytes - 8 words */
"   mov  r2, r6\n   mov  r3, r7\n"
"   bl   mr_core\n"
"   pop  {r1}\n"
"   cmp  r1, #0\n"
"   bne  1f\n"
"   mov  r1, r0\n"
"1: push {r1}\n"
"   mov  r0, r4\n   mov  r1, r5\n   mov  r2, r6\n   mov  r3, r7\n"
"   bl   mr_count\n"
"   mov  r0, r4\n   mov  r1, r5\n"
"   bl   mr_addr\n"
"   pop  {r0}\n"
"   pop  {r4-r7, pc}\n"
/* mr_pass(base, nbytes, pa, pb): the short pass, then the corners; r0 = first failure (burst's first) or 0 */
"   .thumb_func\n"
"mr_pass:\n"
"   push {r4-r7, lr}\n"
"   mov  r4, r0\n   mov  r5, r1\n   mov  r6, r2\n   mov  r7, r3\n"
"   bl   mr_passq\n"
"   push {r0}\n"
"   mov  r0, r4\n   mov  r1, r5\n   mov  r2, r7\n   mov  r3, r6\n"
"   bl   mr_corner\n"
"   pop  {r1}\n"
"   cmp  r1, #0\n"
"   beq  1f\n"
"   mov  r0, r1\n"
"1: pop  {r4-r7, pc}\n"
/* mr_im(base, nbytes, pa, pb): MR_PASS on a block that main has copied to RAM H; put back after, one word a
 * store (no back-to-back writes: no more stress than the boot's load) */
"   .thumb_func\n"
"mr_im:\n"
"   push {r4-r7, lr}\n"
"   mov  r4, r0\n   mov  r5, r1\n"
"   bl   " MR_PASS "\n"
"   ldr  r1, =0x90000000\n"             /* restore: RAM H -> block */
"   adds r2, r1, r5\n"
"   mov  r3, r4\n"
"1: ldr  r6, [r1]\n"
"   str  r6, [r3]\n"
"   adds r1, #4\n"
"   adds r3, #4\n"
"   cmp  r1, r2\n"
"   bne  1b\n"
"   pop  {r4-r7, pc}\n"
"   .ltorg\n"
"   .align 2\n"
"mr_code_end:\n"
"   .text\n");

static void ps(const char *s) { while (*s) PUTC(*s++); }
static void ph(uint32_t v) { int i; for (i = 28; i >= 0; i -= 4) PUTC("0123456789ABCDEF"[(v >> i) & 15u]); }
static uint32_t bad;

#ifdef OF_MEMRACE_QUICK
static const uint32_t pat[] = { 0x00000000u };
#else
static const uint32_t pat[] = { 0x00000000u, 0x55555555u, 0x33333333u, 0x0F0F0F0Fu };
#endif

/* n words from s to d, single stores; with chk, 0 if they read back equal (not for a block's save: words the
 * program never wrote may hold anything, X in a simulation) */
static uint32_t copy_check(uint32_t d, uint32_t s, uint32_t n, uint32_t chk)
{
    uint32_t i, e = 0u;
    for (i = 0u; i < n; i++) ((volatile uint32_t *)d)[i] = ((volatile uint32_t *)s)[i];
    for (i = 0u; chk && i < n; i++) e |= ((volatile uint32_t *)d)[i] ^ ((volatile uint32_t *)s)[i];
    return e;
}

static void skip(const char *name, uint32_t bit) { ps("mr "); ps(name); ps(" skip\n"); bad |= bit; }

/* every pass over the block at a, by the routine f; one line */
static void block(const char *name, uint32_t a, mr_fn f, uint32_t bit)
{
    uint32_t k, ph_, p, q, r, n = 0u, fa = 0u, fe = 0u, fg = 0u;
    for (k = 0u; k < sizeof pat / sizeof pat[0]; k++)
        for (ph_ = 0u; ph_ < 2u; ph_++) {
            p = ph_ ? ~pat[k] : pat[k]; q = ~p;
            for (r = 0u; r < 8u; r++) mr_res[r] = 0u;
            if (f != MR_PASS_C) (void)copy_check(XH, a, BB / 4u, 0u);          /* the save, to RAM H */
            __disable_irq();
            r = f(a, BB, p, q);
            __enable_irq();
            n += mr_res[3] + mr_res[7] + (mr_res[0] != 0u) + (mr_res[4] != 0u);
            if ((r != 0u || mr_res[0] != 0u) && fa == 0u) {
                if (mr_res[0] != 0u) { fa = mr_res[0]; fg = mr_res[1]; fe = mr_res[2]; }
                else                 { fa = mr_res[4]; fg = mr_res[5]; fe = mr_res[6]; }
            }
        }
    ps("mr "); ps(name);
    if (n || fa) { ps(" FAIL "); ph(n); ps(" first "); ph(fa); ps(" exp "); ph(fe); ps(" got "); ph(fg); bad |= bit; }
    else ps(" ok");
    PUTC('\n');
}

int main(void)
{
    uint32_t src, nw;
    mr_fn ram;
#ifdef OF_MEMRACE_SIM
    UartStdOutInit();
#else
    board_uart_init();
#endif
    ps("of_memrace\n");
    if (OF_MEMRACE_BLOCKS & 1u) block("xl", XL, MR_PASS_C, 1u);
    if (OF_MEMRACE_BLOCKS & 2u) block("xh", XH, MR_PASS_C, 2u);
    if (OF_MEMRACE_BLOCKS & 0xCu) {
        /* the routines into RAM L (word alignment kept: their constants are read relative to the pc), only
         * when RAM L and RAM H passed and the copy reads back right */
        src = (uint32_t)mr_code_start & ~3u;
        nw = ((uint32_t)mr_code_end - src + 3u) / 4u;
        if ((bad & 3u) || copy_check(XL, src, nw, 1u)) {
            if (OF_MEMRACE_BLOCKS & 4u) skip("il", 4u);
            if (OF_MEMRACE_BLOCKS & 8u) skip("ih", 8u);
        } else {
            ram = (mr_fn)(XL + ((uint32_t)mr_im - src));    /* bit 0 (thumb) comes with it */
            if (OF_MEMRACE_BLOCKS & 4u) block("il", IM, ram, 4u);
            if (OF_MEMRACE_BLOCKS & 8u) block("ih", IM + BB, ram, 8u);
        }
    }
    ps(bad ? "memrace FAIL " : "memrace ok"); if (bad) ph(bad); PUTC('\n');
#ifdef OF_MEMRACE_SIM
    ps(bad ? "** TEST FAILED **\n" : "** TEST PASSED **\n");
    UartEndSimulation();
#else
    board_uart_flush();
#endif
    for (;;) ;
}
