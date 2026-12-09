# sar_macro_zg3: sar_macro_zg2 with a low-threshold comparator input pair (an OPTION)

`sar_macro_zg3` is `sar_macro_zg2` (`../sar_macro_zg2/README.md`) with ONE change: the comparator's input
pair (the two transistors whose gates are the top plates, W 1 µm L 0.3 µm) is the PDK's low-threshold device
`nfet_01v8_lvt` instead of `nfet_01v8`, at the same places, sizes and wiring. Everything else is
`sar_macro_zg2` as reviewed: **the outline (293.795 × 569.32 µm), the supplies, all 38 pins (LEF identical:
SIZE, every pin rectangle, the obstructions), the rules for the logic and the trim's sense and five-bit
interface.** A flattened XOR of the GDS against `sar_macro_zg2`'s differs on one layer (lvtn, 125/44) in one
place, the pair, (225.3, 283.6)-(226.7, 285.9) µm in the unmirrored cell. It drops into the place of
`sar_macro_zg2`.

**Status (9 December 2026): an OPTION offered by round 2 of the macro series for the project lead's decision;
not yet reviewed (round 3 reviews it).** What it buys: the comparator's common-mode floor about 0.12 V lower
(the plain converter's limit for single-ended sensors), faster decisions everywhere, 18 % less noise, a 29 %
wider trim range at a calibration common mode of 0.9 V. What it costs: about 23 % more offset sigma before a
calibration (the same coverage after one), steps of the trim 29 % larger at 0.9 V, 10 % more common-mode
kick charge, a new trim law for the chip side. The table below is the trade.

| Cell | Analog inputs | Digital pins |
|---|---|---|
| `sar_macro_zg3` | left edge | right edge |
| `sar_macro_zg3_r` | the same, mirrored: right edge | left edge |

Files as for the other macros (`CELL.lef`, `CELL__<corner>.lib`, `CELL.gds`, `CELL.v`, `CELL.cdl`), generated
by `analog/cadence/pv/macro/export_macro.sh`; regenerate them, don't edit them.

## The trade, against sar_macro_zg2

The comparator alone is the extracted cell (`comparator_binl`, extracted on its own: its 179 net-pair
capacitances equal `comparator_bin`'s to the fF, only the pair's model differs); "macro" rows are the extracted
macros. Monte Carlo: all of the PDK's mismatch multipliers of the device types present, tt 27 °C.

| | `sar_macro_zg2` (`comparator_bin`) | `sar_macro_zg3` (`comparator_binl`) |
|---|---|---|
| Floor, fs −40 °C 1.8 V (the worst corner), 0.5 mV: decision delay at CM 0.70 / 0.66 / 0.62 / 0.58 / 0.55 / 0.52 / 0.50 V | 150 / 379 / 1128 ns / — | 12 / 24 / 54 / 139 / 305 / 742 / 1398 ns |
| Floor for a 400 ns / 1.6 µs / 3.2 µs half period (`adc_clkdiv` 4, the reset value / 16 / 32), nominal | about 0.66 / 0.61 / 0.60 V | about 0.54 / 0.50 / 0.48 V |
| The same over mismatch (fs −40 °C 1.8 V, 30 dies, each die's own floor from its delay curve; the team's comparator measured, the same input pair): worst die; mean + 3 sigma | 0.677 / 0.628 / 0.606 V; 0.683 / 0.635 / 0.615 V | 0.558 / 0.513 / 0.492 V; 0.564 / 0.520 / 0.499 V |
| The same at 27 °C (15 dies), mean + 3 sigma | 0.563 / 0.506 / 0.479 V | 0.466 / 0.410 / 0.383 V |
| VINN a single-ended sensor reaching 0 V needs at the worst corner (2 × the floor), `adc_clkdiv` 4 / 8 / 16 / 32 | 1.37 / 1.32 / 1.27 / 1.23 V | 1.13 / 1.08 / 1.04 / 1.00 V |
| Floor, ss −40 °C 1.6 V, 400 ns | about 0.64 V | about 0.53 V |
| Floor over mismatch, a first sample (15 dies, fs −40 °C): dies deciding within 400 ns at CM 0.66 / 0.62 / 0.58 / 0.54 V | 8 / 0 / 0 / 0 of 15 (within 3.2 µs: 15 / 15 / 4 / 0) | 15 / 15 / 15 / 5 of 15 (worst 29 / 69 / 180 / 547 ns; within 3.2 µs: all) |
| Macro, extracted, fs −40 °C 1.8 V, reset clock, plain inputs at comparator CM 0.62 / 0.58 V | 128 for 133 / 127 for 122 (no decision after the first bit) | 133 / 122 (right) |
| Decision delay at 0.5 mV, CM 0.9 / 1.2 / 1.7 V: tt 27 °C | 2.45 / 0.90 / 0.52 ns | 1.42 / 0.71 / 0.48 ns |
| ff 125 °C 1.95 V | 1.62 / 0.77 / 0.48 ns | 1.12 / 0.64 / 0.44 ns |
| ss −40 °C 1.6 V | 4.61 / 1.15 / 0.73 ns | 1.91 / 0.90 / 0.70 ns |
| Input-referred noise (transient noise, tt, CM 0.9 V) | 516 µV rms | 424 µV rms |
| Offset sigma at the reset code, CM 0.89 / 1.20 V | 13.5 / 14.7 mV (61 dies; 90 %: 11.7-15.9 at 0.89 V) | 16.6 / 18.0 mV (60 dies; 90 %: 14.5-19.6) |
| Trim span (K = 0 .. 31), CM 0.9 / 1.2 V | ±34.9 / ±69.6 mV | ±45.3 / ±81.6 mV |
| Dies beyond the span (a calibration ends at 0 or 31), CM 0.89 / 1.20 V | 1 of 61 (Gaussian tails 0.98 %) / 0 (0.000 %) | 1 of 60 (0.65 %) / 0 (0.000 %) |
| Trim steps at CM 0.9 V / 1.2 V (a calibration ends within one step below) | 1.31-3.19, mean 2.33 / 2.54-5.88 mV | 1.69-4.06, mean 3.02 / 3.00-7.06, mean 5.29 mV |
| The reset code's own threshold, worst over 9 corners × CM 0.9 / 1.2 / 1.4 V | 2.1 mV | 2.5 mV |
| Kick: charge drawn from vp / vn in a decision's evaluation (tt, CM 0.9 / 1.7 V) | differential 0.14-0.35 fC; common 1.88 / 3.40 fC | differential the same; common 2.06 / 3.59 fC (+10 %) |
| Comparator supply current idle (clock low), ff 125 °C 1.95 V | 0.165 nA | 0.168 nA |
| Macro, extracted: round 1's 12 code points (full scales, zero and lifted edges, mid; fs −40 °C 1.6 V and sf 125 °C 1.95 V) | 254 / 1 / 128 / 144 / 168 / 128 and 254 / 1 / 128 / 145 / 178 / 128 (the array's +1.5 % gain at the full scales) | the same twelve codes, every residue within 0.06 mV of `sar_macro_zg2`'s |
| Macro, extracted: the logic's calibration against +28.1 mV, tt | ends at 22; then (1.4, 1.0) V 157 for 156, lifted 49 mV 132 for 131 | ends at 22 (the law: 21, the threshold at 22 being 0.12 mV above the offset); then (1.4, 1.0) V 156; the lifted conversion not reached in the run's time limit (by the law it reads high as on `sar_macro_zg2`: the lifted lanes' rule is the same) |

**The chip side's trim law** (the behavioural model's TRIM_LAW 2 form: a side's shift = the sum of its code's
bits' effective weights 9.09 / 4.49 / 2.21 / 1 / 0.69 times a unit, plus the comparator's own offset on the
`vp` side; least squares to the 32 extracted thresholds, tt 27 °C): unit 2.656 mV and own offset +2.52 mV at a
common mode of 0.9 V, 4.658 mV and +4.42 mV at 1.2 V (largest error 0.40 / 0.77 mV); `comparator_bin`: 2.053 /
+2.04 and 3.957 / +3.68. The 32 thresholds at both common modes are in the round's run directory
(`mc/runs/law32_binl_tt27/law32_table.txt`, macro-trim's row form). Everything else of the interface is
`sar_macro_zg2`'s: 32 levels, the trim's sense, the reset code 16, "0 or 31 = at the end", the firmware's
complementary-code dither.

Not bought: a larger low-threshold pair. W 2 µm (L 0.3) measures better on every count (floor about 0.51 V at
400 ns, sigma 12.8 mV on 30 dies, decision 0.99 ns at CM 0.9 V) except a 1.8 × common-mode kick and a narrower
span (±38 mV at 0.9 V), and L 0.5 µm about 0.525 V; neither fits the comparator's NMOS row without re-laying
it (the internal nodes' li1 runs 0.2 µm under the row, the gate and output wires over it, the row abutted).

## How it is made

`analog/cadence/pv/macro/sar_macro_zg3.il` copies the committed cells and re-masters one instance at each
level: `comparator_binl` = `comparator_bin` with NM2 / NM3 re-mastered to the PDK's `nfet_01v8_lvt` pcell
and symbol (same place, orientation, parameters; the pcell differs from `nfet_01v8`'s by one shape, its lvtn
rectangle, 0.18 µm round the diffusion, 0.365 µm from the neighbouring standard gates); `sar_zg3` = `sar_zg2`
with I2 → `comparator_binl`; `sar_macro_zg3` / `_r` = `sar_macro_zg2` / `_r` with the core → `sar_zg3`. Every
connection is kept on re-pointing (17 at the comparator, 36 at each macro); schCheck 0 errors.
`R2_NEG=1` builds the scratch negative control `comparator_binlx` (the lvt pair in the layout only).

## Proof

| What | Result |
|---|---|
| Pegasus LVS (`--blackbox sarcta__C0 --blackbox sarcta__C0b --sch-views schematic_hv`), `comparator_binl`, both macros, and the delivered GDS against the delivered CDL | MATCH and Extraction Clean, 0 stamping conflicts; the CDL is `sar_macro_zg2`'s line for line but MNM2 / MNM3 `nfet_01v8_lvt` |
| LVS negative controls | `comparator_binlx` (lvt in the layout only); CDL copies: the pair back to `nfet_01v8`, NM2 alone, the pair at L 350 nm: MISMATCH, four of four |
| Pegasus DRC | 0 real; the parents' 17 density / fill rules (the comparator alone: 12) |
| Shuttle decks FEOL / BEOL / off-grid, delivered GDS | 0 / 0 / 0, both cells |
| Antenna (`signoff/antenna_adc.py`, each GDS alone) | as `sar_macro_zg2`: 4 over, the bare `ctln<4:1>` pins at 946.7 |
| Latch-up (the review's script) | as `sar_macro_zg2`: n+ to a contacted p-tap at most 14.85 µm; 84 wells tapped, p+ to n-tap at most 2.92 µm |
| Fill blocks over gates | as `sar_macro_zg2`: the comparator's 80 gates under every block, diffusion to met5 |
| Views | `_r` the exact mirror (XOR 0 on 44 layers, 25,689 labels); 153 cells prefixed, none shared; LEF = GDS; LEF against `sar_macro_zg2`'s identical (SIZE, 38 of 38 pins, OBS); layout XOR as above |
| Extraction | 806 FETs, 733 MIM, 38 ports, every MOS at its finger width |

**An extraction note.** The extractor is repeatable (`sar_macro_zg2` extracted again: byte-identical) and a
plain copy of `sar_macro_zg2` extracts identically, yet `sar_macro_zg3`'s extraction moves up to 12.3 fF of
coupling between the top plates and the bottom plates of bits 4 to 7 (`cdac_nout` −17.4 fF in all, `cdac_pout`
+4.2 fF), far from the only drawn difference, the lvtn implant at the comparator. An implant cannot do that
physically; it reads as the extractor's response to the extra layer, up to about 0.4 % of bit 6's weight.
It does not show in the conversions: at round 1's code points the extracted `sar_macro_zg3` gives
`sar_macro_zg2`'s codes with the same residues to 0.01 mV.

## Not proven

Review (round 3); the low-threshold pair's model at L 0.3 µm is an interpolation between the PDK's 0.25 and
0.5 µm characterisations, as the standard pair's is; mismatch at corners other than tt and of the whole macro;
the 45-corner code table on this cell (only round 1's points, above); two macros on one reference pad (the
comparator draws from `vdda`, not `vref`: `sar_macro_zg2`'s figures stand, not re-run); the chip side's
changes (the law above, the kind `sar_macro_zg3`); silicon.

## Regenerate

From `analog/cadence/pv`, after `sar_macro_zg2` exists (`../sar_macro_zg2/README.md`):

```
MACRO_DIR=$PWD/macro virtuoso -nograph -replay macro/sar_macro_zg3.il     # comparator_binl, sar_zg3, sar_macro_zg3, _r
./run_lvs.sh sar_adc sar_macro_zg3 --blackbox sarcta__C0 --blackbox sarcta__C0b --sch-views schematic_hv     # and _r
./run_drc.sh sar_adc sar_macro_zg3
./netlist_spectre.sh sar_adc sar_macro_zg3 runs/sar_macro_zg3.sch.scs spectre cmos_sch cmos.sch schematic_hv schematic veriloga
LVS_SCH_VIEWS=schematic_hv ./run_pex.sh sar_adc sar_macro_zg3 --gnd vssa --filter-source "C (CP)"
AFE_NAME=sar_macro_zg3 SCH=runs/sar_macro_zg3.sch.scs macro/export_macro.sh --cell sar_macro_zg3 --cell sar_macro_zg3_r
```
