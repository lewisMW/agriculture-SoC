# ASIC_ours/openframe/sw

Software for the OpenFrame chip: the boot ROM (`bootrom/`), the linker script, the flash-image tool, the board UART
and small helpers. Each file describes itself in its header.

## sensing_trim.h: the ADC trim registers

`sensing_trim.h` gives the sensing peripheral's trim read-back and trim override registers (0x130 to 0x140, register
map in the header of `agriculture_soc_main/Wrapper/adc_apb_wrapper_rev1.v`). It is self-contained (only `<stdint.h>`),
and every name starts with `SENSING_ADC_TRIM` or `sensing_adc_trim`, so a test includes it beside the project's own
sensing header, which has the peripheral's base address; the helpers take that base as an argument.

Each converter i (0 to 3 on this chip) has a byte lane in each register, its five-bit code in bits [8i+4:8i].
`SENSING_ADC_TRIM_LANE(v, i)` takes instance i's code out of a register value.

A firmware test uses it like this:

1. Calibrate, with the override off (0x140 bit i = 0): set the instances' bits in adc_cal (0x10C), trigger (0x108),
   wait until status (0x004) bits [3:2] read 0, then clear adc_cal (it stays set otherwise, and every conversion
   calibrates again). Status reading 0 is NOT the end of it: the trigger's second calibration runs on (82 x s + 4 x c
   PCLK cycles at most, below): keep the inputs equal until `sensing_adc_wait_quiet(base, 1)` returns
   (`sensing_adc_convert` does it when adc_cal was set).
2. Read both codes per instance with `sensing_adc_trim_read(base, i, &a, &b)` (it waits for the converters to stop:
   read while the second calibration runs, 0x134 shows its trial codes). `b` (0x134) is the code the
   calibration found (16 after reset); `a` (0x130) is the code on the macro's other trim pin, the complement of `b`
   (5 bits). Flag the instance when `SENSING_ADC_TRIM_AT_END(b)`: a code of 0 or 31 means the calibration ran to an end
   stop and the converter's offset is outside the trim's range. (An instance held in adc_inst_rst, 0x124, also reads 31
   and 0; that is not an end stop.)
3. Override, only while the converters have stopped: stop the peripheral's own polling (rtc_ctrl, 0x228, bit 0 = 0,
   if it is on), then `sensing_adc_trim_override(base, i, a, b)` (it waits for status bits [3:2] = 0 and then a
   calibration's bound itself, `sensing_adc_trim_wait_quiet`) writes both codes into
   instance i's lane (the other lanes are kept) and sets its bit in the enable register (0x140). Read 0x130 and 0x134:
   they now show the override. `sensing_adc_trim_release(base, i)` gives the instance its calibration's codes back.
   The override registers reset to 0 and are not cleared by a calibration.

The project's shared sensing header (`nanosoc/system/testcodes/sensing_ip.h`) names the same five registers in its own
style: the fields `adc_trima`, `adc_trimb`, `adc_trima_ovr`, `adc_trimb_ovr` and `adc_trim_ovr` of
`SENSING_IP_REGS`, and the macros `SENSING_TRIM_MASK`, `SENSING_TRIM_RESET`, `SENSING_TRIM_END_LO`/`_HI`,
`SENSING_TRIM_LANE(v, i)`, `SENSING_TRIM_TO_LANE(c, i)` and `SENSING_TRIM_AT_END(c)`, with the same values as the
`SENSING_ADC_TRIM_*` ones here. A test can use either; the names do not clash, so both headers can be included.

## The timers' external inputs

nanosoc's timer 0 and timer 1 take their external inputs (CTRL bit 1: the input as an enable; bit 2: as the clock)
from port 1's inputs 8 and 9. On this chip those inputs are pads 30 and 31 (port 0 bits 6 and 7, header J10.11 and
J10.10), not the flash's select and clock pads, which port 1 bits 8 and 9 still drive (the wrapper's timer tap,
`OF_TIMER_TAP`). Reading port 1's DATA bits 8 and 9 gives pads 30 and 31, as do port 1's interrupts on those bits;
a program that drives P0[6] or P0[7] drives the timers' inputs too. `testcodes/of_timer_tap` counts pulses on pad 30
with both timers (`sim/of_timer_tap.sv` makes them).

## The second sensing peripheral

A chip built with `OF_HARDEN_ADC2ND` has a second sensing peripheral at `SENSING_ADC_2ND_BASE` (`0x60001000`,
defined in `sensing_adc.h`): the first one's register map again, 0x1000 above it. Every helper in `sensing_trim.h`
and `sensing_adc.h` takes a base address and works on either. What differs:

- **on such a chip port 1 bit 12 and port 0 bits 8 and 9 read 0.** Its converters' inputs take pads 22/23 and
  10/11 (`../BOARD.md` section 2): port 1 bit 12 has no pad, and the host link's HOSTIO4 data 3 and mode strap
  (port 1 bits 6 and 7), which were pads 10 and 11, are pads 32 and 33 (J10.9, J10.8), so port 0 bits 8 and 9
  have no pad. As inputs those three bits read 0, and writes to them reach no pin. The strap works as before: open
  (the pad's pull-up) FT1248 + UART2, tied low HOSTIO4;
- it has two converters, each on an input pair of its own (converter 0: pads 22 (VINP) and 23 (VINN); converter 1:
  pads 10 (VINP) and 11 (VINN)): `adc_inst_num` (0x120) reads 2, a sample word has two lanes (bits 15:0), instance
  masks are 0x1 to 0x3;
- **on a chip from this tree it has a reference of its own: pad 14 (J10.27)**, for its two converters; pad 15
  (J10.26) stays the first peripheral's four's. **FLASH_PROG is then pad 35 (J10.6 on revision B of the development
  board; revision A wires J10.1-J10.7 differently: find pad 35 on the board in hand)**, and port 0 bit 11 has no pad
  (it reads 0; writes reach no pin). Build 10 and the builds before this tree have one reference pin, pad 15, for all
  six converters, and FLASH_PROG on pad 14. `../BOARD.md` section 2 and rules A3, T6;
- **on a chip from this tree both converters are `sar_macro_zg4`** (`sar_macro_zg2` with the comparator's input
  pair at low threshold and W 2 um, the same pins and rules; its comparator is `comparator_binw`, a 32-level trim
  of `comparator_bin`'s form, which the dither steps by code: below; `sensing_adc.h` takes every constant that
  depends on the macro per converter from `SENSING_ADC_2ND_KIND0` / `_KIND1`, which `mk_2nd.py` writes): the zero AND the lift on one macro, three control
  bits a converter in register 0x100 (`SENSING_ADC_R_AUX`, reset 0 = the plain converter): bit 0
  `SENSING_ADC_AUX_ZERO0` and bits [3:2] `SENSING_ADC_AUX_LIFT0(n)` for converter 0, bits [9:8]
  `SENSING_ADC_AUX_LIFT1(n)` and bit 10 `SENSING_ADC_AUX_ZERO1` for converter 1 (`SENSING_ADC_AUX_ZERO(c)`,
  `SENSING_ADC_AUX_LIFT(c, n)` by number). Bit 0 and bits [9:8] mean what they meant on the build with
  `sar_macro_z` on converter 0 and `sar_macro_g` on converter 1, so a program written for that build does the same
  here. The items below for "converter 0's zero" hold for each converter's zero, those for "converter 1's lift"
  for each one's lift (`ASIC_ours/macros/sar_macro_zg/README.md`), and with both on one converter:
  - **a zero with a lift**: with its zero bit and a lift set together a converter converts its vn pad against
    itself at the lifted level. With the half lift that works with vn AT GROUND (vn inside that lift's range),
    which neither macro alone can do: the code is mid-scale plus the converter's offset at the lifted common mode
    (the lift's own mismatch included);
  - **a calibration at the lifted level needs the zero taken WITH the lift**: a trim found at one common mode does
    not hold at another (after a calibration at 1.2 V, lifted conversions near ground read a code high, on the
    macro's own runs), and the calibration sequence keeps the sampling switch closed, where the lift does nothing.
    So calibrate (zero bit set) with the vn pad at 0.8 V or more, or keep the reset trim, and then take a zero
    WITH the same lift and subtract its code (`sensing_adc_offset_q8()` on a dithered mean taken with
    `SENSING_ADC_AUX_ZERO(c) | SENSING_ADC_AUX_LIFT(c, n)` set); take that zero at the normal clock
    (`adc_clkdiv` 4);
- converter 0's zero (`sar_macro_z` on the earlier build; `sar_macro_zg4` here (changed 11 Dec: this said `sar_macro_zg2`), with converter 1's zero the same
  through `SENSING_ADC_AUX_ZERO1`): `SENSING_ADC_AUX_ZERO0` in register 0x100 (`SENSING_ADC_R_AUX`) makes its
  conversions convert the vn input against itself, so lane 0 of the word is the converter's own offset about
  mid-scale (127.5) whatever the sensor does: read it to know the offset, or run the calibration with the bit set
  to trim against a true zero, with no switch on the board. The vn pad must be where a normal conversion works
  (the board note's common-mode rule), and the rule for the source (a capacitor at the pin, or a source of
  15 kohm or less) holds for the zero as for a normal conversion. The converter takes the bit only while it
  waits, and no conversion starts before it has: write, then convert;
- **the sampling phase: keep `adc_samplediv` (0x114) at its reset value 8 (1.6 us at 10 MHz) or more with a
  real sensor**, on both peripherals: with 15 kohm in the source and no capacitor at the pin, 0.8 us is not
  enough for any of the thick-oxide converters (1 to 6 LSB off). 4 (0.8 us) only for a source well under
  15 kohm or with the pin capacitor the board note asks for, and **never under 4 on this peripheral**
  (`sar_macro_z` has two switches in series with each input). The chip does not refuse a smaller value;
  `sensing_adc_set_timing()` never lowers the register and raises it to that floor. The sampling switch may
  stay closed 80 us at 125 C (350 us at 85 C): a conversion's sampling is 2 x `adc_samplediv` clock cycles (51 us
  at most at 10 MHz; under about 6 MHz with the register near 255 it would pass 80 us), a calibration's is
  82 x `adc_samplediv` (65.6 us at reset);
- converter 1's lift (`sar_macro_g` on the earlier build; `sar_macro_zg4` here, with converter 0's lift the same
  through `SENSING_ADC_AUX_LIFT0(n)`), for a sensor whose outputs sit near ground: `SENSING_ADC_AUX_LIFT1(n)` in
  register 0x100 lifts both top plates after the sampling, by a quarter of vref (n = 1) or by half of it (n = 2
  or 3), so that the comparator can decide with inputs down to ground; 0, the reset value, is the plain
  converter. The converter takes the bits only while it waits, and no conversion starts before it has: write,
  then convert (no conversion needs discarding). Its rules (the tables are in
  `ASIC_ours/macros/sar_macro_g/README.md`):
  - **a lift only on a channel whose sensor cannot exceed that lift's range.** The macro's README is the
    authority; the ranges in which every code is right, at the lowest supply (1.60 V): `SENSING_ADC_LIFT_HALF`
    (2; 3 acts as 2): both inputs 0 to 0.40 V, common mode 0.30 V or less; `SENSING_ADC_LIFT_QUARTER` (1): VINP
    0 to 0.80 V, VINN 0.3 to 0.80 V, common mode 0.3 to 0.70 V (by the supply: inputs up to `vccd2`/2 - 0.4 V and
    common mode up to `vccd2`/2 - 0.5 V; 0.75 x `vccd2` less the same). Up to 0.3 V above them the code is at most
    one high (hot, high supply). From `vccd2`/2 (HALF) or 0.75 x `vccd2` (QUARTER) upwards the plates pass the
    supply while the comparator decides: that is overstress, not only a wrong code. The code and the
    code-to-volt formula are unchanged;
  - **with a lift set keep `adc_clkdiv` (0x110) at 4**, the reset value (8 at most). The slow ADC clock that the
    board note advises for a low common mode (16 to 32) is for the plain converters only: with the lift it is
    not needed and costs up to 1 LSB on warm silicon (the sample of an input at ground droops through its open
    switch); `sensing_adc_set_timing()` is for a converter WITHOUT a lift. **The two converters of this
    peripheral share the one ADC clock**: while converter 1 has a lift set, converter 0 converts at that clock
    too, so its sensor must be one that works at `adc_clkdiv` 4 to 8 (a common mode of about 0.64 V or more, the
    board note's A5), or the two are used in turn (the lift off before the clock is slowed);
  - **do not calibrate this converter in place while its inputs sit near ground.** A calibration keeps the
    sampling switch closed, so the lift does not act, the comparator sees the inputs' own common mode and the
    trim ends anywhere. Calibrate with the pair at mid level (a common mode of 0.8 V or more), or keep the reset
    trim and subtract a zero reading;
  - inputs at ground need a reference of 1.5 V or more (the lift is 127/256 or 64/256 of VREF);
  - the board side of these rules is in `../BOARD.md` (T2, A5, C1);
- **no converter is enabled at reset** (`adc_inst_en`, 0x11C, reads 0): call
  `sensing_adc_select(SENSING_ADC_2ND_BASE, 0x3)` (or write the register) before the first conversion. Its polling
  is on at reset like the first's, so until a converter is enabled every poll ends in the conversion time-out
  (status bit 6) and stores nothing; `sensing_adc_quiet()` turns the polling off;
- its `rtc_prescale` register (0x22C) has no effect: the RTC tick of both peripherals is the first's;
- its RTC (0x200 to 0x21C) is the first team's RTC control, where the first peripheral has the licensed block:
  the same offsets and names, its own time, alarm period (0x224) and polling switch (0x228). What differs for
  firmware:
  - a time load (RTCLR, 0x208) lands on the second tick after the write (on the fourth, written just after
    power-on); the first peripheral shows it within a second;
  - RTCMR (0x204) is read-only: it shows the armed match, time + period - 1; a write is ignored;
  - RTCRIS and RTCMIS (0x214, 0x218) stay 1 for up to three ticks after an alarm is served or RTCICR (0x21C)
    is written; RTCICR also drops a held alarm;
  - a second time load (RTCLR) within six ticks of the previous one is held back and passed to the RTC at the sixth
    tick after the previous one (it then lands on the second tick after that; of several such writes the last is
    kept); until it is passed on, RTCLR reads the previous value;
  - each access to 0x200-0x21C takes about 4 wait states (at most 21 seen in simulation);
  - **never set the FIRST peripheral's `rtc_prescale` (0x6000022C) below 16** (a tick of at least 32 clock cycles;
    it resets to 5,000,000): **on build 10, at 0 or 1 a read of this RTC's time register (RTCDR, 0x60001200) does
    not return until a reset**: the processor waits on the bus for ever. A chip built from this tree completes
    that read within about 50 clock cycles, but the time it returns is then not reliable. On both, this RTC's
    alarm stops at 0 or 1, and between 2 and 15 this RTC is outside its design rule (at 2 one alarm came a tick
    late in simulation). `../BOARD.md` T5;
- its interrupt is the subsystem's second line: interrupt 12 at the processor (the first peripheral's is 11);
- on a chip without it the whole window reads 0: `sensing_adc_2nd_present()` tells.

**Tested:** `../sim/run_adc2nd.sh <run_dir>` runs `testcodes/of_adc2nd_test` on the chip's RTL built with the
second peripheral: its reset values, registers apart from the first's, six samples from each peripheral on its own
trigger (printed as `sample 0x...` and `sample2 0x...` for `../sim/adc_lane_check.py`), both interrupt lines
pending at the processor, each peripheral sampling on its own RTC's alarm (the second's samples 8 ticks of
its own time apart), and conversions with the improved macros' control bits set, which the runner judges by
the macros of the build (a zero must read mid-scale, through `samplez`: converter 0's with bit 0, and on
`sar_macro_zg` converter 1's with bit 10, printed as `zl2`; the lift pins must go to 11 and back on converter 1,
and on `sar_macro_zg` to 10 and back on converter 0, while the converter waits), and the dither of `sensing_adc.h`
on both of its lanes (`dither2`; h = 2 about the reset code): the trims each macro got at its samplings must be, on
`comparator_bin` (`sar_macro_zg2`; the runner reads the comparator from the macro's CDL), the code stepped by one
with the two pins complementary (15/16 17/14 16/15 15/16 14/17 13/18, trima/trimb), on the team's comparator
units (two codes a step); a program built for the other comparator (`SW_DEFS=SENSING_ADC_BIN_LANES_2ND=0`) fails
it. `NEG=1` runs it on the chip
without the second peripheral, where it must fail; `AUXNEG=zero` (`zero1`) gives converter 0's (1's) macro
`samplep` whatever the bit says and `AUXNEG=lift` (`lift0`) holds converter 1's (0's) lift pins at 00: each must
fail too. In an RTL run the frame model also stands in for the power plan's reference connections: a converter
clocked while its peripheral's reference pad is undriven (`OF_NO_ADC_VREF`: pad 15, `OF_NO_ADC_VREF2`: pad 14) is
an error. Such a chip
runs, unless `HOSTIO4=1`, with the mode strap high (FT1248 + UART2, its pad 33 open as on the board): the runner
sets `BOARD=1`. (Builds before the strap moved to pad 33 had it tied high inside the chip.)

## sensing_adc.h: more accuracy and a lower common mode, in firmware

`sensing_adc.h` (header only, beside `sensing_trim.h`) puts the converter studies' firmware recipes into functions
(`../BOARD.md` A5, A7, T2, U2, U5): `sensing_adc_quiet` / `_resume` (polling off and back), `_select` (0x11C),
`_convert` (one manual trigger), `_dither_mean` (U5: 2h + 1 conversions with each selected converter's trim stepped
symmetrically about its centre through the override registers, which are put back exactly; the mean of each lane in
1/256 code), `_offset_q8` (the offset from a dithered mean with the zero switch at the bias, A7: also for a converter whose
offset is beyond the trim), `_uv` (a mean to microvolts of VINP - VINN, offset subtracted and the +1.46 % gain taken
out, U2) and `_set_timing` (`adc_clkdiv` and `adc_samplediv` for the lowest common mode a sensor reaches, A5/T2).
(New, 11 Dec) `sensing_adc_inst_reset(base, mask)` holds the converters' `adc_inst_rst` bits (0x124) for at least
2 x max(`adc_clkdiv`, `adc_samplediv`) + 4 clock cycles, releases them and returns 0 when the read-back showed the
reset (trims 31 / 0 while held); call it after `sensing_adc_quiet()` and recalibrate or restore the codes after it
(`../BOARD.md` F4). Passed on 17m's routed netlist on both peripherals at 16 phases and at the largest divider.
Fixed point only. Each function's comment says what it expects. **"The ADC idle" in these functions means the converters have STOPPED:** status [3:2] (0x004) reads 0 while the second conversion of a trigger (with `adc_cal` set: a second calibration, which searches the trims again) still runs, and no register shows it. `sensing_adc_wait_quiet(base, cal)` waits for status idle and then that run's bound from the two divider registers (2 x s + 20 x c PCLK cycles after a conversion, 82 x s + 4 x c after a calibration; c = `adc_clkdiv`, s = `adc_samplediv` or c when 0), as half as many status reads (each at least 2 PCLK cycles); `sensing_adc_convert` returns only then, `sensing_adc_quiet`, `_select`, `_set_timing` and `_dither_mean` wait for it, and `sensing_trim.h`'s read, override and release do too (`sensing_adc_trim_wait_quiet`, the calibration bound). A program of its own must do the same before it reads 0x130 / 0x134, writes the trim override, the dividers or `adc_inst_en`, or gives up a calibration's equal inputs. **Tested:** `../sim/run_adc_quiet.sh` (`testcodes/of_adc_quiet`: a calibration, then 0x134 read 32 times at once: all the result; built the old way, waiting for status idle only, the run fails), on the four-converter chip and with both peripherals; the block-level facts in `agriculture_soc_main/Wrapper/sens_quiet_tb.sv` (`make quiet`, `make quiet2nd`).

    uint32_t was = sensing_adc_quiet(BASE);
    sensing_adc_select(BASE, 0xAu);                         /* converters 1 and 3 (U1) */
    sensing_adc_set_timing(BASE, 600u, 10000u);             /* common mode down to 0.60 V, 10 MHz: adc_clkdiv 32 */
    /* zero switch closed (A7): */
    sensing_adc_dither_mean(BASE, 0xAu, 8u, SENSING_ADC_CENTRE_BAL, zero);   /* 17 conversions */
    off1 = sensing_adc_offset_q8(zero[1]);
    /* zero switch open, the sensor connected: */
    sensing_adc_dither_mean(BASE, 0xAu, 8u, SENSING_ADC_CENTRE_BAL, m);
    uv1 = sensing_adc_uv(m[1], off1, 1800000u);             /* VREF in microvolts */
    sensing_adc_resume(BASE, was);

**Cost:** 656 bytes of code with every function used (`-Os`, Cortex-M0), plus the C library's unsigned division (266
bytes) if the program does not have it already (anything that prints a decimal has). No RAM of its own; the deepest
stack is `_dither_mean`'s, 112 bytes plus `_convert`'s 8 (gcc's stack-usage report).

**Tested:** `../sim/run_adc_dither.sh <run_dir>` runs `testcodes/of_adc_dither` on the four-converter chip's RTL,
with the macros' behavioural model in its external-input mode (`../sim/of_adc_input_mon.sv` drives the inputs by
channel) and set as the extracted macros measured: **the core's trim law, 2.1 mV a unit, set explicitly by plusargs**
(`+sar_macro_trim_law=1 +sar_macro_vtrim_unit=2.1e-3`; the model's default became this law on 8 Dec, before it
was the linear 5 mV-a-code law, which this test must not use: the plusargs keep it independent of the default),
the +1.46 % gain, and a +45 mV comparator offset on converter 3, beyond the trim. 19 checks, on 8 Dec all passed: one conversion reads the same code (128) at 0.30 and 0.55 LSB, while
the 17-point dithered mean moves +0.23 code on every lane (7 points: +0.14); the override registers and the trims are
restored; converter 3's calibration ends at its end stop and its offset is measured digitally as 45.3 mV; +1.000 V
then reads 1.00034 V on converters 0-2 and 0.99947 V on converter 3, where the same means without the gain correction
are more than 10 mV off; `_set_timing` gives 4 / 8 / 16 / 32 for 700 / 660 / 640 / 620 mV (BOARD.md A5's floors) and refuses 500 mV.
`NEG=1` is the negative control (a trim that moves nothing): the test then fails, as it must.
**On `comparator_bin`** (the comparator of `sar_macro_zg2`) **and `comparator_binw`** (`sar_macro_zg4`'s: the
second peripheral's two converters on a chip from this tree; unit 2.23 mV at 0.9 V, 3.60 mV at 1.2 V, range
+37.1 / -41.3 mV at 0.9 V) the trim has no units: 32 levels on binary weights (8, 4, 2, 1 and 3/4 of a unit), steps 1.3 to 3.1 mV
and a range of +34.1 / -38.3 mV at a common mode of 0.9 V, about twice at 1.2 V. On such a lane `_dither_mean`
steps the CODE and keeps the pins complementary (trima = 31 - k, trimb = k, k = the calibrated code (or the reset
code 16 with `SENSING_ADC_CENTRE_BAL`) + j, j = -h .. +h): one level a step, so h = 8 spans about +-19 mV at 0.9 V
(+-34 mV with units). Which lanes: `sensing_adc_bin_lanes(base)`, from `SENSING_ADC_BIN_LANES_1ST` (0) and
`SENSING_ADC_BIN_LANES_2ND` (0x3 for this tree's chip; a program for a chip built with other macros defines them
before including the header). The reset code 16 and "0 or 31 = at the end of the range" stay. Tested by
`../sim/run_adc2nd.sh` (above). Not tested: silicon,
where the trim unit's size and uniformity are open (`../BOARD.md` section 5).

## The first program on a new chip: `of_bringup` (new, 11 Dec)

`testcodes/of_bringup` prints the chip's identity, the second peripheral's presence and one conversion of
converters 1 and 3 and of 4 and 5, blinks the LED and ends `bringup ok`; its first store writes 0b1010 to 0x11C
(`../BOARD.md` U1). To build it, copy a sibling test's makefile into its directory:
`cp testcodes/of_timer_tap/makefile testcodes/of_bringup/`. Load it at 0 after the ROM's `stopped` line (or write it to
the flash, below) and open the serial port at 38,400. It passed on 17m's routed netlist at unit delay; not run with
delays or on a board. `of_memcheck` now tests the whole 2 kbyte of each expansion RAM (512 words;
`-DOF_MEMCHECK_X_WORDS=128` gives the old quarter); it passed on the same netlist.

## The first sensing program and the full memory test: `of_firstday`, `of_memfull` (new, 11 Dec)

`testcodes/of_firstday` is `../BOARD.md`'s first-day sequence as one program, to keep as the template for a sensing
program: `adc_inst_en` = 0b1010 first (U1); polling paused on both peripherals (F1, T4); converters 1 and 3
calibrated once at `adc_clkdiv` 32 with the pair at the bias, the codes checked against the end stops (C1-C3); the
reset trim put back through the override (the single-ended rule, C4); three samples read in the interrupt handler;
the converters reset through `sensing_adc_inst_reset()` (F4); the second peripheral's two converters calibrated with
their on-chip zero bits as the end-stop check, the reset trim put back, and zeroed with and without the lift (C1, U5). One line a step on UART2, `firstday ok` at
the end. **It does not drive the pair's changeover switch (A7):** add the GPIO write where its comments say, or hold
the pair at the bias for the whole run. Its waits are BOARD.md's for section 3's network (0.3 s at the bias, 80 ms
after the throw back); the simulation build (`OF_FIRSTDAY_SIM`) has none. On 17m's routed netlist at unit delay,
with every converter's inputs held equal (`XADD='+sar_macro_mode=2 +sar_macro_vdc=0 +sar_macro_vcm=1.3'`;
`OF_ADC_LANES_SAME` only gives every lane the same sine), it prints `firstday ok`. Not run on a board.

`testcodes/of_memfull` tests every word and every byte lane of the five memory blocks, the instruction memory
included: it saves each 128-word chunk, marches it and puts it back, running the march from expansion RAM L with
interrupts off (for the data memory with the stack moved to expansion RAM H). One line a block, `memfull ok` at the
end. Run it after `of_memscreen`, which writes whole words only. On 17m's routed netlist at unit delay it passes, and
with one byte-lane fault forced in each block it reports each block.

## The memory blocks' input hold race: `of_memrace` (new, 11 Dec)

`testcodes/of_memrace` tests a race that the memory screens above exercise only in part. A DFFRAM block keeps a written
word in latches that are open in the second half of the clock cycle and close at the next rising edge, through the
block's own clock tree, so its data-in pins must hold their value for a while after that edge (the tightest hold check
at the chip's memory pins; the shuttle's fill inside the blocks slows that tree). If they do not, the latches that
close last take the value the pins have in the next cycle: the next write's data, to whichever word it goes (the
closing does not depend on the next address), 0 in an idle cycle (seen after single stores and after bursts), or what
the bus carries during a read (not always 0). The release's timing puts those latches in the 16-word slice at byte
offset 0x3C0-0x3FF (words 240-255) of each block. The address pins race on the read side only: the block's output
registers take the addressed word at the rising edge, and the address pins change right after it: to the next address
in a burst, and after a single read to the address of the word written last (the bus bridge keeps it, see below); a
late register takes the word the new address selects. `of_memfull` (a march: the same data in each element) and
`of_memcheck` (each word's own address as its data, written four at a time by `STM`, read back four at a time by `LDM`)
exercise the 1-to-0 direction at every data bit (a write followed by an idle cycle: a lost race stores 0 for a written
1), the 0-to-1 direction only at the few low data bits in which consecutive addresses differ, and back-to-back reads
four words at a time.

`of_memrace` makes every data-in bit change both ways in the cycle after a write. For each 512-word block (expansion
RAM L, expansion RAM H, then the instruction memory's lower and upper blocks) and for four complement pairs (P, ~P) in
both phases: `PUSH {r0-r7}` with the stack pointer in the block writes eight words on eight consecutive clock edges, P
and ~P alternating, then the bus goes idle; `POP {r0-r7}` reads them back on eight consecutive edges; every word is
read again singly (a wrong single read is mostly wrong data stored, but a read-side race can also return the last
written word there; a burst read that races too returns word k+1 for address k and can hide a write race, which the
single reads catch); the same is done again over words 4-507 with the bursts moved by four words, so that the word each
burst ended on is followed by a write of its complement; then every word is written with its own address and read back
by `POP {r0-r6}` bursts (with P / ~P data a late output register that took another word would show only when address
bit 0 changed; with each word holding its address it shows whichever bits changed); then words i and 511-i are written
and read back in pairs (two stores or two loads are not on consecutive edges: an idle cycle lies between). Coverage:
every word but word 511 sees both a 0-to-1 and a 1-to-0 change of every data-in bit right after its write; between
back-to-back reads every address bit changes both ways except bit 8, which only rises (word 255 to 256: multiple loads
only count upwards); the bus bridge answers a read of the word written last from its own copy (see `set_word0` in the
boot ROM), so that word is checked from the memory only after the next sweep's writes. Lines: `mr <block> ok`, `mr
<block> FAIL <n> first <address> exp <value> got <value>` (n: wrong words on single reads plus failing address-check
bursts plus failing burst and corner reads; for a first failure in the address check, exp is the address and got is not
kept) or `mr <block> skip`, then `memrace ok` or `memrace FAIL <mask>`. `OF_MEMRACE_BLOCKS` (default 0xF: 1 RAM L, 2
RAM H, 4 and 8 the instruction memory's blocks) chooses blocks; `OF_MEMRACE_SIM` prints on the stream port and ends the
simulation; `OF_MEMRACE_QUICK` (one pair, no corner pairs) is the short form for simulation. `openframe.ld`; started as
any program.

The instruction memory's blocks are tested by a copy of the routines in RAM L: each block is first copied to RAM H,
tested with interrupts off, and put back by single stores. They are skipped (`mr il skip`, `mr ih skip`) when RAM L or
RAM H failed or the copy of the routines in RAM L reads back wrong, so a dead expansion RAM gives a FAIL line, not a
hang. The image is about 2.3 kbyte: its tail (constants and start-up data) lies in the upper block, which is saved and
put back with it, but a chip whose upper block fails on reads stops before it prints (as `of_memcheck`, 2.7 kbyte,
would). A fault or an NMI while the lower block is under test is fatal (its vector table is overwritten): the processor
locks up until a reset. RAM L and RAM H are left holding test data. A chip whose instruction memory loses the race from
1 to 0 in the words the image occupies (the lower block's slice 15 among them) cannot hold the program the boot ROM
loads by single stores (its check of the copy against the flash's sum fails as read from the memory, result -2): then
this program cannot run from it, and the boot ROM's report is the evidence.

On a board: run it at the board's 1.8 V, then with `vccd1` alone raised to its highest allowed value (through its
current-measurement link, BOARD.md S7; never above 1.95 V, the top of the 1.8 V devices' range), and if possible with
the package cooled. The margin is smallest on fast silicon at the highest supply; the sign-off's timing gives about the
same margin at -40 C and at 100 C on that corner, so the supply, more than the temperature, is the setting to push. Run
it ten times at each setting: a failure that appears only at the high supply or cold is the race; a pass at room
temperature and 1.8 V says little about the margin.

In the bench: `SMALL_SW=1 MEM_GATES=1 SW_DEFS="OF_MEMRACE_SIM OF_MEMRACE_QUICK"`; the boot alone is 3.9 ms of simulated
time (five to eight minutes of wall), and a 600 s runner limit ends the run before the program's last line even for one
instruction-memory block: give all four blocks a limit of about 1,800 s (an estimate; not yet run). On 17m's routed
netlist at unit delay, with the memory blocks as their gate netlists: with expansion RAM H's clock branch for its
slices 12-15 (one eighth of the block) made 3 ns late in the bench, a build of the full pass with one pair and without
the address check gives `mr xl ok`, `mr xh FAIL 00000083 first 9000031C exp FFFFFFFF got 00000000` (word 199, inside
the late eighth) and `mr il skip`; with RAM L's data-in delayed 3 ns inside the block instead (more hold margin), the
short form gives `mr xl ok`. A unit-delay run cannot show the race's margin (the block's cells have no delay there): it
shows that the program produces the accesses described above and reports a block whose clock is made late. A run with
delays at the fast corner, with the block's internal clock made later step by step, is the measurement; it has not been
made.

## The logger: `of_logger` (changed 11 Dec)

`testcodes/of_logger` is the field program: the sensing peripheral samples by itself every `OF_LOGGER_PERIOD_S`
seconds of its RTC (10 by default) and the program prints one line a sample on UART2, `t=<RTC seconds> adc 1h=<code>
3h=<code>` (converter i is byte lane i of the sample word; `h`: the thick-oxide switch). In order, at its start:
polling paused on both peripherals and the converters stopped (status idle, then `../BOARD.md` T4's wait);
`adc_inst_en` = 0b1010 (U1; all four only when built with `OF_LOGGER_ALL_CONVERTERS`, the comparison campaign,
which at the default period stays inside U1's envelope only with both pins of each pair at or below 1.30 V and U1's
other conditions); the FIFO cleared; `rtc_prescale` written to 5,000,000 (it is reset only at power-on, T5 / F8:
before 11 Dec the program relied on its reset value, and after a test program that leaves it at 16 and a warm reset
it polled every 32 us, filled the FIFO and dropped samples); the banner and the converter line; the period and
polling on; the interrupt and the processor's SysTick (a wake-up every 1.68 s). The second peripheral's converters
stay off (reset) and its polling paused.
- **What no program can prevent:** polling is on at every reset, so after a warm reset that finds `rtc_prescale`
  small ALL FOUR converters convert while the boot ROM runs, until the FIFO is full (32 samples), before the logger
  starts; the logger then stops them and clears those samples. Only power-on, or the program that changed the
  register writing it back before it resets the chip, prevents that.
- **The codes are raw**: the reset trim (16), no calibration, no zero subtracted (the converter line says
  `raw codes`). For volts subtract a zero taken with the pair's inputs joined at the bias (U5) and use U2.
- **At every wake it reads status bits 4 and 6**, which say what the LATEST trigger did: `! dropped` when it found
  the FIFO full (bit 4; a drop followed by a trigger that found room is not seen, nor one while the program is
  still printing a backlog); `! timeout: reset` when a conversion timed out with no sample (bit 6, a converter
  that stopped): it then holds `adc_inst_rst` for its converters 600 clocks and more (F4) and resumes polling,
  with the reset trim (no recalibration), once each time the bit comes (the bit stays set until a sample is
  written). **A converter that the reset does not cure gives that one line and then no line at all.** Before
  11 Dec a converter that stopped left it asleep for ever: no sample, no interrupt, and no other wake-up.
- **Not in it:** F10's drive of the floating pads (a cost in current), a watchdog, a zero, a calibration. The
  expansion-RAM build has no byte left for any of them (below).
- `testcodes/of_logger_sim` is the same with a 1 ms RTC "second" (`OF_LOGGER_RTC_PRESCALE` 5000) for the bench;
  `_expram` and `_xip` (below) are the same source (`_xip` with `OF_LOGGER_POLL`: no sleep, no SysTick, the two
  bits read in its loop). Gate level on 17m's routed netlist, unit delay (11 Dec):
  - with `rtc_prescale` written to 16 as the program's first act (the state such a warm reset leaves), the shipped
    program let converters 0 and 2 convert 32 times each before its first write and filled the FIFO (almost every
    sample dropped); the changed one kept converters 0 and 2 off and polled at its period;
  - a real warm reset (a program that left `rtc_prescale` at 16, then the processor's reset request; the ROM's
    `flash: skipped, warm reset`, then the changed logger from the same memory): the register read 16 after the
    reset; all four converters converted 32 times each in the first 3,100 clock cycles after it, while the ROM
    ran; from the logger's start converters 0 and 2 did not convert again, 1 and 3 converted at the program's
    period, and no `! dropped` came from the samples of the ROM's time;
  - with the converters' valid forced low the shipped program printed nothing more, the changed one printed
    `! timeout: reset`, reset the converters and logged again;
  - board mode (`../sim/run_board_sim.sh`: strap high, no host, UART2 decoded, the values checked): `of_logger_sim`
    passes; `of_logger_sim_all` with `BOARD_ADCV=1` passes (12 codes within 0.43 of the ideal, lines 10 s apart);
    `of_logger_xip_sim` with `XIP=1` (`flash: no image`, `flash: in place`, then the program from the flash)
    passes (its lines come slower than the simulation's 10 ms period, as a program run from the flash may);
    `of_logger_expram_sim` at RTL with `ROMLESS=1 DEADMEM="dmem imem_hi"` passes (the upper instruction block
    read 0; the data memory is flip-flops in this tree, which the bench does not kill: not a dead-data-memory run).

## Writing the board's flash, and the debug-probe fallback

The boot ROM loads a program from the development board's SPI flash (`bootrom/of_boot.c`; `mkflashimg.py` makes
the image). Three ways to get a program in; `../BOARD.md` has the pins and the rules around them.

### 1. Through the chip, from the board's USB port: `flashprog.py`

With FLASH_PROG high the chip holds itself in reset and passes the board's FT232H's SPI lines straight to the flash.
`flashprog.py` drives the FT232H (pyftdi) and writes the image. **FLASH_PROG's pin depends on the chip: pad 35,
J10.6, on a chip whose second sensing peripheral has its own reference (built from this tree); pad 14, J10.27, on
build 10 and every chip before, which this tool no longer serves: it refuses `--strap-pin J10.27` (changed 11 Dec,
with the software of that day).** J10.6 is revision B's pin: revision A of the board wires J10.1-J10.7 differently,
so find pad 35 on the board in hand first. **A BOARD WIRED FOR AN EARLIER CHIP HAS THE TOOL'S WIRE ON J10.27: ON A
CHIP FROM THIS TREE THAT PIN IS THE SECOND REFERENCE, AND THE TOOL DRIVES 3.3 V ON WHATEVER J12.2 IS WIRED TO (RULE
A1 OF `../BOARD.md`). MOVE THE WIRE BEFORE THE CHIP IS POWERED.**

1. Wire J12.2 (the FT232H's ADBUS5) to FLASH_PROG's pin (J10.6 on revision B, J10.3 on revision A), so that the tool
   drives FLASH_PROG cleanly. On a chip from this tree J10.27 is the second reference: never wire the tool to it. Never
   J12.1: it is the serial port's DTR#, which would hold the chip in reset whenever a terminal is open. Without the
   wire: `--prog-pin none`, and FLASH_PROG high by hand from a clean source (BOARD.md, S5).
2. Close any terminal on the board's serial port: the FT232H has one channel, serial port or SPI.
3. `pip install pyftdi`, then `python3 flashprog.py PROGRAM.bin --strap-pin J10.6` (on revision A as well;
   `--strap-pin J10.27` is refused: on a chip from this tree J10.27 is the reference of converters 4 and 5; changed 11 Dec; a raw binary or a `.hex`, linked for address 0 with
   `openframe.ld`; or an image `mkflashimg.py` made). 1 MHz by default (`--freq`). Without `--strap-pin` the tool
   refuses to raise FLASH_PROG (there is no default: it cannot tell the chip, and the wrong pin is the reference).
4. The tool: ACBUS0 high (the board's UART buffers off, because one of them drives the same data line) and FLASH_PROG
   high from the moment it opens the port; ACBUS1, the chip's reset, left an input; wake the flash; JEDEC identity
   EF 40 16 or stop before writing anything; clear any block protection; erase the 4 kbyte sectors the image covers;
   program 256-byte pages with the header's page last; read back and apply the boot ROM's own check; FLASH_PROG
   low (the chip boots from the flash); ACBUS0 back to an input.
5. Open the serial port (38,400 8N1) and press RESET: `nanosoc OpenFrame boot`, `flash: loaded`, the program.
   `python3 flashprog.py PROGRAM.bin --strap-pin J10.6 --verify` reads it back without writing.

If the identity reads `ffffff`: FLASH_PROG is not high or the board's UART buffer is still on (fit J2 as well);
`000000`: a short or the flash unpowered.

### 2. A debug probe (SWD), no flash needed

A 3.3 V probe on J10.21 (SWDCK), J10.20 (SWDIO, the probe pulls it up), ground J10.28, at 1 MHz or slower. Attach
after the ROM has printed its `stopped` line (REMAP is then 0 and address 0 is the instruction memory; earlier, load
at 0x20000000 instead, or write 0 to 0x4001F000 first). With OpenOCD and a CMSIS-DAP probe:

    openocd -f interface/cmsis-dap.cfg -c "transport select swd" -c "adapter speed 1000" \
      -c "swd newdap chip cpu -enable" -c "dap create chip.dap -chain-position chip.cpu" \
      -c "target create chip.cpu cortex_m -dap chip.dap" -c "init" -c "halt" \
      -c "load_image PROGRAM.bin 0x0 bin" -c "verify_image PROGRAM.bin 0x0 bin" \
      -c "mww 0xE000ED0C 0x05FA0004" -c "shutdown"

The last write requests a system reset: the ROM prints `flash: skipped, warm reset` and starts the program in the
memory. (Simulated with OpenOCD 0.12.0 on 17m's netlist, 11 Dec, at 1 MHz on a healthy chip, not with a probe, in
the "earlier" form: halt, 0 to 0x4001F000, `of_memfull` loaded at 0 and verified, the reset request: the ROM printed
`flash: skipped, warm reset` and `REMAP->IMEM0`, and the program `memfull ok`; RSTINFO 0x4001F010 then reads 1.) It does so only for a program whose first two words pass the ROM's check (its stack pointer in
the data memory, its entry in the instruction memory: `bootrom/of_boot.c`, `vectors_ok`; read from the source, not
simulated), i.e. one linked with
`openframe.ld`; a program linked with `openframe_expram*.ld` (stack in expansion RAM H) is not started this way: use
`of_start_romless`. The debug port is off while RESET or FLASH_PROG is held and for 72 clocks after (no connect-under-reset); if
it does not answer after FLASH_PROG was moved, press RESET once. The program is lost at power-off.

### 3. A separate SPI programmer on J7

Hold the chip in reset (J10.1 to ground), FLASH_PROG low: the chip leaves the flash's pins alone. Any 3.3 V SPI
programmer on J7 (1 CS#, 2 SO, 5 SCK, 6 SI; ground J10.28) and `flashrom` with the image from
`mkflashimg.py PROGRAM.bin --bin image.bin`, padded to the part's 4 Mbyte with 0xFF
(`python3 -c "import sys; d=open(sys.argv[1],'rb').read(); open(sys.argv[2],'wb').write(d+b'\xff'*(4194304-len(d)))" image.bin full.bin`).

### What has been tested, and what has not

- Tested without a board: `flashprog.py --selftest`, the tool against its flash model (29 cases since 11 Dec: blank flash, deep
  power-down, block protection, a locked status register, two wrong identities, a slow and a stuck erase, a session
  stopped at 40 points never leaving a header over a partial program, an oversized program, verify only, the
  program to run from the flash, four for the refusal to raise FLASH_PROG without `--strap-pin`, and three for `--strap-pin J10.27` refused).
- Tested without a board: the tool's own SPI transfers replayed byte for byte through the chip's FLASH_PROG
  pass-through into the simulation's flash model, after which the chip boots from it
  (`FLASH=prog FLASH_TOOL=1 sim/run_gl_sim.sh ...`, at RTL and on the layout's gate-level netlist).
- Checked: the pyftdi calls (configure options, the GPIO masks on the FT232H's 16-bit port) against pyftdi 0.57's
  own GPIO code.
- **Not tested until there is a board:** the FT232H itself (its USB access, ACBUS0 overpowering the board's 500 ohm
  pull-down on the buffers' enable), the pass-through at 1 MHz on the real wiring, the W25Q32JV's real timings and
  status bits, the OpenOCD commands with a real probe, and the J7 path.
- **(new, 11 Dec) Fit J2 while the tool runs (revision B).** The FT232H's data sheet guarantees its output high
  (2.4 V) at 2 mA only, and holding the board's 500 ohm pull-down above the buffers' 2.0 V threshold takes about
  4 mA: with J2 fitted the buffers are off whatever ACBUS0 manages (without it the identity check stops before
  anything is written if ACBUS0 loses). Take J2 off afterwards to see UART2; on revision A the buffers are off
  unless J2 is fitted (`../BOARD.md`, section 2). **The PC needs pyftdi's USB access:** on Linux a udev rule for
  0403:6014 and membership of `plugdev`; on Windows Zadig's libusb-win32 driver, which replaces the serial port's
  driver for the board's one USB device until it is put back (the SWD path is simpler there). The board's flash is
  a W25Q32FV on revision 5B's schematic (W25Q32JV on newer boards; both answer EF 40 16). A program can also come in over
  the host link, but only through an FT1248 slave adapter, never the board's USB chip (`../BOARD.md`, section 2 and F12).
  An upload over the host link (`U <count>`) cannot be aborted: if the host stops part way the debug monitor takes
  every later byte as upload data and answers nothing. Recover by sending the bytes still owed (any value) until the
  echo and the `]` prompt return, or press RESET; SWD keeps working meanwhile (`../BOARD.md`, section 2, "The debug
  monitor's input rules"; new, 11 Dec).

## A chip whose memories do not work: `openocd_openframe.tcl`

`../BOARD.md` (section 4, "A chip whose memories do not work") has the failure signatures and the reasoning; this is
how to run the checks. Every procedure is in `openocd_openframe.tcl`, which also sets up the SWD target (a 3.3 V
CMSIS-DAP probe on J10.21 SWDCK, J10.20 SWDIO, ground J10.28, 1 MHz; OpenOCD 0.12 or later). The debug port needs no
memory: these work with all five memory regions dead (on build 17m four memory blocks and the flip-flop data
memory).

    # the memory screen, on every chip at bring-up (it overwrites the instruction memory)
    openocd -f interface/cmsis-dap.cfg -f openocd_openframe.tcl -c "init; of_memscreen; shutdown"

    # the four converters by register: polling off, one conversion, then calibrate the thick-oxide pair (0b1010)
    # with each pair's zero switch at the bias (../BOARD.md A7, C1), and read the codes; with sensors on the pins
    # write adc_inst_en = 0b1010 first (U1; changed 11 Dec: the procedures leave all four on)
    openocd -f interface/cmsis-dap.cfg -f openocd_openframe.tcl \
      -c "init; halt; of_wr 0x6000011C 0xA; of_adc_quiet; echo [format 0x%08x [of_adc_convert]]" \
      -c "echo [format 0x%08x [of_adc_calibrate 0xa]]; shutdown"

    # start a program without the boot ROM
    openocd -f interface/cmsis-dap.cfg -f openocd_openframe.tcl -c "init; of_start_romless PROGRAM.bin; shutdown"

    # hold a converter's reset long enough (new, 11 Dec; ../BOARD.md F4): mask 0x2 = converter 1, base optional
    openocd -f interface/cmsis-dap.cfg -f openocd_openframe.tcl -c "init; halt; of_adc_inst_reset 0x2; shutdown"

`of_memscreen` prints one line a block (`ok` or `BAD (n mismatches)`) and returns the number of bad blocks. Its test:
March C- (write 0 up; read 0 write 1 up; read 1 write 0 up; read 0 write 1 down; read 1 write 0 down; read 0), then
each word written with its own address and read back, then 0x55555555 and 0xAAAAAAAA. At 1 MHz with a USB probe
expect tens of seconds for the 9 kbyte of build 17m (2 + 2 + 1 + 2 + 2 kbyte). `of_adc_override i a b` writes converter i's two trim codes (`a` to the
trima pin, `b` to trimb; complementary codes `a = 31 - b` keep the trim's total) and enables the override;
`of_adc_drain` returns the FIFO's samples. The memory map: instruction memory 0x20000000 (lower 2 kbyte) and
0x20000800 (upper), data memory 0x30000000 (1 kbyte), expansion RAMs 0x80000000 and 0x90000000 (2 kbyte each on build 17m; 512 bytes on the builds before; changed 11 Dec;
every memory repeats through its region with no bus error: `../BOARD.md`, F5),
REMAP 0x4001F000, the sensing peripheral 0x60000000.

`of_start_romless` first resets the system with the reset-vector catch (`reset halt`: SYSRESETREQ, which the debug
port survives, and the processor halts before the ROM's first instruction), loads at 0x20000000 (the instruction
memory's own address, valid whatever REMAP holds), writes 0
to REMAP so that address 0 is the instruction memory and the image's vector table is the processor's, sets MSP and PC
from the image's first two words and xPSR's Thumb bit, and resumes. The ROM never runs; a reset runs it again.
(Before 11 Dec it only halted the processor. On a chip whose data memory is dead the ROM ends in its HardFault
handler, and a program started from there by a halt and new registers runs with HardFault still active: no
interrupt is ever taken, a WFI never wakes, and its first SVC or fault locks the processor up. Simulated with
OpenOCD on 17m's netlist: the old procedure from the HardFault handler locked up at the program's first SVC; the
new one ran it.) `verify_image` prints `Error: No working memory available`: the file gives the target no work
area, so that it works with every memory dead, and OpenOCD then reads the image back instead; only a `verify failed`
or `contents differ` line is a mismatch.

**A program that lives wholly in an expansion RAM** (linked at 0x80000000, its first two words its stack pointer and
entry; new, 11 Dec): the boot ROM never starts one (it wants a stack pointer in the data memory and an entry in the
instruction memory), and no linker script here puts a whole program there (`openframe_expram*.ld` keep the code in
the instruction memory). Start it with the probe, `reset halt` first as `of_start_romless` does (a plain `halt` on a
chip whose data memory is dead leaves the ROM's HardFault active):

    openocd -f interface/cmsis-dap.cfg -f openocd_openframe.tcl \
      -c "init; reset halt; load_image PROGRAM.bin 0x80000000 bin; verify_image PROGRAM.bin 0x80000000 bin" \
      -c "reg msp [of_rd 0x80000000]; reg pc [expr {[of_rd 0x80000004] & ~1}]; reg xPSR 0x01000000; resume; shutdown"

REMAP stays 1 after the reset, so address 0 is the boot ROM, whose vectors stop in a loop: such a program takes no
interrupt (and no fault handler of its own) and polls, as a program run from the flash does. (Only a 24-byte stand-in has been run
this way: OpenOCD 0.12.0 on 17m's netlist in simulation, 1 MHz, a healthy chip, 11 Dec; it ran from expansion RAM L
with its stack in H, REMAP 1. No real program has been run like this, and nothing with a probe.)

**Hardware breakpoints** work only below 0x20000000 (the Cortex-M0's breakpoint unit; OpenOCD says "cannot handle
HW breakpoint above address 0x1FFFFFFE"): in the ROM, and in the instruction memory at its address-0 alias, where
`openframe.ld` and `openframe_expram.ld` link programs. A program linked at 0x20000000, code in the expansion RAMs
(`.ramfunc`) and a program run from the flash (`openframe_xip.ld`, 0x70002010) cannot take one: `bp addr 2` without
`hw` sets a soft breakpoint in RAM; in the flash there is none (single step and the two watchpoints still work).

**Probes:** CMSIS-DAP (`interface/cmsis-dap.cfg`) and J-Link (`interface/jlink.cfg`) take the file as it is; an
ST-Link only through `interface/stlink-dap.cfg` (the file then selects `dapdirect_swd`), not `interface/stlink.cfg`
(OpenOCD 0.12.0 parsed the file with each of these interface files and no probe attached; no probe of any kind has
been tried).
`of_start_xip` also starts with `reset halt` (changed 11 Dec). As of commit 752c70d1 (before the setting below) it
ran in OpenOCD 0.12.0 on 17m's netlist in simulation (remote_bitbang, unit delay) with the board's flash model and
`of_logger_xip` of 10 Dec in the flash, at a 1 MHz SWCLK: from a booting chip, and from the ROM's HardFault handler
with every data-memory flop held at 0; the logger printed on UART2 both times. **Flash reads by the probe (changed
11 Dec).** A read through the flash read block after a jump waits about 130 clock cycles (13 us at 10 MHz) and the
debug port answers WAIT; OpenOCD 0.12.0's bit-banging SWD driver then writes ABORT (to clear the sticky flags) and
repeats the read, and in the simulation (remote_bitbang, 4 MHz SWCLK) that repeated read returned 0 with no error:
`of_start_xip` stopped with "header 0x00000000". At 1 MHz no WAIT came. So `of_start_xip` sets
`chip.dap memaccess 255` (255 idle clocks after each access: enough up to about 15 MHz) while it reads the flash and
puts back 8, the value OpenOCD's `cortex_m` target sets, on every way out, a failed read included. In the same
simulation at 4 MHz on a healthy chip it started the flash program (the setting's first form with `of_logger_xip`
of 10 Dec; the form in the file with that of 11 Dec, the setting reading 8 afterwards); its failure paths ran in
OpenOCD's interpreter against stand-ins and in the self-test below. The
setting acts only where the driver adds the idle clocks: OpenOCD's bit-banging drivers (remote_bitbang, and the
GPIO drivers built on the same code, such as linuxgpiod) do; its CMSIS-DAP driver ignores it (that probe's
firmware retries a WAIT itself: not simulated). Any other read of the flash window by the probe (`mdw 0x70002000`
included) has the same trap: keep SWCLK at 1 MHz or slower, or with a bit-banging probe give
`chip.dap memaccess 255` first and `chip.dap memaccess 8` after (left at 255 it makes every access several times
longer, a memory screen included). For a chip whose data memory is dead, link the flash program with
`openframe_xip.ld` (expansion RAMs), not `openframe_xip_ff.ld` (its data and stack are in the data memory's
flip-flops; read from the linker scripts, not simulated).
Do not wire the probe's reset line to the chip's RESET: the debug port is off while RESET is held, and the file's
resets are the processor's SYSRESETREQ.

**Tested how:** the procedures ran in plain Tcl 8.5 (OpenOCD uses Jim Tcl) against a stand-in for OpenOCD's
`read_memory`, `write_memory`, `reg` and `load_image`: the screen passes five healthy blocks and fails exactly the
block with a fault (a dead data memory, one stuck bit in one word of expansion RAM H, an address bit stuck in the
instruction memory's upper block, all five dead); the converter procedures write the register sequence above to a
stand-in peripheral; the ROM-free start sets REMAP 0, MSP and PC from the image. **With OpenOCD (11 Dec):**
OpenOCD 0.12.0 (its remote_bitbang adapter with SWD) drove build 17m's routed netlist in simulation (unit delay, the
memory blocks' models, a 4 MHz SWCLK in simulated time): connect (DPIDR 0x0bb11477, a Cortex-M0 with 4 breakpoints
and 2 watchpoints), halt, registers, memory in all five regions, `of_start_romless`, `of_screen_block` on the data
memory (ok; with one flop held at 1, BAD with 4 mismatches), `of_adc_inst_reset 0xF` (0x1f1f1f1f / 0 while held),
single step, a hardware and a soft breakpoint, a watchpoint, a lockup seen and cleared, `reset halt`, and the whole
`of_memscreen` (five regions ok, about 11 minutes of wall time in simulation). With the board's flash model added
(second check, 11 Dec, 1 MHz SWCLK): `of_start_xip` as of 752c70d1 with `of_logger_xip` in the flash, from a booting
chip and from the ROM's own HardFault handler with every data-memory flop held at 0 (the logger's lines on UART2 both
times), and `of_start_romless` on that chip with `of_logger_expram_sim` (the logger of 10 Dec; its lines t=10 to t=110
on UART2: its interrupt is taken). The screen takes about 24,000 SWD
transactions a kbyte. **Not tested:** a probe on silicon. **SWD (changed 11 Dec):** on build 17m's routed netlist 10 of SoC Labs' 11 debug checks pass at gate level;
the 11th, the lockup sub-test, fails on the prebuilt test's stack, which lies above the 1 kbyte data memory and wraps
onto the test's own variables, not on the debug port; with every data-memory flop dead the probe still attaches and
a ROM-free start runs a program (`../BOARD.md`, section 4).

### A program for a chip whose data memory does not work: `openframe_expram.ld`

The boot ROM keeps its stack in the data memory, so a chip whose data memory does not work never starts a program by
itself; a debug probe can (`of_start_romless`). The program must then keep out of the data memory: link it with
`openframe_expram.ld` (`LINKER_SCRIPT=` in the test's make variables; `OF_LD=` for `../sim/run_gl_sim.sh` and
`../sim/run_board_sim.sh`). Its data and bss go to expansion RAM L (0x80000000, its first 512 bytes), its stack to expansion
RAM H (0x90000000, its first 512 bytes; the script was written for the 512-byte RAMs of the builds before 17m: on
17m, whose RAMs are 2 kbyte, it uses a quarter of each; `openframe_expram2k.ld` uses all 2 kbyte of each; changed 11 Dec), and its code, constants and initialised data must fit the instruction memory's
lower 2 kbyte, so it also runs with the upper block dead.

`testcodes/of_logger_expram` is the logger so built (`testcodes/of_logger_expram_sim` with the simulation's RTC
prescaler). It refers to a symbol only this linker script defines, so a link with another script fails; and it
replaces the C library's `exit()` (the logger never returns), which drops `exit` and the library's 96-byte
reentrancy block (since 11 Dec the ordinary logger does the same, which keeps it under 2 kbyte too).

| Build | Instruction memory | Data memory | Expansion RAM L / H |
|---|---|---|---|
| `of_logger`, `openframe.ld` | 2,040 bytes (code 2,028, initialised data 12) of 4,096 (11 Dec; under the lower 2,048) | 52 bytes of data and bss, the stack above (384 kept free) | - |
| `of_logger_expram`, `openframe_expram.ld` | 2,048 bytes (code 2,036, initialised data 12): the lower 2,048 exactly (11 Dec) | none | 52 bytes / the stack, 512 |
| the same without the `exit()` replacement | about 2,190 bytes: does not fit | none | 148 bytes / 512 |

So the variant costs 8 bytes of code (the link check), and since 11 Dec it leaves nothing under the 2 kbyte (the
simulation build the same): code added to `of_logger.c` must still link as `of_logger_expram` (the link fails with
"does not fit" otherwise; `openframe.ld` has no such check, so the ordinary build can grow past 2,048 bytes without
a word, and then no longer runs with the upper block dead). What it costs is RAM: 512 bytes
of stack in place of up to 972, and no data memory at all.

**Tested (RTL, the board's conditions, 8 Dec, on the tree merged with the tape-out branch):**
`ROMLESS=1 DEADMEM="dmem imem_hi" RTL=1 ../sim/run_board_sim.sh - <dir> of_logger_expram_sim`: the data memory and
the instruction memory's upper block read 0 from time 0 (`../sim/of_dead_mem.sv` forces their read data), REMAP is
held at 0 so that the processor takes the image's own vectors from the instruction memory and the boot ROM never
runs (the bench's stand-in for the probe's start: the SWD path itself is not simulated). PASS: the logger's six
lines on UART2 in the strict format (its mode line, the converters, t=10 to t=40), no framing error, no line from
the ROM. Control: the ordinary logger (`openframe.ld`) started the same way with nothing dead: PASS. Negative
control: the ordinary logger with the data memory dead: not one line, FAIL as it must.

## A program run from the flash: `openframe_xip.ld`, `mkflashimg.py --xip`

A chip built with the wrapper's `OF_HARDEN_XIP` (`../rtl/openframe_project_wrapper.v`) has a flash read block
(`../rtl/of_xip_flash.v`, around PicoRV32's `spimemio`): the board's flash as read-only memory on the bus, so that a
program runs where it stands in the flash and needs no instruction memory. It is there for a chip whose instruction
memory does not work, and it also takes programs larger than that memory's 4 kbyte.

| Address | What |
|---|---|
| 0x70000000 to 0x70FFFFFF | the flash, read only: bus address 0x70000000 + flash address (repeats up to 0x77FFFFFF) |
| 0x78000000 | the hand-over register: write 0x58495001 to give the flash's pads (GPIO 39-42, 36, 37) to the block, 0x58495000 to give them back to the port; reads bit 0. It is 0 after every reset: the pads are then port pins, as the boot ROM and every program expect |

The sensing peripheral keeps 0x60000000 (and its repeats up to 0x6FFFFFFF). While the hand-over is off a read of the
flash returns 0 at once. While it is on, a read waits for the flash: about 64 clock cycles for the word after the
last one and about 130 after a jump (plain single-bit reads, the flash's clock at half the system clock), so code
runs some fifty times slower than from the instruction memory. The logger still prints a line in about 25 ms.

**The system clock it works at: the board's 10 MHz, and not above about 20 MHz.** The flash's clock is the system
clock divided by two (5 MHz on the board) and there is no slower setting. One path binds: the flash puts each bit
out when its clock falls, and the block takes it one system-clock period later; inside that period go the chip's
clock-to-pad delay, the pad, the flash's 6 to 7 ns, the board, the pad back and the path to the flop. The build
bounds the two legs inside the chip at 30 ns each, which with the pads' worst figures (15 ns out into 90 pF, 2.1 ns
in) guarantees 85 ns: inside the board's 100 ns. With the legs a layout usually gives (about 12 ns each) the limit
is near 20 MHz; the build's own figures are in its pad timing report (sign-off's `FLASH_ROUND_TRIP` line). Do not run
a program from the flash on a faster clock than that report allows. The ROM's own loader, which reads the flash
through port pins at about 0.3 MHz, does not use this path.

**What goes where in the flash.** The ordinary image (for the instruction memory) keeps flash address 0. The program
to run from the flash stands at 0x2010, behind a 16-byte header at 0x2000 (`NXIP`, length, CRC-32, inverted length):
`mkflashimg.py [ORDINARY] --xip PROGRAM` makes both, and `flashprog.py [ORDINARY] --xip PROGRAM` writes them (with
`--xip` alone the ordinary image is left as it is). The program is linked with `openframe_xip.ld`: code and constants
at 0x70002010, data and bss in expansion RAM L, the stack in expansion RAM H, nothing in the instruction or the data
memory. Up to 57,328 bytes fit below the flash's first 64 kbyte (the region the script declares; the block itself
reaches 16 Mbyte). The tools refuse a program that was not linked for that place.

**Who starts it.**
- The boot ROM, where it would otherwise stop: after `memory: BAD SUM` three times (the instruction memory does not
  hold what was copied into it), after `flash: BAD SUM` three times, or after `flash: no image` with no program in the
  memory. It switches the hand-over on, checks the header and the CRC-32 of the whole program as read through the
  block, prints `flash: in place` and starts the program from its first two words (stack pointer, entry). With no
  good program at 0x2000 it gives the pads back and stops exactly as before; if a header is there but the program's
  sum is wrong it first says `flash: BAD SUM at 0x2000` (a damaged program, or a flash that the block does not read
  as the port pins did). So a flash that holds only such a program
  starts it at every power-up (`flash: no image`, `flash: in place`), and a flash that holds both starts the ordinary
  one on a chip whose instruction memory works. The ROM that does this is the one built with `OF_XIP=1`
  (`bootrom/of_bootrom_xip.ref`); `bootrom/Makefile` takes the setting from the wrapper's switch, so the ROM always
  matches the chip.
- A debug probe: `openocd -f interface/cmsis-dap.cfg -f openocd_openframe.tcl -c "init; of_start_xip; shutdown"`
  (hand-over on, header checked, MSP and PC from the program's first two words). Only on a chip with the block.

**No interrupts: a program run from the flash polls, and must not enable an interrupt (SysTick included).** While
it runs, address 0 is still the boot ROM (REMAP stays 1), so the processor's vectors are the ROM's, and those stop
in a loop. The vectors cannot be moved: this processor has no vector table offset register. Measured, not read:
`testcodes/of_vtor_probe` writes 0x70002000 and then all ones to 0xE000ED08, where such a register would be, and
reads 0 back both times with no bus error ("VTOR: none", chip RTL, 8 Dec). Such a program polls: `testcodes/of_logger_xip` is the
logger built with `OF_LOGGER_POLL` (it looks at the sensing FIFO in a loop; no handler, no sleep). A fault in such a
program ends in the ROM's loop; a watchdog or a reset starts the ROM again, which takes the same path.
Trampolines in the ROM (its vector entries jumping through a table in the flash) were the alternative: 30 more
vector entries and a stub in a ROM whose normal path must not change, against one `#define` in the program.

**A chip on which no memory block works: `openframe_xip_ff.ld`. Use this script for the program you leave in the
field.** Where the data memory is flip-flops (the memory wrapper's `OF_HARDEN_DMEM_FF`, 256 bytes at its top or
more; the chip of 8 Dec has all of it in flip-flops), link the flash program with `openframe_xip_ff.ld`: its data, bss and stack are then in the data memory's top 256 bytes (0x30000300 to 0x300003FF, where the
boot ROM's own stack is too), and nothing it needs is a pre-hardened block. The logger fits (52 bytes of data and
bss, 160 kept for the stack). In the simulations: `XIP_LD=openframe_xip_ff.ld` beside `XIP_TEST=`.

**Timing on the board, as simulated at 10 MHz.** Before `flash: in place` the ROM sums the program (about 15 ms for
the logger's 1.9 kbyte, `of_logger_xip`). The line itself comes as its first letter, a pause of about 27 ms, then the rest: where the
ROM would stop it prints on every channel it started with, and with no host the stream port holds each such line's
first character until the ROM gives the port up (today's stop lines do the same). The flash program's own first
character follows 50 to 70 ms later (`board_uart_init()` lets the ROM's characters out with a delay loop that is
some fifty times slower from the flash). After that a line of the logger takes about 25 ms.

**For a node that must start whatever has failed:** write BOTH images, `flashprog.py ORDINARY --xip PROGRAM`, the
second linked with `openframe_xip_ff.ld`, before the node goes to the field. A healthy chip then runs the ordinary
one from the instruction memory at full speed; a chip whose instruction memory has failed runs the second from the
flash, and needs no memory block for it. With no second image such a chip stops at `memory: BAD SUM, stopped`.

**Two surprises when the flash is written again.**
- Writing only the ordinary image (`flashprog.py ORDINARY`, or a programmer on J7 that writes the first 8 kbyte)
  leaves whatever program stands at 0x2000 in place, and it stays the ROM's fallback: should the ordinary image later
  be damaged or erased, the ROM runs that older flash program (`flash: in place`) where the ROM of 8 Dec would have
  stopped. `flashprog.py ORDINARY` says so when such a program is there. When the ordinary program changes, write
  the flash program again with it (`flashprog.py ORDINARY --xip PROGRAM`), or remove it with
  `flashprog.py --erase-xip` (the sector of its header erased) if the board is to have none.
- Writing the flash with FLASH_PROG holds the chip in reset, and the instruction memory keeps what it held. If the
  flash then holds only a flash program (no ordinary image), the ROM at the next RESET finds `flash: no image`,
  finds the OLD program still in the instruction memory, and starts that (`REMAP->IMEM0`), not the flash program.
  After writing a flash that has no ordinary image, power the board off and on (not only RESET): the memory then
  holds nothing the ROM accepts, and it goes on to `flash: in place`. `flashprog.py --xip PROGRAM` alone ends by
  saying so.

**A flash that is still busy at the start** (the ROM built with `OF_BUSY=1`, which follows `OF_XIP`). A node
that writes its own flash can be reset in the middle of a sector erase (up to 0.4 s): at the next start the flash
answers nothing but its status, the ROM's three looks 20 ms apart find no image, and the ROM of 8 Dec then stops
for good. This ROM asks the flash's status in each of the two waits between its looks. Only a part that ANSWERS
"busy" (the status byte twice, equal, bit 0 set, not all ones) is waited for: asked again every 200,000 clock
cycles, at most 25 times a wait: 10,000,000 clock cycles in the two waits, 1.0 s at 10 MHz. Then the next look
follows at once; after a wait's last question the ROM prints `flash: busy` and goes on to its usual verdict. A
board with no flash, or a data line that floats at 0 or at 1, is not "busy": it gets the three looks and no more,
and reaches the verdict a few clock cycles EARLIER than before (the question replaces a slightly longer piece of
the wait). Nothing in the stop state changes: once stopped, the ROM does not touch the flash again.

What the wait covers, and a rule for a node that rewrites its own program (from the independent review of this
ROM, 8 Dec): the cap of about 1 s covers a 4 kbyte sector erase (0.4 s at most on the board's W25Q32JV) and page
programs. It does NOT cover a 32 or 64 kbyte block erase (1.6 and 2.0 s at most) or a chip erase (up to 50 s): a
reset during one of those still ends, after the cap, in the verdict the flash's contents give at that moment. And
because the ROM now waits for an interrupted erase to end and then READS the image, a node that replaces its boot
image in place must make the old image's header invalid FIRST and write the new header LAST (or keep a second
program at 0x2000 for the ROM to fall back to): an intact header over a half-written body is read as a bad image,
and the ROM stops with `flash: BAD SUM, stopped`, where the ROM of 8 Dec, finding the flash busy, would have gone
on with the copy still in memory after a reset without a power cycle.

**A flash left in its power-down.** A program may put the flash into deep power-down (0xB9). After a reset the boot
ROM wakes it (0xAB, then 40 us) before it reads anything, the hand-over included, so the ROM's start is not
affected. A debug probe that switches the hand-over on by itself meets a flash that may still be asleep: the block
sends its own wake-up, but its first read command follows inside the part's 3 us wake-up time and is not heard.
So a probe's start must read one word through the block and throw it away before it reads the header (a read at
another address starts a new command, long after the wake-up time): `of_start_xip` does (`../sim/run_xip_unit.sh`
shows the block's side of this, `tclsh openocd_xip_selftest.tcl` the procedure's).

**What a program run from the flash must not do:** drive the flash's port pins (P1[8] to P1[11], P1[13], P1[14]:
the pads are the block's, so nothing happens, and reads of those pins show the block's traffic); switch the
hand-over off while it runs from the flash; put the flash into power-down.

**What the flash sees.** While the block has the pads and is idle, the flash stays SELECTED: after a read the block
keeps the select low and waits for the next word in sequence. So the flash draws its active current, not its
standby current, for as long as a program runs from it. When the hand-over goes off (the ROM's "no good program"
path) or the chip is reset in the middle of a read, the pads are let go at once: the select rises through the pad's
pull-up and the clock and data lines are left where they were. The flash sees an unfinished read command, which it
drops: nothing in it is written or erased, and no clock edge follows. Code that switches the hand-over off and on
again leaves at least three clock cycles between the two writes (two writes one or two cycles apart can show the
pads a runt of under 1 ns before the block's reset lands; nothing in the ROM or the tools does that).

**Tested (8 Dec; the chip's RTL in the frame model with the flash model and its timing checks on, the block's pads
through the real ports; runs of `../sim/run_board_sim.sh` unless said):**
- The block alone, as the bus drives it: `../sim/run_xip_unit.sh <dir> [<gate netlist>]` (Icarus): 1,883 checks at a
  100 ns and a 30 ns clock, at RTL and on the block's own gate netlist (flops starting unknown); a flash that returns
  one wrong bit, a wrong expectation and an 8 ns clock (the flash's timing limits) each fail as they must.
- The wrapper's pads: `../sim/run_wrapper_xip_eq.sh <dir>` (Icarus) against the wrapper before the feature (829b360
  by default; a reference that already has the block is refused), with and without the second peripheral's switch,
  200,000 random steps a run: no difference with the switch at 0; none with the switch at 1 and the hand-over 0; none
  with FLASH_PROG high and the hand-over 0, 1 or unknown; with the hand-over on, GPIO 36, 37, 39-42 and no other. A
  mutant wrapper (`WRAPPER=`, one pad's existing logic changed) fails.
- A probe's start (`ROMLESS=1 XIP=1 ... of_logger_xip_sim`): the bench sets the hand-over bit, the stack pointer and
  the entry; the logger's lines from the flash, no line from the ROM.
- The ROM's start with only the flash program in the flash (`XIP=1 ... of_logger_xip_sim`): `flash: no image`,
  `flash: in place`, the logger's lines.
- A dead instruction memory (`XIP_TEST=of_logger_xip_sim DEADMEM=imem_lo ... of_logger_sim`): `memory: BAD SUM` three
  times, `flash: in place`, the logger's lines; no `REMAP->IMEM0`.
- Every memory block dead (`XIP_TEST=of_logger_xip_sim XIP_LD=openframe_xip_ff.ld
  DEADMEM=dmem,imem_lo,imem_hi,expram ... of_logger_sim`, the data memory flip-flops): the same lines; the flash
  program's data and stack in the flip-flops. Control: the data memory in blocks, dead: the ROM's banner at most.
- A damaged flash program (`XIP_BAD=1`): `flash: BAD SUM at 0x2000`, then the ROM's stop line; nothing starts.
- What could still stop a chip whose blocks are all dead: the flash left in deep power-down at reset (`FLASH_ASLEEP=1`,
  every block dead): the ROM wakes it and the program runs (a part that never wakes: nothing starts, as it must);
  the flash's hold pin (IO3) floating low whenever the chip does not drive it: the program runs (with the wrapper's
  drive of that pin taken away the ROM cannot read the flash, as it must); a flash that answers nothing for its first
  30 ms: the program runs.
- Both programs in the flash on a healthy chip: the ordinary one starts as ever (`flash: loaded`, `REMAP->IMEM0`).
- The existing boot scenarios of `../sim/run_gl_sim.sh` with the new ROM: see `../README.md`'s list; the stop path
  (bad sums, no image, the host's rescue) ends as before when the flash holds no second program.
- The tools: `flashprog.py --selftest` (29 cases: seven for `--strap-pin` (four for the refusal without it, three for J10.27 refused; changed 11 Dec), five for `--xip`, two for the note on a program left at 0x2000,
  one for `--erase-xip`; each of the last three fails on a mutant of the tool); both tools on the two loggers' real
  images;
  `of_start_xip` in plain Tcl against a stand-in for OpenOCD (`tclsh openocd_xip_selftest.tcl`, five cases, each
  also checking the memory-access setting; with the dummy first read left out, the sleeping-flash case fails; the
  form of 11 Dec without the restore on a failed read fails the fifth).
- **Not tested until there is a board or a build:** the real flash part (the block reads it at half the system clock,
  5 MHz on the board, plain 0x03 reads; the model's limits are the datasheet's as the ROM's review recorded them);
  the chip's gate-level netlist with the block (three runs are named for the gate-level set); a probe (OpenOCD
  itself has run against 17m's netlist in simulation since: above).
