/*
 * sensing_adc.h -- more accuracy and a lower input common mode from the chip's six SAR converters (four on the
 * first sensing peripheral, two on the second), in firmware:
 * the "easy wins" of the 8 Dec 2026 ADC studies (../BOARD.md, rules A5, A7, T2, U2, U5). Header only, fixed point,
 * no floating point and no 64-bit arithmetic; needs <stdint.h> and ./sensing_trim.h (the trim registers).
 *
 *   sensing_adc_quiet()        polling off, the converters stopped, FIFO cleared: the state every function below
 *                              expects
 *   sensing_adc_wait_quiet()   the converters REALLY stopped: status[3:2] reading 0 is not that (see below)
 *   sensing_adc_select()       which converters convert (0x11C), written only while they are stopped (BOARD.md T4)
 *   sensing_adc_inst_reset()   reset converters through adc_inst_rst (0x124): the bits HELD long enough to be seen
 *                              (a write of the bits and then 0 back to back is usually missed), then released
 *   sensing_adc_convert()      one manual trigger, the sample word (all lanes)
 *   sensing_adc_dither_mean()  dithered average (U5): N conversions with each selected converter's comparator trim
 *                              stepped symmetrically about its centre through the override registers (0x138-0x140),
 *                              the mean code of each lane in 1/256 code (Q8); the override registers are restored
 *   sensing_adc_offset_q8()    the offset of a converter from a dithered mean taken with the board's zero switch
 *                              closed (A7), in Q8 codes; works beyond the trim's +-34 mV range
 *   sensing_adc_uv()           a Q8 code (offset subtracted) to microvolts of VINP - VINN, with the converters' gain
 *                              (U2: 1 + 0.0146) taken out
 *   sensing_adc_set_timing()   adc_clkdiv / adc_samplediv for the lowest common mode a sensor reaches (A5, T2)
 *
 * The dither (the accuracy study's recipe): the trim's two pins carry a and b units (a code c carries
 * (c >> 1) + (c & 1) units; the calibration's complementary codes sum to 16 units); conversion k uses
 * a = a0 + u/2 and b = b0 - u/2 with u = -2h, -2h + 2, ..., +2h (2h + 1 conversions), so the threshold moves by
 * u units (about 2.1 mV each on the extracted macros) and the total stays at 16. h = 3 gives 7 conversions
 * (about 3.1 mV worst static error), h = 8 gives 17 (about 1.9 mV), against 8.5 mV for one conversion.
 * Centre: the calibrated codes (SENSING_ADC_CENTRE_CAL), or the balance, 8 units a side
 * (SENSING_ADC_CENTRE_BAL, the study's advice for 17 points, with the offset measured digitally).
 * A converter on comparator_bin (sar_macro_zg2) or comparator_binw (sar_macro_zg4): 32 trim levels, binary weights; which lanes
 * have it: sensing_adc_bin_lanes() below) has no units: there the dither steps the CODE and keeps the two pins'
 * codes complementary, trima = 31 - k and trimb = k with k = k0 + j, j = -h .. +h (2h + 1 conversions, one level a
 * step: 1.3 to 3.1 mV at a common mode of 0.9 V, mean 2.3; about twice at 1.2 V). Centre k0: the calibrated code
 * (the trimb pin's, SENSING_ADC_CENTRE_CAL) or the reset code 16 (SENSING_ADC_CENTRE_BAL; on comparator_bin it
 * is within a level of the balance). h = 8 then spans about +-19 mV at 0.9 V (+-34 mV with units).
 *
 * Every function takes the peripheral's base address (SENSING_IP_REGS_BASE, 0x60000000, in the project's sensing
 * header). Costs, and the test that runs it: ./README.md ("sensing_adc.h").
 *
 * The second sensing peripheral (a chip built with OF_HARDEN_ADC2ND): the same register map at
 * SENSING_ADC_2ND_BASE, so every function here and in sensing_trim.h works on it with that base. What differs:
 *   - two converters, each on an input pair of its own (converter 0: pads 22 (VINP) / 23 (VINN), converter 1:
 *     pads 10 (VINP) / 11 (VINN)). Those pads cost port 1 bit 12 (no pad: it reads 0); port 1 bits 6 and 7, the
 *     host link's HOSTIO4 data 3 and its mode strap, move from pads 10 and 11 to pads 32 and 33 (header J10.9 and
 *     J10.8), which costs port 0 bits 8 and 9 (no pad: they read 0);
 *   - on a chip from this tree, a reference of its own: pad 14 (header J10.27) is the reference of its two
 *     converters, pad 15 stays the first peripheral's four's. The flash-programming strap FLASH_PROG is then
 *     pad 35 (header J10.6) and port 0 bit 11 has no pad (it reads 0). (Build 10 and the builds before this
 *     tree had one reference pin, pad 15, for all six converters and FLASH_PROG on pad 14.);
 *     adc_inst_num (0x120) reads 2, a sample has two lanes (bits 15:0), masks are 0x1, 0x2, 0x3;
 *   - adc_inst_en (0x11C) resets to 0: nothing converts until sensing_adc_select(SENSING_ADC_2ND_BASE, mask).
 *     Its polling resets on like the first's, so until then each poll ends in the conversion time-out
 *     (status bit 6) and stores nothing: call sensing_adc_quiet() on it first, or enable its converters;
 *   - its rtc_prescale register (0x22C) has no effect: the RTC tick of both peripherals is the first's;
 *   - its RTC (0x200-0x21C) is the first team's RTC control, at the first peripheral's offsets and names. What
 *     differs for firmware: a time load (RTCLR, 0x208) lands on the SECOND tick after the write (the fourth,
 *     just after power-on); a second RTCLR write within six ticks of the previous one is held back and passed
 *     on at the sixth tick after it (it lands two ticks later; of several such writes the last is kept), and
 *     RTCLR reads the previous value until then; RTCMR (0x204) is read-only and shows the armed match,
 *     time + period - 1; RTCRIS and RTCMIS (0x214, 0x218) stay 1 for up to three ticks after an alarm is
 *     served or RTCICR (0x21C) is written, and RTCICR drops a held alarm; each access there takes about 4 wait
 *     states (at most 21 seen in simulation). The alarm period (0x224) and the polling switch (0x228) work as
 *     the first's.
 *     NEVER SET THE FIRST PERIPHERAL'S rtc_prescale BELOW 16 (SENSING_ADC_R_RTC_PRESCALE at
 *     SENSING_IP_REGS_BASE, SENSING_ADC_PRESCALE_MIN; a tick of at least 32 clock cycles). On build 10, at 0 or 1
 *     a read of this RTC's time register (RTCDR, 0x60001200) does not return until reset: the processor waits
 *     on the bus. A chip built from this tree completes that read within about 50 clock cycles, but the time
 *     it returns is then not reliable; on both, this RTC's alarm stops at 0 or 1;
 *   - its interrupt is interrupt 12 at the processor (the first's is 11);
 *   - register 0x100 (SENSING_ADC_R_AUX; reset 0) holds the control bits of its improved macros, where a
 *     build has them (SENSING_ADC_AUX_* below). A converter takes its bits only while it waits, and no
 *     conversion starts before it has: write them, then convert; a conversion under way is not disturbed;
 *   - a chip without it reads 0 everywhere in its window (adc_inst_num 0): sensing_adc_2nd_present().
 */
#ifndef SENSING_ADC_H
#define SENSING_ADC_H

#include <stdint.h>
#include "sensing_trim.h"

/* register offsets used here (the register map: agriculture_soc_main/Wrapper/adc_apb_wrapper_rev1.v) */
#define SENSING_ADC_R_STATUS     0x004u   /* [1:0] FIFO (0 empty), [3:2] ADC (0 idle) */
/* Two flags in the status register, on a chip built from this tree (build 17m and before: both read 0). A read
 * of the status register changes neither; a FIFO clear (0x220) and a reset clear both.
 *   SENSING_ADC_ST_EMPTY_RD   the last read of the sample register (0x00C) found the FIFO empty: the 0 it returned
 *                             is no sample. Set and cleared only by a read of 0x00C (cleared when it took a sample)
 *   SENSING_ADC_ST_TRIG_DROP  the last trigger (0x108, or polling's) was not taken: it came during a capture and
 *                             was dropped. Set by a dropped trigger, cleared by the next one that is taken */
#define SENSING_ADC_ST_EMPTY_RD  0x080u
#define SENSING_ADC_ST_TRIG_DROP 0x100u
#define SENSING_ADC_R_SAMPLE     0x00Cu   /* one sample, converter i in [8i+7:8i]; reading pops the FIFO */
#define SENSING_ADC_R_AUX        0x100u   /* second peripheral: control bits of its improved macros */
#define SENSING_ADC_R_TRIGGER    0x108u
#define SENSING_ADC_R_CAL        0x10Cu   /* bit i: a LEVEL: while set, EVERY conversion converter i starts
                                           * calibrates (its lane reads 0x00); set, trigger once, clear (C2) */
#define SENSING_ADC_R_CLKDIV     0x110u
#define SENSING_ADC_R_SAMPLEDIV  0x114u
#define SENSING_ADC_R_INST_EN    0x11Cu
#define SENSING_ADC_R_INST_NUM   0x120u
#define SENSING_ADC_R_INST_RST   0x124u   /* bit i holds converter i in reset: a level sampled on the ADC clock;
                                           * hold it with sensing_adc_inst_reset(), never write it and 0 back to back */
#define SENSING_ADC_R_FIFO_CLEAR 0x220u
#define SENSING_ADC_R_RTC_CTRL   0x228u   /* bit 0: autonomous polling */
/* rtc_prescale: clock cycles per half period of the RTC's 1 Hz tick (reset 5,000,000 at 10 MHz). The FIRST
 * peripheral's (0x6000022C) sets the tick of both peripherals; the second's has no effect. Never below
 * SENSING_ADC_PRESCALE_MIN: at 0 or 1 a read of the second peripheral's time register (0x60001200) does not
 * return until reset on build 10 (and is bounded but not reliable on a later chip); see the comment above. */
#define SENSING_ADC_R_RTC_PRESCALE 0x22Cu
#define SENSING_ADC_PRESCALE_MIN 16u

#define SENSING_ADC_CENTRE_CAL   0        /* dither about the trims the converter has now */
#define SENSING_ADC_CENTRE_BAL   1        /* dither about 8 units a side */
#define SENSING_ADC_GAIN_E4      146      /* the converters' gain error, in units of 0.01 % (U2: +1.46 %) */
#define SENSING_ADC_ZERO_Q8      (128 * 256 - 128)   /* the mean code of a zero input, Q8 (127.5) */
#define SENSING_ADC_TIMEOUT      400000u  /* polls of the status register before a conversion is given up */

#define SENSING_ADC_REG(base, off) (*(volatile uint32_t *)((uintptr_t)(base) + (off)))

#define SENSING_ADC_2ND_BASE     0x60001000u   /* the second sensing peripheral: 0x1000 above the first */

/* The second peripheral's register 0x100. Which converter has which macro is the build's choice
 * (agriculture_soc_main/Wrapper/mk_2nd.py); a bit of a converter whose macro is sar_macro_hv does nothing.
 * THE CHIP OF THIS TREE has a revision of sar_macro_zg on BOTH converters (the zero AND the lift on one macro,
 * the same pins and rules; which revision on which converter: SENSING_ADC_2ND_KIND0 / _KIND1 below), three bits
 * a converter, reset 0 = the plain converter:
 *     bit 0       SENSING_ADC_AUX_ZERO0     converter 0's zero      (the same bit as on the z / g build)
 *     bits [3:2]  SENSING_ADC_AUX_LIFT0(n)  converter 0's lift
 *     bits [9:8]  SENSING_ADC_AUX_LIFT1(n)  converter 1's lift      (the same bits as on the z / g build)
 *     bit 10      SENSING_ADC_AUX_ZERO1     converter 1's zero
 *   (SENSING_ADC_AUX_ZERO(c), SENSING_ADC_AUX_LIFT(c, n): the same by converter number.) A program written for
 *   the build with sar_macro_z on converter 0 and sar_macro_g on converter 1 (ZERO0 and LIFT1 only) does the
 *   same on this chip: bits 2, 3 and 10 were plain storage there. The rules below for "converter 0 as
 *   sar_macro_z" hold for EACH converter's zero here, those for "converter 1 as sar_macro_g" for each one's
 *   lift (ASIC_ours/macros/sar_macro_zg/README.md, its rules 1-15; sar_macro_zg2's README for what it changes),
 *   and with both on one converter:
 *       - A ZERO WITH A LIFT: with the zero bit and the lift set together a conversion converts the vn pad
 *         against itself at the lifted level: with lift HALF it works with vn AT GROUND (vn must then be inside
 *         HALF's range), which neither macro alone can do. Its code is mid-scale plus the converter's offset AT
 *         THE LIFTED COMMON MODE (the lift's own mismatch included): subtract THAT from lifted conversions.
 *       - A CALIBRATION AT THE LIFTED LEVEL NEEDS THE ZERO TAKEN WITH THE LIFT: a trim found at one common mode
 *         does not hold at another (measured: after a calibration at 1.2 V, lifted conversions near ground
 *         read a code high), and the calibration sequence itself keeps sample high, where the lift does
 *         nothing. So for a converter used with a lift: calibrate (zero bit set) with the vn pad at 0.8 V or
 *         more, or keep the reset trim, and in both cases take a zero conversion WITH the same lift and
 *         subtract its code (sensing_adc_offset_q8() on a dithered mean taken with ZERO|LIFT set).
 *       - take that zero at the normal clock (adc_clkdiv 4): hot, a held zero drifts against the conversions
 *         it corrects in proportion to the conversion's length;
 *       - the three sampling edges: the logic drops samplep / samplez one gate after sample (both after it,
 *         as this macro wants); nothing for firmware to do;
 *       - adc_samplediv (0x114) 4 or more, the reset 8 with a real sensor (two switches in series, as z).
 *   converter 0 as sar_macro_z: with ZERO0 set its conversions convert the vn input against itself, so the
 *     code is the converter's own offset about mid-scale (vn must be where a normal conversion works; the
 *     board's rule for the source holds as for a normal conversion). A calibration run with the bit set trims
 *     against a true zero. The sampling phase: keep adc_samplediv (0x114) at its reset value 8 (1.6 us at
 *     10 MHz) or more with a real sensor: with 15 kohm in the source and no capacitor at the pin, 0.8 us is
 *     not enough for any thick-oxide converter. 4 (SENSING_ADC_2ND_SAMPLE_NS, 0.8 us) only for a source well
 *     under 15 kohm or with the pin capacitor the board note asks for; never under 4 on this macro (two
 *     switches in series). The chip does not refuse a smaller value; sensing_adc_set_timing() never lowers
 *     the register and raises it to this floor;
 *   converter 1 as sar_macro_g: LIFT1(n) lifts both top plates after sampling (n = 0 none, 1 a quarter of
 *     vref, 2 or 3 half of it), for a sensor whose outputs sit near ground. Its rules:
 *       - a lift only on a channel whose sensor cannot exceed that lift's range. The macro's README
 *         (ASIC_ours/macros/sar_macro_g) is the authority; the ranges in which every code is right, in mV at
 *         the lowest supply (1.60 V): SENSING_ADC_LIFT_HALF: both inputs 0..400, common mode 0..300;
 *         SENSING_ADC_LIFT_QUARTER: VINP 0..800, VINN 300..800, common mode 300..700 (by the supply: inputs
 *         up to vccd2/2 - 0.4 V and common mode up to vccd2/2 - 0.5 V; 0.75 x vccd2 less the same). Up to
 *         300 mV above them the code is at most one high (hot, high supply). From vccd2/2 (HALF) or
 *         0.75 x vccd2 (QUARTER) upwards the plates pass the supply while the comparator decides: that is
 *         overstress, not only a wrong code. The code and the code-to-volt formula are unchanged;
 *       - with a lift set keep adc_clkdiv (0x110) at SENSING_ADC_LIFT_CLKDIV (4, the reset value; 8 at
 *         most): the slow clock of a low common mode (16 to 32) is for the plain converters only and costs
 *         up to 1 LSB with a lift on warm silicon, so sensing_adc_set_timing() is not for a lifted converter.
 *         adc_clkdiv is one register for both converters of the peripheral: converter 0 converts at that
 *         clock too while the lift is set (or use the two in turn);
 *       - do not calibrate this converter while its inputs sit near ground (the lift does not act during a
 *         calibration: the trim ends anywhere): calibrate with the pair at mid level, a common mode of 0.8 V
 *         or more, or keep the reset trim and subtract a zero reading;
 *       - both inputs at ground need a reference of 1.5 V or more.
 *     No conversion needs discarding after a change: the bits are taken before the conversion starts. */
#define SENSING_ADC_AUX_ZERO0    0x00000001u   /* converter 0's zero (sar_macro_z, sar_macro_zg) */
#define SENSING_ADC_AUX_ZERO1    0x00000400u   /* converter 1's zero (sar_macro_zg: bit 10) */
#define SENSING_ADC_AUX_LIFT0(n) (((uint32_t)(n) & 3u) << 2)   /* converter 0's lift (sar_macro_zg: bits [3:2]) */
#define SENSING_ADC_AUX_ZERO(c)    ((c) ? SENSING_ADC_AUX_ZERO1 : SENSING_ADC_AUX_ZERO0)
#define SENSING_ADC_AUX_LIFT(c, n) ((c) ? SENSING_ADC_AUX_LIFT1(n) : SENSING_ADC_AUX_LIFT0(n))
#define SENSING_ADC_2ND_SAMPLE_NS 800u         /* shortest sampling phase of the second peripheral (sar_macro_z),
                                                * for a stiff source; with a real sensor: the reset 1.6 us or more */
#define SENSING_ADC_AUX_LIFT1(n) (((uint32_t)(n) & 3u) << 8)   /* converter 1's lift (sar_macro_g, sar_macro_zg) */
#define SENSING_ADC_LIFT_OFF     0u            /* the n of SENSING_ADC_AUX_LIFT0/1: the plain converter (reset) */
#define SENSING_ADC_LIFT_QUARTER 1u            /* both top plates up by 64/256 of VREF */
#define SENSING_ADC_LIFT_HALF    2u            /* by 127/256 of VREF (3 acts as 2) */
#define SENSING_ADC_LIFT_CLKDIV  4u            /* adc_clkdiv to keep while a converter has a lift set (8 at most) */

/* The second peripheral's macro kind ON EACH CONVERTER, by number, converter 0 first: mk_2nd.py's KINDS (it is the
 * build's choice; mk_2nd.py --check fails when these two are not its KINDS):
 *     2  sar_macro_zg2  comparator_bin
 *     4  sar_macro_zg4  comparator_binw: comparator_bin's input pair at low threshold and W 2 um (a lower
 *                       common-mode floor; the same trim form with its own figures: BOARD.md)
 * THE CHIP OF THIS TREE: see the two values below. A program for a chip built otherwise defines them before
 * including. Every constant of this header that depends on the macro is taken per converter from its kind. */
#ifndef SENSING_ADC_2ND_KIND0
#define SENSING_ADC_2ND_KIND0 4u
#endif
#ifndef SENSING_ADC_2ND_KIND1
#define SENSING_ADC_2ND_KIND1 4u
#endif
/* Per kind: (1) whether its trim is the 32-level binary one (8, 4, 2, 1 and 3/4 of a unit: the dither steps its
 * code, not units; see the top): comparator_bin and comparator_binw both; (2) its common-mode floor in mV for each
 * step s of adc_clkdiv (s = 0..3: 4, 8, 16, 32, a half period of 400 ns x 2^s at 10 MHz): the worst corner (fs
 * -40 C), each die's own floor over mismatch, the sample's mean + 3 sigma, rounded UP to 10 mV (BOARD.md A5 for
 * sar_macro_zg2: 0.683 / 0.658 / 0.635 / 0.615 V; sar_macro_zg4's README: 0.526 / 0.504 / 0.483 / 0.462 V). An
 * unknown kind takes sar_macro_zg2's, the higher. */
#define SENSING_ADC_KIND_BIN(k)          ((k) == 2u || (k) == 4u)
#define SENSING_ADC_KIND_FLOOR_MV(k, s)  ((k) == 4u ? ((s) == 0u ? 530u : (s) == 1u ? 510u : (s) == 2u ? 490u : 470u) \
                                                    : ((s) == 0u ? 690u : (s) == 1u ? 660u : (s) == 2u ? 640u : 620u))
/* the second peripheral's floor for step s: the higher of its two converters' (one adc_clkdiv for both) */
#define SENSING_ADC_2ND_FLOOR_MV(s) \
    (SENSING_ADC_KIND_FLOOR_MV(SENSING_ADC_2ND_KIND0, s) > SENSING_ADC_KIND_FLOOR_MV(SENSING_ADC_2ND_KIND1, s) \
     ? SENSING_ADC_KIND_FLOOR_MV(SENSING_ADC_2ND_KIND0, s) : SENSING_ADC_KIND_FLOOR_MV(SENSING_ADC_2ND_KIND1, s))

/* Which converters have a 32-level binary trim (bit i for converter i). The first peripheral's four keep the
 * team's comparator (17 levels, units); the second's by their kinds above. A program for a chip built otherwise
 * defines these before including (SENSING_ADC_BIN_LANES_2ND=0 on a binary-trim chip: a runner's control). */
#ifndef SENSING_ADC_BIN_LANES_1ST
#define SENSING_ADC_BIN_LANES_1ST 0x0u
#endif
#ifndef SENSING_ADC_BIN_LANES_2ND
#define SENSING_ADC_BIN_LANES_2ND ((SENSING_ADC_KIND_BIN(SENSING_ADC_2ND_KIND0) ? 1u : 0u) | \
                                   (SENSING_ADC_KIND_BIN(SENSING_ADC_2ND_KIND1) ? 2u : 0u))
#endif
static inline uint32_t sensing_adc_bin_lanes(uintptr_t base)
{
    return base == (uintptr_t)SENSING_ADC_2ND_BASE ? SENSING_ADC_BIN_LANES_2ND : SENSING_ADC_BIN_LANES_1ST;
}

/* 1 on a chip that has the second sensing peripheral (its adc_inst_num reads its converter count, 2). */
static inline int sensing_adc_2nd_present(void)
{
    return SENSING_ADC_REG(SENSING_ADC_2ND_BASE, SENSING_ADC_R_INST_NUM) != 0u;
}

/* Polling off, the converters stopped (sensing_adc_trim_wait_quiet: a calibration's bound, since what ran
 * before is not known here), the FIFO empty. Returns the polling bit to give back to sensing_adc_resume(). */
static inline uint32_t sensing_adc_quiet(uintptr_t base)
{
    uint32_t was = SENSING_ADC_REG(base, SENSING_ADC_R_RTC_CTRL) & 1u;
    SENSING_ADC_REG(base, SENSING_ADC_R_RTC_CTRL) = 0u;
    sensing_adc_trim_wait_quiet(base);
    SENSING_ADC_REG(base, SENSING_ADC_R_FIFO_CLEAR) = 1u;
    return was;
}

static inline void sensing_adc_resume(uintptr_t base, uint32_t was)
{
    SENSING_ADC_REG(base, SENSING_ADC_R_RTC_CTRL) = was;
}

/* status[3:2] reads 0: the state machine has dropped the converters' enable. NOT that they have stopped: a
 * second conversion (after a calibration trigger: a second calibration) still runs then (sensing_trim.h,
 * sensing_adc_trim_wait_quiet). Before reading or writing the trims, the dividers or the enables, or giving up a
 * calibration's equal inputs: sensing_adc_wait_quiet(). */
static inline int sensing_adc_wait_idle(uintptr_t base)
{
    uint32_t n = 0;
    while (SENSING_ADC_REG(base, SENSING_ADC_R_STATUS) & 0x0Cu)
        if (++n >= SENSING_ADC_TIMEOUT) return -1;
    return 0;
}

/* The converters have stopped: status idle, then the longest the second run can take, from the two divider
 * registers (PCLK cycles, each status read 2 or more): cal 0, a conversion's 2 x s + 20 x c; cal 1, a
 * calibration's 82 x s + 4 x c (c = adc_clkdiv, 4 when it reads 0; s = adc_samplediv, or c when 0; measured on
 * the block RTL with a margin: sens_quiet_tb). At the reset values 96 and 672 cycles (10 and 67 us at 10 MHz).
 * 0, or -1 when status never read idle. */
static inline int sensing_adc_wait_quiet(uintptr_t base, int cal)
{
    return sensing_adc_wait_stopped(base, cal);                 /* sensing_trim.h: one copy for both headers */
}

/* Which converters convert: bit i for converter i (0b1010: the thick-oxide ones, BOARD.md U1). Call after
 * sensing_adc_quiet(). */
static inline void sensing_adc_select(uintptr_t base, uint32_t mask)
{
    (void)sensing_adc_wait_quiet(base, 1);
    SENSING_ADC_REG(base, SENSING_ADC_R_INST_EN) = mask;
}

/* adc_inst_rst (0x124) reaches each converter's logic as its SYNCHRONOUS reset, sampled on a rising edge of the
 * divided ADC clock (period 2 x adc_clkdiv system clocks, a sampling half period adc_samplediv): a bit written
 * and cleared again in a few clocks is usually missed (review round 3, RTL2-1: 4 tries in 16 took effect). A bit
 * must stay set for at least 2 x max(c, s) + 4 system clocks (c = adc_clkdiv 0x110, 4 when it reads 0;
 * s = adc_samplediv 0x114, c when it reads 0): 52 us at 10 MHz covers every setting.
 * sensing_adc_rst_wait() waits that long by READING THE STATUS REGISTER max(c, s) + 3 times: each read is an APB
 * transfer of 2 system clocks or more, so the wait is at least 2 x max(c, s) + 6 clocks whatever the compiler's
 * optimisation and the processor clock (a nop loop is not: its length depends on the code the compiler makes).
 * One copy, not inlined (the small test programs have little room). */
static void sensing_adc_rst_wait(uintptr_t base) __attribute__((noinline, unused));
static void sensing_adc_rst_wait(uintptr_t base)
{
    uint32_t c = SENSING_ADC_REG(base, SENSING_ADC_R_CLKDIV) & 0xFFu;
    uint32_t s = SENSING_ADC_REG(base, SENSING_ADC_R_SAMPLEDIV) & 0xFFu, n;
    if (c == 0u) c = 4u;
    if (s == 0u) s = c;
    for (n = (c > s ? c : s) + 3u; n; n--)
        (void)SENSING_ADC_REG(base, SENSING_ADC_R_STATUS);
}

/* The two halves of sensing_adc_inst_reset(), for a program that must do something while the converters are
 * held (a test reading the trims, BOARD.md C5). _hold returns when the converters in mask ARE in reset (their
 * trims read 31 / 0 at 0x130 / 0x134 unless overridden); _release returns when they have LEFT it (trims 15 / 16,
 * the reset calibration). Other bits of 0x124 are kept. */
static inline void sensing_adc_inst_reset_hold(uintptr_t base, uint32_t mask)
{
    SENSING_ADC_REG(base, SENSING_ADC_R_INST_RST) |= mask;
    sensing_adc_rst_wait(base);
}

static inline void sensing_adc_inst_reset_release(uintptr_t base, uint32_t mask)
{
    SENSING_ADC_REG(base, SENSING_ADC_R_INST_RST) &= ~mask;
    sensing_adc_rst_wait(base);                 /* one ADC clock edge: the converters leave reset on it */
}

/* Reset the converters in mask (bit i: converter i; the first peripheral 0xF, the second 0x3; bits above
 * adc_inst_num are dropped): the bits set, HELD for one ADC clock period and more, cleared, and the converters
 * seen to leave reset. Each converter's state, result and CALIBRATION go back to their reset values; the trim
 * override (0x138-0x140) is kept. Call after sensing_adc_quiet() (polling paused, converters stopped: T4); after
 * it, recalibrate or restore the trims through the override (C4), then resume polling.
 * Returns 0, or bit i for a converter whose read-back did not show the reset (31 / 0 while held, 15 / 16 after);
 * a converter with its trim override on is not checked (its read-back shows the override). When adc_inst_num
 * reads 0 (a wrong base, a bus that returns 0) nothing is done and mask (0xFFFFFFFF for mask 0) is returned. */
static uint32_t sensing_adc_inst_reset(uintptr_t base, uint32_t mask) __attribute__((noinline, unused));
static uint32_t sensing_adc_inst_reset(uintptr_t base, uint32_t mask)
{
    uint32_t chk, bad = 0u, a, b, i, num = SENSING_ADC_REG(base, SENSING_ADC_R_INST_NUM) & 7u;
    if (num == 0u) return mask ? mask : ~0u;    /* no converter reads present (wrong base, dead bus): all bad */
    mask &= (1u << num) - 1u;
    chk = mask & ~SENSING_ADC_REG(base, SENSING_ADC_TRIM_OVR_EN_OFFSET);
    sensing_adc_inst_reset_hold(base, mask);
    a = SENSING_ADC_REG(base, SENSING_ADC_TRIM_A_OFFSET);
    b = SENSING_ADC_REG(base, SENSING_ADC_TRIM_B_OFFSET);
    sensing_adc_inst_reset_release(base, mask);
    for (i = 0u; i < 4u; i++)
        if (((chk >> i) & 1u) && (SENSING_ADC_TRIM_LANE(a, i) != SENSING_ADC_TRIM_END_HI ||
                                  SENSING_ADC_TRIM_LANE(b, i) != SENSING_ADC_TRIM_END_LO)) bad |= 1u << i;
    a = SENSING_ADC_REG(base, SENSING_ADC_TRIM_A_OFFSET);
    b = SENSING_ADC_REG(base, SENSING_ADC_TRIM_B_OFFSET);
    for (i = 0u; i < 4u; i++)
        if (((chk >> i) & 1u) && (SENSING_ADC_TRIM_LANE(a, i) != 31u - SENSING_ADC_TRIM_RESET ||
                                  SENSING_ADC_TRIM_LANE(b, i) != SENSING_ADC_TRIM_RESET)) bad |= 1u << i;
    return bad;
}

/* One manual trigger; *sample gets the word (every lane). 0 on success, -1 on a time-out. Each trigger runs two
 * conversions (with adc_cal bits set: two calibrations), the second unread; the function returns when that second
 * one has ENDED too (sensing_adc_wait_quiet, by whether a calibration was asked), so the trims, the dividers and
 * the inputs may be changed right after it. */
static int sensing_adc_convert(uintptr_t base, uint32_t *sample)
{
    uint32_t n = 0;
    int cal = (SENSING_ADC_REG(base, SENSING_ADC_R_CAL) & 0x0Fu) != 0u;
    SENSING_ADC_REG(base, SENSING_ADC_R_TRIGGER) = 1u;
    while ((SENSING_ADC_REG(base, SENSING_ADC_R_STATUS) & 0x03u) == 0u)
        if (++n >= SENSING_ADC_TIMEOUT) return -1;
    *sample = SENSING_ADC_REG(base, SENSING_ADC_R_SAMPLE);
    return sensing_adc_wait_quiet(base, cal);
}

static inline uint32_t sensing_adc_units(uint32_t code)   /* trim units a pin code carries */
{
    return (code >> 1) + (code & 1u);
}

static inline uint32_t sensing_adc_code(int32_t units)    /* the pin code for 0..16 units */
{
    return units >= 16 ? 31u : (uint32_t)(2 * units);
}

/* Dithered average (BOARD.md U5) of the converters in mask: 2h + 1 conversions, the trims of each converter in
 * mask stepped by u = -2h .. +2h units (step 2) about the centre (a lane of sensing_adc_bin_lanes(): its code k
 * stepped by j = -h .. +h, trima = 31 - k, trimb = k); mean_q8[i] gets lane i's mean code x 256 (lanes not in
 * mask: 0). The override registers are put back exactly as they were. Returns the number of conversions in which
 * a trim had to be clipped at 0 or 16 units (code 0 or 31 on comparator_bin; 0: the dither was symmetric), or -1
 * on a time-out. Call after sensing_adc_quiet(). h at most 8. */
static int sensing_adc_dither_mean(uintptr_t base, uint32_t mask, uint32_t h, int centre, int32_t mean_q8[4])
{
    uint32_t sa, sb, se, ra, rb;
    uint32_t sum[4] = {0u, 0u, 0u, 0u}, n = 2u * h + 1u, k, i, sample, bin = sensing_adc_bin_lanes(base);
    int32_t a0[4], b0[4], u;
    int clipped = 0, bad = 0;

    sensing_adc_trim_wait_quiet(base);                 /* the converters stopped: the codes are final */
    sa = SENSING_ADC_REG(base, SENSING_ADC_TRIM_A_OVR_OFFSET);
    sb = SENSING_ADC_REG(base, SENSING_ADC_TRIM_B_OVR_OFFSET);
    se = SENSING_ADC_REG(base, SENSING_ADC_TRIM_OVR_EN_OFFSET);
    ra = SENSING_ADC_REG(base, SENSING_ADC_TRIM_A_OFFSET);   /* the codes the macros have now */
    rb = SENSING_ADC_REG(base, SENSING_ADC_TRIM_B_OFFSET);
    for (i = 0; i < 4u; i++) {
        if (bin & (1u << i)) {   /* comparator_bin: a0 is the code k0 (the trimb pin's), b0 unused */
            a0[i] = centre == SENSING_ADC_CENTRE_BAL ? (int32_t)SENSING_ADC_TRIM_RESET : (int32_t)SENSING_ADC_TRIM_LANE(rb, i);
            b0[i] = 0;
            continue;
        }
        a0[i] = centre == SENSING_ADC_CENTRE_BAL ? 8 : (int32_t)sensing_adc_units(SENSING_ADC_TRIM_LANE(ra, i));
        b0[i] = centre == SENSING_ADC_CENTRE_BAL ? 8 : (int32_t)sensing_adc_units(SENSING_ADC_TRIM_LANE(rb, i));
    }
    for (k = 0; k < n && !bad; k++) {
        uint32_t va = sa, vb = sb, ca, cb;
        int clip = 0;
        u = 2 * (int32_t)k - 2 * (int32_t)h;
        for (i = 0; i < 4u; i++) {
            int32_t a = a0[i] + u / 2, b = b0[i] - u / 2;
            if (!(mask & (1u << i))) continue;
            if (bin & (1u << i)) {   /* the code k0 + u/2, complementary on the two pins */
                if (a < 0) { a = 0; clip = 1; }
                if (a > 31) { a = 31; clip = 1; }
                ca = 31u - (uint32_t)a; cb = (uint32_t)a;
            } else {
                if (a < 0) { a = 0; clip = 1; }
                if (a > 16) { a = 16; clip = 1; }
                if (b < 0) { b = 0; clip = 1; }
                if (b > 16) { b = 16; clip = 1; }
                ca = sensing_adc_code(a); cb = sensing_adc_code(b);
            }
            va = (va & ~SENSING_ADC_TRIM_TO_LANE(SENSING_ADC_TRIM_MASK, i)) | SENSING_ADC_TRIM_TO_LANE(ca, i);
            vb = (vb & ~SENSING_ADC_TRIM_TO_LANE(SENSING_ADC_TRIM_MASK, i)) | SENSING_ADC_TRIM_TO_LANE(cb, i);
        }
        clipped += clip;
        SENSING_ADC_REG(base, SENSING_ADC_TRIM_A_OVR_OFFSET) = va;
        SENSING_ADC_REG(base, SENSING_ADC_TRIM_B_OVR_OFFSET) = vb;
        SENSING_ADC_REG(base, SENSING_ADC_TRIM_OVR_EN_OFFSET) = se | mask;
        if (sensing_adc_convert(base, &sample)) bad = 1;
        for (i = 0; i < 4u; i++) sum[i] += (sample >> (8u * i)) & 0xFFu;
    }
    SENSING_ADC_REG(base, SENSING_ADC_TRIM_A_OVR_OFFSET) = sa;     /* put everything back */
    SENSING_ADC_REG(base, SENSING_ADC_TRIM_B_OVR_OFFSET) = sb;
    SENSING_ADC_REG(base, SENSING_ADC_TRIM_OVR_EN_OFFSET) = se;
    for (i = 0; i < 4u; i++)
        mean_q8[i] = (mask & (1u << i)) ? (int32_t)((sum[i] * 256u + n / 2u) / n) : 0;
    return bad ? -1 : clipped;
}

/* The offset of a lane in Q8 codes, from a dithered mean taken with the zero switch closed: subtract it from
 * later means of the same converter (sensing_adc_uv). */
static inline int32_t sensing_adc_offset_q8(int32_t zero_mean_q8)
{
    return zero_mean_q8 - SENSING_ADC_ZERO_Q8;
}

/* VINP - VINN in microvolts from a mean code in Q8 (or code << 8 for a single conversion), with the lane's
 * offset (Q8) subtracted and the gain (U2) taken out: (code + 0.5 - 128) x 2 VREF / 256 / (1 + g).
 * vref_uv: the reference in microvolts (1800000). The reference is never above the logic supply vccd1 at the
 * chip, best 50 mV or more under it (../BOARD.md A3). */
static int32_t sensing_adc_uv(int32_t mean_q8, int32_t offset_q8, uint32_t vref_uv)
{
    int32_t x = mean_q8 - offset_q8 - SENSING_ADC_ZERO_Q8;               /* Q8 codes from zero, +-32768 */
    int32_t k = (int32_t)((vref_uv * 512u / 65536u) * 10000u / (10000u + SENSING_ADC_GAIN_E4)); /* uV/256 per Q8 */
    return (x * k) / 256;                                                /* |x * k| < 2^31 for vref <= 1.8 V */
}

/* adc_clkdiv and adc_samplediv for a sensor whose common mode (VINP + VINN) / 2 falls as low as cm_min_mv, at a
 * system clock of pclk_khz (BOARD.md A5, T2: the first peripheral: half period 400 ns down to 0.69 V, 0.8 us to
 * 0.66 V, 1.6 us to 0.64 V, 3.2 us to 0.62 V, every die at the worst corner (the 30-die sample's mean + 3 sigma,
 * rounded up; until 10 Dec this helper had a typical die's 0.67 / 0.64 / 0.62 / 0.59 V); the second: the floors of its converters' kinds,
 * SENSING_ADC_2ND_FLOOR_MV above; never longer than 3.2 us, for the hold on warm silicon). The
 * sampling phase: adc_samplediv is never lowered (with a real sensor keep the reset value 8, 1.6 us at 10 MHz, or
 * more); it is raised to the floor for a stiff source if it is below it: 400 ns, and SENSING_ADC_2ND_SAMPLE_NS
 * on the second peripheral, whose converter 0 has one more switch in series with each input. Returns the
 * adc_clkdiv written, or -1 if cm_min_mv is below the 3.2 us floor (it then writes the 3.2 us setting: outside
 * the rule).
 * Call after sensing_adc_quiet(). */
static int sensing_adc_set_timing(uintptr_t base, uint32_t cm_min_mv, uint32_t pclk_khz)
{
    static const uint16_t floor_mv[2][4] = {{690u, 660u, 640u, 620u},
        {SENSING_ADC_2ND_FLOOR_MV(0u), SENSING_ADC_2ND_FLOOR_MV(1u), SENSING_ADC_2ND_FLOOR_MV(2u), SENSING_ADC_2ND_FLOOR_MV(3u)}};
    const uint16_t *f = floor_mv[base == (uintptr_t)SENSING_ADC_2ND_BASE];
    uint32_t half_ns = cm_min_mv >= f[0] ? 400u : cm_min_mv >= f[1] ? 800u : cm_min_mv >= f[2] ? 1600u : 3200u;
    uint32_t clkdiv = (half_ns * pclk_khz + 999999u) / 1000000u;      /* system clocks per half period */
    uint32_t smp_ns = (base == (uintptr_t)SENSING_ADC_2ND_BASE) ? SENSING_ADC_2ND_SAMPLE_NS : 400u;
    uint32_t sdmin = ((smp_ns / 2u) * pclk_khz + 999999u) / 1000000u; /* 2 x samplediv clocks >= smp_ns */
    uint32_t sd = SENSING_ADC_REG(base, SENSING_ADC_R_SAMPLEDIV) & 0xFFu;
    if (clkdiv < 1u) clkdiv = 1u;
    if (clkdiv > 255u) clkdiv = 255u;
    if (clkdiv == 1u) sdmin = 2u * sdmin;                             /* samplediv + 1 cycles at clkdiv 1 */
    if (sd == 0u || sd < sdmin) sd = sdmin < 1u ? 1u : sdmin;
    (void)sensing_adc_wait_quiet(base, 1);
    SENSING_ADC_REG(base, SENSING_ADC_R_CLKDIV) = clkdiv;
    SENSING_ADC_REG(base, SENSING_ADC_R_SAMPLEDIV) = sd;
    return cm_min_mv >= f[3] ? (int)clkdiv : -1;
}

#endif /* SENSING_ADC_H */
