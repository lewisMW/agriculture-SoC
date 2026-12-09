# Wiring a sensor and bringing the chip up

This file is for whoever puts the OpenFrame chip of this directory on a board and connects sensors to it:
ChipFoundry's development board (the Caravel development board, revision 5B, with its QFN M.2 card) or a board of
your own. It gathers the board and firmware rules that the design reviews of 28 Nov to 8 Dec 2026 found, each
with the condition it was measured or derived at, and the bring-up sequence that follows from them.

**Changed on 10 Dec 2026:** on a chip from this tree the host link has its HOSTIO4 mode again: data 3 and the
mode strap are pads 32 and 33 (J10.9, J10.8), and port 0 bits 8 and 9 have no pad (section 2, S8).

**Changed on 8 Dec 2026 (afternoon)**, after three studies of the converters' accuracy and input range
(called below "the common-mode study", "the accuracy study" and "the pad-sharing study"): rules A2, A5, T2, C1, U1,
U2 and F1 changed; A7, A8 and U5 are new; section 3 has new circuits. From the off-chip study (the layout inside
ChipFoundry's own frame with the PDK's pad models): T1 and S3 changed, and section 5 lists what is left to the bench.
From the boot study: section 4 has "A chip whose memories do not work" (signatures, a memory screen and the
converters over SWD).
Changed and new rows are marked so.
**Changed on 8 Dec 2026 (evening):** the chip with the second sensing peripheral (next paragraph): its four
input pads and their header pins (section 2), the host link without its HOSTIO4 mode, and the floor of 16 for
`rtc_prescale` (T5, new); A1, A2, step 7 and section 5 name the new pads. A3: the reference is also bounded by the
logic supply `vccd1` (from a review of the macros the same evening). T5 also says what a chip built from this tree
does below the floor (the read of the second peripheral's time is bounded there).

**Changed on 9 Dec 2026:** on a chip built from this tree the second sensing peripheral has **a reference pad of
its own, pad 14 (J10.27)**, for its two converters; pad 15 stays the first peripheral's four's. **FLASH_PROG moves
from pad 14 to pad 35 (J10.6)**, and port 0 bit 11 then has no pad. Both converters of the second peripheral are
**`sar_macro_zg2`** (`sar_macro_zg`'s revision: the on-chip zero AND the lift on one macro, three control bits each,
with helper drivers on the top bits, clamp diodes at its inputs (A1) and a comparator with a 32-level trim, C3 and
U5). A3 and A4 hold for each
reference pin; T6 now says which chips it is for and what holds with two reference pads; S5, A7, A5, T2, C1,
section 2 and the bring-up steps name the new pads and bits. Build 10, and any chip with the second peripheral
built before this tree, keeps one reference pin and FLASH_PROG on pad 14.

**Changed on 9 Dec 2026 (later), from two audits of the five design reviews, a latch-up and ESD review of the
converters' pads, and the review of this tree's second reference pad:** rules that were found or accepted without
being written where a user reads them. A9 (current limit on every analog input pin), S7 (the board's
current-measurement link), S8 (the mode strap low), S9 (scan and the board's flash), U6 (the offset against the
common mode), F6 (a flash that is busy at a reset) and F7 (the sensing interrupt) are new; A3 (a diode to ground on
each reference pin; its capacitors and its evidence put right), T3 (`adc_samplediv` was allowed at 2 on the first
peripheral: wrong; both converters of the second peripheral named), T4 (`adc_inst_rst`; the time-out) and T5 (build
7) changed; section 1 has "Handling the analog pins" and "The kick at the start of every sampling"; section 2 and
the bring-up steps say that FLASH_PROG's J10.6 is revision B's pin and treat J10.27 as the second reference on a
chip from this tree, and has a row for pads 36/37; section 3 two more lines (no sensor from a GPIO; a duty-cycled
sensor); section 4 has "Comparing the two switch kinds on silicon"; section 5 has more in item 8 and a new item 9. Each says where it was checked. **The same rules, for build 7 itself, are in build 7's tree (the
pull request's branch).**

**Nothing here has been measured on silicon.** Every number comes from simulation of the macros' transistor-level
netlists (Spectre, the PDK's models), from the gate-level netlist of the layout, or from the PDK's own data, as
each rule says. Where silicon may differ, the rule says how to check it on the bench.

The chip, as far as this file is concerned: an Arm Cortex-M0 system with a boot ROM that loads a program from an
SPI flash; a sensing peripheral with an RTC, a FIFO and **four 8-bit SAR converters on two differential input
pairs**. Pair 0 (pads 16/17) feeds converters 0 and 1, pair 1 (pads 12/13) converters 2 and 3. Converters 0
and 2 are `sar_macro` (a sampling switch of 1.8 V devices), 1 and 3 are `sar_macro_hv` (a thick-oxide switch).
The reference comes in on pad 15. A sample is one 32-bit word, converter i in bits [8i+7:8i]; the ideal code is
`128 + 128 x (VINP - VINN) / VREF`. Register map: the header of `agriculture_soc_main/Wrapper/adc_apb_wrapper_rev1.v`;
firmware names: `nanosoc/system/testcodes/sensing_ip.h` and `sw/sensing_trim.h`.

**A chip with the second sensing peripheral** (`adc_2nd 1` in `Cadence/scripts/config.tcl`, the RTL's
`OF_HARDEN_ADC2ND`; build 10 is one) has two more converters, each on an input pair of its own: the second
peripheral's converter 0 on **pads 22 (VINP) and 23 (VINN)**, its converter 1 on **pads 10 (VINP) and 11
(VINN)**. In build 10 both are `sar_macro_hv`; in a build from this tree both are `sar_macro_zg2`: the zero on chip
(A7) and the lift for a sensor near ground (A5, T2) on each, set in the second peripheral's register 0x100 (bit 0
converter 0's zero, bits [3:2] its lift, bits [9:8] converter 1's lift, bit 10 its zero; reset 0 = the plain
converter). **On a chip from this tree its reference is pad 14 (J10.27), its own; the first peripheral's four
converters keep pad 15** (build 10: all six on pad 15). Its registers are the
first peripheral's map again at 0x60001000; **both its converters are off
at reset** (write `adc_inst_en`, 0x6000111C, to use them); a sample word has two lanes, converter i in bits
[8i+7:8i]. The four pads are analog inputs set like pads 12 and 13 (the rules below for pads 12 and 13 apply to
them, with the rules that name their macros: derived from the pad setting, not simulated on these pads). They
cost port 1 bit 12 (no pad) and, on build 10, the host link's **HOSTIO4 mode** (the strap tied high inside:
FT1248 + UART2 always). On a chip from this tree the host link's data 3 and **mode strap are pads 32 and 33
(J10.9, J10.8)**, set as pads 10 and 11 are on a chip without the second peripheral (the strap open: FT1248 +
UART2; tied low: HOSTIO4), so port 0 bits 8 and 9 have no pad (they read 0); and pad 14 is no longer FLASH_PROG's
pad: FLASH_PROG is pad 35 (J10.6), and port 0 bit 11 has no pad (it reads 0).

## 1. The rules

"Measured at" names the simulation or the source; tt, ss, ff are the process corners, with the temperature and
supply where they matter. One LSB is 1.8 V / 128 = 14.1 mV of differential input.

### Analog inputs and the reference (pads 12, 13, 15, 16, 17; with the second peripheral also 10, 11, 22, 23, and on a chip from this tree 14, its reference)

| Rule | What | Measured at | Why |
|---|---|---|---|
| A1 | Nothing above 1.8 V and nothing below 0 V on pads 12, 13, 15, 16 and 17 (and 10, 11, 22, 23 on a chip with the second peripheral; and 14, its reference, on a chip from this tree), for **both** macro kinds, at any time, the board unpowered included. Divide every sensor whose output can exceed 1.8 V, and clamp every input that can be driven from outside: a series resistor and low-leakage diodes to the 1.8 V rail and to ground (for example a BAV199 pair behind 1-10 kohm). On a chip from this tree the second peripheral's four input pins (10, 11, 22, 23) also have clamp diodes inside their macros (`sar_macro_zg2`, a diode to each rail): they do not widen this rule. Keep the inputs between the rails: 0.2 V above the macro's supply (an input at 1.8 V with `vccd2` at 1.6 V) draws 395 nA at 125 C, 0.4 code low through 15 kohm (0.03 nA at 27 C); within the rails the clamps leak under 1.2 nA (10 uV through 15 kohm). | Spectre, both macros on one pad, 150 ohm pad resistor; tt, ss, ff agree within 0.02 V | The thick-oxide switch protects only itself: the comparator behind the top plate is a 1.8 V device and sees the input during sampling (3.31 V at a 3.3 V input on both kinds). The pads clamp only at VDDIO (3.3 V) plus a diode. Below about -0.3 V the switches' junctions inject into the substrate that all four converters share. |
| A2 (changed) | **100 nF from every ADC input pin to ground** (pads 12, 13, 16, 17; and 10, 11, 22, 23 on a chip with the second peripheral), next to the pin: the rule, not one choice among several. After a step of the source, space the samples by several times the source resistance times 100 nF (47 kohm: 4.7 ms). Only a board that cannot take the capacitor falls back to: one converter per pair, the thick-oxide one (U1), with a source of at most about 30 kohm (15 kohm with both converters of the pair on), or several quick triggers keeping the last sample. A longer `adc_samplediv` helps converters 1 and 3 only. | Spectre, both macros' switch netlists on one pair, 150 ohm pad, 9.65 pF per macro, 1.4 V step: with 100 nF the pin moves at most 0.27 mV (0.02 LSB). Without it, ff 100 C, 15 kohm, the reset 1.6 us sampling: converters 0/2 read 97 mV (6.9 LSB) off, converters 1/3 3.3 mV (0.2 LSB); ff 60 C, 47 kohm: 65 mV off on 0/2 after 8 us of sampling and still 65 mV after 51 us. Held top plates drift between triggers (tt 27 C: 1.2 V to 0.74 V in 3 s; ff 100 C: to 0.32 V). Earlier figures (tt, ss): half an LSB at 15 kohm with both converters, 30 kohm with one (the accuracy study; review round 4) | Each pin drives two sampling arrays at once whose top plates hold an old voltage, so every sample starts with a kick that must settle through the source. On fast silicon from about 60 C the 1.8 V switch (converters 0 and 2) loses its gate boost within 1 to 8 us of sampling and turns itself off, so a longer sampling phase does not rescue a high source resistance there. Because the held plates drift between triggers, the first sample of every trigger sees a full step even from a sensor at DC. |
| A3 | **Each reference pin** (pad 15; on a chip from this tree also pad 14, the second peripheral's) from a **stiff 1.8 V source: 100 ohm or less at DC**, with **10 uF and 100 nF at that pin**. **On a chip with two reference pins (pad 15 and pad 14) each pin has its OWN 100 nF and 10 uF to analog ground (1 uF was enough in the two-pin simulation below), at the pin or at the header; the second pin's are not shared with the first's. Never leave them off.** **(new, 9 Dec) A Schottky diode from each reference pin (J10.26; J10.27 on a chip from this tree) to ground, at the pin**, cathode to the pin: it keeps the pin from going below ground while the reference wire is fitted or the board is unplugged. One source of 100 ohm or less may feed both pins **if each has its own capacitors** (at most 0.03 code between the two peripherals, no code wrong); without them one shared 100 ohm source couples the two peripherals by up to 2.2 codes. Two sources, or a low-impedance driver, are better: one shared 100 ohm source also shifts the gain of both by up to 1.4 mV in steady state (0.1 code at full scale; computed), which two sources or a driver remove. On the shuttle's development board both pads reach header pins only (pad 15 J10.26, pad 14 J10.27, analog ground J10.28 beside them), so the capacitors are fitted at the header, on an adapter board: behind the pad's 150 ohm the trace to them does not matter. **Never a resistor divider.** Use the same 1.8 V supply that feeds `vccd2`, or a reference IC powered from the board's supplies; never above `vccd2`. **(changed 8 Dec, evening) And never above the logic supply `vccd1` as it stands at the chip; best 50 mV or more under it.** A reference taken from the same 1.8 V rail as `vccd1` sits at the rail's level, so the logic's own drop between the board and the chip decides that margin (not simulated). | Two reference pins (the reference-split study, 9 Dec; Spectre, schematic level, ss 100 C unless said, 150 ohm on each ESD pin): each pin from its own stiff source: 0.0001 code in either direction, in or out of phase; both from ONE 100 ohm source with 100 nF + 1 uF at each pin: at most 0.03 code (0.030 with the second peripheral's two as victims, 0.023 with the first's four; 0.031 at tt 27 C, 0.030 at sf -40 C 1.6 V), no code wrong: the source's slow common sag, not a transient passed between the peripherals; the control, one 100 ohm source and NO capacitors: 2.2 codes with the second's two as victims (2 of 60 codes wrong), 1.1 with the first's four; the capacitors at the header (30 and 60 nH with 1 ohm of trace between them and the pad): the same to the third decimal (on the pad's direct pin it would matter: 0.30 code at 10 nH, 0.52 at 30 nH with six converters on one direct pin); each pad alone: the first's four as on the signed-off layout, the second's two better still. Not simulated: the six macros' shared ground return, extracted netlists, clock skew between the peripherals. One pin: ngspice model of board, package and on-chip routes with the macros' measured charge (23 pC a conversion each); Spectre of four cores on the routed reference network, ss 100 C. The logic below the reference (the review of `sar_macro_zb`, 8 Dec, schematic level, one corner each): `sar_macro_hv` reads the bottom of the range 0.33 LSB low at fs 125 C with the logic 0.18 V under the reference (1.62 V against 1.8 V); 0.22 LSB at fs 105 C, 0.15 at fs 85 C, 0.06 at fs 27 C. `sar_macro_z` (the second peripheral's converter 0 in the build before this tree; this tree's `sar_macro_zg2` was not in that run) 0.29 LSB low at fs 125 C with the logic 0.18 V under, 0.06 with the logic at the reference's level. `sar_macro` and `sar_macro_g` were not in that run | Four converters take about 13 uA from the reference at the fastest rate; 500 ohm already costs half an LSB of gain at full scale, 10 kohm nine LSB. The reference drives the bit-switch devices directly. The bit drivers of every macro are inverters supplied from the reference and driven by the chip's logic (`vccd1`). The diode: the latch-up and ESD review (9 Dec, build 7's layout): the bit drivers' n-wells are on the reference's net; the diode is that review's advice, not simulated. |
| A4 | The reference (each reference pin: pad 15, and pad 14 on a chip from this tree) present **from power-up**, before the first conversion (the chip converts by itself about 7 s after reset, see F1). If it must be switched: polling off first, then one discarded conversion after it settles. | Spectre, `sar_macro` schematic, reference applied after a sample | A reference applied after a conversion sampled without it lifts the held top plate by 1.9 V, putting 2.2-3.4 V on a thin-oxide sampling transistor until the next sample. |
| A5 (changed) | Input common mode `(VINP + VINN) / 2` **at or above the floor of the `adc_clkdiv` in use** (T2): **0.69 V at 4** (the reset value, a 400 ns half period), **0.66 V at 8**, **0.64 V at 16**, **0.62 V at 32**: every die at the worst corner (fs -40 C), measured over mismatch on the extracted comparator (9 Dec: 30 dies, each die's own floor; these figures are the sample's mean + 3 sigma, the slowest of the 30 being 0.677 / 0.651 / 0.628 / 0.606 V); at 27 C (a bench) 0.56 / 0.53 / 0.51 / 0.48 V. The same for every converter of this chip (the team's comparator and `comparator_bin` share the input pair: their delays agree within 1 %). **Below its floor a converter errs by several codes, not by the last one only**: one LSB of overdrive buys only 7 mV of common mode. The figures quoted before (0.67 / 0.64 / 0.62 / 0.59 V; 'about 0.65 V at 4, 0.60 V from 16 up' on the extracted core, table below) are a typical die's. For a single-ended sensor on VINP that reaches 0 V the common mode there is VINN / 2: **VINN at 1.40 V with `adc_clkdiv` 8** (0.70 V against 0.66; with 4 the margin is 17 mV), **or VINN at 1.30 V with `adc_clkdiv` 32** (0.65 V against 0.62); then VINP may run from 0 to 1.8 V at every corner. **Not VINN at 1.20 V at the worst corner, whatever the clock** (0.60 V is below the floor of the slow dies even at 32; on a 27 C bench it holds from `adc_clkdiv` 4). **On `sar_macro_zg3`** (the low-threshold comparator pair, an option of 9 Dec): 0.56 / 0.54 / 0.52 / 0.50 V at 4 / 8 / 16 / 32 by the same measure (0.47 / 0.44 / 0.41 / 0.38 V at 27 C): VINN 1.20 V works at every setting. **Not VINN at 1.0 V or 0.9 V for a sensor that reaches ground:** on the extracted core at fs -40 C, VINN 1.0 V fails below VINP of about 0.2 V even at `adc_clkdiv` 16, and 0.9 V fails at 0 V. Bias VINN from the same 1.8 V (1.40 V: 100 kohm from 1.8 V and 357 kohm to ground; 1.30 V: 100 kohm and 260 kohm), 100 nF at the pin. **On a converter with a lift (`sar_macro_g`; `sar_macro_zg2`, both converters of the second peripheral on a chip from this tree: `SENSING_ADC_AUX_LIFT0(n)` for converter 0, bits [3:2]) a sensor near ground needs no VINN bias and no slow clock:** `SENSING_ADC_AUX_LIFT1(2)` (lift 1x) for both inputs between 0 V and `vccd2`/2 - 0.4 V (0.40 V at the lowest supply) with a common mode up to `vccd2`/2 - 0.5 V (0.30 V); `SENSING_ADC_AUX_LIFT1(1)` (lift 01) for VINP from 0 V to 0.75 x `vccd2` - 0.4 V (0.80 V) with VINN from 0.3 V to the same, common mode 0.3 V to 0.75 x `vccd2` - 0.5 V (0.70 V); these are the ranges in which every code is right, and the macro's README is the authority for them. Up to 0.3 V above them the code is at most one high (hot, high supply). The code is the same: 128 + 128 x (VINP - VINN) / VREF. **Set a lift only where the sensor cannot exceed that range**: from `vccd2`/2 (lift 1x) or 0.75 x `vccd2` (lift 01) upwards the plates pass the supply while the comparator decides (its input gates see up to 2.7 V in every conversion): overstress, not only a wrong code. VREF 1.5 V or more for inputs at ground (the lift is 127/256 or 64/256 of VREF). With the field at 0 the converter is a plain thick-oxide converter and everything above applies. | Spectre on the core's comparator, buffers and latch (schematic, times 1.6 for extraction), 0.5 mV input: decision at CM 0.70 / 0.65 / 0.60 / 0.55 V in 117 ns / 0.38 us / 1.5 us / 7.5 us (fs -40 C), 12.9 ns / 28 ns / 74 ns / 0.22 us (tt 27 C), every decision right. Closed loop, fs -40 C, VINN 1.2 V, VINP 0 V: 6 LSB off at 400 ns, exact at 3.2 us (the common-mode study). **The extracted core**, closed loop, fs -40 C (coordinator's runs, 8 Dec): the table below this one `sar_macro_g`: Spectre closed loop at 21 corners (schematic), every code exact inside those ranges; extracted, fs / ss / sf -40 C 1.6 V and ff 125 C 1.95 V, both inputs at ground +- half a code: 128 / 127 (the plain converter: 224 / 31 at fs -40 C); the ranges' edges at fs -40 C 1.6 V and sf 125 C 1.95 V: every code right (`ASIC_ours/macros/sar_macro_g/README.md`). | The comparator is slow at a low common mode, not stuck: below the floor it has not decided by the end of the half period. A longer half period lowers the floor. **Signature: a code stuck at 63** that does not move with the input (the first bit decided, every later bit left at its default) is the comparator not deciding; raise `adc_clkdiv` or the common mode. |
| A6 | Unused input pair: tie both of its pins to the VINN bias, and switch its converters off (`adc_inst_en`). | design | Its converters would otherwise sample a floating node at every capture. |
| A7 (new) | **A zero switch per pair:** an analog switch (one GPIO each) that joins VINP to the pair's VINN bias. Firmware closes it to calibrate (C1) and to measure the offset digitally (U5), at bring-up and in the field. **The second peripheral's converter 0 (`sar_macro_z`) has the zero inside the macro:** bit 0 of that peripheral's register 0x100 (`SENSING_ADC_AUX_ZERO0`) makes its sampling take the VINN pad on both sides, so its pair needs no switch. **On a chip from this tree both of its converters have it (`sar_macro_zg2`): bit 0 for converter 0, bit 10 (`SENSING_ADC_AUX_ZERO1`) for converter 1; and set together with a lift the zero works with the VINN pad at ground (inside that lift's range, A5): the code is then the offset at the lifted common mode, which is the one to subtract from lifted conversions (C1).** The VINN bias must still be where a normal conversion works (A5), and the rule for the source (A2, A3) holds for the zero as for a normal conversion. | design; the accuracy study: the switch's own Ron and leakage stay inside the zero (at most 0.3 mV with 50 ohm and 5 uA) | The chip has no input short: no other way to show a converter a known zero. |
| A8 (new) | **Codes of a single-ended sensor.** A 0-1.8 V sensor against a fixed VINN gets **128 of the 256 codes wherever VINN sits** (full scale is +/- VREF across the two inputs). For more: VREF and VINN both at a stiff **1.3-1.4 V** (codes 0-177 at 1.3 V, 0-165 at 1.4 V; `adc_clkdiv` **8 at 1.4 V, 32 at 1.3 V**); or **one op-amp per pair as a differential driver** (all 256 codes, common mode fixed at 0.9 V): section 3. | the bit drivers run on VREF: the first trial settles to a quarter LSB in 167 / 337 / 678 ns at VREF 1.8 / 1.4 / 1.2 V (schematic, ss -40 C; the common-mode study) and in **440 ns at 1.4 V and 596 ns at 1.3 V on the extracted core** (ss -40 C; coordinator's runs, 8 Dec): `adc_clkdiv` 8 (800 ns) covers the settling of both, and the common mode at VINP 0 V asks for 32 at 1.3 V (A5: 0.65 V against 0.62 V; 16's floor is 0.64 V); the op-amp driver is derived, not simulated | Codes are set by VREF and the input range; the comparator's offset in LSB grows by 1.4 at a 1.3 V reference (the trim still covers it). |
| A9 (new, 9 Dec) | **No more than 100 uA into or out of any analog input pin (pads 12, 13, 16, 17; and 10, 11, 22, 23 on a chip with the second peripheral), whatever a wire on it does: 10 kohm in series between A1's clamp diodes and the pin, with A2's 100 nF on the pin's side of it.** In order: the source, A1's series resistor, A1's diodes to the 1.8 V rail and to ground, 10 kohm, the pin with its 100 nF. A silicon clamp such as the BAV199 conducts at about the voltage at which the chip's own junctions conduct, so on its own it does not keep the chip's current small; behind 10 kohm at most about 70 uA (0.7 V / 10 kohm) can reach the pad. **What it costs:** with the 100 nF fitted the converters sample from the capacitor (A2), so the resistor only adds to the source's resistance in A2's spacing rule: 10 kohm x 100 nF = 1 ms a time constant, and a full-scale step settles to half an LSB in about 6.2 time constants (ln 512): about 6 ms for the resistor alone, plus the source's own share. **Never the 10 kohm without the 100 nF:** it alone would use 10 of the 15 kohm that A2 allows a pair with both converters on (30 kohm with one; T3 for the second peripheral's converters). Not on a reference pin: A3 asks 100 ohm or less there, and gives it a diode instead. | The SKY130 I/O library's public user guide: a pin may be taken above its pad supply or below ground only with the current limited externally to 100 uA. The latch-up and ESD review of 9 Dec (build 7's layout: GDS and DEF): each analog pad net of build 7 reaches only its pin and two macros' inputs (one macro's on the second peripheral's pads), with no diode and no other cell: **there is no second ESD stage on the chip behind the frame's 150 ohm** (215 to 290 ohm with contacts, review round 4); the frame's primary diodes go to VDDIO and VSSIO. Pads 10, 11, 22 and 23 have the same pad setting as 12 and 13 (the wrapper), so the same holds there by inference (that review measured build 7 only); in `sar_macro_z`/`_zg` the zero switches stand 67 to 71 um from the macro's digital edge, about 30 um nearer the logic than build 7's switches. The 70 uA is that review's bound (derived); the settling figures are derived from A2's 100 nF, not simulated with the resistor | Each input pad reaches the n+ diffusion of the sampling switches behind only the pad's resistor, with no closed guard ring round it (the nearest substrate tap 0.35 to 0.43 um on one side). Below about -0.3 V that diffusion injects into the substrate that every converter and the logic share; above the rails the comparator's 1.8 V gates see the input (A1). |

**The floor on the extracted core, per clock setting** (A5, T2): closed loop on the extracted core, fs -40 C, one
conversion per point, trims at 16, no calibration; the code against the ideal one (coordinator's runs, 8 Dec). "63,
stuck" is a conversion the comparator did not decide (the first bit decided, every later bit at its default). Right
here means within -1 to -2, the extraction's known gain and offset. From `adc_clkdiv` 16 to 32 the floor does not
move measurably: 0.600 V passes and 0.525 V fails at both (nothing was sampled between).

| VINP | VINN | Common mode | Ideal | `adc_clkdiv` 4 (400 ns) | 16 (1.6 us) | 32 (3.2 us) |
|---|---|---|---|---|---|---|
| 0 V | 1.2 V | 0.600 V | 42 | 48 (+6, wrong) | 40 (right) | 41 (right) |
| 0.05 V | 1.2 V | 0.625 V | 46 | 48 (+2, wrong) | 44 (right) | 44 (right) |
| 0.10 V | 1.2 V | 0.650 V | 49 | 48 (right) | 48 (right) | 48 (right) |
| 0.15 V | 1.2 V | 0.675 V | 53 | 52 (right) | 52 (right) | 52 (right) |
| 0.30 V | 1.2 V | 0.750 V | 64 | 62 (right) | 62 (right) | 62 (right) |
| 0 V | 1.0 V | 0.500 V | 56 | 63, stuck | 63, stuck | 63, stuck |
| 0.05 V | 1.0 V | 0.525 V | 60 | 63, stuck | 63, stuck | 63, stuck |
| 0.20 V | 1.0 V | 0.600 V | 71 | 63, stuck | 71 (right) | 70 (right) |
| 0 V | 0.9 V | 0.450 V | 64 | 63, stuck | 63, stuck | not run |

A code of 63 next to an ideal of 63 or 64 (the last row) is not a conversion: it does not move with the input.

**Handling the analog pins (new, 9 Dec).** On the development board every analog pad reaches a bare header pin
(section 2: pads 12, 13, 15, 16, 17 on J11.3, J11.2, J10.26, J10.25, J10.24; with the second peripheral 22, 23 on
J10.19, J10.18 and 10, 11 on J11.5, J11.4; on a chip from this tree pad 14, the second reference, on J10.27) with
nothing on the chip between the pin and a 1.8 V-oxide device (a sampling switch, the comparator behind a
thick-oxide switch, or the bit drivers on a reference) but the frame's 150 ohm and its primary diodes (A9's
source). So: fit A2's 100 nF at every input pin and A3's capacitors and diode at every reference pin **before the
first power-up**; **never wire a bare analog header pin while the board is powered**; touch the headers only with
the usual precautions against static (a grounded wrist strap); keep every analog pin within 0 to 1.8 V (A1) and its
current within 100 uA (A9). The latch-up and ESD review names a discharge into a bare analog pin, or a hot plug with
no capacitor at it, as the case where the missing second ESD stage matters: a damaged switch then loads the pin
that both converters of the pair share, and the pair reads wrong or leaks. The audits of the same day judged it the
most likely way to lose a pair of converters on the bench. Not simulated: no ESD or substrate model was run.

### Supplies, reset and test pins

| Rule | What | Measured at | Why |
|---|---|---|---|
| S1 | `vccd2` (the converters' supply) from the **same 1.8 V regulator** as `vccd` and `vccd1`, with 1-10 uF plus 100 nF at its pin. On the development board: the link J11.21-J11.22, **never J11.20-J11.21** (J11.20 is the LED's pad, driven at 3.3 V). | development board schematic (revision 5B); macro views | Nothing else feeds `vccd2`; each macro carries about 245 pF of thin-oxide MOS decoupling on it, so 3.3 V on `vccd2` can short the converters' supply for good. |
| S2 | **Fit the `vccd2` link and the reference wire with the board unpowered.** | ngspice: +1V8 stepped into the card's 100 nF through about 20 nH | A live fit rings to about 3 V at the macros (no pad clamp modelled); with a normal 20 us power-up ramp the overshoot is 3 mV. |
| S3 (changed) | **Required, not advised:** a **reset supervisor** on RESET that watches the 1.8 V rail (and 3.3 V), **or a press of RESET after every power-up** (on the development board: SW1 once the supplies are up). 1.8 V (`vccd`, `vccd1`, `vccd2`) **never before** 3.3 V (`vddio`) while the reference or a sensor is fed from the 1.8 V. After any 1.8 V dip, or a link changed with power on: press RESET. | the frame's power-on reset (ChipFoundry's frame sources): it watches only 3.3 V and releases after about 15 ms; pad 15's diode to VDDIO. **Run C of the off-chip study:** the layout's netlist inside ChipFoundry's own frame with its power-on reset, its reset pad and the PDK's pad models, the 1.8 V rails 2 us after the 3.3 V (after the power-on reset had released): no reset reached our logic and the chip stayed silent until RESET was pressed; after the press it booted normally | A 1.8 V rail that comes up after the power-on reset has released gets no reset at all (random mode and processor state). 1.8 V ahead of 3.3 V forward-biases the pad diode from the reference into the unpowered VDDIO (about 11 mA through 100 ohm). |
| S4 | **TEST (pad 18) and SE (pad 19) wired to ground** on every board that is not on a tester (a removable 0 ohm link is fine). | RTL and gate-level runs of the configuration block | TEST high for a few clock edges about 6 us after a reset release selects a test mode, which only another RESET, FLASH_PROG or a power cycle clears (the watchdog does not). In scan mode the chip still boots and prints, but the RTC counts at the system clock and the ADC readings are meaningless. |
| S5 | RESET and FLASH_PROG (pad 14; **pad 35, J10.6, on a chip from this tree**) from a clean source: a supervisor or a debounced switch, never a bouncing wire. FLASH_PROG open or to ground except while programming. | gate-level reading of the configuration block's reset synchroniser | A runt pulse can leave the debug port off until the next clean reset; FLASH_PROG has no glitch filter and resets the chip. |
| S6 | `vdda1` and `vdda2` may stay unlinked. | ngspice, the PDK's pad analog multiplexer: 0.03-0.11 nA from the pad with `vdda1` at 3.3 V, 0 V or floating | They bias only the pads' unused analog buses. |
| S7 (new, 9 Dec) | **Never leave the development board's current-measurement link for the 1.8 V logic supply (`vccd1`) open while the board is powered: put an ammeter in its place.** The review that found this read the link as J3, from the shuttle operator's article on measuring power on the board: check the link's name on the board in hand. | the round-2 pad review (5 Dec), from the pad configuration of that time: inferred, not simulated; the pad list has changed since (pads 10, 22, 23 and, on a chip from this tree, 14 are analog; 35 is FLASH_PROG), the mechanism has not | With `vccd1` off and the frame powered, every pad that our logic controls reads its controls as 0 and drives low (the review counted the 27 bidirectional pads and pads 0, 3, 5, 8 and 39), against the USB chip on GPIO 1 and 4 and the UART buffer on GPIO 5 (current through both drivers). The analog pads and the pads with fixed settings are not affected. |
| S8 (new, 9 Dec; changed 10 Dec) | **On a chip WITHOUT the second peripheral (build 7 and earlier) the mode strap is pad 11 (J11.4); on a chip from this tree with it, pad 33 (J10.8). Either: the mode strap tied low (the host link's HOSTIO4 mode) only with the board's UART buffer off:** on revision 5B fit J2 (or keep the USB chip's ACBUS0 high) first; the boot messages then do not reach the USB serial port. On revision A check the buffers' enable on the board in hand (section 2). Change the strap only while RESET is held. On a chip with the second peripheral there is no strap (it is tied high inside: section 2) and nothing here applies. | the wrapper's pad table (`rtl/openframe_project_wrapper.v`, GPIO 5 and the strap); the round-2 pad and board reviews (5 Dec), against the board's schematic of revision 5B | In HOSTIO4 mode GPIO 5 (P1[4]) is a host-link data line that the chip drives in turn with the traffic, and the board's UART buffer drives the same net whenever it is on (section 2: on unless J2 is fitted or ACBUS0 is high): two push-pull drivers on one net. The strap reaches the pad logic directly, with no synchroniser: a change while the chip runs switches GPIO 5's drive at once. |
| S9 (new, 9 Dec) | **A scan session (TEST and SE high, S4) sends random SPI traffic to the board's flash. On a board of your own put a removable link in the line from pad 39 to the flash's CS#, with a pull-up to the flash's supply on the flash's side, and open it for every scan session.** On the development board pad 39 is wired to the flash (J7.1 reaches the same net; whether a link can be put in there was not checked): after any scan session there read the flash's identity and status registers before trusting it, then write the image(s) again. | the RTL (README, "What scan does on the development board": every port register is a scan flop during a shift, so pads 36, 37 and 39-42 follow shift data); the review of the flip-flop scan option (8 Dec, finding M4) | The random traffic can hold a write enable followed by an erase or a program, or a write of the flash's status register that sets its protection bits; on flash parts with a one-time lock that protection can become permanent. The board's flash is a W25Q32JV (the identity `sw/flashprog.py` expects, EF 40 16); whether a random write can lock it for good was not checked here: treat it as possible. A deselected flash ignores its clock and data lines. |

### Clock and the ADC's timing registers

| Rule | What | Measured at | Why |
|---|---|---|---|
| T1 (changed) | Clock on pad 38: a 3.3 V CMOS square wave, 10 MHz as designed (the boot ROM's 38,400 baud, the RTC's reset prescaler and the ADC's reset dividers assume it). Timing holds to about a 57 ns period at the worst corner. | static timing of the layout, all corners; the PDK's library of the frame's pad (tt 25 C 3.3 V, ss 100 C 3.0 V) and the frame bench (the layout's netlist inside ChipFoundry's own frame with the PDK's pad models), the off-chip study | **The pads' input thresholds are 25 % and 75 % of the pad supply** (VIL 0.825 V, VIH 2.475 V at 3.3 V): a 1.8 V clock or signal does not toggle them. Outputs: 2.97 V high, 0.33 V low; into 15.6 pF a pad's delay is 5 to 8 ns and its edges 2 to 3.7 ns. The boot ROM clocks the flash at about 0.3 MHz, so the flash pins have more than 100 times the part's timing (measured at the flash in the frame bench: SCK high at least 2.8 us, low at least 600 ns, chip-select set-up 4.2 us). At another frequency the serial port runs at f/260 baud and firmware must set `rtc_prescale` to f/2 (never below 16: T5). |
| T2 (changed) | Half a period of the ADC clock **at least 400 ns**: `adc_clkdiv` (0x110) **at least 4** at 10 MHz (the reset value is 4). For a sensor whose common mode goes below 0.69 V: **8, 16 or 32** by A5's floors (0.66 / 0.64 / 0.62 V at the worst corner, every die; 32 adds about 20 mV over 16); a conversion then takes about 30 to 64 us instead of 9 us). **Never above 32 on a warm board** with the thick-oxide converters: their held sample droops over a long conversion. **A converter with a lift set (`sar_macro_g`: the second peripheral's converter 1, bits [9:8] of that peripheral's register 0x100, `SENSING_ADC_AUX_LIFT1`; on a chip from this tree either of its converters, `sar_macro_zg2`, converter 0's lift in bits [3:2], `SENSING_ADC_AUX_LIFT0`) stays at `adc_clkdiv` 4 (8 at most); the 16 to 32 above is for the plain converters only.** A zero taken to subtract from lifted conversions is taken at that clock too (`sar_macro_zg`'s README, rule 10). Write the two dividers only with the converters stopped (T4). With a lift, the sample of an input at ground droops through its open switch on hot silicon. | Spectre, four cores on the routed reference network, ss 100 C, pad resistor 215-300 ohm: 0.012-0.100 LSB at 400 ns, 0.11-0.48 LSB at 300 ns. Hold over a conversion, `sar_macro_hv`: 1.3 LSB at `adc_clkdiv` 255 (520 us) at ff 85 C, 6.2 LSB at ff 125 C; about 0.16 LSB at 32, ff 85 C (`sar_macro`: 0.12 and 0.47 LSB at 255) (the common-mode study) `sar_macro_g`, `lift` = 1x, one input at ground and the other 0.4 V or more away, ff 125 C: 1 of 14 conversions 1 LSB off at a 1.6 us half period, 3 of 14 at 3.2 us; exact at 400 ns at every corner and at 800 ns at ff 125 C (14 of 14); fs 125 C and tt 85 C exact at all three (schematic, the macro builder's and the reviewer's runs). | The reference recovers through the pad's series resistor between decisions; a longer half period gives the comparator time at a low common mode; the held sample leaks away over a long conversion on hot silicon. |
| T3 (changed 9 Dec) | Sampling phase (2 x `adc_samplediv`, 0x114, clock cycles): **keep the reset value 8 (1.6 us at 10 MHz) or more with a real sensor.** A shorter phase is for a stiff source only (well under 15 kohm, or the pin capacitor of A2): then at least 400 ns on the first peripheral's converters, **`adc_samplediv` 0 or at least 4** (0 makes the sampling phase follow `adc_clkdiv`, which T2 keeps at 4 or more: 800 ns), and at least 0.8 us on **both converters of the second peripheral** (`sar_macro_zg2` on a chip from this tree, `sar_macro_z` as converter 0 before it: two switches in series with each input; `adc_samplediv` 4, **never less**). Until 9 Dec this rule allowed 2 on the first peripheral: wrong whenever a calibration runs beside a conversion (the last column), as the register's own description in the wrapper's header (0x114: "0 or >= 4") said. The register is per peripheral, so one value serves both of a peripheral's rules. The chip refuses no value; `sensing_adc_set_timing()` never lowers the register. The switch may stay closed 80 us at 125 C and 350 us at 85 C: a conversion's sampling is 51 us at most at 10 MHz (`adc_samplediv` 255), a calibration's 82 x `adc_samplediv` cycles (65.6 us at reset). | Spectre, both macros on one pair, stiff source: at 200 ns the 1.8 V switch errs by up to 5.9 LSB (ss 100 C); 15 kohm + 2 pF at the pin, 0.8 us: `sar_macro_hv` 1.1 to 4.2 LSB off, `sar_macro_z` 1.4 to 6.0 LSB; at 1.6 us `sar_macro_z` within 0.16 LSB of `sar_macro_hv`; stiff source, 0.8 us: both exact (schematic, `ASIC_ours/macros/sar_macro_z/README.md`). The RTL (`agriculture_soc_main/ADC/sar_adc.v`, the same in `sar_adc_2nd.v`): one clock divider serves every converter of a peripheral, and it counts `adc_samplediv` while ANY active converter's `sample` is high (`div_now`, and `sample` the OR of the active converters'); read, not simulated | The 1.8 V switch settles more slowly than the thick-oxide one, so a short phase shows on converters 0 and 2 only. While one converter calibrates, its `sample` stays high for the whole calibration, so the other converters' bit decisions in that conversion run at `adc_samplediv`'s half period, which T2 needs at 400 ns or more. |
| T4 (changed 9 Dec) | Change `adc_clkdiv`, `adc_samplediv`, `adc_inst_en`, **`adc_inst_rst`** and the trim override (0x138-0x140) only with polling paused (`rtc_ctrl` 0x228 bit 0 = 0) and the converters stopped (status 0x004 bits [3:2] = 0, AND THEN the wait below); the same for the second peripheral at 0x60001000. **"Idle" here means THE CONVERTERS HAVE STOPPED, which status [3:2] = 0 does NOT say:** each trigger runs a second conversion (with `adc_cal` set a second CALIBRATION) that status does not show; after status reads 0 wait 2 x s + 20 x c PCLK cycles (after a calibration trigger 82 x s + 4 x c; c = `adc_clkdiv`, s = `adc_samplediv` or c when it reads 0; at the reset values 96 and 672 cycles, 10 and 67 us at 10 MHz), as `sensing_adc_wait_quiet()` does (`sw/sensing_adc.h`). A trim override switched on, or a calibration's equal inputs given up, inside that second calibration REPLACES the calibration (it ends on the override's codes or the new inputs: an end stop and codes off in every later conversion); a divider, an enable or a trigger landing in the second run is harmless (block RTL, both peripherals: `agriculture_soc_main/Wrapper/sens_quiet_tb.sv`). The one exception is F4's pulse of `adc_inst_rst` for a converter that has stopped. **Where the register's header text and the README said that `adc_inst_en` and `adc_inst_rst` "may change at any time", this rule is the one to follow.** | RTL simulation of the peripheral; the RTL read (`sar_adc.v`: a capture's `valid` needs at least one active converter) | A converter enabled while a capture waits joins the next conversion (the stale-lane fix of review round 4, in build 7 and since), and a converter switched off or reset during a capture reads 0 in its lane, but only while another converter stays active: if the last active one is switched off or reset during a capture, the capture never completes and ends in the time-out (status bit 6, F4). A divider or override written during a conversion lands in the middle of it (review round 4). |
| T5 (new) | **Never set `rtc_prescale` (0x6000022C, the first peripheral's register, which sets the RTC tick of both peripherals) below 16**; its reset value is 5,000,000 (1 Hz at 10 MHz), and a program that wants faster RTC seconds writes 16 or more. **On build 10 (the second peripheral as first built), at 0 or 1 a read of the second peripheral's time register (RTCDR, 0x60001200) never completes: the processor waits on the bus until a reset**, and that RTC's alarm stops. A chip built from this tree bounds that read (it completes within about 50 clock cycles), but at 0 or 1 the time it returns is not reliable and that RTC's alarm still stops: the floor stands on every chip. | RTL simulation of the second peripheral's RTC with the tick made as the chip makes it (the independent review, 8 Dec): `rtc_prescale` 4, 8, 15, 16 and 64: 400 reads each, none stalled, alarms on time; 2: none stalled, one alarm a tick late; 1 and 0: the first read did not complete in 20,000 cycles, no alarm. The bounded design (this tree): at 1 and 0, 400 reads each complete with at most 28 cycles of waiting (40 at 2), no alarm; at 16 and above its bus answers, time and alarms are those of build 10's design in every clock cycle (random traffic, 24 runs, synchronous and asynchronous ticks). The first peripheral's own time register at 0 or 1: not simulated (a run of it on build 7's RTL was started on 9 Dec; its result goes into build 7's `BOARD.md`, T5, and here) | The second peripheral's RTC uses its time only when two samples one clock cycle apart agree, and reads again until they do. At 0 or 1 the tick toggles every clock cycle, the time changes every two, and the samples never settle. Its design rule is a tick of at least 32 clock cycles (16 or more). |
| T6 (new, 9 Dec; changed the same day) | **Only for a chip with ONE reference pin for its six converters (the builds up to the trial build of 8 December, build 10 included): the two sensing peripherals share the reference pin: let them convert at the same time only while both still have the reset values of `adc_clkdiv` (4) and `adc_samplediv` (8).** Once either register of either peripheral has been written to another value (T2's 16 for a low common mode, or 8), **never let the two peripherals sample or convert at the same time until the next reset**: stop one peripheral's polling and wait for it to be idle before the other converts. Writing the old values back does not restore the phase. This includes the zero conversion of a calibration: take it while the other peripheral is idle. **On a chip with two reference pads (built from this tree: the first peripheral on pad 15, the second on pad 14) this rule does not apply: the two peripherals no longer share the reference pin or its on-chip network, and with each pin's own capacitors (A3) they disturb each other by at most 0.03 code even when one 100 ohm source feeds both (0.0001 code with two sources; A3's measurements). Converters that share one reference pad must share their clock: their bit drivers switch on the clock edge opposite to the decisions, so a neighbour's reference dip (up to 0.24 V for an instant between decisions with `sar_macro_zg2`, 0.04 to 0.10 V with `sar_macro_zg`) cannot meet a decision; from unrelated clocks it could (measured on the extracted macros, ff -40 C: a neighbour's edges 3 ns before the decisions move a decision by up to 0.87 LSB with two `sar_macro_zg2`, 0.30 LSB with two `sar_macro_zg`). On a chip from this tree this holds by construction: each peripheral has its own reference pad and one ADC clock divider for its converters. What they still share is the macros' ground return (`vssa` of all six macros, one net on `vssd2`): not simulated, nor are the extracted netlists or the skew between the two peripherals' clocks.** | Spectre, six cores (schematic) on the routed six-macro reference network, 100 nF + 1 uF at the pin, 400 ns half period, ss 100 C, tt 27 C and sf -40 C 1.6 V, pad resistor 150 to 300 ohm; the dividers' phase from an RTL simulation of the two peripherals. In phase (reset dividers): at most 0.09 code at full scale at 150 ohm, no code changed up to 260 ohm. Out of phase, a decision 10 / 40 / 100 / 200 ns after the other peripheral's arrays switch: 1.7 / 3.2 / 2.1 / 0.4 codes at 150 ohm, up to 4.1 at 300 ohm, codes wrong; `adc_clkdiv` 4 against 5: 0.9 code at 150 ohm, 2.1 at 300 ohm. A conversion near mid-scale (a zero conversion included) still moves by 0.4 to 0.6 code. Not simulated: extracted netlists, the shared ground return, the skew between the two dividers' clock trees | When one peripheral's arrays switch, the reference dips at every macro (up to 74 mV at 150 ohm) and comes back through the pad's series resistor in 100 to 300 ns. With both dividers at their reset values every decision of one peripheral falls 400 or 1200 ns after the other's edges; after a write the two dividers stand at whatever offset the write left (100 ns steps), and a decision can fall inside the dip. |

### Calibration and the trims

| Rule | What | Measured at | Why |
|---|---|---|---|
| C1 (changed) | Calibrate a pair **only with its two inputs held equal** (VINP = VINN, at a common mode of 0.9-1.3 V): close the pair's zero switch (A7). **The joined pins then sit where the board's two networks put them, not at a voltage of the chip's:** VINP's source (VP through RP) against VINN's bias (VN through RN) gives (VP/RP + VN/RN) / (1/RP + 1/RN); a 0.75 V sensor through 21 kohm against a 1.20 V bias through 66.7 kohm sits at 0.86 V, below the 0.9-1.3 V asked here (build 7's end-to-end mixed-signal run, schematic macros, tt 27 C: no code error there without mismatch; with it, U6's offset against common mode applies). Keep the joined pair inside the window with the board's networks: calibrate when the sensor reads high enough, or give the bias side the lower resistance so that its level sets the joined voltage (1.2 V is the level recommended below for the lanes without a lift). And **keep the switch closed until the converters have stopped (T4), not only until status reads idle: the trigger's second calibration runs on, and inputs given up then replace the calibration**. The chip has no input short of its own. On the second peripheral's converter 0 set its zero bit (A7) in place of closing a switch (on a chip from this tree either converter: bit 0 or bit 10). **A converter used with a lift (`sar_macro_zg`, `sar_macro_zg2`): keep its reset trim (16; after a calibration write 16 back through the trim override, 0x138-0x140) and subtract a zero converted WITH the same lift** (`vn` where the sensor holds it, the zero bit set; dithered as in U5 for a fraction of a code): worst 0.53 LSB over the lift-1x range at 27 C, within 0.34-0.81 LSB at -40 and 125 C (Monte Carlo of the extracted `comparator_bin`, `sar_macro_zg2`'s README). A calibration holds only at its own common mode: the trim's effect doubles from a comparator common mode of 0.9 to 1.2 V while the offset it cancels does not, so after a calibration at 1.2 V lifted conversions near ground (comparator common mode 0.88-0.92 V) read about half the offset high (a code for a 28 mV offset), and subtracting a lifted zero after such a calibration still leaves up to 1.5 LSB at the top of the 1x range. Calibrate the lanes used without a lift at a pad level of 1.2 V: the trim's range there is about twice that at 0.9 V (C3). **Do not calibrate a converter in place while its inputs sit near ground** (a sensor on the converter with a lift): the calibration compares with `sample` high, where a lift does nothing and the comparator sees the inputs' own common mode (the trim ends at 0 or 31). Calibrate with the pair at 0.8 V or more, or keep the reset trim and subtract a zero reading. | RTL and Spectre: the calibration keeps the sampling switches closed and nulls whatever difference the pins carry; a converter calibrated on a live input read 9-10 LSB off its uncalibrated partner (behavioural model) | Both converters of the pair then agree on the same wrong code, so comparing them does not reveal it. |
| C2 | `adc_cal` (0x10C) is a level: set the pair's bits, trigger once, wait until the sample arrives, **clear `adc_cal`**, **keep the inputs equal (the zero switch closed) until the converters have stopped (T4: the trigger's second calibration runs on after status reads idle)**, then take one more conversion and discard it. | RTL | Every conversion that starts while a bit is set calibrates (and returns 0x00 in that lane); each trigger runs two conversions. |
| C3 | After a calibration, **once the converters have stopped (T4; read earlier, 0x134 shows the second calibration's trial codes)**, read the code of each converter (`adc_trimb`, 0x134, `SENSING_TRIM_LANE`). **Reject 0 or 31** (`SENSING_TRIM_AT_END`): see the bring-up step 11 below. The range is **about +/-34 mV** at a calibration common mode of 0.9 V (extracted macros, tt; 34-40 mV at ss and ff) and about twice that at 1.2 V. The comparator's offset sigma: 9.6 mV in the review of 7 December (vth0 and voff only); **13.5 mV on `comparator_bin` and 13.4 mV on the team's comparator with all of the PDK's mismatch terms** (toxe and the pfet's nfactor add the rest) (61 dies, 90 % interval 11.7-15.9 mV, 14.7 mV at 1.2 V): the range is 2.6 sigma at 0.9 V (about 1 % of converters beyond it) and 4.7 sigma at 1.2 V (none expected): **calibrate at 1.2 V**. **On `sar_macro_zg2`** (the second peripheral on a chip from this tree; its comparator `comparator_bin`): 32 distinct levels, steps 1.3 to 3.1 mV (mean 2.3) and range **+34.1 / -38.3 mV at a common mode of 0.9 V**, about twice at 1.2 V (+66.0 / -73.7 mV): the trim cell's extracted table, tt 27 C, at those two common modes; a calibration ends within one step below the offset. Reset code 16, and 0 or 31 = at the end of the range, as on the others. | mixed-signal runs of the extracted macros; Monte Carlo of the comparator (56 dies); of the extracted `comparator_bin` (61 dies at 0.9 and 1.2 V, round 2: `sar_macro_zg2`'s README) | An end stop means the inputs were not equal, a supply was missing, or (about 1 % of converters calibrated at 0.9 V, none expected at 1.2 V) the offset exceeds the range; that converter then reads with a constant offset that firmware can subtract. |
| C4 | **Recalibrate after every reset**, warm resets included, or store the codes once and **restore them through the override** (`adc_trima_ovr` = 31 - code, `adc_trimb_ovr` = code in the converter's lane, then its bit in `adc_trim_ovr`, 0x138-0x140) at every boot, **with the converters stopped (T4): an override switched on while a calibration's second run goes on spoils that calibration**. | RTL | A system reset clears the calibration and the override registers; `adc_inst_rst` clears that converter's calibration (not the override). The override is what lets a board that cannot short its inputs in the field calibrate once, at bring-up. Keep the two codes complementary: two high codes slow the comparator. |
| C5 | A **missing `vccd2`** looks like this: every lane reads 0x00, and a calibration runs to an end stop (0x134 reads 0, 0x130 reads 31). If `vccd2` arrives later without a reset, conversions work again but keep the wrong trim (about +3 LSB) until recalibrated. While a converter is held in `adc_inst_rst`, its read-back also shows 31/0: not a calibration result. | Spectre (`sar_macro`, `vdda` unpowered) and RTL | Nothing on the chip reports a missing supply: the converters convert, from the logic's point of view. |

### Which converters to use, and accuracy

| Rule | What | Measured at | Why |
|---|---|---|---|
| U1 (changed) | **One converter per pair for sensors: converters 1 and 3** (the thick-oxide switch), `adc_inst_en` (0x11C) = **0b1010**, written early (F1). Both converters of a pair only for runs that compare the two switch kinds. A converter that is off, or held in `adc_inst_rst`, never samples. | the 1.8 V switch's netlist: one transistor sees the input plus `vdda`, up to about 3.6 V, on 4.15 nm oxide while it tracks. Measured, the idle switch (switched off or held in reset; Spectre, ff 100 C at 1.95 V, tt, ss -40 C; 3 s idle; power-up with the pad already at 1.8 V): no device sees more than the supply or the pad (at most 1.95 V), and it loads the pad with at most 0.25 nA (the accuracy study) | The 1.8 V switch's lifetime under the tracking stress is not known; idle, it is within its rating. One converter per pair doubles the source resistance allowed (A2) and removes the 1.8 V switch's leakage load from the pin. At reset all four converters are on and the peripheral polls by itself (U4): until firmware writes 0x11C the 1.8 V switches track for 3.2 us every 5 s. |
| U2 (changed) | The gain is about **+1.46 %** (codes up to 2 LSB from ideal at full scale). Convert codes to volts with it: `VINP - VINN = (code + 0.5 - 128) x 2 x VREF / 256 / (1 + 0.0146)`. What is left is about +/-0.35 % from process (+/-0.45 LSB at full scale); calibrate two points in firmware where that matters. | mixed-signal runs of the extracted macros, both kinds (+1.25 to +1.7 %); the top-plate capacitances from the extraction (fixed 138-140 fF of 9.65-9.76 pF); MIM density +/-11.5 % at the capacitor corners (the accuracy study) | Parasitic capacitance on the arrays' top plates divides the input charge. |
| U3 | Inputs near 0.2 V against a VINN of 1.2-1.4 V read 0.7-1.5 LSB high, on both kinds. | Spectre, both macros, tt and ss | Input-dependent charge injection; an end effect, not a fault. |
| U4 | Each trigger converts twice; the FIFO receives one sample per trigger, all four lanes from one capture. With no program at all the peripheral polls by itself every 5 s (from about 7 s after reset) and fills its FIFO in about 80 s. | RTL and mixed-signal runs | Firmware that starts late finds old, uncalibrated samples: clear the FIFO first (F1). |
| U5 (new) | **For a slow sensor, average with the trim dithered:** N conversions with the converter's trim stepped symmetrically about its calibrated (or balanced) value through the override registers (0x138-0x140), then the mean code; the trims restored afterwards. Measure the offset the same way with the zero switch closed (A7) and subtract it: that also covers the converters whose offset is beyond the trim range (C3). **Take that zero at the common mode the sensor works at**: above a common mode of 1.4 V the comparator's offset at the reset code walks with it (extracted macros at 125 C, CM 1.85 V: about -4 mV, a quarter LSB, on `sar_macro_zg2`; about -7.5 mV, half an LSB, on the low-threshold pairs of `sar_macro_zg3` / `sar_macro_zg4`), and a calibration at 1.2 V does not hold up there (macro-r3, 9 Dec). Worst static error about **8.5 mV with one conversion, 3.1 mV with 7** (trim steps -6 to +6 units), **2.8 mV with 9, 1.9 mV with 17** (-16 to +16). | model of 60 dies with 10-20 % trim-unit errors; transistor level (schematic core, tt): the mean of 33 dithered conversions moves 0.242 code for a quarter-LSB input step, where one conversion moves a whole code or none (the accuracy study). One trim unit moves the threshold about 2.1 mV (extracted macros). **Firmware: `sw/sensing_adc.h`** (dithered mean, digital offset, gain, the clock setting for a low common mode), run on the four-converter chip's RTL with the model set to the core's trim law: the 17-point mean resolves a quarter-LSB step (+0.23 code on every lane) where one conversion does not, and +1.000 V reads within 0.6 mV after offset and gain, a converter with a +45 mV offset (beyond the trim) included (`sw/README.md`) | The 14 mV code is coarse for a slow sensor (an NTC divider moves about 20 mV per kelvin); the trim moves the comparator's threshold in steps much finer than a code. Change the override only with the converters stopped (T4: status idle and then the wait) and keep the two codes' units summing to 16 (C4). **On `sar_macro_zg2`** (`comparator_bin`: no units, 32 levels) the dither steps the CODE and keeps the two codes complementary, `adc_trima_ovr` = 31 - k and `adc_trimb_ovr` = k with k the calibrated code + j, j = -h .. +h: one level a step (mean 2.3 mV at 0.9 V); `sensing_adc.h` does so on the lanes `sensing_adc_bin_lanes()` names (the second peripheral's two on a chip from this tree). The first decision after a trim change is pulled toward the previous code's threshold, for that one decision only: a one-code step by under 0.25 mV at a comparator common mode of 0.9 V, up to 0.5 mV at 1.2 V and 1 mV at 1.4 V (a jump of 19 codes: 5-10 mV at 1.2 V); harmless for the dither. |
| U6 (new, 9 Dec) | **The comparator's offset moves with the input common mode**, so a calibration (C1) or a zero (U5) taken with the pair joined at VINN's bias is exact at that common mode only. Per die it moves by sigma 3.4 mV (largest 6.5 mV) between common modes of 0.9 and 1.4 V, and by sigma 4.5 mV (largest 9.5 mV) from 0.9 to 0.7 V (indicative); measured on the extracted `comparator_bin` at the reset trim (31 dies): sigma 3.05 mV (largest 7.4) from 0.89 to 1.30 V, 4.97 mV (largest 10.1) from 0.89 to 0.70 V. A CALIBRATED trim moves much more (its effect scales with the common mode): calibrated at 1.2 V, the error at a common mode of 0.70 V is sigma 0.97 LSB (worst 1.8 LSB), against 0.46 / 1.09 LSB for the reset trim with a zero taken at 1.2 V. With VINN fixed the common mode follows VINP/2, so a single-ended sensor sees a slow bow in the transfer curve (not a code-to-code error): about 0.25 LSB typical and 0.5 LSB worst between common modes of 0.9 and 1.4 V; with VINN at 1.2 V and VINP from 0.2 to 1.8 V, about 0.5 LSB typical and 1 LSB on a bad die. Where that matters: a two-point calibration in firmware over the range in use (U2), or the zero taken with the pair joined at the common mode of the expected reading (with a lift, C1's zero with the same lift). | Monte Carlo of the comparator, the same 28 dies at common modes 0.9 and 1.4 V (one seed), tt 27 C only; 10 dies at 0.7 V, indicative (the run's evaluate window was shorter than the slowest decisions there). Review round 3 (7 Dec), on the comparator as reviewed that day; not re-run on the macros of these chips | Below the soil and temperature sensors' own error, by that review's judgement; but C1 and U5 zero at VINN's bias, which for a single-ended sensor is not the common mode of its readings. |

### The kick at the start of every sampling (new, 9 Dec)

Every macro kind on these chips (`sar_macro`, `sar_macro_hv`, and the second peripheral's `sar_macro_zg`, whose
README says the same; on a chip from this tree `sar_macro_zg2`, whose helper drivers remove it at the fast and
typical corners and cut it 3 to 100 times at the skewed ones: its README) puts a short overstress on a few devices at the start of every sampling
(`../macros/sar_macro/README.md`, "The kick at the start of every sampling", has the measurements, made on the
extracted `sar_macro` and `sar_macro_hv`). When the SAR logic resets the control words after a code just below
mid-scale (126 or 127; a zero conversion reads about there), the array jumps for some nanoseconds until the MSB's
driver catches up. On the extracted layouts at 1.95 V (ff, -40 C and 125 C, the worse of the two): the MSB's two
bit drivers see up to 2.8 V across the conducting transistor, about 7 ns above 2.25 V a conversion; `sar_macro`'s
thin-oxide switch (converters 0 and 2) 2.64 V gate over channel, 9 to 10 ns above 2.25 V a conversion (the
thick-oxide switches are of 5 V devices); and the N array's MSB driver's drain goes 0.65 to 0.85 V below ground,
injecting at most 84 uA peak and 0.06 pC a conversion into the substrate (it does not conduct at -40 C). The
latch-up and ESD review found that injector 0.35 um from a substrate tap inside the macro and 95 um or more from
the nearest n-well of the logic on build 7 (the newer floorplans were not measured). It is there with `sample`
exactly on time; no change of timing or firmware removes it (the cure is in the array: MSB drivers scaled to their
load).

**What a user should do: nothing is required.** This is a judgement, not a measurement of wear: the public PDK
documents give no absolute maximum, overshoot or wear-out figure for these devices, so no lifetime can be stated.
For scale: an ordinary conversion of inputs at the top of the range holds the comparator's input pair at 2.44 V for
0.40 us and `sar_macro`'s switch at 2.41 V for 0.75 us by design, 60 to 110 times the kick's time above 2.25 V. The
stress counts per conversion, so if any wear shows it would be expected first on a converter that converts
continuously at full rate for long periods (at the reset clock settings a conversion takes about 9 us, so about
1 ms a second above 2.25 V, derived), not on one polled every few seconds (U4: one trigger every 5 s, two
conversions). Users who want margin log on the thick-oxide converters (U1) and keep the inputs away from the top
of the range; the bottom plates' part cannot be avoided. Not proven: silicon, what the substrate does with the
injected charge, corners other than ff -40 C and ff 125 C at 1.95 V, mismatch.

### Firmware, at start

| Rule | What |
|---|---|
| F1 (changed) | First: `rtc_ctrl` = 0 (polling off), wait for the converters to stop (status idle and then T4's wait; `sensing_adc_quiet()`), write `adc_inst_en` (0x11C) with the converters the board uses (0b1010 for sensors, U1), `fifo_clear`; then `adc_clkdiv`/`adc_samplediv` for the sensors' common mode (T2, A5; on a chip with the second peripheral read T6 before writing either), calibrate with the zero switch (C1-C3) or restore the stored codes (C4), and only then set the period and switch polling back on. |
| F2 | After a calibration check every lane with `SENSING_TRIM_AT_END`, and convert a known input once: all lanes 0x00 means C5. |
| F3 | Print on UART2 (`sw/board_uart.h`), not on the stream port: with no host on the host-link pins the stream port takes nothing and a program waits there for ever. |
| F4 | If samples stop or status bit 6 (conversion timed out) is set: pulse `adc_inst_rst` (0x124) for the converters concerned (write their bits, then 0), then recalibrate or restore. |
| F5 | Build for the chip's memories: 4 kbyte of program and initialised data, 1 kbyte of RAM (`sw/openframe.ld`), and two 512-byte RAMs at 0x80000000 and 0x90000000 for buffers. No floating point, no full printf. A sensing logger with calibration fits in about 2 to 3.5 kbyte. |
| F6 (new, 9 Dec) | **Firmware that writes the board's flash: before any reset it requests (a system reset request, or letting the watchdog expire), read the flash's status register (command 0x05) until bit 0 (busy) is 0; feed the watchdog through every erase; erase in 4 kbyte sectors; and when it replaces its own boot image, make the old header invalid first and write the new header last** (or keep a second program for the ROM to fall back to: `sw/README.md`). **Which build has which ROM:** build 7's ROM and the trial build 10's read the flash three times, 20 ms apart (about 41 ms in all), and never ask whether it is busy: a flash in the middle of an erase answers nothing, the ROM takes that for "no image", starts what the instruction memory holds if that still looks like a program, and otherwise prints `flash: no image, memory: no program, stopped` and does not look at the flash again until the next reset (recovery: RESET once the erase has ended). **A chip built from this tree** with the flash read block on (`OF_HARDEN_XIP`, on in this tree; the ROM's `OF_BUSY` follows it) asks the flash's status in its waits and waits up to about 1 s for a flash that answers "busy": that covers a 4 kbyte sector erase (0.4 s at most on the W25Q32JV) and page programs, NOT a 32 or 64 kbyte block erase (1.6 or 2.0 s) or a chip erase (up to 50 s), and it then reads the image, so an intact header over a half-written image stops it with `flash: BAD SUM, stopped` (`sw/README.md`, "A flash that is still busy at the start"). Source: `sw/bootrom/of_boot.c` and its Makefile; the review of the waiting ROM (8 Dec). |
| F7 (new, 9 Dec) | **The sensing interrupt's routine reads `status` (0x004) bits [1:0] before every read of the sample (0x00C) and loops while they are not 0; it never takes a read of 0x00C as a sample by itself** (both peripherals: the second's wrapper is generated from the first's). An empty FIFO reads 0x00 (the same as a code of 0 and a calibrating converter's lane), and the interrupt is a registered level that falls a few clock cycles after the read that empties the FIFO (three, by review round 3's count): a routine that reads one sample and returns can be entered again and would store a 0x00 that is no sample. **Never count triggers either:** a trigger (0x108) that arrives while a conversion is under way, polling's included, is dropped without a flag; wait for "FIFO not empty" with a time-out, as `sw/sensing_adc.h` does. Source: `agriculture_soc_main/FIFO/fifo_apb_adc.v` (a read while empty returns 0), the wrappers (`irq_reg`), `FSM/wrapper_control.v` (a trigger is taken in the idle state only); read, not simulated on the processor. |

## 2. Pins on the development board

From ChipFoundry's published schematic of revision 5B; **check them against the board in hand** (revision A
differs on J10.1-7 and in its UART buffers: on a chip from this tree that range holds FLASH_PROG, J10.6 on
revision B).

**WARNING, A BOARD WIRED FOR AN EARLIER CHIP: ON BUILD 10 AND EARLIER J10.27 IS FLASH_PROG, AND THE PROGRAMMING
TOOL'S WIRE (J12.2) OR A PULL-UP MAY STILL BE ON IT. ON A CHIP FROM THIS TREE J10.27 IS THE SECOND PERIPHERAL'S
REFERENCE: 3.3 V THERE BREAKS RULE A1 FOR ITS TWO CONVERTERS. TAKE EVERY WIRE OFF J10.27, FIT A3'S CAPACITORS AND
DIODE THERE, AND MOVE THE PROGRAMMING WIRE TO FLASH_PROG'S PIN (J10.6 ON REVISION B) BEFORE THE CHIP IS POWERED.** The pins of J10 and J11 were checked against the board's layout file
of revision B in the shuttle operator's public board repository on 9 December 2026: pads 10 to 17, 22, 23 and 35
each reach only their header pin and the connector to the chip's carrier, no other part.

| Signal | Pad | Header pin | Notes |
|---|---|---|---|
| VREF (the first peripheral's four converters; on build 10 and earlier all six) | 15 | J10.26 | A3, A4; J10.27 next to it is FLASH_PROG on build 10 and earlier, the second reference on a chip from this tree |
| VREF2: the second peripheral's reference (a chip from this tree only) | 14 | J10.27 | A3, A4 for this pin too; its own 10 uF + 100 nF and A3's diode; J10.28 next to it is analog ground, J10.26 the first reference. **On build 10 and earlier this pin is FLASH_PROG: a board wired for those chips may still have the programming tool's wire (J12.2) or a pull-up on J10.27, which would put 3.3 V on this chip's reference (A1). Remove it before this chip is fitted.** |
| VINP[0], VINN[0] (pair 0: converters 0, 1) | 16, 17 | J10.25, J10.24 | A1, A2, A5; J10.23 next to J10.24 is TEST |
| VINP[1], VINN[1] (pair 1: converters 2, 3) | 12, 13 | J11.3, J11.2 | ground on J11.1; **J11.4 next to J11.3 is pad 11**: on a chip without the second peripheral the mode strap, pulled up to 3.3 V on chip (a bridge would put 3.3 V on an analog input); on a chip with it, VINN of the second peripheral's converter 1, with no pull-up |
| Second peripheral, converter 0 (`sar_macro_hv` in build 10, `sar_macro_zg2` from this tree): VINP, VINN (a chip with the second peripheral only) | 22, 23 | J10.19, J10.18 | A1, A2, A5; J10.20 next to J10.19 is SWDIO, J10.17 next to J10.18 is P0[0] (pad 24), a port pin; without the second peripheral pad 22 is unused and pad 23 is P1[12] |
| Second peripheral, converter 1 (`sar_macro_hv` in build 10, `sar_macro_zg2` from this tree): VINP, VINN (the same chip) | 10, 11 | J11.5, J11.4 | A1, A2, A5; **J11.6 next to J11.5 is the host link's select (pad 9), which the chip drives**; without the second peripheral pad 10 is P1[6] and pad 11 the mode strap |
| ground for the analog circuits | - | J10.28, J11.1 | |
| `vccd2` | - | J11.21 | S1, S2: link to J11.22 (+1V8) |
| +1V8, +3V3 | - | J11.22-24, J11.26-27 (J10.3 is +3V3) | never feed VREF from J10.3 |
| TEST, SE | 18, 19 | J10.23, J10.22 | S4: to ground |
| SWDCK, SWDIO | 20, 21 | J10.21, J10.20 | a 3.3 V probe that pulls SWDIO up; not on the board: on the bring-up list (section 4, "A chip whose memories do not work") |
| FLASH_PROG (build 10 and earlier) | 14 | J10.27 | S5; high = program the flash through the chip |
| FLASH_PROG (a chip from this tree) | 35 | J10.6 (**revision B's pin: J10.1-J10.7 are wired differently on revision A, so find pad 35 on the board in hand before wiring anything to it**) | S5; the same function and pull-down. Port 0 bit 11 has no pad (it reads 0). Neighbours on revision B: J10.7 (P0[10], pad 34) and J10.5 (P1[13], pad 36: driven high while a program runs from the flash) |
| RESET | - | J10.1 (button SW1) | also the USB chip's ACBUS1: a programming tool must leave ACBUS1 alone |
| clock | 38 | J11.19 | the 10 MHz oscillator; a link on J6 stops it |
| UART2 (38,400 8N1) | 5 (RX), 6 (TX) | the USB chip's serial port; TX also on J4.3 | the board's UART buffers are on unless J2 is fitted or ACBUS0 is high |
| LED | 43 | D3, on J11.20 | active low; firmware drives it |
| flash | 39-42 | J7 (1 CS#, 2 SO, 5 SCK, 6 SI) | J7 reaches the flash directly (programming fallback, chip held in reset); S9 after a scan session; F6 for firmware that writes it |
| Timer 0's and timer 1's external inputs (port 1 inputs 8 and 9; also P0[6], P0[7]) | 30, 31 | J10.11, J10.10 (by the count of these rows) | the timer tap: what the timers count or gate on and port 1's interrupts on bits 8 and 9 come from these pins; port 1 bits 8 and 9 still drive the flash's select and clock on pads 39 and 40. A program that uses P0[6] or P0[7] as an output drives the timers' inputs as well |
| P1[13], P1[14] | 36, 37 | J10.5, J10.4 | header pins only (the flash's write-protect and hold inputs have pull-ups of their own on the board). The boot ROM drives both high while it reads the flash (a 4 kbyte image takes 0.175 s at 10 MHz), and on a chip with the flash read block pad 36 is driven high while a program runs from the flash: nothing on these pins may pull them low then (new, 9 Dec) |

**The host link on a chip with the second peripheral.** Pads 10 and 11 are converter inputs there. **On a chip from this tree** the host link's HOSTIO4 data 3 (port 1 bit 6) and its mode strap (port 1 bit 7) are **pads 32 and 33 (J10.9, J10.8, by the count of the rows above; check on the board in hand)**, set as pads 10 and 11 are on a chip without the second peripheral: the strap an input with the pad's pull-up, so an open J10.8 is FT1248 + UART2, the board as it is; tied to ground (with RESET held, S8) it is HOSTIO4. The FT1248 host link is on pads 0, 7, 8 and 9 (J11.15, J11.8, J11.7, J11.6) and UART2 on pads 5 and 6, as on every chip with the strap high. A HOSTIO4 adapter takes seven wires: req1, req2, ack, data 0 on pads 0, 7, 8, 9 (J11.15, J11.8, J11.7, J11.6), data 1 and 2 on pads 5 and 6 (the board's UART lines: S8), data 3 on pad 32 (J10.9), and the strap J10.8 to ground. **Port 0 bits 8 and 9 and port 1 bit 12 have no pad**: read as inputs they are 0, and what a program writes to them reaches no pin. **On build 10** the strap was tied high inside the chip and port 1 bit 6 had no pad: that chip's host link is FT1248 only.

## 3. Sensor circuits

Every circuit below has 100 nF from each ADC input pin to ground (A2) and a zero switch per pair (A7).

- **Single-ended sensor, 0 to 1.8 V output:** sensor -> 1 kohm -> VINP; VINN at 1.40 V (100 kohm / 357 kohm on the
  1.8 V) with `adc_clkdiv` 8, codes 28 (0 V) to 156 (1.8 V); or VINN at 1.30 V (100 kohm / 260 kohm) with
  `adc_clkdiv` 32 (A5), codes 35 (0 V) to 163 (1.8 V). Not VINN 1.20 V (A5). Either way 128 codes (A8). Not a lower VINN (A5).
- **More codes, single-ended (new):** VREF and VINN both from a stiff 1.3-1.4 V reference (a reference IC on the
  board's supply, 100 ohm or less, 10 uF and 100 nF at pad 15; VINN through 1 kohm from that node with its own
  100 nF), `adc_clkdiv` 8 at 1.4 V and 32 at 1.3 V (the bit drivers need 8: the extracted core settles in 596 ns
  at 1.3 V; the common mode at VINP 0 V is 0.70 V at 1.4 V and 0.65 V at 1.3 V, against A5's floors over mismatch
  0.66 V at 8 and 0.62 V at 32). Codes 0 to 177 (1.3 V) or 0 to 165 (1.4 V) for 0-1.8 V. Not yet run across
  the four converters on the shared reference.
- **All 256 codes (new; derived, not simulated):** one dual op-amp per pair on the 1.8 V rail (rail-to-rail input and
  output): a follower drives VINP with the sensor, an inverting stage around 0.9 V (two equal resistors, the
  non-inverting input at 0.9 V from the reference) drives VINN = 1.8 V - sensor. The difference spans +/-1.8 V, the
  common mode stays at 0.9 V (no floor), the source impedance is low, and the op-amp's rail limits the inputs to
  1.8 V. Each output through about 100 ohm into the pin's 100 nF (isolation). Expected errors: about 0.2 % of gain
  from 0.1 % resistors and 0.1-0.7 LSB of offset from the op-amp: remove both with a two-point calibration (U2).
- **Sensor on 3.3 V (output up to 3.3 V):** divide by 2 (two 10 kohm resistors, so about 5 kohm of source), and a
  BAV199 to +1V8 and ground behind the divider if the sensor can be powered while the chip is not.
- **Resistive sensor (NTC, LDR, soil probe):** a divider from the reference node, so that the reading is
  ratiometric.
- **High-impedance sensor (100 kohm to 1 Mohm):** the 100 nF at the pin carries it; space the samples by several
  times R x 100 nF.
- **Zero switch (new, A7):** a low-leakage analog switch (Ron about 50 ohm or less) from VINP to the pair's VINN node,
  driven by a spare GPIO: closed for calibration (C1) and for the digital offset (U5), open otherwise.
- **Not from a GPIO (new, 9 Dec):** do not power a sensor from a GPIO: its high is 3.3 V (2.97 V at the pad, T1),
  not ratiometric to the reference and above A1's 1.8 V. Power a resistive sensor from the reference node (above),
  or switch the board's 1.8 V with a load switch that a GPIO drives. (Review round 3, sensors-8.)
- **A duty-cycled sensor (new, 9 Dec):** the peripheral's own polling (U4) converts on its own schedule and cannot
  power a sensor first. Turn polling off (F1), power the sensor from firmware, wait for its settling and for A2's
  spacing, then trigger (0x108; 0x60001108 for the second peripheral) and read the sample as F7 says. (Review
  round 3, sensors-7.)

## 4. Bringing the chip up, step by step

1. **Before power.** Identify the board's revision. With an ohmmeter: J11.21, J11.22 and J10.24-J10.26 not shorted to
   ground, and on a chip from this tree J10.27 (the second reference) too, with nothing else wired to J10.27 (the
   warning in section 2). Fit the `vccd2` link (J11.21-J11.22), the reference network with its diode (A3) at J10.26
   and, on a chip from this tree, a second one of its own at J10.27, the 100 nF at every input pin (A2), the VINN
   bias (A5), and wire TEST and SE to ground (S4), all **unpowered** (S2), before the first power-up. No sensor yet,
   and from here on **no wiring of a bare analog header pin while the board is powered** ("Handling the analog
   pins", above). The current-measurement link of `vccd1` stays fitted or an ammeter takes its place (S7).
2. **Power (USB) and measure.** J11.26 3.3 V; J11.22 and J11.21 1.8 V; J10.26 the reference (at most `vccd2`, and not above `vccd1`: A3), and on a chip from this tree J10.27 the same; the
   VINN pins at their bias. Nothing on the analog pins above 1.8 V.
3. **Clock and reset.** J11.19: 10 MHz, 0-3.3 V. J10.1 high. TEST and SE stay low through power-up and a press of
   RESET. Press RESET after every power-up unless a supervisor does it (S3, changed).
4. **Sign of life.** GPIO 7 (J11.8), the host link's clock, toggles within about 40 us of reset with no host attached: the
   boot ROM is running. The serial port
   (38,400 8N1) shows `nanosoc OpenFrame boot`, then, with a blank flash, `flash: no image, memory: no program,
   stopped`, repeated every 0.12 s. One junk character at reset is normal (pad 6 floats while the chip is in reset).
   The banner and then silence, or `memory: BAD SUM`: a memory block (below, "A chip whose memories do not work").
5. **First program.** On every chip, first screen the five memory blocks over SWD (`of_memscreen`, below; it takes
   seconds and overwrites the instruction memory). Then either a debug probe on SWD (3.3 V, pulls SWDIO up, 1 MHz or slower): attach after the
   `stopped` line, halt, load the image at address 0, request a system reset: the ROM prints
   `flash: skipped, warm reset` and starts it. Or write the board's flash from its USB port through the chip with
   `sw/flashprog.py` (J12.2 wired to FLASH_PROG's pin, J10.6 on a chip from this tree (revision B's pin: find pad 35 on a revision A board), J10.27 before, so that it drives FLASH_PROG; **never to J10.27 on a chip from this tree, where it is the second reference: the tool drives 3.3 V on whatever J12.2 is wired to**; it raises FLASH_PROG only with `--strap-pin` naming that pin, J10.6 or J10.27; it keeps the USB chip's ACBUS0 high, the
   board's UART buffer off, and leaves ACBUS1, the chip's reset, alone; `sw/README.md`, "Writing the board's
   flash", has the recipe, the SWD commands and what is still untested). Fallback: hold RESET (J10.1 to ground) and program the flash with any
   3.3 V SPI programmer on J7. After writing, RESET: `flash: loaded`, then the program. A program that writes the
   flash itself keeps F6.
6. **Firmware's first lines:** F1 to F5 (0x11C = 0b1010 among the first writes); drive the LED (pad 43) high, drive
   unused port pins low (not pads 1-4, which the USB chip drives, nor the flash's 39-42).
7. **Converters alive.** With polling off and all four converters on for this step only, trigger once: four lanes,
   none 0x00 or 0xFF with the inputs at mid-range. All 0x00: C5 (`vccd2` missing). Then back to 0b1010 (U1). On a
   chip with the second peripheral, the same at 0x60001000: its polling off (0x60001228 = 0), its two converters on
   (0x6000111C = 0x3; both are off at reset), trigger at 0x60001108, two lanes in bits 15:0 of 0x6000100C.
8. **Calibrate.** Close each pair's zero switch (A7, C1), set the `adc_cal` bits of the converters in use, trigger,
   wait, clear, wait until the converters have stopped (T4), discard one conversion (C2). Read 0x134: each code
   between 1 and 30 (C3). Convert the zero: 127 to 129. With the dithered average (U5) the zero's mean code is the
   offset to subtract; store it with the codes (C4).
9. **Linearity check.** VINP at the reference node against VINN at 1.40 V: about 156; VINP at 0.3 V: about 50; between
   them the codes follow `128 + 128 x (VINP - VINN) / 1.8` to within about 2 LSB (U2, U3).
10. **Sensors.** Connect them last, within A1 and A2 (100 nF at every input pin). Log on converters 1 and 3 (U1);
    for a sensor whose common mode goes below 0.69 V set `adc_clkdiv` 8, 16 or 32 by A5's floors (A5, T2). A code stuck at 63 that does
    not follow the input: the common mode is below the floor (A5).
11. **A calibration ended at 0 or 31.** Check, in order: `vccd2` at J11.21 (C5); the reference at J10.26 (for the
    second peripheral on a chip from this tree, J10.27); the
    pair's two pins equal and their common mode 0.9-1.3 V during the calibration (C1, A5); `adc_clkdiv` at least 4
    (T2). Calibrate again with the pair joined. Still at the same end while the other converter of the pair is not:
    that converter's offset is beyond the trim range. With the pair joined, step the override code c from 0 to 31
    (`adc_trima_ovr` lane = 31 - c, `adc_trimb_ovr` lane = c, the converter's bit in `adc_trim_ovr`), average 8
    conversions at each, keep the code that reads nearest 128, and subtract the remaining difference from 128 from
    every sample of that converter. Both converters of the pair at the same end: the pair's wiring, the reference
    or `vccd2`. Changing from run to run: decisions are slow; raise `adc_clkdiv` and `adc_samplediv` (8 and 16) and
    repeat. Store the codes (C4).
12. **A converter stopped delivering** (samples stop, a lane stuck, or status bit 6 set): pulse `adc_inst_rst`
    (0x124) for it, write 0 again, then recalibrate or restore its code (F4). While it is held in reset its trims read
    31/0 (C5).
13. **Odd behaviour after a reset** (time stamps running about ten million times too fast, the debug probe silent,
    pads 0, 7, 8 or 9 driven hard): the chip took a test mode at the reset. Check TEST and SE (S4) and press RESET; the
    watchdog does not clear it.

### Comparing the two switch kinds on silicon (new, 9 Dec)

Each input pair of the first peripheral feeds one converter of each kind (converters 0 and 2 `sar_macro`, the 1.8 V
switch; 1 and 3 `sar_macro_hv`, the thick-oxide switch) so that the two switches can be compared on one signal:
that is why both kinds are on the chip (the second peripheral's converters are of one kind and do not enter this
comparison). The plan below is from review round 4 (8 Dec, "pair" review, finding 7; written for build 6, which had
the same first peripheral). It is for the bench after bring-up; nothing in it has been run.

- **What the chip gives:** both converters of a pair sample the same node at the same clock edge and land in one
  FIFO word, so the source's noise and drift cancel in their difference; each converter can run alone
  (`adc_inst_en`), and the other's being on or off changes the remaining converter's sample by under 0.01 mV
  (that review's bench); the sampling time and the conversion speed are the firmware's (`adc_samplediv`,
  `adc_clkdiv`); the trims can be read and forced (0x130-0x140); pair 1 is a second, independent copy. There is no
  internal test input for these four: every stimulus comes from the board.
- **Why it needs care:** at the reset settings, with a stiff source, both switches settle to well under 0.01 LSB;
  the two macros' offsets (several mV) and gains (about 1.5 %) are larger than the switches' own differences. The
  clearest signature in simulation: at a 200 ns sampling phase after a full-range step the 1.8 V switch errs by up
  to 5.9 LSB and the thick-oxide one by 2.6 (ss 100 C); with 47 kohm in series and each converter alone, 2.8 against
  2.5 LSB. So the measurement compares each converter with ITSELF under changed conditions, not one macro with the
  other.
- **Instruments:** a 16-bit DAC with a buffer (or a precision source and divider) on VINP, VINN held at a fixed bias
  with 100 nF; a switch that inserts 0, 10, 47 or 100 kohm in series with no capacitor at the pin; a second switch
  that alternates VINP between two levels on successive triggers; a hot plate to 85 C.
- **Steps:** (1) for each converter alone, its trims forced to fixed codes, find the code-transition levels T(k)
  by a servo search (VINP in 0.2 mV steps, 64 conversions a step, the level where half the codes are k); (2) repeat
  with `adc_samplediv` from 1 to 255, with the series resistors, with the alternating step, at 85 C, and at
  `adc_clkdiv` 255 (a long hold): the CHANGE of T(k) from step 1 is the switch's own behaviour (settling,
  injection, hold leakage), the macro's static terms cancel; plot it against the input level; (3) both converters
  of the pair together (the shared node: A2); (4) the same on pair 1, and swap which pair the source drives, to
  tell the board from the chip; (5) for the 1.8 V switch's oxide stress (U1): hours of conversions at VINP 1.7 V and
  85 C, T(k) before and after, both kinds.
- **These conditions are outside the rules on purpose:** a sampling phase under 400 ns (T3: `adc_samplediv` 1 to
  3 only with the converter alone and no calibration running, `adc_clkdiv` still 4 or more by T2), no pin
  capacitor with up to 100 kohm in series (A2), `adc_clkdiv` 255 warm (T2), and step (5) is a stress test meant to
  age the 1.8 V switch: do it on a chip set aside for it. A1 (0 to 1.8 V) holds throughout: power the DAC's
  buffer from the board's 1.8 V so that it cannot leave that range.

### A chip whose memories do not work (new)

The chip has five memory blocks (DFFRAM macros): the instruction memory's lower and upper 2 kbyte (0x20000000 and
0x20000800; at address 0 once REMAP is 0), the data memory, 1 kbyte (0x30000000), and the expansion RAMs L and H,
512 bytes each (0x80000000, 0x90000000). The boot ROM needs the data memory (its stack) and the instruction
memory's lower block. **The converters need none of them:** their registers and the 16-sample FIFO are flip-flops,
and a debug master reaches them at 0x60000000 with no memory working.

**Signatures** (gate-level runs of the layout's netlist with a block's read data held at a constant; the boot study):

| What the serial port shows | The fault |
|---|---|
| `nanosoc OpenFrame boot`, then silence (no flash access, REMAP stays 1) | the data memory (or the processor): no path through the ROM starts a program, the debug probe's start by reset request included |
| `memory: BAD SUM` three times, then `memory: BAD SUM, stopped`, with a flash that verifies | the instruction memory's lower block |
| `memory: BAD SUM` three times, then `flash: in place` and the flash program's lines | the instruction memory's lower block, on a chip with the flash read block and both images in the flash: it runs the second program from the flash (below) |
| a normal boot; programs over 2 kbyte fail, shorter ones run (the logger is under 2 kbyte) | the instruction memory's upper block |
| a normal boot; a program's buffers in 0x80000000 or 0x90000000 go wrong | an expansion RAM (the ROM never uses them) |
| `flash: no image` with a programmed flash | not a memory: the flash's wiring, or a busy flash |
| nothing at all: no banner, GPIO 7 still, the debug probe silent too | FLASH_PROG (pad 14; pad 35, J10.6, on a chip from this tree) high: it holds the whole chip in reset, SWD included (S5) |

**A 3.3 V SWD probe is on the bring-up list** (a CMSIS-DAP probe with OpenOCD 0.12 or later): the development board
has no host-link adapter, and SWD is the only way in that survives a dead data memory. `sw/openocd_openframe.tcl`
has the procedures below; `sw/README.md` has the commands.

- **Memory screen, on every chip:** `of_memscreen`: a March C- test, an address pass (each word its own address)
  and a checkerboard over all five blocks, one line a block. Nothing else screens the data memory or the expansion
  RAMs (the ROM's read-back check covers only the program's image in the instruction memory, and scan does not reach
  inside the blocks). Load the program again afterwards.
- **The converters by register, with no working memory:** halt; polling off (`rtc_ctrl` 0x228 = 0), wait for
  status (0x004) bits [3:2] to read 0, clear the FIFO (0x220 = 1); trigger (0x108 = 1), wait for status [1:0] to be
  non-zero, read the sample word at 0x6000000C (converter i in bits [8i+7:8i]). Calibrate with the pair's inputs
  joined (C1): `adc_cal` 0x10C = the converters' bits, trigger, 0x10C = 0, one more conversion discarded (C2), the
  codes at 0x134 (C3). Force trim codes with 0x138 / 0x13C (five bits a lane) and 0x140 (bit i). Read 0x00C until
  status [1:0] is 0 to drain the FIFO (polling's samples, U4). (`of_adc_quiet`, `of_adc_convert`,
  `of_adc_calibrate`, `of_adc_override`, `of_adc_drain`.)
- **A program started without the ROM:** `of_start_romless image.bin`: halt, load the image at 0x20000000, write 0
  to REMAP (0x4001F000), set SP and PC from the image's first two words, resume. With a dead data memory the program
  must keep its data and stack out of it: link it with `sw/openframe_expram.ld` (data in expansion RAM L, the stack
  in H, code within the instruction memory's lower 2 kbyte); `sw/testcodes/of_logger_expram` is the logger so built
  (1,896 bytes). At RTL, started this way with the data memory and the upper instruction block reading 0, it logs
  normally, where the ordinary logger prints nothing (`sw/README.md`). A reset runs the ROM again, which stops.
- **A program from the flash** (a chip with the flash read block, `OF_HARDEN_XIP`; `sw/README.md`, "A program run
  from the flash"): before a board goes to the field write BOTH images, `flashprog.py ORDINARY --xip PROGRAM`, the
  second linked with `sw/openframe_xip_ff.ld`. Where the ROM would stop it starts the second from the flash
  (`flash: in place`), and that needs no memory block. Such a program polls (no interrupt may be enabled: the
  vectors stay the ROM's) and runs on the board's 10 MHz (not above about 20 MHz). When the flash is written again:
  writing only the ordinary image leaves the old flash program in place as the fallback (write both again); and
  after writing a flash that holds no ordinary image, power the board off and on, not only RESET (through
  FLASH_PROG the instruction memory keeps its old program, which the ROM would start instead).

What has been simulated and what has not: the same register sequence over the **host link** (gate level, the layout's
netlist, the coordinator's run of 8 Dec) gave, with the data, instruction and expansion memories all reading 0, the
same replies as with working memories: the sample word 0x984a73b8 (the four converter models' codes) and the
calibration codes 0x10101010. **The SWD path is not simulated** on this layout (SWD reached the debug port and memory
at gate level on the 5 Dec layout, never with dead memories), and the OpenOCD procedures have run only in plain Tcl
against a stand-in for OpenOCD's memory commands (healthy blocks, a dead block, a stuck bit, an address fault, the
converter registers), not in OpenOCD and not on a probe.

## 5. Open until there is silicon

**What is left to the bench, most likely to stop a first board first** (changed; the off-chip study's order):

1. **Power order and the reset** (S3): a 1.8 V rail that rises after the power-on reset has released, or a 1.8 V dip,
   gives no reset; in simulation the chip then sits silent, on silicon its state is unknown. A supervisor, or RESET
   after every power-up.
2. **Getting the first program in.** `sw/flashprog.py` has run only against our models of the USB chip and the flash
   (ACBUS0, the board's UART buffers, the real part's identity and timing are untested); SWD has not been simulated on
   this layout. The separate programmer on J7 with the chip held in reset is the path with the fewest assumptions (the
   chip leaves the flash's pins undriven in reset).
3. **Board wiring and straps:** the `vccd2` link (S1, S2), the reference wiring (A3), TEST and SE to ground (S4), and
   nothing bridging J11.4 (pad 11: the mode strap, or with the second peripheral an analog input) to the analog
   input J11.3 next to it; with the second peripheral also nothing bridging J11.5 to J11.6 (the host link's select)
   or J10.19 to J10.20 (SWDIO).
4. **Firmware driving GPIO 1, 2 or 4.** GPIO 1-4 are the board's USB chip's own lines (its SPI lines while FLASH_PROG
   is high): with its port open as a serial port the USB chip drives GPIO 1 (RTS#) and GPIO 4 (TXD), and the buffer U2
   drives GPIO 2 with a copy of UART2's transmit line. A program that makes one of them an output fights that driver
   (current through both drivers, the serial port or the flash path corrupted): leave GPIO 1-4 inputs. The boot ROM
   and the logger do (board-mode runs check it).
5. **The analog pads:** input range, source impedance and the reference are simulated at transistor level with the
   pad's resistor, never with the pad's ESD network in a transient (section 1, A1-A8).
6. **Ringing on 2 to 4 ns edges** (the flash clock, the host-link clock, UART2's transmit line) on board traces: the
   timing margins are over 100 times, so only a double edge from ringing could matter. Look with a scope at bring-up.
7. **UART receive tolerance:** never measured (the chip's transmit was shown at +-3 % baud; the real mismatch is
   0.16 %).
8. **ESD, latch-up and leakage** with one rail off, the power-on reset's real 15 ms and its behaviour on slow ramps:
   no model shows them. (9 Dec) What is known from build 7's layout (the latch-up and ESD review): no second ESD
   stage on the chip behind the frame's 150 ohm on any analog pad ("Handling the analog pins", A9); no deck that
   ran on build 7 checks latch-up or ESD at all (the Cadence deck and the shuttle's KLayout decks have no such rule,
   and the shuttle's precheck skipped Magic); by the open PDK's letter, 504 decoupling fingers per macro on `vssa`
   stand 15.85 um from a substrate tap against 15 um (judged a small practical risk), and the 5 V PMOS of the
   thick-oxide switches sit 0.18 um inside their well against 0.33 um (a question to the switch's owner). The
   logic's nearest n-well was 101 to 109 um from any pad-connected diffusion on build 7; the newer floorplans were
   not measured, and in `sar_macro_z`/`_zg` the zero switches stand about 30 um nearer the logic. **The project
   lead's decision of 9 Dec:** build 7's four converters have no second ESD stage, and on the next trial build the
   first peripheral's four keep the team's macros and still have none; an improved combined macro, in work, adds
   clamp diodes at the second peripheral's two converters' inputs on that build; until a chip has it, and for the first peripheral's four always, the
   handling rule of section 1 holds for every analog pin. No substrate simulation and no injection current.
9. **GPIO 7's clock during conversions (new, 9 Dec).** In the board's FT1248 mode GPIO 7 (J11.8) carries the host
   link's clock all the time, during conversions too (about 312.5 kHz by the 28 Nov review; not re-measured since);
   step 4 uses it as the sign of life. Pad 7 is on the same (right) edge as pair 1 (pads 12, 13), five pads away,
   and on a chip with the second peripheral as pads 10 and 11 (its converter 1), three and four pads away, pad 10
   beside pad 9, the host link's select, which the chip drives; pad 14 (the second reference on a chip from this
   tree) is on the right edge too, seven pads away; pair 0, pad 15 and pads 22, 23 are on the top edge.
   **Its effect on the converters was never estimated, simulated or measured.** At bring-up: compare the spread
   of codes of the converters on the right edge with pair 0's on the same steady input.

Also open:
The pad's series resistance (150 to about 290 ohm), the comparator's offset spread and the trim range, the real
power-on-reset delay and supply ramps on the board, the source-resistance limits (simulated on the schematic;
extraction adds about 10 % and slows the 1.8 V switch), how often real dies reach the fast corner where the 1.8 V
switch loses its boost, the trim law's uniformity on silicon (U5), the 1.3-1.4 V reference and the op-amp driver
(section 3), the flash programming path at speed on a real board, and the lifetime of the 1.8 V switch (U1).
