/*
 * sensing_trim.h -- the ADC trim read-back and trim override registers of the
 * sensing peripheral (module adc_apb_wrapper_rev2; register map in the header
 * of agriculture_soc_main/Wrapper/adc_apb_wrapper_rev1.v and _rev2.v).
 *
 * Self-contained: only <stdint.h>. Every name starts with SENSING_ADC_TRIM or
 * sensing_adc_trim, so this file can sit beside the project's own sensing
 * header. Offsets are byte offsets from the peripheral's base address, which
 * the caller passes in (the project's sensing header has it). That header
 * (nanosoc/system/testcodes/sensing_ip.h) also names these registers, as
 * fields adc_trima .. adc_trim_ovr and macros SENSING_TRIM_*: the same values.
 *
 * Each converter (ADC instance i, 0 .. NUM_ADC_INSTANCES-1) has one byte lane
 * in every register below: its five-bit code is in bits [8i+4:8i].
 *
 *   0x130 trima      (RO) the code on instance i's macro pin trima, in the
 *                         macro's sense: the complement of the calibration's
 *                         code, or the override while it is on (the
 *                         calibration's own code cannot be read then).
 *   0x134 trimb      (RO) the code on the macro pin trimb: the code the
 *                         calibration found (16 after reset), or the override.
 *                         0 or 31 after a calibration: it ran to an end stop.
 *                         An instance held in adc_inst_rst (0x124) reads 31
 *                         (0x130) and 0 (0x134): that is not an end stop.
 *                         Read with the converter idle: during a calibration
 *                         a read can be torn.
 *   0x138 trima_ovr  (RW) the trima code the macro takes while overridden.
 *   0x13C trimb_ovr  (RW) the trimb code the macro takes while overridden.
 *                         (both: byte lanes, a write changes only the lanes it
 *                         strobes; reset 0)
 *   0x140 ovr_en     (RW) bit i = 1: instance i's macro takes trima_ovr and
 *                         trimb_ovr instead of its calibration's codes (reset 0).
 *
 * Change the override registers only while the converter is idle, and read 0x130 / 0x134 only then: IDLE MEANS
 * THE CONVERTERS HAVE STOPPED, which status[3:2] (0x004) reading 0 does NOT say (sensing_adc_trim_wait_quiet()
 * below). The three functions here wait for it themselves.
 */
#ifndef SENSING_ADC_TRIM_H
#define SENSING_ADC_TRIM_H

#include <stdint.h>

#define SENSING_ADC_TRIM_A_OFFSET        0x130u  /* RO: codes on the macros' trima pins */
#define SENSING_ADC_TRIM_B_OFFSET        0x134u  /* RO: codes on the macros' trimb pins (calibration result) */
#define SENSING_ADC_TRIM_A_OVR_OFFSET    0x138u  /* RW: override codes for trima */
#define SENSING_ADC_TRIM_B_OVR_OFFSET    0x13Cu  /* RW: override codes for trimb */
#define SENSING_ADC_TRIM_OVR_EN_OFFSET   0x140u  /* RW: bit i enables instance i's override */

#define SENSING_ADC_TRIM_MASK            0x1Fu   /* five bits per lane */
#define SENSING_ADC_TRIM_RESET           16u     /* the calibration code after reset (trimb lane) */
#define SENSING_ADC_TRIM_END_LO          0u      /* end stops of a calibration */
#define SENSING_ADC_TRIM_END_HI          31u

/* instance i's code in a register value v */
#define SENSING_ADC_TRIM_LANE(v, i)      (((uint32_t)(v) >> (8u * (uint32_t)(i))) & SENSING_ADC_TRIM_MASK)
/* a register value with code c in instance i's lane */
#define SENSING_ADC_TRIM_TO_LANE(c, i)   (((uint32_t)(c) & SENSING_ADC_TRIM_MASK) << (8u * (uint32_t)(i)))
/* 1 when a calibration code sits at an end stop (meaningful after a calibration,
 * with the override off and the instance not held in adc_inst_rst) */
#define SENSING_ADC_TRIM_AT_END(c)       ((((c) & SENSING_ADC_TRIM_MASK) == SENSING_ADC_TRIM_END_LO) || \
                                          (((c) & SENSING_ADC_TRIM_MASK) == SENSING_ADC_TRIM_END_HI))

/* the register at offset off of the peripheral at base */
#define SENSING_ADC_TRIM_REG(base, off)  (*(volatile uint32_t *)((uintptr_t)(base) + (off)))

/* THE CONVERTERS REALLY STOPPED. status[3:2] (0x004) reads 0 while a SECOND conversion, or after a calibration
 * trigger a SECOND CALIBRATION, still runs: the state machine holds the converters' enable until it has seen the
 * first result, so they start a second one, which nobody reads. A second calibration searches the trims again from
 * the start (0x130 / 0x134 then show its trial codes), ends on the inputs it sees by then, and an override switched
 * on meanwhile makes it search on the override's codes: either way the calibration is replaced. No register tells
 * when the second run ends. This waits for status idle and then a bound computed from the two divider registers,
 * a calibration's length: 82 x s + 4 x c PCLK cycles (c = adc_clkdiv 0x110, 4 when it reads 0; s = adc_samplediv
 * 0x114, or c when it reads 0; measured on the block RTL, agriculture_soc_main/Wrapper/sens_quiet_tb.sv: the
 * second calibration ends 651 of 672 cycles after status idle at the reset values). Each read of the status
 * register is an APB transfer of 2 PCLK cycles or more, so half as many reads are enough at any processor clock.
 * At the reset values (4, 8): 672 cycles, 67 us at 10 MHz. */
#define SENSING_ADC_TRIM_R_STATUS        0x004u
#define SENSING_ADC_TRIM_R_CLKDIV        0x110u
#define SENSING_ADC_TRIM_R_SAMPLEDIV     0x114u
/* sensing_adc_wait_stopped(base, cal): status idle (-1 when it is not after 400000 polls), then the bound for what ran
 * (0): cal 0 a conversion, 2 x s + 20 x c; cal 1 a calibration, 82 x s + 4 x c (the bound above). One copy, not inlined: the
 * small test programs have little room. sensing_adc_trim_wait_quiet(base) is it with a calibration's bound. */
static int sensing_adc_wait_stopped(uintptr_t base, int cal) __attribute__((noinline, unused));
static int sensing_adc_wait_stopped(uintptr_t base, int cal)
{
    uint32_t c = SENSING_ADC_TRIM_REG(base, SENSING_ADC_TRIM_R_CLKDIV) & 0xFFu;
    uint32_t s = SENSING_ADC_TRIM_REG(base, SENSING_ADC_TRIM_R_SAMPLEDIV) & 0xFFu, n = 400000u;
    while (SENSING_ADC_TRIM_REG(base, SENSING_ADC_TRIM_R_STATUS) & 0x0Cu)                       /* status idle */
        if (--n == 0u) return -1;
    if (c == 0u) c = 4u;
    if (s == 0u) s = c;
    for (n = cal ? 41u * s + 2u * c + 1u : s + 10u * c + 1u; n; n--)     /* half the bound in reads, and one more */
        (void)SENSING_ADC_TRIM_REG(base, SENSING_ADC_TRIM_R_STATUS);
    return 0;
}
#define sensing_adc_trim_wait_quiet(base) ((void)sensing_adc_wait_stopped((base), 1))

/* Read both codes of instance i (after a calibration: *b is the calibration's code). Waits for the converters to
 * stop first (sensing_adc_trim_wait_quiet). */
static inline void sensing_adc_trim_read(uintptr_t base, unsigned i, uint32_t *a, uint32_t *b)
{
    sensing_adc_trim_wait_quiet(base);
    *a = SENSING_ADC_TRIM_LANE(SENSING_ADC_TRIM_REG(base, SENSING_ADC_TRIM_A_OFFSET), i);
    *b = SENSING_ADC_TRIM_LANE(SENSING_ADC_TRIM_REG(base, SENSING_ADC_TRIM_B_OFFSET), i);
}

/* Give instance i the codes a (trima pin) and b (trimb pin) and switch its
 * override on. Waits for the converters to stop first (a calibration's second
 * run would otherwise search on these codes). The writes strobe a full
 * word, so they set every lane: the other lanes are read first and written back. */
static inline void sensing_adc_trim_override(uintptr_t base, unsigned i, uint32_t a, uint32_t b)
{
    uint32_t keep = ~SENSING_ADC_TRIM_TO_LANE(SENSING_ADC_TRIM_MASK, i), va, vb;
    sensing_adc_trim_wait_quiet(base);
    va = SENSING_ADC_TRIM_REG(base, SENSING_ADC_TRIM_A_OVR_OFFSET) & keep;
    vb = SENSING_ADC_TRIM_REG(base, SENSING_ADC_TRIM_B_OVR_OFFSET) & keep;
    SENSING_ADC_TRIM_REG(base, SENSING_ADC_TRIM_A_OVR_OFFSET) = va | SENSING_ADC_TRIM_TO_LANE(a, i);
    SENSING_ADC_TRIM_REG(base, SENSING_ADC_TRIM_B_OVR_OFFSET) = vb | SENSING_ADC_TRIM_TO_LANE(b, i);
    SENSING_ADC_TRIM_REG(base, SENSING_ADC_TRIM_OVR_EN_OFFSET) |= (1u << i);
}

/* Switch instance i's override off: it takes its calibration's codes again. Waits for the converters to stop. */
static inline void sensing_adc_trim_release(uintptr_t base, unsigned i)
{
    sensing_adc_trim_wait_quiet(base);
    SENSING_ADC_TRIM_REG(base, SENSING_ADC_TRIM_OVR_EN_OFFSET) &= ~(1u << i);
}

#endif /* SENSING_ADC_TRIM_H */
