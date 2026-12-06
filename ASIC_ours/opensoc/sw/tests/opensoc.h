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
/* its RTC (agriculture_soc_main/RTC/rtc_control_v1core.v around RTC/rtc_control.v,
   the 2025 RTC control: the PL031's offsets; README "RTC" says what each does here) */
#define RTC_DR           REG32(SENS_BASE + 0x200)   /* the time, seconds (read only) */
#define RTC_MR           REG32(SENS_BASE + 0x204)   /* the armed alarm match: time + period - 1 (read only) */
#define RTC_LR           REG32(SENS_BASE + 0x208)   /* write: load the time (lands on the 2nd tick); read: last written */
#define RTC_CR           REG32(SENS_BASE + 0x20c)   /* bit 0 counter enable: reads 1, writes cannot clear it */
#define RTC_IMSC         REG32(SENS_BASE + 0x210)   /* bit 0 alarm interrupt mask (set at every arm) */
#define RTC_RIS          REG32(SENS_BASE + 0x214)   /* bit 0 raw alarm flag (read only) */
#define RTC_MIS          REG32(SENS_BASE + 0x218)   /* bit 0 flag AND mask (read only) */
#define RTC_ICR          REG32(SENS_BASE + 0x21c)   /* write 1: clear the flag; drops a pending alarm */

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
