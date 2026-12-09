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

**Status (9 December 2026): offered by round 3 of the macro series; its electrical table against
`sar_macro_zg2` and `sar_macro_zg3` is being measured (this file is completed with it); not yet independently
reviewed.** Why the change: round 2 measured that a low-threshold pair lowers the comparator's common-mode
floor (the plain converter's limit for single-ended sensors) by about 0.12 V (`sar_macro_zg3`, W 1 µm), and
that the same device at W 2 µm lowers it a little further at a smaller offset sigma; round 2 could not build it
by swapping the device (the comparator's NMOS row had to be laid out again). This cell is that layout.

| Cell | Analog inputs | Digital pins |
|---|---|---|
| `sar_macro_zg4` | left edge | right edge |
| `sar_macro_zg4_r` | the same, mirrored: right edge | left edge |

Files as for the other macros (`CELL.lef`, `CELL__<corner>.lib`, `CELL.gds`, `CELL.v`, `CELL.cdl`), generated
by `analog/cadence/pv/macro/export_macro.sh`; regenerate them, don't edit them.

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

Before it draws, the generator checks what it assumes (the pair's names, master, W, L, places and
gate-contact sides; the li1 shapes it patches, by net and box). `R3_NEG=1` builds the scratch negative control
`comparator_binwx` (the W 2 µm low-threshold pair in the layout only).

## Proof (structure)

Round 3's status file `macro-r3.md`, run directory `work/macro-r3/` (scripts and outputs named there).

| What | Result |
|---|---|
| Pegasus LVS (`--blackbox sarcta__C0 --blackbox sarcta__C0b --sch-views schematic_hv`), `comparator_binw`, both macros, and the delivered GDS against the delivered CDL | MATCH and Extraction Clean, 0 stamping conflicts; the CDL is `sar_macro_zg2`'s but MNM2 / MNM3 `nfet_01v8_lvt W=2u L=300n` |
| LVS negative controls | `comparator_binwx` (the W 2 µm lvt pair in the layout only); CDL copies of the delivered macro: the pair back to W 1 µm (parameter), the pair back to `nfet_01v8` (instance subtype), NM2 alone at W 1 µm (parameter): MISMATCH, four of four |
| Pegasus DRC, both cells and `comparator_binw`, the cells and the delivered GDS | 0 real; the parents' 17 density / fill items (the comparator alone: 12, as `comparator_binl`) |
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

## Not proven

The electrical table (being measured, round 3); the review; silicon.

## Regenerate

From `analog/cadence/pv`, after `sar_macro_zg2` exists (`../sar_macro_zg2/README.md`):

```
MACRO_DIR=$PWD/macro virtuoso -nograph -replay macro/sar_macro_zg4.il     # comparator_binw, sar_zg4, sar_macro_zg4, _r
./run_lvs.sh sar_adc sar_macro_zg4 --blackbox sarcta__C0 --blackbox sarcta__C0b --sch-views schematic_hv     # and _r
./run_drc.sh sar_adc sar_macro_zg4
./netlist_spectre.sh sar_adc sar_macro_zg4 runs/sar_macro_zg4.sch.scs spectre cmos_sch cmos.sch schematic_hv schematic veriloga
LVS_SCH_VIEWS=schematic_hv ./run_pex.sh sar_adc sar_macro_zg4 --gnd vssa --filter-source "C (CP)"
AFE_NAME=sar_macro_zg4 SCH=runs/sar_macro_zg4.sch.scs macro/export_macro.sh --cell sar_macro_zg4 --cell sar_macro_zg4_r
```
