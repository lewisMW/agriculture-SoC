/* irq.c -- interrupt test for simulation: the machine timer interrupt
 * (mtimecmp) and the UART's receive interrupt on external IRQ 1 (Hazard3's
 * meiea/meinext). The bench sends one character after "irq uart"; the program
 * prints "IRQ PASS" or "IRQ FAIL <why>". */
#include "opensoc.h"

#define TIMER_MTIMEH     REG32(TIMER_BASE + 0x0c)
#define TIMER_MTIMECMP   REG32(TIMER_BASE + 0x10)
#define TIMER_MTIMECMPH  REG32(TIMER_BASE + 0x14)

static volatile uint32_t n_timer, n_ext, ext_irq, got;

__attribute__((interrupt("machine"), aligned(4)))
void isr(void) {
    uint32_t mcause, next;
    asm volatile ("csrr %0, mcause" : "=r"(mcause));
    if (mcause == 0x80000007u) {                 /* machine timer */
        n_timer++;
        TIMER_MTIMECMPH = 0xffffffffu;           /* far in the future */
        TIMER_MTIMECMP  = 0xffffffffu;
    } else if (mcause == 0x8000000bu) {          /* machine external */
        asm volatile ("csrr %0, 0xbe4" : "=r"(next));   /* meinext */
        n_ext++;
        ext_irq = next;
        while (!(UART_FSTAT & (1u << 25)))       /* RX FIFO not empty */
            got = UART_RX & 0xff;
    } else {
        n_ext = 1000;                            /* unexpected trap */
    }
}

static void fail(const char *why) {
    uart_puts("IRQ FAIL ");
    uart_puts(why);
    uart_puts("\r\n");
    for (;;) ;
}

int main(void) {
    uart_puts("irq test\r\n");
    asm volatile ("csrw mtvec, %0" :: "r"(isr));
    /* timer: 100 us from now */
    uint32_t now = TIMER_MTIME;
    TIMER_MTIMECMPH = 0xffffffffu;
    TIMER_MTIMECMP  = now + 100;
    TIMER_MTIMECMPH = TIMER_MTIMEH;
    asm volatile ("csrs mie, %0" :: "r"(1u << 7));       /* mtie */
    asm volatile ("csrs mstatus, %0" :: "r"(1u << 3));   /* mie */
    uint32_t t0 = TIMER_MTIME;
    while (n_timer == 0)
        if (TIMER_MTIME - t0 > 1000) fail("no timer interrupt");
    if (TIMER_MTIME - now < 100) fail("timer interrupt early");
    uart_puts("irq timer ok\r\n");
    /* UART receive interrupt on IRQ 1 */
    UART_CSR = 1u | (1u << 3);                           /* en, rxie */
    asm volatile ("csrw 0xbe0, %0" :: "r"((1u << (16 + IRQ_UART)) | 0u));  /* meiea */
    asm volatile ("csrs mie, %0" :: "r"(1u << 11));      /* meie */
    uart_puts("irq uart\r\n");
    t0 = TIMER_MTIME;
    while (n_ext == 0)
        if (TIMER_MTIME - t0 > 5000) fail("no UART interrupt");
    asm volatile ("csrc mstatus, %0" :: "r"(1u << 3));
    if (n_ext != 1) fail("unexpected trap or repeated interrupt");
    if ((ext_irq >> 2) != IRQ_UART || (ext_irq & 0x80000000u)) fail("meinext is not IRQ 1");
    if (got != 'q') fail("wrong character");
    uart_puts("IRQ PASS\r\n");
    while (UART_CSR & 2u) ;
    for (;;) ;
}
