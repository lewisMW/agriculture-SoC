/* sensing.c -- chip-level test of the sensing path, for simulation.
 *
 * The RTC is the 2025 RTC control (agriculture_soc_main/RTC/rtc_control_v1core.v
 * around RTC/rtc_control.v), with its own register map (opensoc.h): RTCDR 0x200,
 * RTCMR 0x204 (the armed match, read only), RTCLR 0x208 (a load lands on the
 * second tick after the write).
 *
 * Sets the RTC's tick fast (prescale 50: one "second" every 100 clocks),
 * checks that the time runs and that a LOAD sets it, then lets the RTC alarm
 * (every 2 ticks) start conversions with the sensing peripheral's interrupt
 * (IRQ 0, "sample in the FIFO") enabled. The interrupt handler reads the
 * samples. After three it stops polling and prints them, then prints
 * "SENSING PASS" or "SENSING FAIL <why>".
 */
#include "opensoc.h"

#define N_WANT 3

static volatile uint32_t nsamples;
static volatile uint32_t samples[8];
static volatile uint32_t nirq;

__attribute__((interrupt("machine"), aligned(4)))
void isr(void) {
    nirq++;
    while (SENS_STATUS & 3u) {          /* FIFO not empty */
        uint32_t s = SENS_MEAS_LO;      /* reading pops the FIFO */
        if (nsamples < 8) samples[nsamples] = s;
        nsamples++;
    }
    if (nsamples >= N_WANT) {
        SENS_RTC_CTRL = 0;              /* polling off */
        SENS_IRQ_ENABLE = 0;
    }
}

static void fail(const char *why) {
    uart_puts("SENSING FAIL ");
    uart_puts(why);
    uart_puts("\r\n");
    for (;;) ;
}

static void wait_us(uint32_t us) {
    uint32_t t = TIMER_MTIME;
    while (TIMER_MTIME - t < us) ;
}

int main(void) {
    uart_puts("sensing test\r\n");
    SENS_RTC_CTRL = 0;                  /* polling off while setting up */
    SENS_IRQ_ENABLE = 0;
    SENS_RTC_PRESCALE = 50;
    SENS_ALARM_OFF = 2;
    SENS_FIFO_CLEAR = 1;

    /* the time runs, and LOAD sets it (on the second tick, about 20 us) */
    uint32_t t0 = RTC_DR;
    wait_us(60);                        /* about 6 ticks */
    uint32_t t1 = RTC_DR;
    if (t1 <= t0) fail("rtc time does not run");
    RTC_LR = 1000;
    if (RTC_LR != 1000) fail("rtc load register");
    uint32_t t2 = RTC_DR, tw = TIMER_MTIME;
    while (t2 < 1000 && TIMER_MTIME - tw < 40) t2 = RTC_DR;
    if (t2 < 1000 || t2 > 1001) fail("rtc load");
    if (SENS_ALARM_OFF != 2) fail("rtc alarm period");
    uart_puts("rtc time ok: ");
    uart_puthex(t0, 8); uart_putc(' ');
    uart_puthex(t1, 8); uart_putc(' ');
    uart_puthex(t2, 8); uart_puts("\r\n");

    /* interrupt: IRQ 0 in Hazard3's enable array, machine external interrupts */
    SENS_FIFO_CLEAR = 1;
    asm volatile ("csrw mtvec, %0" :: "r"(isr));
    asm volatile ("csrw 0xbe0, %0" :: "r"((1u << (16 + IRQ_SENSING)) | 0u));  /* meiea */
    asm volatile ("csrs mie, %0" :: "r"(1u << 11));
    asm volatile ("csrs mstatus, %0" :: "r"(1u << 3));
    SENS_IRQ_ENABLE = 1;                /* interrupt while the FIFO holds a sample */
    SENS_RTC_CTRL = 1;                  /* polling on: each alarm starts a conversion */

    uint32_t start = TIMER_MTIME;
    while (nsamples < N_WANT)
        if (TIMER_MTIME - start > 2000) fail("timeout: no samples");
    asm volatile ("csrc mstatus, %0" :: "r"(1u << 3));
    uint32_t tn = RTC_DR, mr = RTC_MR;  /* the last arm: match = time + period - 1 */

    for (uint32_t i = 0; i < N_WANT; i++) {
        uart_puts("sample ");
        uart_puthex(samples[i], 2);
        uart_puts("\r\n");
        if (samples[i] > 0xff) fail("sample wider than 8 bits");
        if (samples[i] < 0x10 || samples[i] > 0xf0) fail("sample implausible");
    }
    if (nirq == 0) fail("no interrupt");
    if (tn < 1000 + 2 * N_WANT) fail("rtc time after the alarms");
    if (mr + 4 < tn || mr > tn + 2) fail("rtc match not near the time");
    uart_puts("SENSING PASS\r\n");
    while (UART_CSR & 2u) ;
    for (;;) ;
}
