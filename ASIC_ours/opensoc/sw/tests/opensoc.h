/* opensoc.h -- register addresses of the open SoC, for the test programs.
   See ASIC_ours/opensoc/README.md for the memory map. */
#ifndef OPENSOC_H
#define OPENSOC_H
#include <stdint.h>

#define REG32(a) (*(volatile uint32_t *)(a))

/* UART (libfpga uart_mini) */
#define UART_BASE   0x40000000u
#define UART_CSR    REG32(UART_BASE + 0x00)
#define UART_DIV    REG32(UART_BASE + 0x04)
#define UART_FSTAT  REG32(UART_BASE + 0x08)
#define UART_TX     REG32(UART_BASE + 0x0c)
#define UART_RX     REG32(UART_BASE + 0x10)
#define UART_FSTAT_TXFULL (1u << 8)

/* RISC-V timer: mtime counts microseconds */
#define TIMER_BASE  0x40001000u
#define TIMER_CTRL  REG32(TIMER_BASE + 0x00)
#define TIMER_MTIME REG32(TIMER_BASE + 0x08)

/* GPIO */
#define GPIO_BASE   0x40002000u
#define GPIO_OUT    REG32(GPIO_BASE + 0x00)
#define GPIO_OE     REG32(GPIO_BASE + 0x04)
#define GPIO_IN     REG32(GPIO_BASE + 0x08)
#define GPIO_LED    (1u << 22)

/* sensing peripheral (adc_apb_wrapper_rev2) */
#define SENS_BASE        0x40004000u
#define SENS_STATUS      REG32(SENS_BASE + 0x004)
#define SENS_MEAS_LO     REG32(SENS_BASE + 0x00c)
#define SENS_IRQ_ENABLE  REG32(SENS_BASE + 0x118)
#define SENS_FIFO_CLEAR  REG32(SENS_BASE + 0x220)
#define SENS_ALARM_OFF   REG32(SENS_BASE + 0x224)
#define SENS_RTC_CTRL    REG32(SENS_BASE + 0x228)
#define SENS_RTC_PRESCALE REG32(SENS_BASE + 0x22c)
/* its RTC (rtl/rtc_control_2.v) */
#define RTC_TIME         REG32(SENS_BASE + 0x200)
#define RTC_ALARM        REG32(SENS_BASE + 0x204)
#define RTC_LOAD         REG32(SENS_BASE + 0x208)
#define RTC_STATUS       REG32(SENS_BASE + 0x210)
#define RTC_ELAPSED      REG32(SENS_BASE + 0x214)

/* Hazard3 external interrupt enable array: IRQ 0 sensing, IRQ 1 UART */
#define IRQ_SENSING 0
#define IRQ_UART    1

static inline void uart_putc(char c) {
    while (UART_FSTAT & UART_FSTAT_TXFULL) ;
    UART_TX = (uint8_t)c;
}
static inline void uart_puts(const char *s) {
    while (*s) uart_putc(*s++);
}
static inline void uart_puthex(uint32_t v, int digits) {
    for (int i = digits - 1; i >= 0; i--)
        uart_putc("0123456789abcdef"[(v >> (4 * i)) & 0xf]);
}
#endif
