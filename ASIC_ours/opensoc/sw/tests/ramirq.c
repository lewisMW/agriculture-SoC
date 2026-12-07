/* ramirq.c -- interrupts that arrive while the processor waits on a RAM read
 * (simulation; sim/tb_opensoc.v test "ramirq"). The program runs a RAM test
 * from RAM (every instruction fetch and every load is a RAM read with a wait
 * state) with the machine timer interrupt enabled but the timer itself never
 * due. The bench forces the timer interrupt line high in the address phase or
 * in the wait state of RAM reads; the handler acknowledges each one on GPIO
 * pad 0 (it toggles bit 0), waits until the bench has released the line
 * (mip.mtip clear) and returns. The program prints "ramirq <count>" and
 * "RAMIRQ PASS" if the RAM test held throughout, else "RAMIRQ FAIL ...". */
#include "opensoc.h"

#define TIMER_MTIMECMP   REG32(TIMER_BASE + 0x10)
#define TIMER_MTIMECMPH  REG32(TIMER_BASE + 0x14)
#define LO      0x20000800u
#define RAM_END 0x20002000u

static volatile uint32_t n_irq;

__attribute__((interrupt("machine"), aligned(4)))
void isr(void) {
    uint32_t mcause, mip;
    asm volatile ("csrr %0, mcause" : "=r"(mcause));
    if (mcause != 0x80000007u) {
        uart_puts("RAMIRQ FAIL unexpected trap\r\n");
        for (;;) ;
    }
    n_irq++;
    GPIO_OUT ^= 1u;                         /* acknowledge on pad 0 */
    do asm volatile ("csrr %0, mip" : "=r"(mip)); while (mip & (1u << 7));
}

static void fail(uint32_t a, uint32_t got, uint32_t exp) {
    uart_puts("RAMIRQ FAIL ");
    uart_puthex(a, 8); uart_putc(' ');
    uart_puthex(got, 8); uart_putc(' ');
    uart_puthex(exp, 8); uart_puts("\r\n");
    for (;;) ;
}

static uint32_t pat(uint32_t a, uint32_t k) { return (a * 0x9E3779B1u) ^ (a >> 7) ^ k; }

int main(void) {
    uart_puts("ramirq\r\n");
    GPIO_OUT = GPIO_LED;
    GPIO_OE  = GPIO_LED | 1u;
    TIMER_MTIMECMPH = 0xffffffffu;          /* the timer itself is never due */
    TIMER_MTIMECMP  = 0xffffffffu;
    asm volatile ("csrw mtvec, %0" :: "r"(isr));
    asm volatile ("csrs mie, %0" :: "r"(1u << 7));
    asm volatile ("csrs mstatus, %0" :: "r"(1u << 3));
    uart_puts("ramirq go\r\n");
    while (UART_CSR & 2u) ;
    for (uint32_t k = 0; k < 3; k++) {
        for (uint32_t a = LO; a < RAM_END; a += 4) REG32(a) = pat(a, k);
        for (uint32_t a = LO; a < RAM_END; a += 4) if (REG32(a) != pat(a, k)) fail(a, REG32(a), pat(a, k));
        for (uint32_t a = LO; a < LO + 512; a += 4) {
            *(volatile uint8_t *)(a + 1) = 0x5A;
            uint32_t exp = (pat(a, k) & 0xffff00ffu) | 0x5A00u;
            if (REG32(a) != exp) fail(a, REG32(a), exp);
        }
    }
    asm volatile ("csrc mstatus, %0" :: "r"(1u << 3));
    uart_puts("ramirq ");
    uart_puthex(n_irq, 8);
    uart_puts("\r\nRAMIRQ PASS\r\n");
    while (UART_CSR & 2u) ;
    for (;;) ;
}
