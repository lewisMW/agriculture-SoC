#ifndef SENSING_IP_H
#define SENSING_IP_H

#include <stdint.h>

#define SENSING_IP_REGS_BASE        (0x60000000)

typedef struct 
{
    volatile uint32_t RESERVED0;         // 0x000 - (unused or reserved)
    volatile uint32_t status_reg;        // 0x004
    volatile uint32_t measurement_high;  // 0x008
    volatile uint32_t measurement_low;   // 0x00C - one sample: ADC instance i in [8i+7:8i] (SENSING_SAMPLE_LANE); reading pops the FIFO
    volatile uint32_t RESERVED1[60];     // 0x010 padding to 0x100
    volatile uint32_t pll_control;       // 0x100
    volatile uint32_t amux;              // 0x104
    volatile uint32_t adc_trigger;       // 0x108 - bit0=1 -> manual one-shot sample
    volatile uint32_t adc_cal;           // 0x10C - [n-1:0] a LEVEL: while bit i = 1 EVERY conversion instance i starts calibrates (its lane reads 0x00; a trigger runs two); set, trigger once, clear (BOARD.md C1-C3; sensing_calibrate() in sensing_driver.h)
    volatile uint32_t adc_clkdiv;        // 0x110 - [7:0] system-clock cycles per half period of the ADC clock (reset 4)
    volatile uint32_t adc_samplediv;     // 0x114 - [7:0] the same while the ADC samples; 0 = as adc_clkdiv (reset 8)
    volatile uint32_t irq_enable;        // 0x118 - interrupt enables: [0] FIFO holds a sample, [1] FIFO full (reset 0)
    volatile uint32_t adc_inst_en;       // 0x11C - [n-1:0] ADC instance enables (reset all 1 on the first peripheral, 0 on the second); change only with polling paused and the converters stopped (BOARD.md T4); on 17m 0b1010 is the first sensing write (U1)
    volatile uint32_t adc_inst_num;      // 0x120 - (RO) number of ADC instances n, 1..4
    volatile uint32_t adc_inst_rst;      // 0x124 - [n-1:0] bit i = 1 holds ADC instance i in reset (reset 0); calibrate it again after the release. HOLD a bit at least 2 x max(clkdiv, samplediv) + 4 clocks (52 us at 10 MHz covers every setting) before writing 0: it is sampled on the ADC clock, and a write and 0 back to back is usually missed (sensing_adc_inst_reset() in ASIC_ours/openframe/sw/sensing_adc.h)
    volatile uint32_t RESERVED2[2];      // 0x128 padding to 0x130
    volatile uint32_t adc_trima;         // 0x130 - (RO) the code on ADC instance i's macro pin trima in [8i+4:8i] (SENSING_TRIM_LANE): the complement of its calibration code, or the override
    volatile uint32_t adc_trimb;         // 0x134 - (RO) the code on the macro pin trimb: the code instance i's calibration found (16 after reset; 0 or 31: it ran to an end stop), or the override
    volatile uint32_t adc_trima_ovr;     // 0x138 - instance i's trima code in [8i+4:8i] while its adc_trim_ovr bit is set (reset 0)
    volatile uint32_t adc_trimb_ovr;     // 0x13C - the same for trimb (reset 0)
    volatile uint32_t adc_trim_ovr;      // 0x140 - [n-1:0] bit i = 1: instance i's macro takes adc_trima_ovr/adc_trimb_ovr, not its calibration's codes (reset 0); change only while the ADC is idle
    volatile uint32_t RESERVED3[47];     // 0x144 padding to 0x200
    volatile uint32_t rtc_dr;            // 0x200 - RTC Data Register
    volatile uint32_t rtc_mr;            // 0x204 - RTC Match Register
    volatile uint32_t rtc_lr;            // 0x208 - RTC Load Register (a time loaded before the first tick after power-on, up to 1 s, reads back in rtc_dr only after that tick)
    volatile uint32_t rtc_cr;            // 0x20C - RTC Control Register: start is set-only here (a write of 0 is ignored, FIX-3)
    volatile uint32_t rtc_imsc;          // 0x210 - RTC Interrupt Mask Set or Clear
    volatile uint32_t rtc_ris;           // 0x214 - RTC Raw Interrupt Status
    volatile uint32_t rtc_mis;           // 0x218 - RTC Masked Interrupt Status
    volatile uint32_t rtc_icr;           // 0x21C - RTC Interrupt Clear Register
    volatile uint32_t fifo_clear;        // 0x220 - Clear FIFO Register (any write flushes)
    volatile uint32_t rtc_alarm_offset;  // 0x224 - polling period in RTC seconds
    volatile uint32_t rtc_ctrl;          // 0x228 - bit0 = autonomous-polling enable (reset 1)
    volatile uint32_t rtc_prescale;      // 0x22C - system-clock cycles per half period of the RTC's 1 Hz tick; reset by power-on only (a value written survives warm and watchdog resets); never below 16 (BOARD.md T5)
} sensing_ip_regs_t;
#define SENSING_IP_REGS ((volatile sensing_ip_regs_t *) SENSING_IP_REGS_BASE)


// STATUS_REG
#define STATUS_FIFO_MASK      0x03
#define STATUS_ADC_MASK       0x0C
#define STATUS_ADC_SHIFT      2
#define STATUS_FIFO_DROP_MASK 0x10   // [4] last sample dropped (FIFO was full)
#define STATUS_RTC_INTR_MASK  0x20   // [5] RTC match pending: a status bit only, no RTC interrupt reaches the processor (poll it, or use the sample interrupt)
#define STATUS_ADC_TIMEOUT_MASK 0x40 // [6] last conversion timed out (FIX-2); clears on the next written sample

#define STATUS_FIFO_EMPTY     0x00
#define STATUS_FIFO_READY     0x01
#define STATUS_FIFO_FULL      0x02

#define STATUS_ADC_IDLE       0x00
#define STATUS_ADC_RUNNING    0x01

// ADC_CAL
#define ADC_CAL_ENABLE        0x01   // instance 0 (on 17m the thin-oxide converter: calibrate (1u << 1) | (1u << 3)); instance i is (1u << i)

// ADC_TRIGGER
#define ADC_TRIGGER_ONESHOT   0x01

// IRQ_ENABLE (0x118). The interrupt is level: it stays high while an enabled
// condition holds, so the handler reads the samples out (or clears the enable)
// before it returns. It is the processor's interrupt 11, EXP0_Handler.
#define SENSING_IRQ_SAMPLE_READY 0x01   // bit0: the FIFO holds at least one sample
#define SENSING_IRQ_FIFO_FULL    0x02   // bit1: the FIFO is full
#define SENSING_IRQn             11     // NVIC interrupt number

// ADC_CLKDIV, ADC_SAMPLEDIV (0x110, 0x114): the reset values
#define SENSING_ADC_CLKDIV_RESET    4u
#define SENSING_ADC_SAMPLEDIV_RESET 8u

// RTC_CTRL (0x228)
#define RTC_CTRL_POLL_ENABLE  0x01   // bit0: 1 = autonomous polling on (reset), 0 = paused

// RTC_PRESCALE (0x22C): half the system clock frequency in Hz gives a 1 Hz tick,
// and that is the register's reset value for the chip's intended clock. A
// program that counts RTC seconds in simulation cannot wait for real seconds:
// it writes SENSING_RTC_PRESCALE_FAST first, which makes a "second" 100 clocks.
#ifndef SENSING_RTC_PRESCALE_FAST
#define SENSING_RTC_PRESCALE_FAST 50u
#endif
// The register's reset value: 1 Hz from 10 MHz. A build for a board with a
// different clock passes its value with -D (e.g. 12500000u at 25 MHz).
#ifndef SENSING_RTC_PRESCALE_RESET
#define SENSING_RTC_PRESCALE_RESET 5000000u
#endif

// MEASUREMENT_LO: one 8-bit result per ADC instance, all from the same capture.
// A disabled instance's lane reads 0.
#define SENSING_SAMPLE_LANE(sample, i) (((sample) >> (8u * (i))) & 0xFFu)

// ADC_TRIMA, ADC_TRIMB (0x130, 0x134, read-only) and their override
// ADC_TRIMA_OVR, ADC_TRIMB_OVR, ADC_TRIM_OVR (0x138, 0x13C, 0x140): one byte
// lane per ADC instance, its 5-bit comparator trim code in bits [8i+4:8i].
// adc_trimb is the code instance i's calibration found; adc_trima, the code on
// the macro's other trim pin, is its complement (31 - code). After a reset
// they read 16 and 15. A calibration that ends with adc_trimb at 0 or 31 ran to
// an end stop: that converter's offset is outside the trim's range. Setting
// bit i of adc_trim_ovr gives instance i's macro the codes in its lanes of
// adc_trima_ovr and adc_trimb_ovr instead (the read-back registers then show
// them); clearing it gives the calibration's codes back. A calibration does not
// clear the override. Same registers as ASIC_ours/openframe/sw/sensing_trim.h.
#define SENSING_TRIM_MASK       0x1Fu   // five bits per lane
#define SENSING_TRIM_RESET      16u     // adc_trimb after reset (adc_trima reads 31 - 16 = 15)
#define SENSING_TRIM_END_LO     0u      // the end stops of a calibration
#define SENSING_TRIM_END_HI     31u
#define SENSING_TRIM_LANE(v, i)       (((v) >> (8u * (i))) & SENSING_TRIM_MASK)   // instance i's code in a register value
#define SENSING_TRIM_TO_LANE(c, i)    (((c) & SENSING_TRIM_MASK) << (8u * (i)))   // a register value with code c in instance i's lane
#define SENSING_TRIM_AT_END(c)        ((((c) & SENSING_TRIM_MASK) == SENSING_TRIM_END_LO) || \
                                       (((c) & SENSING_TRIM_MASK) == SENSING_TRIM_END_HI))

#define GET_FIFO_STATUS(status_reg)    ((status_reg) & STATUS_FIFO_MASK)
#define GET_ADC_STATUS(status_reg)     (((status_reg) & STATUS_ADC_MASK) >> STATUS_ADC_SHIFT)

#endif // SENSING_IP_H