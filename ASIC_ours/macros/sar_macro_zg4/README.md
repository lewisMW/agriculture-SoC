# sar_macro_zg4: sar_macro_zg2 with a low-threshold comparator input pair at W 2 µm

`sar_macro_zg4` is `sar_macro_zg2` (`../sar_macro_zg2/README.md`) with ONE change: the comparator's input pair
(the two transistors whose gates are the top plates) is the PDK's low-threshold device `nfet_01v8_lvt` at
**W 2 µm** (L 0.3 µm, one finger) instead of `nfet_01v8` at W 1 µm. Everything else is `sar_macro_zg2` as
reviewed: **the outline (293.795 × 569.32 µm), the supplies, all 38 pins (LEF identical: SIZE, every pin
rectangle, the obstructions), the rules for the logic and the trim's sense and five-bit interface.** The
comparator keeps its footprint and pins: the pair grows DOWN by 1 µm inside the comparator's own NMOS guard
ring, its gate contacts and every gate wire where they were. A flattened XOR of the GDS against
`sar_macro_zg2`'s differs only inside (225.3, 283.4)-(227.7, 286.0) µm in the unmirrored cell (the
comparator's NMOS row): the pair's longer diffusion, poly, contacts and implants, its lvtn, and three li1
patches on nets the pair already met. It drops into the place of `sar_macro_zg2`.

**Status (11 December 2026, evening): both converters of the second sensing peripheral of build 17m, the layout
submitted. The two GDS files of this directory are that cell PLUS the foundry-rule repairs made afterwards for the next
build: the foundry-rule repairs (n-well +16 strips, hvi +25 strips a cell: section "Foundry-rule repairs") and a closed
p+ substrate ring round each input clamp's p+ diode (tap, p+ implant, contacts and li1: section "Clamp guard rings");
no other layer differs. The LEF, the timing libraries, the Verilog model and the CDL are build 17m's files, unchanged.
The changed GDS has passed its own checks (those sections' tables) but no build and no independent check yet.**
The review of 11 Dec found the cell in the chip identical to the GDS this directory held at build 17m (a per-layer
XOR: 44 layers, none differing), traced every pin's meaning in the transistor netlist against the RTL, the behavioural model and the
routed netlist, and ran the chip's routed netlist with this macro, schematic and extracted from the final GDS, in
both of the second peripheral's places: each converter reads its own pad pair against pad 14's reference (codes
exact; the macros' known gain taken out for the extracted run). Its independent review before the build gave a
final pass with conditions (10 Dec), which `../../openframe/BOARD.md` carries (A5, T2, C1, C3, U5). What was not checked at chip level:
linearity, the zero and the lift through the chip's logic with delays, corners. (Written 9 December: offered by
round 3 of the macro series as the RECOMMENDED cell of the family for a lower common-mode floor; round 3's
whole-corner proof was stopped part way: section "Not proven".) What it buys against `sar_macro_zg2`: the comparator's common-mode floor
about 0.16 V lower at the worst corner over mismatch (0.526 against 0.683 V at the reset clock: a single-ended
sensor that reaches 0 V needs VINN 1.05 V instead of 1.37 V), every decision 1.2 to 3.7 times faster, about 25 %
less noise, about 15 % less offset sigma (11.8 against 13.9 mV, 90 dies each) and better trim coverage at both calibration common modes. What it costs: a
common-mode kick about 1.9 times `sar_macro_zg2`'s (no code moved anywhere it was measured), an offset near the
top rail about twice `sar_macro_zg2`'s (about half an LSB at CM 1.85 to 1.9 V hot, removed by a zero taken at
the operating common mode), a trim span 9 % narrower in mV at 1.2 V (5.0 sigma, wider than zg2's 4.7 sigma), a new trim law for the chip
side. Against `sar_macro_zg3`: 0.04 V lower floor and 24 % less offset sigma, for twice the kick and a narrower
span at 1.2 V in mV.

| Cell | Analog inputs | Digital pins |
|---|---|---|
| `sar_macro_zg4` | left edge | right edge |
| `sar_macro_zg4_r` | the same, mirrored: right edge | left edge |

Files as for the other macros (`CELL.lef`, `CELL__<corner>.lib`, `CELL.gds`, `CELL.v`, `CELL.cdl`), generated
by `analog/cadence/pv/macro/export_macro.sh`; regenerate them, don't edit them.

## The trade, against sar_macro_zg2 and sar_macro_zg3

Round 3's runs unless a cell says round 2 (`../sar_macro_zg3/README.md`, `../sar_macro_zg2/README.md`). The
comparators alone are the extracted cells (`comparator_bin`, `comparator_binl`, `comparator_binw`, each
extracted on its own); "macro" rows are the extracted macros. Monte Carlo: all of the PDK's mismatch
multipliers of the device types present (the low-threshold model's own four included), tt 27 °C unless said.
Negative thresholds read high. Corner names are the sections of the PDK's ngspice library, whose first letter is
the PMOS: `fs` is SLOW NMOS with fast PMOS, `sf` fast NMOS with slow PMOS (measured on single devices,
`../sar_macro_z/README.md`; changed 11 Dec).

| | `sar_macro_zg2` (`comparator_bin`) | `sar_macro_zg3` (`comparator_binl`) | `sar_macro_zg4` (`comparator_binw`) |
|---|---|---|---|
| Input pair | `nfet_01v8` W 1 µm | `nfet_01v8_lvt` W 1 µm | `nfet_01v8_lvt` W 2 µm |
| Floor over mismatch, fs −40 °C 1.8 V (the worst corner), each die's own floor at 0.5 mV, mean + 3 sigma, for a 400 ns / 800 ns / 1.6 µs / 3.2 µs half period (`adc_clkdiv` 4 / 8 / 16 / 32) | 0.683 / 0.658 / 0.635 / 0.615 V (round 2, the team's comparator, the same pair, 30 dies) | 0.564 / 0.541 / 0.520 / 0.499 V (round 2, 30 dies); round 3's 15 more 0.561 / 0.537 / 0.516 / 0.495 V | **0.526 / 0.504 / 0.483 / 0.462 V** (30 dies; worst die 0.522 / 0.499 / 0.478 / 0.457) |
| The same at 27 °C (15 dies) | 0.563 / 0.534 / 0.506 / 0.479 V | 0.466 / 0.438 / 0.410 / 0.383 V | **0.424 / 0.396 / 0.370 / 0.343 V** |
| VINN a single-ended sensor reaching 0 V needs at the worst corner (2 × the floor), `adc_clkdiv` 4 / 8 / 16 / 32 | 1.37 / 1.32 / 1.27 / 1.23 V | 1.13 / 1.08 / 1.04 / 1.00 V | **1.05 / 1.01 / 0.97 / 0.92 V** |
| The floor ON THE MACRO, fs −40 °C 1.8 V, reset clock, nominal: inputs at code centres 5.5 LSB apart, right at / wrong at | 0.674 / 0.634 V | 0.554 / 0.514 V | **0.524 / 0.484 V** |
| Decision delay at 0.5 mV, CM 0.9 / 1.2 / 1.7 V: tt 27 °C | 2.47 / 0.90 / 0.52 ns | 1.42 / 0.71 / 0.48 ns | 0.96 / 0.54 / 0.42 ns |
| ff 125 °C 1.95 V | 1.62 / 0.77 / 0.48 ns | 1.12 / 0.64 / 0.44 ns | 0.80 / 0.49 / 0.37 ns |
| ss −40 °C 1.6 V | 4.61 / 1.16 / 0.73 ns | 1.91 / 0.90 / 0.70 ns | 1.24 / 0.70 / 0.65 ns |
| Input-referred noise (transient noise, tt, CM 0.9 V, comparator alone) | 516 / 562 µV rms (rounds 2 / 3) | 424 / 384 µV | 403 µV |
| Offset sigma at the reset code, CM 0.89 / 1.20 V (pooled dies; 30-die samples spread about ±25 %) | 13.9 / 14.8 mV (91) | 15.5 / 16.8 mV (90) | **11.8 / 12.6 mV (90)** |
| Trim span half, CM 0.89 V (K = 0 .. 31, mean over the dies), in sigma; Gaussian tails beyond | 35.0 mV, 2.52 σ; 1.21 % (2 of 91 dies beyond) | 45.4 mV, 2.92 σ; 0.37 % (1 of 90) | 38.3 mV, 3.25 σ; 0.17 % (0 of 90) |
| The same at CM 1.20 V | 69.6 mV, 4.71 σ; 0.000 % | 81.6 mV, 4.86 σ; 0.000 % | 63.2 mV, 5.03 σ; 0.000 % (9 % narrower in mV than zg2's, wider in sigma) |
| Trim law, nominal (32 thresholds): span at CM 0.9 / 1.2 V; mean step | 72.2 / 139.8 mV; 2.33 / 4.51 mV | 93.5 / 164.1 mV; 3.02 / 5.29 mV | 78.4 / 126.8 mV; 2.53 / 4.09 mV |
| The reset code's threshold, worst over 9 corners × CM 0.9 / 1.2 / 1.4 V | 2.1 mV (round 2) | 2.5 mV (round 2) | 2.6 mV |
| The same near the top rail, comparator alone, CM 1.85 / 1.90 V: fs 125 °C 1.95 V; ff 125 °C; tt | −2.28 / −2.53; −4.16 / −4.59; −3.22 / −3.59 mV | −3.09 / −3.47; −5.22 / −5.72; −4.41 / −4.97 mV | −4.53 / −5.09; −6.22 / −6.84; −5.97 / −6.72 mV (a named cost) |
| The macro's threshold at CM 1.85 V, fs 125 °C 1.95 V (residue sweep at the last decision) | −3.0 .. −4.6 mV (0.25 LSB) | −6.05 .. −9.0 mV (about 0.5 LSB) | −6.05 .. −9.0 mV; at CM 1.90 V beyond −7.43 mV: an input at a code centre reads one code high there (zg2, zg3: right) |
| Kick, comparator alone: charge drawn from vp / vn in a decision's evaluation, common mode, tt CM 0.9 / 1.7 V; differential | −1.80 / −3.31 fC; −0.24 fC | −1.98 / −3.50 fC; −0.24 fC | −3.37 / −6.51 fC (1.9 ×, a named cost); −0.25 fC |
| Kick on the macro's plates, held phase of each decision, fs 125 °C 1.95 V, CM 1.85 V: common mode; differential at most; transient peak | −0.39 mV; 0.12 mV; 27..29 mV | −0.42 mV; 0.12 mV; 26 mV | −0.81 mV; 0.30 mV; 45 mV |
| Macro, extracted: round 1's 12 code points (full scales, the zero with lift 1x, both lift edges, mid; fs −40 °C 1.6 V, sf 125 °C 1.95 V) | 254 / 1 / 128 / 144 / 168 / 128 and 254 / 1 / 128 / 145 / 178 / 128 | the same twelve, residues within 0.06 mV | the same twelve; residues within 0.5 mV (full scale about 0.03 LSB more gain) |
| Macro, extracted: the same six points at fs 125 °C 1.95 V and sf −40 °C 1.6 V | as zg3 | the same codes as zg2, residues within 0.03 mV | fs 125 °C: both full scales and the zero with lift 1x the same codes (254 / 1 / 128), residues within 0.55 mV; the other three and sf −40 °C not run |
| Macro, extracted: the logic's calibration against an offset of −40 mV, tt | | ends at 8 (its law: 8) | ends at 6 (its law: 6); the plates within ±3.2 mV during it (zg3 ±1.9) |
| The lifted 49 mV after that calibration | | 130 for 131 (one low: BOARD C1's rule) | 130 for 131 (the same) |
| Hold, `adc_clkdiv` 32, fs 125 °C 1.95 V, lift 1x at ground: residue | +8.9914 mV | +8.9908 mV | +8.9969 mV |
| Two macros on one reference pad behind 150 Ω, the same clock (schematic): the reference at the decisions, fs / ff 125 °C 1.95 V | 0.630 / 0.282 mV | the same | the same |
| Comparator supply current idle (clock low), ff 125 °C 1.95 V, CM 0.9 V | 0.165 nA | 0.168 nA | 0.209 nA |

**The chip side's trim law** (the behavioural model's TRIM_LAW 2 form: a side's shift = the sum of its code's
bits' effective weights 9.09 / 4.49 / 2.21 / 1 / 0.69 times a unit, plus the comparator's own offset on the
`vp` side; least squares to the 32 extracted thresholds of `comparator_binw`, tt 27 °C): **unit 2.228 mV and own
offset +2.18 mV at a common mode of 0.9 V, 3.600 mV and +3.75 mV at 1.2 V** (largest error 0.34 / 0.60 mV);
`comparator_bin`: 2.053 / +2.04 and 3.968 / +3.71 (`comparator_binl`: 2.656 / +2.52 and 4.658 / +4.42). With it a
+28.1 mV offset calibrates to 23 at 1.2 V and 27 at 0.9 V, −40 mV to 6 at 1.2 V (the extracted macro: 6). The 32
thresholds at both common modes are in round 3's run directory (`mc/runs/law32_binw_tt27/law32_table.txt`,
macro-trim's row form). Everything else of the interface is `sar_macro_zg2`'s: 32 levels, the trim's sense,
the reset code 16, "0 or 31 = at the end", the firmware's complementary-code dither.

## How it is made

`analog/cadence/pv/macro/sar_macro_zg4.il` copies the committed `sar_macro_zg2` cells and re-masters one
instance at each level:

- `comparator_binw` = `comparator_bin` (sar_macro_zg2's comparator) with NM2 / NM3 re-mastered to the PDK's
  `nfet_01v8_lvt` pcell and symbol at `w` = `fw` = 2 µm (`as`/`ad` 530f, `ps`/`pd` 4.53 µm), L 0.3 µm. NM2 is
  placed R180 with its gate contact at the pcell's bottom (drawn on top), so it grows down at the same origin;
  NM3 is placed R0 with its gate contact on top, so its origin moves 1 µm down (9.81, 5.12 → 9.81, 4.12 in the
  comparator's frame). Both diffusions then span y 4.12..6.12 µm, inside the closed met1 + met2 `vss` ring of
  the NMOS row (y 4.5..7.1 µm: metal over the grown diffusion, no contact to it). The longer source / drain li1
  strips would leave 0.05 to 0.1 µm gaps to the li1 risers they already met; three li1 rectangles close them,
  each on the net it joins (`net19` (8.115, 4.075)-(8.645, 6.12), `net18` (9.055, 4.12)-(9.755, 6.12), `net17`
  (10.165, 4.11)-(10.695, 6.12)): no new connection. The pcell draws its own lvtn, 0.18 µm round each
  diffusion; the two merge.
- `sar_zg4` = `sar_zg2` with I2 → `comparator_binw`; `sar_macro_zg4` / `_r` = `sar_macro_zg2` / `_r` with the
  core → `sar_zg4`. Every connection is kept on re-pointing (17 at the comparator, 36 at each macro);
  schCheck 0 errors (the inherited 2 warnings).

`analog/cadence/pv/macro/sar_macro_zg4_rules.il` then adds the rectangles of the two foundry-rule repairs (section
"Foundry-rule repairs" below): one n-well rectangle in `sarg_dly`, ten n-well and 25 hvi rectangles in each macro's
top cell. It is run after `sar_macro_zg4.il` (which overwrites the macros' cells) and can be run again.
`sar_macro_zg4_rings.il` adds the clamp rings (section "Clamp guard rings") in the same way, independently of it.

Before it draws, the generator checks what it assumes (the pair's names, master, W, L, places and
gate-contact sides; the li1 shapes it patches, by net and box). `R3_NEG=1` builds the scratch negative control
`comparator_binwx` (the W 2 µm low-threshold pair in the layout only).

## Proof (structure)

Round 3's status file `macro-r3.md`, run directory `work/macro-r3/` (scripts and outputs named there).

| What | Result |
|---|---|
| Pegasus LVS (`--blackbox sarcta__C0 --blackbox sarcta__C0b --sch-views schematic_hv`), `comparator_binw`, both macros, and the delivered GDS against the delivered CDL | MATCH and Extraction Clean, 0 stamping conflicts; the CDL is `sar_macro_zg2`'s but MNM2 / MNM3 `nfet_01v8_lvt W=2u L=300n` |
| LVS negative controls | `comparator_binwx` (the W 2 µm lvt pair in the layout only); CDL copies of the delivered macro: the pair back to W 1 µm (parameter), the pair back to `nfet_01v8` (instance subtype), NM2 alone at W 1 µm (parameter): MISMATCH, four of four |
| Pegasus DRC, both cells and `comparator_binw`, the cells and the delivered GDS | 0 real among that deck's results; the parents' 17 density / fill items (the comparator alone: 12, as `comparator_binl`) |
| The implant, measured on the delivered GDS (the PDK's Pegasus deck codes lvtn.3a, lvtn to a gate it does not enclose, as lvtn to lvtn, and the shuttle's deck checks only lvtn width / spacing / straddle: this measurement is the only check of that rule) | one new lvtn polygon, 5.43 µm²; it holds exactly the two pair gates (2.0 × 0.3 µm), covers no other gate even in part, encloses them by 0.180 µm (lvtn.4b), lies 0.365 µm from the nearest other gate (lvtn.3a, 0.18), no nwell, hvtp or tap near it |
| Shuttle decks FEOL / BEOL / off-grid, delivered GDS | 0 / 0 / 0, both cells |
| Antenna (`signoff/antenna_adc.py`, each GDS alone) | as `sar_macro_zg2`: 4 over, the bare `ctln<4:1>` pins at 946.7 (the pair's gate area doubles on the top plates: their ratio halves) |
| Latch-up (the review's script) | as `sar_macro_zg2`: n+ to a contacted p-tap at most 14.85 µm; 84 wells tapped, p+ to n-tap at most 2.92 µm |
| Fill blocks over gates | the comparator's 80 gates (16.59 µm², the pair's added area included) under every block, diffusion to met5 |
| Views | `_r` the exact mirror; 153 cells prefixed, none shared; LEF = GDS; LEF against `sar_macro_zg2`'s identical (SIZE, 38 of 38 pins, OBS); export AGREE for both cells |
| Layout XOR against `sar_macro_zg2` | only inside (225.3, 283.4)-(227.7, 286.0) µm: diffusion +1.66, poly +0.60, licon +0.36 / −0.01, li1 +1.23, nsdm +2.22, lvtn +5.43 µm² |
| Extraction | 806 FETs, 733 MIM, 38 ports, every MOS at its finger width; `comparator_binw` alone: every net pair within 0.1 fF of `comparator_bin`'s (the pair's own junctions scale with W in the model) |

**An extraction note** (round 3; for every extracted netlist of this family, not this cell only). Quantus's own
output (DSPF from the same Pegasus data) of `sar_macro_zg2` and `sar_macro_zg3` is identical value for value; the
OA extracted view that `run_pex.sh` netlists keeps only part of the per-MIM-unit couplings from each unit's top
plate terminal to its own bottom plate (about 2.5 fF a unit, which the PDK's MIM model already counts as its
perimeter term, about 3 fF a 4 × 4 µm unit), and which part depends on the database order. So two extractions
of cells that differ only at the comparator differ by up to about 17 fF between a top plate and one bit's
bottom plate (up to 0.6 % of that bit); conversions do not show it (the same codes to 0.1 µV on a hybrid with
the other cell's netlist), but a sub-LSB comparison of two cells is made on a hybrid netlist.

## Foundry-rule repairs (11 December 2026, after build 17m)

The PDK's 5 V device cells break two of the foundry's published rules at their default settings, and neither the
PDK's rule deck nor the shuttle's open decks report them (the review of 11 Dec found both by measurement):
**difftap.17** (a p+ diffusion under the thick-oxide marker lies at least 0.33 µm inside its n-well; the 5 V p-FET cell
draws 0.18 µm on its gate-end edge: 16 devices a macro, 6 in our delay cell `sarg_dly`, 10 in the five bootstrapped
switches) and **difftap.22** (a p+ body tap under the marker is enclosed by it by at least 0.18 µm; the 5 V n-FET cell
draws the tap with an edge on the marker's edge: 25 taps a macro, all in the switches).

`sar_macro_zg4_rules.il` repairs both with ADDED rectangles only: one n-well rectangle in `sarg_dly` (our cell), ten
n-well and 25 hvi rectangles in the top cell of each macro (the switch is a teammate's cell and the device cells are
the PDK's: neither is edited). Each rectangle reaches back into material that is already there, so the mask gains a
strip of 1.69 × 0.15 µm of n-well a device and 0.18 µm of hvi along each tap edge (1.69 or 3.16 µm long).

(The table was measured on the GDS with these repairs alone, before the clamp rings were added.)

| What (both cells unless said) | Result |
|---|---|
| Flattened XOR against build 17m's macro, layer by layer (44 layers) | n-well +16 strips (4.056 µm²), hvi +25 strips (8.928 µm²); nothing removed; no other layer; every text where it was; `_r` the exact mirror |
| The same against the layout checked on the whole chip on 11 Dec (the contingency) | no difference on any layer |
| The two rules measured on the layout | 16 and 25 places before, 0 and 0 after |
| The PDK's Pegasus deck with the high-voltage rules corrected and coincident edges counted (a copy of the deck) | `hvdifftap.17` 16 and `hvdifftap.22` 25 results before, none after; every other count the same (the 17 density / fill items and the waived lvtn item) |
| The same deck with the four further corrections of the 11 Dec deck review | 49 results before and after, the same classes |
| The open KLayout deck, every switch on; the shuttle precheck's own front-end, back-end, off-grid, pin-label and zero-area scripts | 0 before and after |
| Magic's full rule set, fill-block layers removed from a copy | the 178 well markers gone; the other four classes (the diode cells' contacts, three wide-metal spacing classes: known artefacts) count for count |
| Pegasus LVS from the library as the flow runs it, and the delivered GDS against the delivered CDL | MATCH and Extraction Clean, 0 stamping conflicts |
| Magic extraction and netgen against the delivered CDL | circuits match uniquely, pin lists equivalent, no property errors |
| Extracted device lists, both flows, against build 17m's macro | identical (659 and 1543 device lines; only net names of the grown wells differ) |
| What each strip could come too close to | another n-well: more than 5 µm; n+ outside the wells 0.74 µm (rule 0.43); hvi to another hvi polygon 4.5 µm (0.70), to thin-oxide diffusion 2.6 µm (0.18); no strip over a gate, a diffusion or an implant edge; the n-well strips cross 0.075 µm² of gate-end poly a device (field poly, no device) |
| LEF, timing libraries, Verilog model, CDL | not regenerated: the export reproduces all 14 files with only the date line differing |

One further rule concerns this macro and is NOT repaired in these files: the six 5 V wells of `sarg_dly` are on `vdda`
(1.8 V) together with the thin-oxide wells (hvnwell.10; no deck codes it). The foundry's exemption is a text `lv_net`
on the text layer over the net's li1; `analog/cadence/pv/macro/lvnet_tag.py` adds it to a copy of the GDS (six texts,
no shape). Whether the tagged file is used is decided at integration.

## Clamp guard rings (11 December 2026, after build 17m)

With an input pulled above `vdda` the clamp's p+ diode (the PDK's `diode_pd2nw_05v5`, in an n-well on `vdda`) injects
current into the substrate through its well; the review of 11 Dec found the well tapped on two sides only (the n+
diode's own p-tap ring 2.1 µm to one side, the macro's edge strip 3.4 µm to another). `sar_macro_zg4_rings.il` closes
the ring: three legs of p+ tap 0.5 µm wide round each of the two wells (west, east and the side towards the other
clamp), 0.545 to 0.59 µm from the well, running into the n+ diode's existing p-tap ring (the fourth side). Their li1
joins that ring's li1, so the new taps are on `vssa` through the contacts and metal already there. Added shapes only,
in the macro's top cell: nothing is moved, no metal, no device, no pin.

The other ring of the usual pair, an n-well collector on `vdda` round the n+ diode, does NOT fit and is not drawn: the
two diodes are 2.095 µm apart, and an n-well leg (0.84 µm) with its spacing to the p+ diode's well (1.27 µm) and to the
p-tap ring (0.13 µm) needs 2.24 µm. The rings do nothing for an input driven while `vccd2` is unpowered: the board
rule (`BOARD.md` A1, A9) stays as it is.

| What (both cells) | Result |
|---|---|
| Flattened XOR against the GDS with the rule repairs alone | tap +35.07 µm² (two U shapes), p+ implant +52.23 µm², contacts +138 (3.9882 µm²), li1 +35.07 µm²; nothing removed; no other layer; `_r` the exact mirror |
| Measured on the GDS | each p+ diode's well inside a closed p-tap polygon (not closed before) carrying 173 contacts, 69 of them new; new tap to the well 0.545 µm (rule 0.13), to other diffusion 0.725 µm (0.27); new p+ implant to n+ implant 0.475 µm (0.38); new li1 to other li1 0.725 µm (0.17); new contacts to existing ones 0.34 µm (0.17); no metal1 contact added |
| The corrected Pegasus decks, the open KLayout deck with every switch on, the precheck's own scripts, Magic's full rule set on a copy without the fill-block layers | the counts of the GDS with the rule repairs alone: nothing new |
| Pegasus LVS from the library and on the delivered GDS against the delivered CDL; Magic extraction and netgen | MATCH and Extraction Clean, 0 stamping conflicts; circuits match uniquely, pin lists equivalent, no property errors |
| Extracted device lists, both flows, against build 17m's macro | identical |
| LEF, timing libraries, Verilog model, CDL | not regenerated: the export reproduces all 14 files with only the date line differing |

Not re-run: the parasitic extraction and the simulations. No device changes and no shape on a signal net; the nearest
pin-net li1 is 0.9 µm from the new li1 over 1.8 µm (estimated at a few hundredths of a femtofarad; not extracted). What the ring gains on silicon
cannot be put in numbers here (no substrate model).

## Reliability notes (11 December 2026, the review of build 17m)

- **No thin-oxide overstress of the switch's kind.** In Spectre runs of this macro extracted from the final GDS
  (ff 125 C 1.95 V, the worst kick sequence, every transistor's terminal voltages and bulk currents saved) no junction
  is forward-biased beyond 0.47 V at any time (the worst at start-up); the input diodes never conduct (forward at most
  0.27 V, reverse at most 2.22 V). The largest thin-oxide stress is the comparator's input pair, 2.46 V for 100-200 ns
  a conversion while the top plates sit above the supply: about a millionth of the damage per conversion of
  `sar_macro`'s bootstrap (`../sar_macro/README.md`; estimated with a power law).
- **Back-power through the input diodes:** with `vccd2` unpowered and nothing in series, a 1.8 V source on an input
  drives about 7.7 mA through the pad's 150 ohm and the diode into `vccd2` (17.7 mA from 3.3 V): arithmetic, not
  simulated. The board rule (`BOARD.md` A1, A9): 10 kohm with clamp diodes to the board's 1.8 V, or 12 kohm or more
  without them.
- **ESD:** these inputs have a diode to each rail behind the pad's 150 ohm, a local second stage the first
  peripheral's macros lack; the reference pin (pad 14), as on every kind, is exposed through the bit drivers' wells
  and channels (`BOARD.md`, "Handling the analog pins").

## What the chain's macro check compares (11 December 2026)

The sign-off chain's `macrogds` step checks the fill-block layers, the cell-name prefixes (every cell under the
macro carries its prefix) and the count and kinds of placements. It compares no geometry: a stale or edited macro
GDS would pass it. For build 17m an independent per-layer XOR of the chip's cells against the GDS this directory held
at that build found no difference (the review of 11 Dec); a later build should add that XOR to the chain, and against
build 17m's macro it must show exactly the rule repairs' strips and the clamp rings' shapes (sections "Foundry-rule
repairs" and "Clamp guard rings").

## Not proven

- **The independent review** of this cell (round 3 built and measured it): done before build 17m, passed with
  conditions, final (10 Dec; changed 11 Dec; the conditions are in `BOARD.md`).
- **The corner table.** Round 0's 45 corners on the schematic netlist: ONE run (tt 27 °C 1.8 V: 31 of 31
  right, no code differs from `sar_macro_zg`'s or `sar_macro_zg2`'s); the other 44 not run. On the extracted
  cell: round 1's 12 points (fs −40 °C 1.6 V, sf 125 °C 1.95 V) and the high common mode at fs 125 °C 1.95 V
  run; the same six points at fs 125 °C (the first three running when round 3 stopped), sf −40 °C, ff −40 / 125 °C,
  ss −40 / 125 °C and tt not run. The commands are in round 3's run directory (`macro_r3_notstarted.txt`);
  what passes: no code `sar_macro_zg` / `sar_macro_zg2` gets right that this cell gets wrong (reader
  `sim/macro_r3_tab45.py`; mind round 2's caution that schematic comparators carry a +3..+8 mV reset-code bias
  hot at a high common mode), and at the extracted points the codes of `sar_macro_zg3` / `sar_macro_zg2`.
- **The kick and conversion-window excursions at the four skewed corners** on the extracted cell against
  `sar_macro_zg2`'s (round 0's `x5` runs): not run (the comparator is not in that path; its larger kick shows
  only on the top plates, measured above).
- **Two extracted macros on one reference pad**: only the schematic pair was run (equal to `sar_macro_zg2`).
- **The macro's noise at macro level**: one coarse run (18 decisions) at most; the comparator-level figure
  stands. Monte Carlo of the arrays or of the whole macro; mismatch at corners other than tt (the floor: fs
  −40 °C and 27 °C). The floors at 3.2 µs extrapolate each die's own slope below the lowest common mode run.
- The low-threshold pair's model at L 0.3 µm interpolates the PDK's 0.25 and 0.5 µm characterisations, as the
  standard pair's does; neither card models gate tunnelling (the oxide is the standard device's).
- The chip side's changes (the law above, the kind `sar_macro_zg4`); silicon.

## Regenerate

From `analog/cadence/pv`, after `sar_macro_zg2` exists (`../sar_macro_zg2/README.md`):

```
MACRO_DIR=$PWD/macro virtuoso -nograph -replay macro/sar_macro_zg4.il     # comparator_binw, sar_zg4, sar_macro_zg4, _r
virtuoso -nograph -replay macro/sar_macro_zg4_rules.il                    # the two foundry-rule repairs (sarg_dly, both macros)
virtuoso -nograph -replay macro/sar_macro_zg4_rings.il                    # the p+ ring round each clamp's p+ diode (both macros)
./run_lvs.sh sar_adc sar_macro_zg4 --blackbox sarcta__C0 --blackbox sarcta__C0b --sch-views schematic_hv     # and _r
./run_drc.sh sar_adc sar_macro_zg4
./netlist_spectre.sh sar_adc sar_macro_zg4 runs/sar_macro_zg4.sch.scs spectre cmos_sch cmos.sch schematic_hv schematic veriloga
LVS_SCH_VIEWS=schematic_hv ./run_pex.sh sar_adc sar_macro_zg4 --gnd vssa --filter-source "C (CP)"
AFE_NAME=sar_macro_zg4 SCH=runs/sar_macro_zg4.sch.scs macro/export_macro.sh --cell sar_macro_zg4 --cell sar_macro_zg4_r
```
