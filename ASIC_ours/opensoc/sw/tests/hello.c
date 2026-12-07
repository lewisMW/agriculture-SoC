/* hello.c -- the smallest program for the flash boot test. */
#include "opensoc.h"
int main(void) {
    uart_puts("hello from flash\r\n");
    while (UART_CSR & 2u) ;     /* wait until sent */
    return 0;
}
