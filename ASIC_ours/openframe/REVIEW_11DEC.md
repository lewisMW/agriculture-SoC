# The review of build 17m, 11 December 2026

Build 17m (commit 3138e337 of this tree) is the layout submitted to the shuttle (ChipFoundry OpenFrame, SKY130). On
11 Dec, while a corrected layout could still be sent, it was reviewed again from the primary files (the layout, the
routed netlist, the tool reports and new simulations) by rounds of independent reviewers, each round checking the
one before. This file says, for a reader who was not there, what that review checked, what it found, what it
corrected in the record and what is left for the bench. The board and firmware rules it produced are in `BOARD.md`
(marked "11 Dec"), the macro notes in `../macros/sar_macro/README.md` and `../macros/sar_macro_zg4/README.md`, the
open items in `TODO.md` ("After the review of 11 Dec"). The bring-up in one ordered list is `BRINGUP_PLAN_11DEC.md`.

**Verdict: no reason to resubmit was found.** The one check of the shuttle's that could have asked for a layout
change (the n-well against the low-threshold implant, "Open", below) was waived by the shuttle's reviewer on
11 Dec. The ninth round, which ran after the submission, found no reason either ("The ninth round", below).

## Gaps closed (claims that had been believed without a test)

| What had never been checked on 17m | Result |
|---|---|
| The seam between the logic and the converters at chip level (no mixed-signal run of 17m, none of any chip with `sar_macro_zg4`) | 17m's routed netlist with all six macros, schematic and then extracted from the final GDS, a program loaded from the flash by the boot ROM, a different voltage on every pad pair and different references on pads 15 and 14: all 18 codes right, each converter reading its own pair against its own reference; the control (two pairs exchanged on the bench) fails by name. Unit delay, a behavioural pad frame, ideal supplies, tt 27 C. |
| The memory blocks in LVS (black boxes in every LVS; no LVS record from their release) | Block-level LVS of the released block's GDS against its gate netlist: MATCH. |
| Our wrapper against the shuttle's frame (the precheck's XOR looks only outside the die) | All 913 pin shapes agree with the template; a name-free extraction rebuilds exactly the frame's 88 tie groups (516 pad controls) and joins nothing else. |
| Supplies joined by name in our LVS | A name-free extraction of the submitted GDS: `vccd1`, `vssd1`, `vccd2`, `vssd2` are each one piece of metal joining all their pins; each reference net reaches only its own macros. |
| A dead data memory on 17m's netlist | The ROM prints its banner and stops; the debug probe still attaches; a ROM-free start (the sequence of the OpenOCD procedure `of_start_romless`, driven by the bench's own probe model, not by OpenOCD) runs a program. |
| Crosstalk glitches in the fast corners | 133 (ff -40 C) and 44 (ff 100 C) violations; none can be stored: a circuit simulation of the memory blocks' input cells passes 0-1 mV of the worst glitches, and the aggressors switch outside the capture windows. |
| Functions never simulated on 17m | Pass at unit delay: both sensing interrupts taken; the timer, dual-timer, GPIO and UART2-receive interrupts; both 2 kbyte expansion RAMs over their whole range; the watchdog, lockup and software resets; FIFO full and overflow; the RTC registers, `adc_inst_rst`, the trim overrides and the time-out bit; a program upload over the host link, and one with the skip word after the ROM had stopped on a bad flash image (`flash: skipped, host`); the ROM's flash faults; the FIFO drain loop with the real bus bridge. SWD: 10 of 11 debug checks (the 11th fails on the test image's stack, not on the debug port). |
| The converters' oxide stress | Quantified per device on the final-GDS extractions: the largest thin-oxide stress is `sar_macro`'s bootstrap PMOS for the whole sampling phase (converters 0 and 2), not the start-of-sampling kick; what its breakdown would do to the converter sharing its pins (`BOARD.md` U1, U1a). Confirmed in a transient of both extracted macros on one pin pair behind the rules' board network: with a 1 kohm drain-side fault in converter 0's switch the healthy converter 1 reads 32 codes low; each `sar_macro` has the same switch on VINN, stressed at every sampling under A5's bias (so U1 gives no input-level allowance), whose breakdown would make converter 1 read 45-85 codes high. |
| Hold with the corrected supply loss on unequal clock branches | Positive in every consistent estimate over all 14,460 hold-critical paths; negative only in the cold scan views at 1.5 times the loss (rule S11: scan at room temperature). |
| The shuttle's 27 tape-out checks (as run on the first submission) | 26 pass or cannot fail on 17m; one ("special created layers" rule 1) will show markers, a check the shuttle's reviewer waived on 11 Dec ("Open"). |
| The converters' features at chip level (`sar_macro_zg4`'s zero and lifts, the written trims, both peripherals' calibration, the automatic path to interrupts 11 and 12) | On 17m's routed netlist with the six macros extracted from the final GDS every one of these works (run D: 71 checks pass). The first peripheral's calibration, which that run's test program set up wrongly, passes when redone (run G: 25 of 25 checks; run H, schematic macros: the same); run D's other failures follow from that error or are an invalid reading ("Runs made during the review", below). |
| The mismatch of the first peripheral's comparator and capacitor arrays | Monte Carlo with all of the PDK's mismatch models: offset sigma 12.8 mV at a common mode of 0.9 V, 14.3 mV at 1.2 V (about +/-3 LSB at 3 sigma); the trim covers 4.9 sigma at 1.2 V but 2.8 at 0.9 V; DNL 0.24 LSB and INL 0.14 LSB at 99.7 %, no missing code; noise 0.04 LSB. Rules: `BOARD.md` C1, C3 and the paragraph above C1. |
| The analog board rules as a design (the network they prescribe, with the extracted macros) | The input, reference and supply networks cost under 0.1 LSB at every rate and for sources of 100 ohm to 100 kohm (a slow sensor, tt 27 C). The calibration as written did not work: a zero switch across the pins leaves them near the sensor's level, below the comparator's floor for a sensor that reads low. Corrected: a changeover ahead of VINP's 10 kohm and calibration at VINN's 1.30 V (`BOARD.md` A7, C1, section 3). |
| The routed netlist's connectivity | On the sign-off database: 0 floating instance terminals, 0 undriven nets, 0 nets with more than one driver; every input pin of the 10 macros is driven by a cell or a port; the 10 loads of the 6 tie cells are flops and gates (no macro pin, no port); 6,264 of 6,288 scan-enable pins hang on the scan-enable tree (the other 24 use the scan multiplexer as logic, covered by the equivalence check). |

## Corrections to earlier statements in the record

1. **Supply drop.** Every supply-drop run since 10 Dec put an ideal source on every pin shape of a supply net,
   including the other supply pad's middle port, which carries almost no supply current: the frame ties it to the
   supply's own bond pad by a 4 um met5 strap of about 16 ohm, about 1.5 mA of the 28 mA (inferred: 25 mV over
   16 ohm). It is not "a clamp reference only", as this item first said (the ninth round, below). With the real feed
   points only: static, `vccd1` drop 24.9 mV (record 8.1), `vssd1` rise 9.1 mV (7.8), worst instance 33.9 mV (15.9);
   dynamic at the assumed activity of 0.2, `vccd1` minimum 1.691 V = 109 mV drop (record 55), `vssd1` bounce
   61.8 mV (60.2), worst cell drop plus bounce 149.9 mV (102), 342,209 `vccd1` grid nodes under 1.71 V (the analysis's 90 mV threshold; a node count, not instances; record
   0). "The launch and capture clock branches differ by at most 7.4 mV" was computed on 10 paths with a
   name-matching fault: over all hold-critical paths it is -25 to +44 mV (hold still positive). The package model's
   6 nH row applies (the core supply is a corner pin), and the package sag adds to the on-die drop. The run at the
   measured activity read 62 mV but carried only 55 % of its intended charge (the memory blocks' current was applied
   at their output toggles instead of once a cycle, and the tool scheduled 68 % of the power report's logic charge).
   Reconciled and corrected (11 Dec, ninth round): every dynamic run until then used a 20 ns analysis period (the
   recorded activity's 50 MHz), five times the board's rate, and the measured-activity runs carried the logic at 68 %
   of its charge. At the board's 10 MHz (100 ns period, the recorded memory test's rates scaled to 10 MHz) with the
   full charge of that busy program, 0.90 nC a cycle (logic 0.30 nC from the power report on the layout; the four
   memory blocks 0.60 nC from their clock wiring), on the die with the real feed points: worst instance drop plus
   ground bounce 81 mV (a memory block; 79 mV at standard cells), `vccd1` minimum 1.741 V, `vssd1` bounce 34 mV, no
   instance over 90 mV (5 % of the supply, the analysis's own threshold) and none over 150 mV. The same charge at the
   20 ns period gives 151 mV: the 20 ns runs describe a 50 MHz clock. The package loop (both bond wires and the die's
   decoupling in one circuit, driven by the tool's current) rings at about 19-32 MHz; at about 8-9 nH it rings at the
   clock's second harmonic. Lowest supply across the worst cell at 10 MHz, board at 1.800 V, before any regulator
   error: about 1.65 V for a 3-6 nH loop (1.63 V with a lossier decoupling) and about 1.60 V at the resonant 8-9 nH
   loop, for under a nanosecond after each rising edge; set-up at 10 MHz keeps more than 14 ns even with the whole
   path at 1.60 V. At the assumed activity of 0.2 (not rerun at 100 ns) the earlier 1.41-1.50 V figures remain an
   upper bound on the sag. Estimates from a vectorless analysis with recorded activity and a lumped package model;
   measured on no board. The steps that led here: correction 19 of the ninth round.
2. **Glitch counts.** The typical corner has 50 glitch violations on 44 nets (worst 1,099 mV), not 2 (795 mV); the
   fast corners had never been analysed (above). None can be stored.
3. **"Fill blocks over the whole macro."** The converter macros' fill blocks cover 48-50 % of each macro's box, on
   all 15 block layers. 17m is NOT the first build that keeps the shuttle's metal fill out of them, as the record
   and this item first said: the first submission's macros already blocked fill on every fill layer, and in the
   files the shuttle returned for it their fill lies under none of our blocks. Only the two `sar_macro_zg4` boxes
   (about 0.17 mm2) are new in 17m. The most blocked 700 um window is 25.7 % blocked (the shuttle's rules start at
   30 %).
4. **"Metal density 29.9-32.3 % after our own fill"** describes a layout that was not submitted: the submitted GDS
   carries no fill of ours (own density m1 22.9, m2 8.4, m3 6.8, m4 30.1, m5 35.9 %); metal density rests on the
   shuttle's fill, which passed on the first submission.
5. **The evidence list of gate-level runs** claims more than its runs show: "30 unit-delay runs" are 15 distinct
   scenarios; `swd` is listed as passing although its program printed TEST FAILED (10 of 11 checks pass, above);
   `rand_u2` carries the same simulator artefact as `rand_u5` (3 of 5 random-start seeds are valid, not 4);
   `dead_dmem_none` kills no flop (the dead-memory test above replaces it); `adc_trigger` checks no sample value.
   "No timing violation" in the delay runs means: 99.08 % of path delays annotated, every set-up / hold and
   recovery / removal check annotated, 30 % of pulse-width checks (the rest at the model's 1.0 ns), clock 50 ns.
6. **This tree's documents.** `BOARD.md` named the second peripheral's converters `sar_macro_zg2` and gave that
   cell's figures; described five DFFRAM blocks and 512-byte expansion RAMs; gave GPIO 7 as the sign of life (on 17m
   the host link's clock runs only with a host); told firmware to pulse `adc_inst_rst` (a pulse is not reliable);
   contradicted itself on the mode strap; gave T1's 57 ns without its supply assumption; did not say that the
   frame's `vccd` (QFN 18) must be powered; gave revision B's header pins only; worded U1 as an accuracy rule, not a
   reliability one; and let A9's 10 kohm stand where a source that can be on while the chip is off needs 12 kohm or
   more. `sw/README.md` offered `--strap-pin J10.27` (pad 14, a reference pin on 17m). README and `TODO.md` still
   named build 7 as the layout submitted. All corrected on 11 Dec.
7. **The filled layout's DRC.** At least 198 of the 283 extra boundary results that the sign-off judge credited to
   the fill cells are probably the placement boundary, which a layout read and write in our relabel step turns from
   a box into a polygon (not a mask layer; the precheck passed on the submitted file): the explanation is corrected,
   not the verdict.
8. **The review's own first round, corrected by later ones:** the board notes on pads 36 / 37 and the UART buffers
   were right (checked in the board's layout files); the kick's "2.8 V" is a drain-to-source voltage, not an oxide
   voltage; keeping converters 0 / 2 below 1.0 V input is not enough to bring their oxide to 2.2 V (0.5 V is).
9. **The analog board rules on calibration** (`BOARD.md`): the zero switch across the pins (A7), a calibration
   window of 0.9-1.3 V against A5's VINN of 1.30-1.40 V (C1, C3), no settling waits (C2), A2's "4.7 ms" (one time
   constant without A9's resistor), section 3's circuits without A9's 10 kohm, C3's "61 dies" (another comparator's
   sample) and a trim unit of 2.1 mV (2.29 mV at 0.9 V, 4.42 mV at 1.2 V). The "source of 1 kohm or less" that this
   review first proposed (U1a) had been simulated with 1 ohm and is withdrawn. All corrected on 11 Dec.

## Runs made during the review (every run listed here has finished)

- The feature-level mixed-signal runs (`sar_macro_zg4`'s zero and lifts through the routed logic, written trims and
  calibration of both peripherals, the automatic path from the RTC alarm to interrupts 11 and 12; 17m's routed
  netlist, unit delay, behavioural pads, ideal supplies, tt 27 C). **Macros extracted from the final GDS (run D):
  71 checks pass:** every plain code; `sar_macro_zg4`'s on-chip zero per converter (each bit zeroes only its own
  converter); the written trims move every code by 3 on all six converters, down for code 31 and up for code 0 (the
  macro README's law); both lifts on both converters (142 / 150 exactly at a common mode of 0.20 V, where the plain
  conversion is wrong); the second peripheral's calibration through its on-chip zeros (codes exact after it); the
  automatic path on both peripherals with interrupts 11 and 12 each taken once. **Schematic macros (run E): 60
  pass**, the same functions (the written trims move codes by 7 there: schematic trim nodes carry no parasitics).
  **The control (run F**, two converters' control bits exchanged): the judge names the exchange. **The first
  peripheral's calibration lines failed in all three because of the test program, not the chip:** it joined the
  bench's pins while the bench's drivers still held a difference (against `BOARD.md` C1); the lanes not calibrating
  read exactly that leftover difference, and the trims ran to the end stops in the right direction. Two one-code
  differences between the two conversions of a trigger are on a lane below its floor (an invalid reading anyway).
  Corrected calibration runs, both pins driven to 1.20 V before the switches close (pass: under 0.5 mV between the
  pins at every calibration sampling, trims 8-24, the conversions after it exact):

**Run G (six macros extracted from the final GDS): PASS, 25 checks passed, 0 failed, 11 of 11 program lines:** under
0.5 mV between the pins at all 12 calibration samplings of converters 0-3; every trim of the six converters 16 / 15
(8-24 asked); the lanes not calibrating 128; the codes before and after as expected; the second peripheral's
calibration too.

**Run H (schematic macros): PASS, 25 checks passed, 0 failed, 11 of 11 program lines** (trims 15 / 16; the lanes not
calibrating 127 or 128).

- Runs with delays never made before (17m's routed netlist with its delays and the memory blocks' own). The debug
  port with an asynchronous debug clock (870 transactions a run: identity, power-up, halt, 320 words written and
  read back, a program loaded and run, core registers): **the control (the probe sampling at the wrong moment)
  reported a fault in each of its 20 transactions and stopped, as it must**; with delays the chip's debug data line
  changes 1.6-6.1 ns after the debug clock's rising edge.

**The debug port with delays, fast corner, debug clock about 3.8 MHz: PASS:** 870 transactions, 0 faults, 0
miscompares, 27 checks ok, 352 words read back, 0 simulator errors; the chip's debug data line changes 1.6-2.1 ns
after the debug clock's rising edge. One hold-check message in the whole run, at a flop inside the processor
(counted, not inspected: licensed); no transaction was disturbed.

**The debug port with delays, slow corner, debug clock about 1 MHz: PASS:** 870 transactions, 0 faults, 0
miscompares, 27 checks ok, 352 words read back, 0 simulator errors; the chip's debug data line changes 4.5-6.1 ns
after the debug clock's rising edge. Two set-up-check messages in the whole run, at a flop inside the processor
(counted, not inspected: licensed); no transaction was disturbed.

**The data-memory check with delays, slow corner, memories as gates: PASS** (finished 11 Dec): the test program passed after 45.4 ms of simulated time; 0 timing violations (0 at asynchronous first stages, 0 elsewhere); 99.08 % of path delays annotated; the converters' glitch monitor on all six macros: 0 runts, 0 input changes while the clock was high, 0 glitches.

**The data-memory check with delays, fast corner, memories as gates: PASS** (finished 11 Dec): the test program passed after 45.4 ms of simulated time; 0 timing violations (0 at asynchronous first stages, 0 elsewhere); 99.08 % of path delays annotated; the converters' glitch monitor on all six macros: 0 runts, 0 input changes while the clock was high, 0 glitches.

**The interrupts with delays, slow corner: PASS** (finished 11 Dec): the test program passed after 33.5 ms of simulated time; 0 timing violations (0 at asynchronous first stages, 0 elsewhere; the second RTC's crossings 0 as well); 99.08 % of path delays annotated; the converters' glitch monitor on all six macros: 0 runts, 0 input changes while the clock was high, 0 glitches.

**The UART2 receive interrupt with delays, fast corner, memories as gates, the program loaded from the flash by the boot ROM: PASS** (finished 11 Dec): `flash: loaded`, four characters received with four receive interrupts taken, the test program passed after 71.9 ms of simulated time; 0 timing violations (0 at asynchronous first stages, 0 elsewhere); 99.08 % of path delays annotated; the converters' glitch monitor on all six macros: 0 runts, 0 input changes while the clock was high, 0 glitches.

These four runs used the bench of an earlier commit of this tree with 17m's routed netlist and delays; at the fast
corner the memory blocks take their release's minimum-wire delays ("The memory blocks' input pins", below).

**A program upload over the host link with delays, slow corner: PASS:** the host's stream completes over the link,
`flash: no image`, the uploaded program passes; no timing violation (98.04 % of path delays annotated: this run
takes the memory blocks as models).

- The rescue path (an upload over the host link with the skip word after the ROM stopped on a bad flash image): PASS
  on 17m's routed netlist (`flash: skipped, host`, then the program), unit delay.
- The supply reconciliation (item 1): done, figures in item 1; nothing to change on the chip.
- The memory-block review (antenna, supply hook-up, pin timing, block-level delay runs): no reason to resubmit.
  The antenna items are all inside the released block (26 at the met1 etch, 1.01-1.79 times the limit, each a
  single gate; one met3 item passes the PDK's own rule); every power strap is fed 24-25 times; the timing views
  match the block's netlist; every pin slack is positive; the released block with its delays at the slow and fast
  corners: 0 errors in 3,551 checks. On the bench `of_memscreen` is the only full bit-level screen: it has never run
  and makes no byte-lane writes.
- The firmware review (the shipped programs and the rules against the register map): nothing in silicon. The
  register map agrees in the RTL, the headers and the documents; no shipped program's stack exceeds the 1 kbyte data
  memory (smallest margin 444 bytes); the logger writes 0b1010 before its first poll. Found: no helper holds
  `adc_inst_rst`; `sensing_init(period, 1)` leaves converter 0 calibrating at every poll; `flashprog.py` still
  accepts `--strap-pin J10.27`; stale sizes and comments. The rules are in `BOARD.md` (F1, F4, F8, step 5); the
  tool and library changes were made with these documents (the software of 11 Dec, `TODO.md`): a reset helper and
  an OpenOCD procedure that hold `adc_inst_rst`, a one-shot `sensing_init(period, 1)` of converters 1 and 3,
  `flashprog.py` refusing J10.27, `of_memcheck` over 2 kbyte and a first program for silicon, `of_bringup`. The
  reset helper, the calibration, `of_memcheck` and `of_bringup` passed on 17m's routed netlist at unit delay; the
  tool's refusal passed its self-test; the OpenOCD procedure was run only against a stand-in.
- The mismatch analysis of the first peripheral's converters and the analog board rules simulated as a design:
  "Gaps closed" above; the rules they corrected: item 9.
- The chip-level proof of the contingency fix ("Open", first item), on a copy: only the four low-threshold p-FET
  cells differ from 17m (n-well added, a sliver of low-threshold implant removed); the shuttle's rule 1 then shows
  no marker (17m: 78 flat, 12 hierarchical); DRC rule counts identical to 17m's; the macro check passes. The whole
  sign-off chain then passed on it with every result identical to 17m's: LVS at transistor level and with the macros
  as black boxes (MATCH; the stamped digest identical), the 88 tie groups, the DRC counts, the fill and its density
  table, no fill under a fill block; the shuttle's other created-layer rules, emulated on it, give 0; the project
  files differ only in the GDS. It has not been submitted, and the shuttle's precheck on it (about 3.5 hours) has
  not been run.

## Open

- **The shuttle's "special created layers" rule 1 (the n-well / low-threshold-implant check): waived by the
  shuttle's reviewer on 11 Dec.** It shows 12 hierarchical (78 flat) markers on 17m, every one an n-well edge lying
  exactly on a low-threshold-implant edge in the p-FETs of the sampling switches (all three macro kinds). The
  high-voltage implant check must still pass: we draw no `hvntm`, so 0 markers are expected there. The prepared fix
  (the n-well grown in four p-FET cells, a small notch in one) is kept, not needed.
- **The high-voltage implant** of the thick-oxide n-FETs (drawn without `hvntm`): the foundry's public tables say
  it is generated at mask making ("The last round's reviews", below); the operator's answer is the formal
  confirmation.
- **The precheck's LVS takes the six converter macros and the four memory blocks as abstracts.** Our LVS compares the
  macros at transistor level (MATCH) and the memory block was compared at block level (MATCH); whether to say so in
  the submission notes or rerun the precheck's LVS with the netlists is to be decided.
- **Not simulated:** with delays, the RTC tick crossings and the watchdog (with delays the debug port at both
  corners, the host-link upload, the interrupts (slow corner), UART2 receive (fast corner) and the data-memory
  check at both corners have passed: "Runs made during the review", above); ESD at the analog pads (estimated from a reduced simulation in
  the ninth round: a bare chip about human-body class 1A to 1B for pads 12, 13, 16, 17, 14 and 15, not measured;
  this item first said that a 2 kV discharge was marginal); digital noise
  reaching the converters (estimated at 0.15-0.35 LSB; corrected by a first simulation in the ninth round:
  "Corrections from the ninth round", item 16); the converters' linearity and calibration at chip level at
  corners with real pads and supplies; whether a real FTDI adapter restarts the host link after the chip stops its
  clock. Nothing has run on an FPGA or on silicon.
- The last round's reviews:
  - **The high-voltage implant (hvntm) of the thick-oxide n-FETs:** no reason to resubmit; leave the layout as it
    is. SkyWater's own documentation marks the HVNTM mask as created by CAD from the drawn layers for the 5 V /
    10.5 V n-FET (a drawn hvntm is only OR-ed with it), and the open PDK's own pad and RF n-FET cells draw none
    (round 5's review, from the foundry's public tables and the PDK's layouts; confidence high). The operator's
    answer ("Open", above) remains the formal confirmation.
  - **Published failures of other chips on this process, held against 17m:** none found that is both present in 17m
    and unchecked. One board rule follows, about the frame's 1.8 V (`vccd`, QFN 18) and the 3.3 V supply, because
    nothing on the die enforces the pads' condition that their low-voltage controls be valid: `BOARD.md` S12 (S7
    covers `vccd1` only). The pad cell's transistor netlist was then simulated with the frame's ties: when the
    power-on reset holds the pads disabled while 3.3 V rises, an analog pad stays high-impedance with 1.8 V absent,
    late, removed or sagging (leakage of nanoamperes); only a 3.3 V interruption that the power-on reset misses
    while 1.8 V is off leaves the pad's latches undefined (simulated: high impedance, a pull-up to 3.3 V or a
    strong drive, by a pre-bias either way). The power-on reset's own circuit, simulated from the frame's public
    schematic netlist, fires again after any drop of 3.3 V to 0.5 V or below, however short, and never after a sag
    that stays at 1.0 V or above; its release delay spreads from 58 us to about 0.4 s over the corners (15 ms is the
    nominal figure). That is the cell in the frame (the frame layout the shuttle returned for the first submission
    holds it, device for device; 17m goes into the same frame, inferred). Simulated once more, the pad and the reset in
    separate decks (the pad's with the reset taken as not firing): the pad's latches keep "driver off" through sags
    of 3.3 V down to 0.8 V with 1.8 V off and can be lost only at about 0.5-0.6 V, a depth at which the reset fires
    again (it re-arms between a 0.8 V and a 1.0 V bottom): in the model no sag both escapes the reset and upsets a
    latch at tt 27 C and ff 100 C. At the slow-cold corner (ss -40 C) the margin is nearly gone: the latches are lost
    at a 0.8 V sag under the largest imbalance assumed, where the reset fires again for sags of 1 ms or longer but
    not for 10 us (0 to 0.25 V between the two bands: not resolved by the models); both supplies sagging together
    stays safe there too. (Superseded in the ninth round: at a tight simulator tolerance and without an added
    imbalance no latch is lost there, nor in any sag the reset misses at the corners run: "The ninth round", the
    third pad check.) So: never leave the 1.8 V off while 3.3 V is on. The rule: both supplies on and off
    together; after
    any dip of 3.3 V, both off until 3.3 V is below 0.5 V (this also resets the processor, which a shallow sag does
    not); the RESET pad never reaches the pads.
  - **The clock's high phase after the pad** (the tightest set-up check at 10 MHz is a half-cycle one): the pad's
    input buffer, simulated at three corners with source edges of 1-5 ns and a source duty of 45-55 %, makes the
    high phase 0.06-0.30 ns LONGER than the source's (worst 45.06 ns from a 45 % oscillator; no double switching):
    the margin stands (+15.9 ns at the slow corner's 1.60 V).
  - **Hold under unequal supply on the clock branches, checked a second time** (own scripts, both rail runs): no
    reason to resubmit. Every register hold check keeps at least +0.156 ns with every pessimism stacked (+0.278 ns
    in the central estimate). The thin spot is the 8 reset-synchroniser removal checks: +0.20 ns in the central
    estimate, -0.08 ns only with every pessimism stacked at the assumed activity; harmless by design, because seven
    more synchroniser stages follow.
  - **Every device of the three converter macros against SkyWater's table of the layers a designer must draw:** no
    reason to resubmit. No device kind lacks a layer the table marks as drawn by design, and none of the layers it
    marks as created by CAD only (hvtp, ncm, hvntm) is drawn. Two drawn layers the table does not list for their
    devices (the contact of `sar_macro_zg4`'s clamp diodes, layers under the MIM capacitors) change no mask in a way
    that matters (round 5's review).

## The ninth round (11 Dec, after the submission)

The reviews below (where two or more reviews checked one question they share an entry) and the coordinator's runs, after the layout had gone to the shuttle. Each entry says what was
checked, by what kind of evidence, the result and what remains. None found a reason to resubmit; nothing changed in
the layout. The rules they changed are marked "11 Dec" in `BOARD.md`.

- **A board designed from the rules alone** (on paper: a bring-up set-up and a battery sensor node, from `BOARD.md`
  only). The zero switch's waits were too short (computed on the rules' own network: 10 ms at the bias calibrates
  at 1.20 V, or 0.96 V without the divider's 1 uF; 0.3 s gives 1.297-1.300 V): now 0.3 s at the bias and 80 ms
  after the throw back. Also found: no supply-current figure for the chip exists (`BOARD.md` section 5, item 11); no
  package pin table (added); S12's "dip" had no level (now defined in S12).
- **The first day's software** (gate level on 17m's routed netlist, unit delay). Three helper faults fixed, each
  tested against its old behaviour as a control. Two new programs: `of_firstday` (the first-day sequence as one
  program: passes with the inputs held equal; with sine inputs the calibration reaches an end stop and the program
  reports a failure, as a negative control must) and `of_memfull` (every word and byte lane of the five memories, the
  instruction memory included: passes; one fault forced in each block is caught at its word).
- **The debug procedures in the real debug tool** (OpenOCD 0.12.0 built for the review, driving 17m's routed netlist
  at unit delay). Connect, halt, registers, memory in every region, single step, hardware and software breakpoints, a
  watchpoint, a lockup seen and cleared, reset halt and reset run, the memory screen with a stuck-bit control caught,
  the converter reset and conversions: all work. Found and fixed in the procedure file: the ROM-free start only
  halted the processor, and on a chip whose data memory is dead a program started that way stays in the fault
  handler and locks up at its first fault (simulated). Hardware breakpoints work only below 0x20000000.
- **A check suite for the shuttle's returned integrated layout** (a tool, dry-run on the first submission's returned
  package). Our wrapper inside their file shows no geometric difference from the file we submitted on all 60 layers
  (a control with one added box is caught); their fill lies under none of our fill blocks and breaks no spacing rule
  against our shapes; their density figures reproduce; all 913 of our pin shapes touch frame metal; each analog pin
  reaches one pad cell through the 150 ohm terminal; they add only marker layers in our area. Their flow renames
  our cell hierarchy, so the suite compares flat geometry. Ready for 17m's package (about 15 minutes); it does not
  extract timing with their fill.
- **The second check of the round's patches.** Twelve corrections before commit, among them the revision-A jumper's
  reason and `of_firstday`'s waits and calibration settings brought in line with `BOARD.md`; 44 programs rebuilt
  before and after, byte-identical where unchanged; the final `of_firstday` passes at gate level; no input of the
  build changed (the build's state check against the built commit).
- **The corners left out** (circuit simulation of the frame's reset cell and pad). At `sf` -40 C (fast NMOS) the
  reset misses every 1 ms sag of 3.3 V that stays at 0.65 V or above (superseded in part by the third pad check,
  below: at a tight tolerance it misses 0.70 V and fires at 0.65 V). Its first estimate of a window in which a
  pad's latch is lost with 1.8 V off was narrowed by the second check (below). The reset's release against the
  3.3 V ramp: 2.855 V or above for a 10 ms ramp at every corner run, 2.02 V for a 100 ms ramp (ff 100 C) (`BOARD.md`
  S12). Two gaps in the chip-level mixed-signal bench were closed for the corner runs: the converters' supply value
  and the connect rules' supply per corner.
- **The thin-switch converters 0 and 2, and the second check of their envelope.** They may be used inside an
  envelope (`BOARD.md` U1) as a second reading of the same pins as converters 1 and 3; the bootstrap device's oxide
  voltage is about 0.98 x the pin + 0.96 x `vccd2` (simulated, four corners, four supplies). The second check
  corrected the first in eleven places, chiefly: the power-law exponent 40 is the optimistic end here, because the
  stress lies above the assumed ten-year limit, so the rates were cut (both pins at or below 0.90 V: 1,000 readings a
  second, was any rate; a pin up to 1.8 V: one a minute, was one in 10 s), and the board's regulator may reach
  1.86 V. On a 2.2 V oxide limit every row holds beyond 20 years; only a soak on sacrificed chips can show whether
  the limit is lower (`BOARD.md` step 14). Committed after the second check.
- **Electromigration on the signal and clock nets** (never checked before). All
  64,445 routed nets at 125 C, the clock at its 20 MHz constraint, activity 0.2: the worst reaches 31 % of its DC
  limit (16 % at the board's 10 MHz with measured toggle rates), the RMS at most 25 %, no net above 50 % of either.
  Every signal and clock net uses single-cut vias and minimum-width wires; no source gives a via RMS limit, and
  against the per-cut DC limit as a stand-in 421 nets exceed it (worst 2.9 times; 174 nets, worst 2.1 times, at the board's 10 MHz): judged not a wear-out risk for
  symmetric currents. No routed clock net has more than 80 sinks. For the next build: `TODO.md`.
- **The frame's nets in the shuttle's integrated layout of the first submission** (connectivity extraction of the
  frame only). No metal joint between any two of the 14 supplies (they meet only through clamps and back-to-back
  diodes); the 63 bond pads in the QFN-64 order, with every supply's package pin; each of our 913 pins on the right
  port of the right pad; each analog pin reaches its pad only through 2 x 75 ohm, with no bond pad on its net. The
  analog pads 10-17 sit on the `vdda1` / `vssa1` segment (QFN 40, 47 / 38, 52), pads 22 and 23 on `vdda2` / `vssa2`
  (QFN 9 / 1). The record's "clamp reference only" was wrong (Corrections, item 1, above). Ready for 17m's package
  (about 14 minutes).
- **The capacitance of the shuttle's real fill, and hold with it net by net:** the paragraph below this list.
- **The pad-latch window, second check** (superseded by the third check, below: the losses it found came from the
  simulator's default minimum conductance). Without the first check's push current and with the PDK's mismatch
  models and at a tighter simulator tolerance (reltol 1e-4), the window at `sf` -40 C narrows to long sags: a 100 ms
  sag to 0.70 V lost the output enable in 1 of 15 samples; 1 ms sags to 0.75 V and every 10 us sag kept it; a pin is driven only if three latch groups go wrong
  together (estimated 0.3-4 % a pad). Looked up: the pad library's guide requires hold before the 1.8 V supply is
  removed, and the frame's data sheet warns that pads may drive with 1.8 V off; S12 now rests on that requirement.
  Every other pad deck of the review's rounds 5 to 9 ran at reltol 1e-3.
- **The committed rescue procedures with the board's flash model** (the real debug tool at the procedure file's
  1 MHz). Starting a program from the flash works on a healthy chip and with the data memory forced dead (the ROM
  itself then ends in its fault handler); the ROM-free start runs the interrupt-driven logging program on the
  forced-dead chip. At a 4 MHz probe clock, with a bit-banging probe, a read of the flash window can return 0 with
  no error: fixed in the procedure file and committed after its second check (below). The unknown values seen in
  that bench were the bench's own: word 0 of the data memory, which has no reset and which that bench never set,
  is the ROM's host-link skip word; not a chip finding (on silicon the ROM compares it with a 32-bit key). On the
  corrected bench the software README's route "load a program without a flash" passed in the real debug tool at
  1 MHz on a healthy chip; a program wholly in an expansion RAM was started only as a 24-byte stand-in.
- **The field logging program** (gate level on 17m's routed netlist). The shipped program has two faults, both
  reproduced and both gone with a patch in the same runs: started after a test that left the RTC prescaler changed
  (as after a warm reset), every converter, 0 and 2 included, converted before the program's own settings and
  samples were dropped; and when a converter stops answering, the program falls silent for ever. Fixed and
  committed after its second check (below). From the same fault model: while a conversion times out, the enabled
  converters convert back to back for 8.6 ms at each poll (`BOARD.md` U1).
- **The second check of the logging program's and the probe procedures' patches** (gate level on 17m's routed
  netlist, unit delay; the procedure file in the real debug tool on the netlist and in the tool's own script
  interpreter). 27 corrections before commit (15 and 12). New, simulated: after a warm, watchdog or debugger reset
  that finds `rtc_prescale` lowered by the program before (it is reset by power-on only), polling, on at every
  reset, converts on all four converters, 0 and 2 included, while the boot ROM runs: 16 triggers, 32 conversions of
  each, until the FIFO is full, before any program can write 0x11C (`BOARD.md` T5 and U1). And a fault the first
  probe patch had introduced (a failed read inside the flash start left the probe's access setting slowed for the
  rest of the session): fixed, and checked in both.
- **The seam between the logic and the converters with the logic's delays** (the review finished after this
  entry was first written; its findings close the entry). Two gate-level runs of 10 Dec with the routed netlist's delays at both corners had converted on all six
  converters (the macros as behavioural models) with a glitch monitor on their controls, and passed: no runt, no
  control change while a comparator decided, no glitch (read from the runs' summaries). Not yet with delays: a
  calibration, the second peripheral's zero and lift, `adc_samplediv` 4, and any run with the transistor-level
  macros.
  Its findings: by construction every control the logic drives into a macro is launched by the one edge on which
  the comparator starts its reset, and the decision is read half a converter clock later (about 400 ns on the board
  at `adc_clkdiv` 4). Static timing at the seam: the 170 control pins keep 8.1-12.2 ns of slack against their
  15 ns budget. The order "controls change after the comparator's clock falls" is held by delay only (at least
  0.70 ns fast and 2.37 ns slow in the delay runs), not by a constraint (`TODO.md`). Crosstalk at the macro pins:
  98 glitches within the tool's default threshold, the worst 754 mV on a trim line; the review's "an occasional
  one-trim-step error" was corrected by the crosstalk review (below). At unit delay with a 50 ns clock the
  first-day program and four divider pairs pass on all six converters. The long runs with delays (changed 11 Dec,
  later): the first-day program (calibrations of converters 1 and 3 and of the second peripheral's two) passed at
  the slow corner by every criterion; at the fast corner the program passed (its 16 result lines equal the
  unit-delay reference, 0 timing violations) but the glitch monitor counted two data glitches on one trim line, so
  the run fails by its criterion S3 (the coordinator's runs and "The trim-line pulse at a calibration's start",
  below). The divider program's runs at both corners are running.
- **The audit of the round.** Every coordinator pass line and most reviewers' claims re-checked against their
  files; 25 load-bearing assumptions looked up (17 confirmed; 2 refuted as applied, the corner letters and
  "exponent 40 is conservative"; 6 not checked). Found: the `sar_macro` README's wear sentence rested on the
  exponent 40 (corrected); the corner letters, measured on single devices (`BOARD.md`, "Corner names"); the
  regulator's 1.74-1.86 V is a 25 C figure; U1's "a chip with no program stops" holds only with every converter
  healthy; the chip-level "corner" mixed-signal runs corner the analog side only.
- **ESD and latch-up at the analog pins** (never looked at before; the pad's transistor netlist, reduced models).
  Every stress pair has a discharge path through the frame's devices, and no macro gate is on a pad. On pads 10,
  11, 22 and 23 our macro's input diode, not the pad, takes a positive overdrive (5-8 mA simulated, 12 mA for an ideal
  diode; no closed guard ring; on pads 22 and 23 about 18 um from logic): A9's 10 kohm is the latch-up rule there. A bare chip is
  estimated at human-body class 1A to 1B for pads 12-17 (low confidence; not measured), the reference pins the most
  exposed; a field cable needs a surge clamp at the connector. A 2 kV discharge onto `vccd2` peaks at 2.5 V
  (simulated). CDM was not quantified, and the PDK's latch-up rules were never run on the macros. Rules: `BOARD.md`
  A1, A2, A3, A9, S12 and "Handling the analog pins".
- **The chip's supply current, and its second check** (never estimated before: the PDK's liberty energies and
  leakage, the power tool with recorded activity, SPICE of the macro and the pad). The second check corrected the
  first: the memory blocks' clock wiring (22.9 pF a block, a lower bound) had been left out, so the four blocks draw
  about 6.0 mA at 10 MHz and `vccd1` is about 8.6-9.2 mA in every running state (estimated; `BOARD.md`, "Supply
  current"); the bring-up window is 7-11.5 mA. The supply-drop rerun with the corrected charge: the coordinator's
  runs, below. Committed after the second check.
- **The memory blocks' input hold with the shuttle's fill inside them, and its second check** (the block's released
  gate netlist and parasitics with each net's capacitance scaled by the fill measured inside these blocks; the second
  check pin by pin across the block boundary): no reason to resubmit; the paragraph after "The shuttle's fill and
  the record's timing", below.
- **The pad-latch window, third check** (the pad and the frame's reset simulated together, at a tight simulator
  tolerance: reltol 1e-4 with abstol and gmin 1e-13). No sag that the reset misses loses a latch in the model: at
  `sf` -40 C nominal devices hold at every depth (the reset re-arms at 0.70 V for 1 ms sags, not 0.65 V); 30
  mismatch samples hold through a 100 ms sag to 0.70 V, and the second check's losses (1 of 15, 7 of 15) return when
  only gmin is put back to its default 1e-12 S (a simulator artefact); at `ss` -40 C 10 us sags to 0.85-0.75 V escape
  the reset with every latch held. 1.8 V falling to 0 V with 3.3 V steady leaves every latch at its full state; a
  floating 1.8 V rail stays within microvolts of 0 V, and a late 1.8 V rewrites the latches to their tied state. The
  reset's release against the ramp is unchanged at the tight tolerance. Looked up (twice): the pad library's guide
  says that no supply will be grounded while another is active and that floating one is OK, and it asks for the
  hold mode before the 1.8 V is removed, which the frame ties off. `BOARD.md` S12 now rests on the library's
  documented use, with each simulated number's tolerance; supervisor levels proposed. Not run: the Monte Carlo at
  a still lower gmin, the 1 ms Monte Carlo at the tight tolerance, a second simulator.
- **Crosstalk at the converter macros' pins** (the tool's noise analysis with timing windows on the sign-off
  database; the comparator's schematic in ngspice with estimated wiring; a first estimate). It corrects the seam
  review's crosstalk item: the worst glitch (754 mV) is a dip on a trim bit that is high, whose switch stays on; the
  threshold moves by at most 0.02 mV (0.08 mV on the largest trim bit). The real sensitivity is a low trim bit lifted within about -0.5 to +1.5 ns of
  the comparator's clock edge: the comparator's own clock lifts some at every decision (0.03-0.07 LSB, systematic,
  taken out by the calibration) and the debug-clock nets by up to 206 mV while a probe clocks the debug port (0.17 LSB
  when aligned): `BOARD.md` C6. On the board's 10 MHz clock nothing outside the converters switches within 24 ns of a
  decision; at 20 MHz the latest logic would (`BOARD.md` T1). With the shuttle's fill the chip-wide glitch
  violations go from 133 to 119-132, and no clock, reset, set or latch pin is a victim. Sign-off timing does include
  crosstalk delta delay (hold increments up to -0.148 ns), against a comment in the sign-off scripts (`TODO.md`).
  Not simulated: the extracted macro with a glitch source; the first peripheral's comparator.
- **The public bug history of every borrowed part** (51 known issues across 16 parts, each tested against 17m's
  netlist and flow): none both applies to 17m and is uncovered at a level that threatens a function. The PDK's
  reported issue that the hold-fix delay cells' library timing is optimistic does not reproduce on our version
  (cells extracted from the PDK's own layouts: 0.96-1.08 times their library delay, slower where they differ: safe
  for hold). A second reported issue does (a loaded `clkbuf_16` 13-25 % slower in the library than extracted, the
  clock gate only 3-8 %: up to about 50 ps of skew error), bounded by the coordinator's run (below). Rule F9's
  wording corrected. The hold margin against published practice: 17m signs off at 0.25 ns / 5 % (the open flow's
  defaults) and repairs to 0.30 ns; projects on this shuttle raised theirs to 0.25-0.7 ns after hold failures.
- **Latch-up, and its second check** (never checked by any deck on this chip; estimates).
  `sar_macro_zg4`'s p+ input diodes on pads 10, 11, 22 and 23 have no closed guard ring; by the PDK's vertical-PNP
  model, used beyond the current up to which it is characterised, 67-88 % of an overdrive current goes into the
  shared substrate, not into `vccd2`, entering 19-22 um from the core's diffusions at both macros. With A9's 10 kohm
  latch-up is implausible at every pin; without it, or in a 100 mA pin test, the first estimate could not rule it
  out (no substrate model). No latch-up rule ran anywhere: the sign-off deck and the
  shuttle's decks have none, and the precheck's optional Magic check was skipped; Magic's full check, run on the
  macros, gives 504 tap-distance markers in each of `sar_macro` and `sar_macro_hv` (decap strips 15-20 um from a
  p-tap, far from the pins); `sar_macro_zg4` has no such marker. The core's taps: every point of a cell within 6.9 um of one.
  Rules: `BOARD.md` A9 (the latch-up protection on those pins), S1 (never `vccd2` off with `vccd1` on).
  The second check (the layout measured again; a three-dimensional resistor model of the substrate): the first
  estimate left out a contacted p-tap strip 3 um wide on the converters' ground along the macro's whole core-facing
  edge, 3.6 um from the diode, which with the rings of the n+ input diodes takes about 90 % of the injected hole
  current; the rise under the nearest logic is then about 5 mV per mA (2-16 mV over the model's variants, nearly
  independent of the unknown bulk resistivity), so about 100 mA would be needed to lift it 0.5 V, against 6-11 mA in
  the fault and pin-test cases: the hole path is not expected to trigger the logic. Open: the electron injection from
  the diode's own n-well once that well is pulled toward ground (`vccd2` held at 0 V with `vccd1` on, or a large pin
  current), not modelled; the PDK's PNP model is characterised only up to about 0.2 mA for this diode. So A9's 10 kohm
  stays, with narrower wording; S1 gains "never `vccd2` at 0 V while `vccd1` is on, one bench channel for both"; A1
  gains the rule for a sensor line that can be shorted to 12 V or 24 V (its clamp pumps the shared 1.8 V rail).
- **What the reference system's own community has published** (its code hosting's history and project pages): no
  bring-up report, errata or measured result of the reference's silicon was found. Since the reference's taped-out
  version its system RTL changed by +1,392 / -367 lines in 12 files: only the host-link master and the debug monitor
  in 17m are byte-identical to what was taped out. Found: an interrupted upload over the host link leaves the
  monitor deaf until the owed bytes arrive or RESET is pressed (the reference's maintainers met it on their bench
  and added an optional time-out after our version); the monitor's input rules were in no document; the FT232H's
  regulator erratum. All in `BOARD.md` section 2 ("The debug monitor's input rules") and F12.
- **Noise from the logic into the converters through the substrate and the supplies** (never analysed before; a
  first estimate). The extracted `sar_macro_hv` on the board bench with its ground shifted by 50 mV exactly at every
  comparator edge: the comparison moves by at most 1.5 mV (0.11 LSB) at the ends of the scale and 0.24 mV at a zero
  input, because the on-die reference follows the local ground (48.7 of the 50 mV); 20 mV of ringing at the
  package's 25 MHz: at most 3.2 mV; no code changed in nine runs. The error acts as a gain error, the same at every
  decision: expected 0.01-0.1 % of gain and under 0.03 LSB of offset. No macro has a deep n-well; all six share the
  p-substrate. Asleep against busy and the on-chip zero are almost blind to this mechanism (the error vanishes at
  mid-scale); the test that shows it compares code transitions near both ends of the scale at 10 MHz with dividers
  4 / 8 against 5 MHz with 2 / 4. Board rule: one ground plane (`BOARD.md` S13, estimated). Not simulated: the other
  two macro kinds; no substrate extraction exists for this PDK in our flow.
- **The supply drop at the board's clock** (the power tool's dynamic analysis rerun on the routed layout at a 100 ns
  period with the full charge, 0.90 nC a cycle; the package model driven by its current). Every dynamic run before
  it had used a 20 ns period, five times the board's rate, and the runs at the recorded activity carried the logic at
  68 % of its charge. At 10 MHz: worst instance 80.9 mV (a memory block; 79.3 mV at standard cells), `vccd1` at least
  1.741 V, `vssd1` bounce 34.4 mV, no instance over 90 mV; about 1.63-1.65 V at the worst cell with the package, about
  1.60 V for under a nanosecond with a resonant 8-9 nH loop. The memory pins' hold loses 0.02-0.04 ns to this droop
  (the blocks' drop exceeds their launching registers' by 0-16 mV). Estimates (vectorless with recorded activity, a
  lumped package model); item 1 above, `BOARD.md` T1 and "Supply current".
- **The audit of the round's second half** (the later reports' claims and the coordinator's statements against
  their files): found the corrected-charge supply-drop run logged as "0 violations" (the coordinator's runs, below)
  and the committed S12 text reversed by the third pad check; listed the committed sentences that later reports make
  wrong (among corrections 10-23); confirmed in the RTL that the flash read block sends the byte that ends a quad
  continuous-read mode (F9). Its own estimate of the lowest supply at the corrected charge (about 1.57 V) was
  overtaken by the run at the board's clock (above).
- **The capacitance of the shuttle's fill by a second route, and hold re-timed with it** (one reviewer; not checked
  a second time). The open PDK's own fill generator, run as its script runs it, matches the shuttle's real fill in
  kind on four windows of the first submission's returned layout, at 88-93 % of its density (it leaves out squares
  that would cross its window): MEASURED; the shuttle's knowledge base says only that the shuttle fills the whole
  chip at integration, not with which tool. Its fill was put on 17m in seven
  windows (one of them in a memory channel) and within 15 um of every segment of the two clock trunks' first two
  levels and of the four memory blocks' clock nets, extracted as floating fill with the sign-off-class extractor
  (the integrated Quantus of the record's second extraction, which without fill reproduces that extraction's hold
  and set-up exactly) and re-timed. MEASURED with the generated fill: clock level 1 x1.33 / x1.30, level 2 x1.06 / x1.08, the memory clock
  nets x1.35 / 1.17 / 1.26 / 1.61; in the cold view the memory pins lose 0.057 ns of hold (0.085 ns had been
  charged for this term), the inputs from the pads 0.056 ns (0.144 ns slow-cold, with +0.43 ns left), the register
  classes 0.011-0.032 ns. Inside the memory block (its released layout with the generator's fill: met1 2.8 %, met2
  14.8 %, met3 36.4 %, met4 41.8 %, in line with the shuttle's real fill measured inside the blocks) the clock trunk
  is almost unexposed on met1 and partly exposed on met2: its factor is about 1.03-1.08, an ESTIMATE from the
  measured exposure and calculated increments, not a layout extraction (the earlier cases took 1.23 and 1.46). The
  memory-pin margins with these figures: the paragraph on the memory pins, below. The trunk's first two levels add
  0.056 ns of clock delay at the capture flops (cold), not the 0.29 ns once given (correction 25); levels 3-9 were
  not filled. On the one memory clock net that runs alone through open area three methods disagree (a field
  calculation x1.31, Magic on the same synthetic geometry x1.44-1.49, the extractor on the real net x1.61), so the
  review's earlier "Magic is about 2 x high" holds against the field calculation only (correction 24); the margins
  rest on the direct re-timing.
- **Which markers of the open rule tools on the macros and the memory block are the tools' own** (each foundry
  quantity measured by hand at the markers; the tools' artefacts and the lessons here). Thirteen of Magic's message
  classes on our macros are artefacts: deleting only the fill-block shapes that the macros draw at the shuttle's
  request (42-90 a macro) removes those 13 with every other count unchanged (Magic reads those layers
  as obstructions that erase the taps under them); another class is Magic reading the n+ diodes' substrate contacts
  as taps (all enclosed by 0.200 um or more), and three lie wholly on continuous metal. The legacy KLayout deck's
  markers are edge pairs at distance 0, fill-block shapes read as metal, an obsolete rule and rules coded wider than
  the foundry's text. Unresolved (LOW): `sar_macro_zg4`'s input-diode cell draws four 10 x 2 um
  well and substrate contacts on the diffusion layer where the foundry's layer definitions call for the tap layer;
  read as taps they pass every tap rule, no foundry rule was found that covers the choice, and no electrical effect
  is expected (that the two layers make the same mask is inferred, not checked). The memory block: Magic's full set
  on two clips holding 75 of its 107 cell types: every marker within 1 um of a clip's cut edge, none inside; the
  other 32 types and the whole block not run. Lessons for the chain (`TODO.md`): a Magic judge must strip the
  fill-block layers first, and the open KLayout deck's floating-metal check runs only with its back-end switch on.
- **The next-build tracker against the record** (its about 300 items): eleven items settled or overtaken but never
  written in (among them the trim registers at gate level, the RTC prescaler's floor, two antenna items whose
  figures on 17m are far inside the shuttle's yardstick, build 7's hold shortfall, the runs not yet made with
  delays, the supply figures, GPIO 7's "sign of life"): written in (`TODO.md`). The same staleness in `BOARD.md`
  section 5, item 10, and in the README's sentence that the flow's stripes are at most 24 um wide (the 60 um plate
  on the reference net under pad 15 is one): corrected. New as an item: `sar_macro`'s boosted n-wells (four a
  macro, eight on the chip), at up to about 3.7 V while sampling, with their thin-oxide p+ 0.18 um inside the well, the
  spacing for a 1.8 V well: no junction risk (the PDK's diode model breaks down at 16.8 V); the margin at the p+
  edge not simulated: LOW, no silicon change (`BOARD.md` U1).
- **The trim-line pulse at a calibration's start** (the seam's fast-corner delay run; a FIRST estimate, not checked
  a second time: the routed netlist's cone and its delay file, the gates at transistor level from the open cells,
  the comparator's schematic in ngspice). Each converter's trim outputs are combinational after their last
  registers (the calibration's value OR its mask): at a calibration's start, whenever the trim held its top bit (after
  any reset, and after a calibration that kept it), one input of the MSB trim gate falls while the other rises on the
  same edge, a two-input hazard that only a register removes; on the second
  peripheral's converter 0 a hold-fix delay cell on one path gives the 0.232 ns dip the run saw, reproduced exactly
  from the delay file. Both pulses were at the start of a calibration (the two calibrations of one trigger), each a
  dip of a high trim line in the comparator's reset, about 400 ns before the next decision in the bench: harmless
  (the next decision moved by less than 15 uV, simulated). What the simulator hid: the same node drives the low twin
  line, whose lift the simulator filtered (the pulse was shorter than the next gate's delay). At transistor level (one
  converter's gates swept) a lift starts to matter at a skew of about 0.22-0.25 ns at ff -40 C (0.33-0.36 ns tt,
  0.62-0.65 ns ss), and the six converters' skews at ff are 0.16-0.22 ns: possible on some dies at the fast corner. In `sar_macro_zg4` an off trim
  capacitor's plate floats; a lift ties it to ground again and moves the next decision by about 24 mV to more than
  30 mV (schematic simulation; no published source either way). On this chip that decision is the first of the 7
  votes on the MSB trim bit, so a calibration would end about one trim step (2.2-2.6 mV) off, only when that bit is
  marginal (estimated); nothing during conversions. The first peripheral's macros were not simulated for this. The criterion was right
  to fail the run and too strict as worded: an amended criterion and a structural check for the bench (`TODO.md`).
  Bring-up: `BOARD.md` C7, the plan's step 15.
- **The memory blocks' input race made to happen in simulation, and the second check of its test program** (a
  third method beside the two static checks): a test program that stores changing data on consecutive cycles
  catches the write-side race (with one block's internal clock forced 3 ns late it reports 513 wrong words while the
  other blocks pass; unit delay); a lost race shows as wrong data, never as an unknown value. The second check found
  that this first version could pass a chip that loses the race: with data alternating by word parity, a late
  output register that takes a word differing in any address bit but the lowest returns the same value; the last
  word of each burst never saw 0 -> 1 (the idle bus is 0); and a dead or racing expansion RAM would make it hang or
  overwrite its own code (read from the code). The corrected version writes every word with its own address and
  reads the block back in bursts, repeats the bursts shifted by four words, and tests the instruction memory only
  after both expansion RAMs pass: every word but the last then sees both directions at every bit, and every address
  bit changes both ways between back-to-back reads except the top one, which only rises. Its image (about 2.3
  kbyte) reaches into the instruction memory's upper block, so a chip whose upper block fails on reads cannot run
  it. At unit delay its controls behave as designed and it passes on all four blocks in its short form (the
  coordinator's runs, below). It is not yet in the tree. Two corrections: the existing march tests do catch the
  1 -> 0 direction (the
  data pins return to 0 after each write), and the fast-corner delay runs time the memory blocks at their release's
  minimum-wire delays, about 0.3 ns easier for this race than the sign-off's cold view. The delay sweep that measures
  the margin: the paragraph on the memory pins, below.
- **Two checks of these documents' changes** (each sentence against the report it cites, before commit).
- **The coordinator's runs:**
  - The full memory screen through the real debug tool (the shipped screen, all 9 kbyte, on the routed netlist):
    0 of 5 blocks bad; the control, one stuck bit forced in the data memory: that block bad (4 mismatches), 1 of 5.
  - The returned-layout suite end to end on the first submission's package (a dry run): every check passes except
    the density check, which fails with that build's own real counts, and the slot check (unassigned): as predicted.
  - Two chip-level mixed-signal runs of 17m with the analog side at corners, the macros extracted from the final
    GDS: ss -40 C with `vccd2` at 1.60 V and ff 125 C at 1.95 V, **the digital netlist at unit delay**. Both pass
    (18 printed codes checked, worst 0.02 LSB at the pads). They corner the analog side only. The two calibration
    runs at the same corners followed on the same lane: both pass (25 checks passed, 0 failed, 11 of 11 program
    lines each): all four corner runs pass.
  - The data-memory check with delays at both corners (the memory blocks as gate netlists with their own timing
    files; at the fast corner their release's minimum-wire delays, about 0.3 ns easier for the memory pins' hold race
    than the sign-off's cold view; without fill): PASS ("Runs made during the review").
  - The supply drop rerun with the memory blocks' corrected clock charge (0.60 nC a cycle, recorded activity), at
    the 20 ns analysis period of every earlier run: `vccd1` at least 1.696 V; the worst instance, drop and bounce
    together, 143.0 mV, a memory block (114.1 mV at 0.46 nC); the worst clock cell 137.7 mV. First logged as "0
    violations", which was the ground net's line: on `vccd1` 310,157 grid nodes (not instances) were under the
    analysis's 1.71 V. Superseded by the run at the board's clock ("The supply drop at the board's clock", above).
  - The bounding hold case for the clock-buffer mismatch (the delay cells derated to 0.80 early and `clkbuf_16` to
    0.85): no hold check fails in any of the five hold views; worst +0.127 ns (cold) and +0.108 ns (typical: the
    reset synchronisers' removal check); no end point under +0.1 ns.
  - The seam with the logic's delays, the first-day program (calibrations of converters 1 and 3 and of the second
    peripheral's two; about 26 ms simulated a run): slow corner PASS by every criterion, 0 data glitches; fast
    corner: the program passed (its 16 result lines equal the unit-delay reference), 0 timing violations, every
    control change 0.70 ns or more after a comparator-clock fall and 198 ns or more before the next rise, but the
    glitch monitor counted 2 data glitches on the second peripheral's converter 0's trim bus: FAIL by criterion S3
    ("The trim-line pulse at a calibration's start", above). The divider program at both corners: running.
  - The memory-race delay sweep (the race test's first version; fast corner; the memory blocks as gate netlists
    with their release's minimum-wire delays; each step makes the blocks' internal clock that much later): step
    +0 ns passed (the paragraph on the memory pins, below); steps +1.0 and +1.5 ns running.
  - The race test's corrected version at unit delay: with the upper instruction block's worst slice's write clocks
    forced 3 ns late it reports that block as failing, at a word of that slice that read all ones for all zeros,
    and ends with a failure line (the control's criterion met; the runner's verdict reads FAIL because the program
    fails by design); with an expansion RAM's data delayed 3 ns inside the block instead it reports that block
    passed and ends with its pass line; its short form on all four blocks: runner PASS with the five pass lines; its
    full form: the first run stopped at the run's own simulated-time limit (30 ms) after three of the four blocks
    had passed, before the upper instruction block (a limit of the run, not a failure); rerun with a longer limit:
    running.

**The shuttle's fill and the record's timing.** MEASURED on the shuttle's integrated layout of the first
submission (the layout, not silicon: an extraction of 37 windows of 60 x 60 um with and without their fill, each
fill piece left floating): the fill adds 5-10 % to
the wire capacitance in the dense routed core (worst single net 45 %), 13 % where the routing is less dense,
23-32 % in the memory channels (worst net 76 %), 7-10 % inside the memory blocks and 19-47 % in sparse areas (worst
net 84 %). Scaled into 17m's sign-off database as blanket factors (the first reviewer): cold
hold +0.266 ns without fill (this run's hold figure; the +0.164 ns signed off for the 8 reset synchronisers'
removal checks is a different check), +0.252 ns at the core's average factors, +0.187 ns at the less dense area's, +0.096 ns at +10 % on every net
and -0.198 ns (18 end points) only at 1.45 on every net (a bound, not a prediction); the pins over the
slow-cold transition limit rise from 21 to 633-2,100 (worst 1.10-1.17 times the limit; 743, worst 1.21 times, with
the second reviewer's per-net factors, below); the flash round trip from 39.1 to 39.6-40.3 ns (40.7 ns per net),
against the board's 100 ns clock. Set-up against the 50 ns constraint goes slightly negative,
which does not matter at the board's 10 MHz. Their fill also goes inside the memory blocks (+7-10 % on the blocks'
internal wires), which the blocks' timing models do not include. **PREDICTED for 17m net by net** (a second
reviewer: each net's factor fitted on the measured windows from its own routing density in 17m's layout, the scaled
extraction read back into the sign-off database, which without scaling reproduces the record's hold in all 12 hold
views to the picosecond; the sign-off's 5 % derate and the 0.25 ns hold uncertainty included): no hold check fails
in any of the 12 hold views with every net at its median factor (worst +0.119 ns, an asynchronous pad input, cold)
or at its upper factor (worst +0.036 ns, the same kind). Between registers of the system clock hold keeps at least
+0.27 ns (median factors) and +0.20 ns in an adversarial case (each path's capture-only clock branch at its upper
factor, the rest unscaled). The fill's effect sits on the system clock's trunk, which runs from pad 38 through the
sparse part of the user area (with every clock net at its upper factor the clock arrives 0.35 ns later; the
"about 0.29 ns of it on the trunk" first given here was a median that included a cycle slip: with the real fill the
trunk's first two levels add about 0.06 ns cold, correction 25): it cancels between registers of that clock and
shows only where the launch does not
come through the same trunk. There, in the adversarial case or with a further 10 % derate, 26 end points reach zero
(worst -0.081 ns, slow-cold): 10 pad inputs, asynchronous signals into two-flop synchronisers or static straps (the
host link's mode strap, TEST, port and header pins), and 16 on the debug-clock crossing, which the constraints time
as a two-cycle path between two independent sources (the probe's clock and the oscillator) and which passed 870
debug transactions in delay simulation without fill with the probe's clock at every phase. None is a real hold
requirement. The inputs that are data to a clock the chip sends out keep at least +1.3 ns (the host link, an
adapter's output hold taken as 0) and +2.7 ns (the flash; about 100 ns by the read block's design) of real hold
margin. Scan capture (test mode only) keeps +0.038 ns in the adversarial case (S11: patterns at room temperature).
For the input checks blanket factors are not a bound in either direction (+0.119 ns at the median per-net factors
against +0.187 ns at the less dense area's blanket one). To check when the shuttle returns 17m's integrated layout:
the factors on 17m's own fill (the check suite, above). A second route (added 11 Dec, later; one reviewer, not
checked a second time: the PDK's own fill generator, validated on the first submission's returned layout, and the
sign-off-class extractor; the entry in the list above) re-timed 17m with the generated fill on the clock trunk's
first two levels, the memory clock nets and seven windows: the register classes lose 0.011-0.032 ns, the inputs
from the pads 0.056 ns and the memory pins 0.057 ns in the cold view (MEASURED); the adversarial register case is
about +0.26 ns, against +0.20 ns above (an ESTIMATE: the core's leaves measured 1.000-1.015 with the generated fill in
the dense windows, against the 1.16 upper factor used above). Clock levels 3-9 were not filled.

**The memory blocks' input pins with the fill inside the blocks** (added 11 Dec). Hold with the fill is closed
between registers (above); the memory blocks' input pins were checked separately, twice (the block's released gate
netlist and parasitics, each net's capacitance scaled by the fill factors measured inside these blocks on the first
submission's integrated layout; the second check pin by pin across the block boundary, reproducing the flow's
per-pin memory report exactly; the figures below are the second check's). No register-to-register hold path inside a
block can fail: every tight check starts at an input pin. At the worst pins (one expansion RAM's data-in bit 31 and
the low instruction block's address bit 0, ff -40 C 1.95 V) the physical hold margin, without the sign-off's 0.5 ns
memory-pin allowance, is +0.60 ns with the realistic fill, +0.43 ns with the pessimistic fill and +0.35 ns with the
pessimistic fill and the chip's memory clock branch slowed alone; with 5 % on-chip variation inside the block as
well, +0.44 / +0.27 / +0.19 ns. It reaches zero only with four pessimisms stacked (the block's max-wire corner, the
pessimistic fill and 10 % variation both inside the block and on the chip side: -0.01 ns). Against the sign-off's
allowance the slack is +0.095 ns (realistic), -0.067 ns (pessimistic: 31 data and 6 address pins under 0) and
-0.152 ns (pessimistic with the clock branch slowed): in the pessimistic case the fill inside the blocks uses the
whole 0.5 ns, which was introduced on 19 Nov for a different cross-corner race, not sized for fill. The other
corners keep more (typical +0.87 ns after the allowance, realistic fill). The supply droop at the board's clock and full
charge costs 0.02-0.04 ns more (the blocks' drop exceeds their launching registers' by 0-16 mV): +0.40 ns with the
pessimistic fill, +0.15 to +0.16 ns with the pessimistic fill, the clock branch slowed and 5 % variation inside the
block, +0.08 to +0.12 ns with every droop pessimism stacked; zero only if the fill on the blocks' clock trunk adds
about 2.1-2.4 times the measured worst-percentile capacitance (estimates; the board cannot reach the corner's 1.95 V,
which moves every figure up). The march tests catch only the 1 -> 0 direction of this race (the data pins return to 0
after each write): the bring-up plan has a back-to-back alternating-data write test (step 11, cold and at the
highest logic supply in step 21). To measure when the shuttle returns 17m's integrated layout: the fill factors
inside the memory blocks on 17m's own fill. A third method: a test program that stores changing data on
consecutive cycles was shown to catch the race at unit delay (one block's internal clock forced 3 ns late: 513 wrong
words); the delay sweep that makes that clock later step by step at the fast corner (about an hour a step; read
against the minimum-wire block, about 0.3 ns easier than the cold view, so the first failing step is expected near
+1.0 to +1.2 ns) is running:
(added 11 Dec, later) the first step, +0 ns, passed; the sweep's file holds, in its own words:
`MEMRACE step +0 ns: PASS | program: mr xl ok ;mr xh ok ;mr il ok ;mr ih ok ;memrace ok ; | latch margin w240 b31: margin 3.327 ns;margin 3.550 ns; |       TIMING_JUDGE: 0 violations, 0 at asynchronous first stages, 0 elsewhere: PASS | sdf named in log 6 x | VERDICT sw_d0: PASS (the runner passed)`
(the monitor watches word 240, bit 31 of one expansion RAM). Steps +1.0 and +1.5 ns are running. Two limits: the
bench's fast corner times the blocks at their minimum-wire delays, about 0.31 ns easier for this race than the
sign-off's cold view, with no fill and no derate; and the swept program is the race test's first version, which the
second check corrected (above): the sweep's result stands for that version, and for the corrected test it would
have to be run again with it.

**The margins by case** (added 11 Dec, later; the one statement of them: the physical hold margin at the worst
memory pin, ff -40 C 1.95 V, without the sign-off's 0.5 ns allowance; the first four rows charge the chip-level fill
term at 0.085 ns and the fill inside the block at 0.17 ns (realistic) or 0.33 ns (pessimistic), 0.72 ns per unit of
the block's clock-trunk factor):

| Case | Margin | Kind | Source |
|---|---|---|---|
| Realistic fill inside the block (trunk x1.23) | +0.60 ns | timed, with fill factors measured on the first submission's real fill | the second check, above |
| Pessimistic fill inside the block (trunk x1.46) | +0.43 ns | the same | the same |
| The same, the chip's memory clock branch slowed alone and 5 % variation inside the block | +0.19 ns | the same | the same |
| The same with the supply droop at the board's clock and full charge, every droop pessimism stacked | +0.08 to +0.12 ns | estimate | above; correction 21 |
| The last row with the second route's fill: the chip-level term 0.057 ns (MEASURED with the generated fill; about 0.06 ns allowing for its 88-93 % density), the block's trunk x1.03-1.08 (ESTIMATED from its measured exposure to the generated fill, not a layout extraction), so 0.02-0.06 ns inside the block | about +0.37 to +0.45 ns | estimate | the second route (one reviewer, not checked a second time) |

The second route's own report gives about +0.34 to +0.42 ns for the last row: it starts from the audit's version of
the fourth row (+0.04 to +0.09 ns), which takes the larger droop of the supply analysis at the 20 ns period instead
of the board's clock; the droop is the only difference. Zero would need the block's trunk factor at about 1.5. The
delay sweep above measures the race directly and uses none of these factors.

**Corrections from the ninth round** (to the review's working record and to these documents):
1. "+10 % wire capacitance is a pessimistic bound for the shuttle's fill" (the working record) is wrong for long nets
   in sparse areas (above).
2. "21 pins over the slow-cold transition limit" is a count without fill: with the fill, 743 by the per-net factors
   (worst 1.21 times the limit; 633 to 2,100 with blanket factors).
3. The core supply pads' middle port is not "a clamp reference only": item 1 of "Corrections", above.
4. The first pad-window finding (a window of 0.65-0.85 V for 1 ms sags, rated medium) rested on an added push
   current; the second check narrowed it to long sags near 0.70 V, rare. The corner where a sag can both escape the
   reset and upset a latch is `sf` -40 C (fast NMOS); "The last round's reviews" (above) looked at ss -40 C.
5. The thin-switch lifetimes: the first envelope's "any rate" at 0.90 V and "beyond 15 years even on the
   pessimistic limit" held only for the exponent 40, the optimistic end here; corrected before commit, and the
   `sar_macro` README's "not within any realistic lifetime" now too.
6. "A ROM-free start runs a program on a chip with a dead data memory" ("Gaps closed") was shown with a bench
   sequence that reset the processor first; the procedure as then shipped only halted it. Corrected, and since run
   in the real debug tool on a chip whose data memory was forced dead.
7. The ESD estimate: a bare chip's thin-oxide pins are estimated below 1 kV human-body, not "2 kV marginal"; the
   reference pins are more exposed than `sar_macro`'s inputs, not as exposed.
8. The board's 1.8 V regulator is specified 1.74-1.86 V at 25 C only (about 0.01 V more over -40 to 85 C).
9. `BOARD.md` U1's "a chip with no program converts 16 times after a reset and stops" holds only with every
   converter healthy, and not after a warm reset that finds `rtc_prescale` lowered (32 conversions of each
   converter while the boot ROM runs): U1, T5.
10. The pad-latch window (item 4; "The last round's reviews"): the third check found no latch lost in any sag that
    the reset misses. "Can, rarely, upset a latch" (`BOARD.md` S12) and the counts 1 of 15 / 7 of 15 came from the
    simulator's default minimum conductance; the slow-cold "margin nearly gone" came from an added push current. At
    `sf` -40 C the reset re-arms at 0.70 V at the tight tolerance, not 0.65 V. The finding in three steps: the first
    check's window came from an added push current, the second check's losses from the default minimum conductance,
    the third check (0 of 30 mismatch samples lost; the losses return with that conductance alone) is what stands:
    no simulation of the pad's schematic netlist shows a latch lost in a sag the reset misses. The netlists carry no
    layout leakage, so this is no proof for silicon: S12 rests on the library's documented use, not on a simulation.
11. Every pad deck of rounds 5 to 9 modelled "1.8 V off" as 0 V; the pad library's guide says a supply is never
    grounded while another is active and that floating one is OK. A floating rail sits within microvolts of 0 V in
    the model, so the decks stand; the rules now say "absent (off or floating)".
12. The second pad check's "1 ms sags to 0.75 V, 0 of 40 samples" was 0 of 10 (the 40 are at 0.70 V).
13. An overdrive of pads 10, 11, 22 and 23 does not go mostly "into `vccd2`": 67-88 % goes into the substrate and out
    through the ground pins (`BOARD.md` A9, S12 and "Handling the analog pins"). That 67-88 % uses the PDK's PNP
    model beyond the current up to which it is characterised, and the latch-up review's "no p-type guard ring round
    the diode and none round the macro" left out a contacted p-tap strip along the macro's core-facing edge, 3.6 um
    from the diode, which its second check found decisive for the hole path (the ninth round, "Latch-up"). The ESD review's
    distance from logic for pads 10 and 11 counted logic cells only: decap and fill diffusion is about 21-22 um away.
    The PDK's latch-up rules are not only in Magic's tech file: SkyWater's public layer table documents a 6 um
    tap-to-diffusion default (15 um inside the low-tap-density marker); Magic implements only the 15 um rule.
14. The seam review's "an occasional one-trim-step error" from crosstalk at the macros' pins was wrong in kind (the
    crosstalk review).
15. The comment in the sign-off scripts (`signoff/timing_margins.tcl`) that the extraction has no coupling and that
    crosstalk delay is not credibly modelled is wrong: coupling is extracted (up to 59 fF a pair) and sign-off
    timing includes crosstalk delta delay. Listed in `TODO.md`; the file is a build input and is not changed.
16. The first round's estimate of digital noise at the converters (0.15-0.35 LSB) assumed a board-referred reference;
    the on-die reference follows the local ground, so the effect is 3-10 times smaller (a first estimate). The
    asleep-against-busy check (`BOARD.md` step 14, `BRINGUP_PLAN_11DEC.md` step 19) is almost blind to it: both
    now give the review's test at the code transitions.
17. Rule F9 said that nothing on the chip ends a continuous-read mode; the flash read block sends the byte that ends
    the quad one (the boot ROM sends none; the rule stands).
18. The first check of the memory pins' hold with fill was optimistic by 0.05-0.17 ns (it compared the block's
    min-wire netlist with the max-wire model of the cold view): the second check's figures are above.
19. The supply drop and the supply current, in three steps. The first supply-current estimate left out the memory
    blocks' clock wiring (4.6 mA for the four blocks, not about 6.0). Item 1's 78.1 mV and 1.678 V carried 0.42 nC a
    cycle; the coordinator's rerun at 0.60 nC of memory charge read 143.0 mV (114.1 mV at 0.46 nC) and was first
    logged as "0 violations" (the ground net's line; on `vccd1` 310,157 grid nodes were under 1.71 V), from which an
    audit estimated the lowest supply at about 1.57 V. Every one of those runs used a 20 ns analysis period (50 MHz),
    and the recorded-activity runs carried 68 % of the logic's charge. What stands now: at the board's 100 ns with
    the full 0.90 nC, 80.9 mV on the die, no instance over 90 mV, about 1.63-1.65 V at the worst cell with the
    package (1.60 V for under a nanosecond with an 8-9 nH loop): an estimate from a vectorless analysis with recorded
    activity and a lumped package model, measured on no board. The counts "342,209" (item 1) and "310,157" are grid
    nodes, not instances.
20. `BOARD.md` T1's "the worst cell stays at about 1.62-1.68 V" at a program's activity: about 1.63-1.65 V at the
    full charge and the board's clock (item 19), about 1.60 V only with a resonant loop.
21. The memory pins' hold: "a march test cannot show this race" was too strong (the data pins return to 0 after
    each write, so the marches catch the 1 -> 0 direction), and the margin quoted with "every credible pessimism"
    carried a 60 mV droop; with the droop at the board's clock the stacked case is +0.08 to +0.12 ns (the paragraph on
    the memory pins, above).
22. The fast-corner delay runs ("Runs made during the review") time the memory blocks at their release's
    minimum-wire delays: they are not the memory pins' worst case.
23. `TODO.md`'s closed item on the supply figures quoted 1.62-1.68 V: corrected with item 19.
24. "Magic's floating-fill figure is about 2 x high" (the second route's first part, in the review's working record)
    holds only against that review's own field calculation: on the one memory clock net that runs alone through open
    area the field calculation gives x1.31, Magic on the same synthetic geometry x1.44-1.49 and the sign-off-class
    extractor on the real net x1.61. The margins with fill rest on the direct re-timing, not on that ratio.
25. "About 0.29 ns of it on the trunk" (the fill paragraph, above: the per-net prediction's figure at the end of the
    clock's first level) was the median of four pins, one of which had slipped a whole 50 ns cycle; their minimum,
    +76 ps, agrees with the wire's own arithmetic (R x dC / 2 = +61-62 ps). With the real fill the trunk's first two
    levels add 0.056 ns cold and 0.144 ns slow-cold at the capture flops (measured; levels 3-9 not filled).
26. The two pulses of the seam's fast-corner delay run were first logged as lying at a calibration's first
    comparator-clock fall and right after its end, and as "harmless by its timing": both are at the start of a
    calibration (the two calibrations of one trigger), each a dip of a high trim line, harmless as such; the hazard
    behind them can also lift the low twin line on a die where the skew is large enough, which the simulator would
    not show, and that lift is not harmless in `sar_macro_zg4` ("The trim-line pulse at a calibration's start": a
    first estimate).
27. The race test "catches the race" (above) held for the write side with one block's clock late: its first version
    could pass a chip that loses the read-side race or the 0 -> 1 direction at a burst's last word, and would hang
    on a dead expansion RAM (the second check; corrected). The bring-up plan's step 11 asked for back-to-back reads of
    word pairs whose addresses differ in every bit: two loads reach a block three cycles apart, not back to back
    (simulated), so the step now describes the corrected test.

**Closed in the ninth round:**
- Hold with the shuttle's fill, net by net: met between registers as predicted for 17m (above). What remains: the
  registers of the debug-clock crossing cannot be inspected (licensed; that the single ones are a handshake's data
  registers is inferred), a host-link adapter's output hold was taken as 0, not looked up, and the factors are
  checked on 17m's own fill when its integrated layout returns.
- The software README's route "load a program without a flash" in the real debug tool (above).
- The logging program's fixes and the probe procedures' flash-read fix: committed after their second check.
- The chip's supply current: estimated and checked a second time (`BOARD.md`, "Supply current"); measured only at
  bring-up.
- With delays: the interrupts (slow corner), UART2 receive (fast corner) and the data-memory check (both
  corners); the chip-level calibration runs at both analog corners.
- The supply drop at the board's clock and the full charge (an estimate; correction 19).
- The second check of the latch-up estimate (`BOARD.md` A9, S1, A1).
- With delays: a calibration of four converters at the slow corner, passed by every criterion (the
  coordinator's runs; at the fast corner: the trim-line pulse, open below).
- The fill's capacitance by a second route on 17m: the register classes, the inputs from the pads and the memory
  pins re-timed with the PDK's generated fill (one reviewer; clock levels 3-9 and the memory block's trunk open,
  below).
- The race test's second check: its corrections, its two controls and its short form on all four blocks, at unit
  delay (the program is not yet in the tree).
- The tracker's stale items, written into `TODO.md`.

**Open at the end of the ninth round:**
- The seam between the logic and the converters with the logic's delays for the second peripheral's zero and lift
  and `adc_samplediv` 4: the divider program's runs at both corners are running; with the transistor-level macros:
  not run (plain conversions and a calibration ran with delays against the macros' behavioural models, above).
- The trim-line hazard at a calibration's start: a first estimate, not checked a second time (only one converter's
  gates swept at transistor level, without extracted wiring or on-chip variation; the first peripheral's macros not
  simulated for a floating trim plate). Bring-up: `BOARD.md` C7.
- The memory pins' hold: the delay sweep's steps +1.0 and +1.5 ns (running; step +0 passed: the paragraph on the
  memory pins, above), and the sweep with the corrected race test; the corrected test's full form (its first run
  stopped at the run's own time limit after three of the four blocks had passed; the rerun is running) and its
  commit; the memory block's internal clock trunk by a layout extraction with the generated fill (its factor is an
  estimate).
- Clock levels 3-9 of the system clock with the real fill (the second route filled levels 1 and 2 only; a ready run
  of about 15 minutes).
- The capacitance of the shuttle's fill by a field solver on the real layout (changed 11 Dec, later: a second,
  sign-off-class extractor has re-timed 17m with the PDK's generated fill, above, one reviewer); without that, both hold conclusions with fill
  rest on the factors one extractor measured.
- The electron path of the latch-up estimate (not modelled; `BOARD.md` A9) and a pin-level latch-up test (on
  silicon only).
- The checks of 17m's returned integrated layout (the suite, the frame's nets, the fill factors, the fill inside
  the memory blocks): when it arrives.
- The soak that would show the thin oxide's real limit (`BOARD.md` step 14): on silicon only.
- The chip's supply current is an estimate (`BOARD.md`, "Supply current"): measured only at bring-up.

## Bring-up tests that follow

`BRINGUP_PLAN_11DEC.md` is the plan in one ordered list of 23 steps. It merges `BOARD.md` section 4, step 14 and
the first-day checklist: the supplies at plug-in; the 3.3 V current before and
after the LED pin is driven; `vccd2`'s current with every converter off as the chip's baseline; each analog pin's
leakage at 0.9 V before a sensor is connected; converter 0 against 1 (and 2 against 3) at 0.30 and 1.75 V; the
converters' code transitions at two clock rates (digital noise); the memory check at 10 MHz while lowering `vccd1` in 25 mV steps, and the
memory screen hot and cold; a soak of converters 0 / 2 with converter 3 as the control; the host link with a real
adapter; a timer counting pad 30; single step, breakpoints and a lockup through the debug probe.
