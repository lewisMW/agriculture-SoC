/* io.c -- pad test for simulation: the GPIO outputs and inputs on their pads
 * and the UART receiver. The bench answers each step (sim/tb_opensoc.v, test
 * "io"):
 *   "gpio out A"  all 22 general GPIO outputs enabled, pattern 0x2aaaaa: the
 *                 bench checks the pads
 *   "gpio out B"  pattern 0x155555
 *   "gpio in"     outputs off; the bench drives a pattern on the pads, then
 *                 sends 'g' on the UART; the program prints "in <hex>"
 *   "uart"        the program echoes the next three characters it receives
 *                 as "rx <c><c><c>"
 * then "IO DONE". */
#include "opensoc.h"

#define GEN_MASK 0x3fffffu      /* bits 0-21: the general GPIO pads */

static char uart_getc(void) {
    while (UART_FSTAT & (1u << 25)) ;   /* RX FIFO empty */
    return (char)UART_RX;
}

static void wait_us(uint32_t us) {
    uint32_t t = TIMER_MTIME;
    while (TIMER_MTIME - t < us) ;
}

int main(void) {
    GPIO_OUT = GPIO_LED | 0x2aaaaau;
    GPIO_OE  = GPIO_LED | GEN_MASK;
    uart_puts("gpio out A\r\n");
    while (UART_CSR & 2u) ;
    wait_us(200);
    GPIO_OUT = GPIO_LED | 0x155555u;
    uart_puts("gpio out B\r\n");
    while (UART_CSR & 2u) ;
    wait_us(200);
    GPIO_OE = GPIO_LED;
    uart_puts("gpio in\r\n");
    (void)uart_getc();                  /* the bench's go-ahead */
    uart_puts("in ");
    uart_puthex(GPIO_IN & GEN_MASK, 6);
    uart_puts("\r\nuart\r\n");
    char a = uart_getc(), b = uart_getc(), c = uart_getc();
    uart_puts("rx ");
    uart_putc(a); uart_putc(b); uart_putc(c);
    uart_puts("\r\nIO DONE\r\n");
    while (UART_CSR & 2u) ;
    for (;;) ;
}
