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
   61.8 mV (60.2), worst cell drop plus bounce 149.9 mV (102), 342,209 instances over the 90 mV convention (record
   0). "The launch and capture clock branches differ by at most 7.4 mV" was computed on 10 paths with a
   name-matching fault: over all hold-critical paths it is -25 to +44 mV (hold still positive). The package model's
   6 nH row applies (the core supply is a corner pin), and the package sag adds to the on-die drop. The run at the
   measured activity read 62 mV but carried only 55 % of its intended charge (the memory blocks' current was applied
   at their output toggles instead of once a cycle, and the tool scheduled 68 % of the power report's logic charge).
   Reconciled: worst cell 78.1 mV at the charge the tool carries (`vccd1` minimum 1.743 V, `vssd1` 53.1 mV, no
   instance over 90 mV), about 96 mV at the power report's charge (an estimate). The package loop (both bond wires
   and the die's decoupling in one circuit, driven by the tool's current) rings at about 23-33 MHz; a loop of about
   8 nH puts the 10 MHz clock's falling edge one ringing period after the rising one (20 MHz sits on the resonance),
   and the earlier hand model under-stated the package sag at the assumed activity about two times. Lowest supply
   across the worst cell at 10 MHz, board at 1.800 V: 1.678 V at the measured activity, about 1.652 V at the power
   report's charge (1.624 V with the worst loop), all above the 1.60 V of the slow timing corner before any regulator
   error; 1.49-1.50 V at the assumed activity of 0.2 (1.41 V with the worst loop) for 2-3 ns after each rising edge,
   where set-up stays positive. The assumed activity carries about three times a real program's charge: the
   measured rows describe the chip.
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

## Runs made during the review (four were still going when this was written)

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

Still running when this was written (11 Dec): the data-memory check with delays, slow corner, memories as gates.

Still running when this was written (11 Dec): the data-memory check with delays, fast corner, memories as gates.

Still running when this was written (11 Dec): the interrupts with delays, slow corner.

Still running when this was written (11 Dec): the UART2 receive interrupt with delays, fast corner.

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
  corners and the host-link upload have passed; UART2 receive, the interrupts and the data-memory checks were still
  running: "Runs made during the review", above); ESD at the analog pads (estimated from a reduced simulation in
  the ninth round: a bare chip about human-body class 1A to 1B for pads 12, 13, 16, 17, 14 and 15, not measured;
  this item first said that a 2 kV discharge was marginal); digital noise
  reaching the converters (estimated at 0.15-0.35 LSB); the converters' linearity and calibration at chip level at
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
    stays safe there too. So: never leave the 1.8 V off while 3.3 V is on. The rule: both supplies on and off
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

Nineteen reviews (the two of the thin-switch converters and the two of the fill share an entry each) and the
coordinator's runs, after the layout had gone to the shuttle. Each entry says what was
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
  reset misses every 1 ms sag of 3.3 V that stays at 0.65 V or above. Its first estimate of a window in which a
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
- **The pad-latch window, second check.** Without the first check's push current and with the PDK's mismatch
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
- **The seam between the logic and the converters with the logic's delays** (a review still being written when
  this was). Two gate-level runs of 10 Dec with the routed netlist's delays at both corners had converted on all six
  converters (the macros as behavioural models) with a glitch monitor on their controls, and passed: no runt, no
  control change while a comparator decided, no glitch (read from the runs' summaries). Not yet with delays: a
  calibration, the second peripheral's zero and lift, `adc_samplediv` 4, and any run with the transistor-level
  macros.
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
- **The coordinator's runs:**
  - The full memory screen through the real debug tool (the shipped screen, all 9 kbyte, on the routed netlist):
    0 of 5 blocks bad; the control, one stuck bit forced in the data memory: that block bad (4 mismatches), 1 of 5.
  - The returned-layout suite end to end on the first submission's package (a dry run): every check passes except
    the density check, which fails with that build's own real counts, and the slot check (unassigned): as predicted.
  - Two chip-level mixed-signal runs of 17m with the analog side at corners, the macros extracted from the final
    GDS: ss -40 C with `vccd2` at 1.60 V and ff 125 C at 1.95 V, **the digital netlist at unit delay**. Both pass
    (18 printed codes checked, worst 0.02 LSB at the pads). They corner the analog side only. The two calibration
    runs at the same corners followed on the same lane (not finished when this was written).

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
sparse part of the user area (with every clock net at its upper factor the clock arrives 0.35 ns later, about
0.29 ns of it on the trunk): it cancels between registers of that clock and shows only where the launch does not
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
the factors on 17m's own fill (the check suite, above).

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

**Closed in the ninth round:**
- Hold with the shuttle's fill, net by net: met between registers as predicted for 17m (above). What remains: the
  registers of the debug-clock crossing cannot be inspected (licensed; that the single ones are a handshake's data
  registers is inferred), a host-link adapter's output hold was taken as 0, not looked up, and the factors are
  checked on 17m's own fill when its integrated layout returns.
- The software README's route "load a program without a flash" in the real debug tool (above).
- The logging program's fixes and the probe procedures' flash-read fix: committed after their second check.

**Open at the end of the ninth round:**
- The seam between the logic and the converters with the logic's delays for a calibration, the second
  peripheral's zero and lift and `adc_samplediv` 4, and with the transistor-level macros (plain conversions passed
  with delays against the macros' behavioural models, above).
- The checks of 17m's returned integrated layout (the suite, the frame's nets, the fill factors): when it arrives.
- The soak that would show the thin oxide's real limit (`BOARD.md` step 14): on silicon only.
- No figure for the chip's supply current (`BOARD.md` section 5, item 11).

## Bring-up tests that follow

`BRINGUP_PLAN_11DEC.md` is the plan in one ordered list of 23 steps. It merges `BOARD.md` section 4, step 14 and
the first-day checklist: the supplies at plug-in; the 3.3 V current before and
after the LED pin is driven; `vccd2`'s current with every converter off as the chip's baseline; each analog pin's
leakage at 0.9 V before a sensor is connected; converter 0 against 1 (and 2 against 3) at 0.30 and 1.75 V; the same
input with the processor idle and busy; the memory check at 10 MHz while lowering `vccd1` in 25 mV steps, and the
memory screen hot and cold; a soak of converters 0 / 2 with converter 3 as the control; the host link with a real
adapter; a timer counting pad 30; single step, breakpoints and a lockup through the debug probe.
