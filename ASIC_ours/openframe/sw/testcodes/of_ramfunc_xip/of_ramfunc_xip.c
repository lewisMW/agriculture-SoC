/*
 * of_ramfunc_xip.c -- code run from expansion RAM: a program that runs straight from the board's flash (execute in
 * place, ../../openframe_xip2k.ld) copies one of its functions, stored in its flash image, into expansion RAM through
 * the flash read block (flash address A = bus address 0x70000000 + A) and calls it there; then calls the same
 * function's twin that stays in the flash, and compares results and times. For a chip with 2 kbyte expansion
 * memories (config.tcl's of_expram_2k 1); the copy and the call fit 512 byte too.
 *
 *   work_ram()    section .ramfunc: linked to run in expansion RAM L (0x8000xxxx), stored in the flash after the
 *                 initialised data (__ramfunc_load__), NOT copied by the startup code: this program copies it;
 *   work_flash()  the same body, left where it is linked: fetched from the flash through the read block.
 * Each is a leaf (no calls, no division: no library code in the flash under the RAM copy); their bodies are one
 * macro, so the code is the same but for where it runs.
 *
 * (Linked for the instruction memory, ../../openframe_expram2k.ld, it is 1,156 bytes too large for that script's 2 kbyte
 * code region; the code that would tell the two cases apart is kept: from the instruction memory only the values would
 * be checked.)
 * Uses ../../of_ramfunc.h (OF_RAMFUNC, of_ramfunc_copy). A fourth copy, in the instruction memory's 0x20000000
 * window, is timed for scale.
 * Checks: the copy reads back equal to the stored image word by word; both return the same, non-zero, value; the
 * function in RAM is at least 8 times faster than its twin in the flash (timer 0 counting the bus clock); the same
 * bytes copied to expansion RAM H (0x90000400, the function is position independent: PC-relative branches and
 * literals only) run there and give the same value (code in both expansion regions).
 * CONTROL: built with -DOF_RAMFUNC_NO_COPY (SW_DEFS=OF_RAMFUNC_NO_COPY) the copy into L is skipped and the program
 * calls into memory that holds no code: it must not pass (it says FAILED at the read-back, then calls, and hangs or
 * faults: the run ends by its time limit without "TEST PASSED").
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
#include "../../of_ramfunc.h"

#define R32(a)   (*(volatile uint32_t *)(a))
#define TIMER0   0x40000000u            /* CMSDK APB timer: CTRL +0, VALUE +4, RELOAD +8 */
#define N_TURNS  64u
#define H_COPY   0x90000400u            /* where the second copy runs, in expansion RAM H (the stack is at its top) */
#define I_COPY   0x20000C00u            /* and a third in the instruction memory (its 0x20000000 window: in a program run
                                           from the flash address 0 is still the boot ROM), for its speed */

extern char __StackTop;

static void ps(const char *s) { while (*s) UartPutc((unsigned char)*s++); }

static void ph(uint32_t v)
{
    int i;
    ps("0x");
    for (i = 28; i >= 0; i -= 4) UartPutc((unsigned char)"0123456789ABCDEF"[(v >> i) & 15u]);
}

/* the work: xorshift and a running sum, n turns (shifts, xors and adds only) */
#define WORK_BODY                                                   \
    {                                                               \
        uint32_t x = seed, s = 0u;                                  \
        while (n--) {                                               \
            x ^= x << 13; x ^= x >> 17; x ^= x << 5;                \
            s += x ^ (s >> 3);                                      \
        }                                                           \
        return s;                                                   \
    }

OF_RAMFUNC uint32_t work_ram(uint32_t n, uint32_t seed) WORK_BODY
__attribute__((noinline)) uint32_t work_flash(uint32_t n, uint32_t seed) WORK_BODY

typedef uint32_t (*work_fn)(uint32_t, uint32_t);

static uint32_t t_start(void)
{
    R32(TIMER0 + 0x00u) = 0u;              /* CTRL: off */
    R32(TIMER0 + 0x08u) = 0xFFFFFFFFu;     /* RELOAD */
    R32(TIMER0 + 0x04u) = 0xFFFFFFFFu;     /* VALUE */
    R32(TIMER0 + 0x00u) = 1u;              /* enable, the bus clock */
    return R32(TIMER0 + 0x04u);
}
static uint32_t t_since(uint32_t t0) { return t0 - R32(TIMER0 + 0x04u); }

int main(void)
{
    volatile uint32_t *src = (volatile uint32_t *)&__ramfunc_load__;
    volatile uint32_t *dst = (volatile uint32_t *)&__ramfunc_start__;
    uint32_t nw = ((uint32_t)&__ramfunc_end__ - (uint32_t)&__ramfunc_start__) / 4u;
    uint32_t i, r_ram, r_flash, r_h, r_i, t0, c_ram, c_flash, c_h, c_i, here, bad = 0u, diff = 0u;
    work_fn f_h, f_i;

    UartStdOutInit();
    ps("of_ramfunc_xip: main at "); ph((uint32_t)&main);
    ps(", work_flash at "); ph((uint32_t)&work_flash);
    ps(", work_ram at "); ph((uint32_t)&work_ram);
    ps(", stored at "); ph((uint32_t)&__ramfunc_load__); ps(", "); ph(nw); ps(" words\n");
    /* run from the flash (openframe_xip2k.ld) or from the instruction memory (openframe_expram2k.ld) */
    here = (uint32_t)&main >> 24;
    if (here != 0x70u && here != 0x00u) { ps("FAIL: main is neither in the flash window nor in the instruction memory\n"); bad++; }
    ps(here == 0x70u ? "running from the flash\n" : "running from the instruction memory\n");
    if (((uint32_t)&work_flash >> 24) != here) { ps("FAIL: work_flash is not where main is\n"); bad++; }
    if (((uint32_t)&work_ram >> 28) != 0x8u) { ps("FAIL: work_ram is not linked into expansion RAM L\n"); bad++; }
    if (((uint32_t)&__ramfunc_load__ >> 24) != here || nw == 0u) { ps("FAIL: .ramfunc is not stored with the program\n"); bad++; }

#ifndef OF_RAMFUNC_NO_COPY
    if (of_ramfunc_copy() != nw) { ps("FAIL: of_ramfunc_copy copied another number of words\n"); bad++; }  /* through the read block */
#else
    ps("CONTROL: the copy into expansion RAM L is skipped\n");
#endif
    for (i = 0; i < nw; i++) if (dst[i] != src[i]) diff++;
    if (diff) { ps("FAIL: "); ph(diff); ps(" words of the copy in expansion RAM L differ from the flash image\n"); bad++; }
    else ps("copy in expansion RAM L: equal to the flash image\n");

    t0 = t_start(); r_ram = work_ram(N_TURNS, 0x1234567u);     c_ram = t_since(t0);
    t0 = t_start(); r_flash = work_flash(N_TURNS, 0x1234567u); c_flash = t_since(t0);
    ps("work_ram: "); ph(r_ram); ps(" in "); ph(c_ram); ps(" timer counts; work_flash: "); ph(r_flash);
    ps(" in "); ph(c_flash); ps(" timer counts\n");
    if (r_ram != r_flash || r_ram == 0u) { ps("FAIL: the two runs give different values\n"); bad++; }
    if (c_ram == 0u) { ps("FAIL: no time\n"); bad++; }
    else if (here == 0x70u && c_flash < 8u * c_ram) { ps("FAIL: the function in RAM is not at least 8 times faster than in the flash\n"); bad++; }
    else { ps("in place / in expansion RAM L: "); ph((100u * c_flash) / c_ram); ps(" percent\n"); }

    /* the same bytes in expansion RAM H, called there (Thumb: the address's bit 0 set) */
    if ((uint32_t)&__StackTop - 0x100u < H_COPY + 4u * nw) { ps("FAIL: no room for the copy in expansion RAM H below the stack\n"); bad++; }
    else {
        for (i = 0; i < nw; i++) ((volatile uint32_t *)H_COPY)[i] = dst[i];
        f_h = (work_fn)((H_COPY + ((uint32_t)&work_ram - (uint32_t)&__ramfunc_start__)) | 1u);
        t0 = t_start(); r_h = f_h(N_TURNS, 0x1234567u); c_h = t_since(t0);
        ps("the copy in expansion RAM H at "); ph((uint32_t)f_h & ~1u); ps(": "); ph(r_h); ps(" in "); ph(c_h); ps(" timer counts\n");
        if (r_h != r_flash) { ps("FAIL: the copy in expansion RAM H gives another value\n"); bad++; }
    }

    /* for scale: the same bytes in the instruction memory, called there (information; only the value is checked) */
    for (i = 0; i < nw; i++) ((volatile uint32_t *)I_COPY)[i] = dst[i];
    f_i = (work_fn)((I_COPY + ((uint32_t)&work_ram - (uint32_t)&__ramfunc_start__)) | 1u);
    t0 = t_start(); r_i = f_i(N_TURNS, 0x1234567u); c_i = t_since(t0);
    ps("the copy in the instruction memory at "); ph((uint32_t)f_i & ~1u); ps(": "); ph(r_i); ps(" in "); ph(c_i); ps(" timer counts\n");
    if (r_i != r_flash) { ps("FAIL: the copy in the instruction memory gives another value\n"); bad++; }

    ps(bad ? "** TEST FAILED **\n" : "** TEST PASSED **\n");
    UartEndSimulation();
    return 0;
}
