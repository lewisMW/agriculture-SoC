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
 * Change the override registers only while the converter is idle.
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

/* Read both codes of instance i (after a calibration: *b is the calibration's code). */
static inline void sensing_adc_trim_read(uintptr_t base, unsigned i, uint32_t *a, uint32_t *b)
{
    *a = SENSING_ADC_TRIM_LANE(SENSING_ADC_TRIM_REG(base, SENSING_ADC_TRIM_A_OFFSET), i);
    *b = SENSING_ADC_TRIM_LANE(SENSING_ADC_TRIM_REG(base, SENSING_ADC_TRIM_B_OFFSET), i);
}

/* Give instance i the codes a (trima pin) and b (trimb pin) and switch its
 * override on. Call only while the converter is idle. The writes strobe a full
 * word, so they set every lane: the other lanes are read first and written back. */
static inline void sensing_adc_trim_override(uintptr_t base, unsigned i, uint32_t a, uint32_t b)
{
    uint32_t keep = ~SENSING_ADC_TRIM_TO_LANE(SENSING_ADC_TRIM_MASK, i);
    uint32_t va = SENSING_ADC_TRIM_REG(base, SENSING_ADC_TRIM_A_OVR_OFFSET) & keep;
    uint32_t vb = SENSING_ADC_TRIM_REG(base, SENSING_ADC_TRIM_B_OVR_OFFSET) & keep;
    SENSING_ADC_TRIM_REG(base, SENSING_ADC_TRIM_A_OVR_OFFSET) = va | SENSING_ADC_TRIM_TO_LANE(a, i);
    SENSING_ADC_TRIM_REG(base, SENSING_ADC_TRIM_B_OVR_OFFSET) = vb | SENSING_ADC_TRIM_TO_LANE(b, i);
    SENSING_ADC_TRIM_REG(base, SENSING_ADC_TRIM_OVR_EN_OFFSET) |= (1u << i);
}

/* Switch instance i's override off: it takes its calibration's codes again. */
static inline void sensing_adc_trim_release(uintptr_t base, unsigned i)
{
    SENSING_ADC_TRIM_REG(base, SENSING_ADC_TRIM_OVR_EN_OFFSET) &= ~(1u << i);
}

#endif /* SENSING_ADC_TRIM_H */
