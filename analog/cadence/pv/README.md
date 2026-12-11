# Physical verification and extraction (`analog/cadence/pv`)

This directory holds batch DRC, LVS and parasitic extraction for the `sar_adc`
cells and the ADC macro. It also produces the netlists the AMS flow simulates
and the macro's hand-off views for the digital flow. Everything runs headless
on the Cadence box; run `source ~/.bashrc` first to get the licence and tool paths.

| Script | Does |
|---|---|
| `run_lvs.sh <LIB> <CELL>` | strmout → GDS, `si` → CDL, then Pegasus LVS. Exits 0 only on MATCH. `--rc` also writes the Quantus input. `--cdl-only` only netlists. `--blackbox SUBCELL` compares a subcell by its pins only, and `--exclude-hcell SUBCELL` compares it flattened into its parent (see below). `--sch-views "schematic_hv"` puts schematic views before `schematic` in the netlister's view list (the core's `layout_hv` option); the CDL starts with `*.EXPAND_ON_M_FACTOR` (`--no-expand-m` leaves it out). |
| `run_drc.sh <LIB> <CELL>` | strmout + Pegasus DRC. `violations.txt` separates REAL rules from density/fill rules (CDR/CDRW), which only chip fill can meet. Runs with the deck's fill-block layers kept apart from its res layers ([below](#the-macro-on-vdda-vssa-and-vref-28-nov-2026)). |
| `run_pex.sh <LIB> <CELL>` | LVS `--rc` → Quantus (`rc_coupled`, ground `vss`, or `--gnd NET`: the macro needs `--gnd vssa`) → OA view `av_extracted` → `<CELL>.pex.scs`. Takes `--blackbox`, `--exclude-hcell` and `--filter-source` too. Run it on our own cells only: the team's CDAC and switch cells already have an `av_extracted` view of their own, which it would overwrite. |
| `netlist_spectre.sh <LIB> <CELL> <OUT> [views]` | Spectre netlist of a cell as `subckt <CELL> … ends`, with its children. |
| `lvs_deck.sh` | Prints the PDK LVS deck with our fixes applied (below). The deck itself isn't committed; the script generates it from `$SKY130`. |
| `rebind_moved.il` | After the comparator's cells are copied from `sky130_analog_lib` into `sar_adc`, points their references at the copies and runs Check-and-Save. |
| `macro/` | SKILL that generates the ADC macro and its two placement variants: schematics and symbols (`schgen.il`, `afe_sch.il`) and the layouts (`afe_lay.il`, `AFE_VARIANT=l\|r\|b`). `cmp_lay.il` generated the comparator wrapper's layout; the wrapper is the analog team's cell now. For the chip's macros on the analog team's core: `sar_macro.il` (the thin top cells `sar_macro`, `sar_macro_hv` and their mirrored variants) and `sar_ant_bridge.il` (the met5 bridge on the core's top-plate routes, an edit inside the core); see the section on those macros. `sar_z_core.il` and `sar_macro_z.il` make the macro with the on-chip zero ([last section](#the-macro-with-an-on-chip-zero-sar_macro_z-8-dec-2026)). |
| `macro/export_macro.sh` | Writes the hand-off views (GDS, LEF, Liberty, Verilog, CDL) of a macro and its variants to `ASIC_ours/macros/<name>`: `sar_afe*` by default, `AFE_NAME=sar_macro` or `sar_macro_hv` for the macros on the core. `export_macro.py` writes the views from one supply table, `antenna.py` traces each pin's antenna areas from the GDS, `check_views.py` checks the views against each other, and `gds_prefix.py` renames every cell below the macro's top `<macro>__<cell>` (the CDL likewise), so several macros can share one chip. |
| `macro/innovus_smoke/` | Innovus smoke test of those views with `sky130_fd_sc_hd`: all three variants along the bottom of one die. |

Outputs go to `runs/` (gitignored).

## Results (Pegasus 23.2, patched deck)

| Cell | Owner | Version | LVS | Real DRC (density/fill excluded) |
|---|---|---|---|---|
| `inverter` | analog team (CDAC) | 19 Oct + poly fix | MATCH | clean |
| `mim_cap_adc` | analog team (CDAC) | PR #130 | MATCH | clean |
| `carray_8b` | analog team (CDAC) | 16 Nov, from #135: the `vssa` shield is no longer one solid plane | MATCH, 324 unit caps | clean |
| `cdac_8b` | analog team (CDAC) | 16 Nov, from #135: on the new array | MATCH | clean |
| `bootstrap_sw` | analog team (switch) | 15 Nov layout from the `bootstrap-sw` branch (enable inverter resized); schematic on `sar_adc/inv_lvt`; narrower via stack | MATCH | clean |
| `trim` | analog team (comparator) | `Erick_dev` (9 Oct) | MATCH 7/7, `sarcta__C0` black-boxed | clean |
| `comparator_core` | analog team (comparator) | `Erick_dev` (9 Oct) + n-well fix | MATCH 17/17, `sarcta__C0` black-boxed | clean |
| `comparator` (wrapper) | analog team | layout as generated; schematic from the comparator verification suite | **MISMATCH since 28 Nov**: the schematic inverts the output ([below](#the-macro-on-vdda-vssa-and-vref-28-nov-2026)); 17/17 with the generated schematic | none of its own |
| `RS_latch` | Erick | 4 Dec (vss source strap + met1 rail) | MATCH, 8 FETs; extracted (426 C, 95 R) | clean |
| **`sar_afe`**, `sar_afe_r`, `sar_afe_b` (ADC macro) | — | generated, 28 Nov | **MATCH, all three** | clean |

Every row but `trim` was run again on 20 Nov 2026, on the tree with #135 merged
(see [the rebuild](#the-macro-on-the-teams-current-cells-20-nov-2026)); the
macro and the wrapper again on 28 Nov.

The fixes to the team's cells are commits on their branches in the PR stack:
- **Inverter:** a poly rectangle at (0.345, 1.875)–(0.675, 2.145) encloses the input contact (licon.8/8a). The team's 19 Oct inverter still needs it; with it, `cdac_8b` is clean too.
- **Comparator:** an n-well rectangle at (1.75, 11.885)–(16.05, 13.245) merges the six Vdd PMOS wells.
- **Bootstrapped switch (19 Nov, and again on the resized switch on 20 Nov):** the via stack from the boost capacitors' top-plate strap (met4) down to met2 has 2 × 2 cuts instead of 3 × 2. See [below](#the-shuttles-decks-and-the-solid-metal-guideline-19-nov-2026).
- **Capacitor array:** none now. The slots added to the met2 `vssa` plane on 19 Nov went with that plane: the array from #135 has no solid plane.

Two earlier fixes are no longer needed: the team's 19 Oct `carray_8b` makes the
whole `vssa` plane its pin, and their 20 Oct `bootstrap_sw` schematic points its
inverter back at `inv_lvt`.

### The ADC macro

`sar_afe` is the ADC's analog front end as one hard macro, 260 × 429.32 µm,
for the chip's bottom-left corner. From bottom to top:
- **Supply buses:** one met3 bus per supply, joining that supply's left and right straps.
- **The two `cdac_8b`:** each is a `carray_8b`, its 9 bit-driver inverters and the bootstrapped switch. N sits at the bottom and P above it, mirrored, so both cells' input and top-plate corners face a 12 µm gap. The analog inputs come in from the left edge straight to those corners.
- **Supply buses** again.

The comparator sits to the right of the CDACs, level with the gap, rotated
so its inputs face them. `macro/afe_lay.il` generates the layouts and
`macro/afe_sch.il` the schematics; the layout script reads the leaf cells'
pin positions from their layouts.

- **Digital pins** (ctlp/ctln, sample, clk, trima/trimb, outp/outn): met3 stubs on the right edge, on the `sky130_fd_sc_hd` met3 tracks. Each CDAC's `ctl` pins (on its right edge) run straight across.
- **Analog inputs** (vinp/vinn): met3 stubs on the left edge.
- **Supplies:** eight full-height met4 straps. From each edge inward they are `vssa` (the only ground), `vdda` (the switches), `vref` (the CDAC reference: the bit drivers) and `vdda` again (the comparator's feed comes from the right-hand one). Each CDAC's supply pins, on its outer edge, drop onto the buses. Until 28 Nov the outer straps were `vss` and the inner ones `vdd`.
- **met5:** drawn only for the comparator's clock. Since 28 Nov the fill blocks cover met5 too, and the LEF obstructs met5 over most of the macro (`ASIC_ours/macros/sar_afe/README.md`).
- **Variants:** `sar_afe_r` is `sar_afe` mirrored (inputs on the right), and `sar_afe_b` is `sar_afe` rotated by 90° (inputs at the bottom, digital pins as met2 on the top edge, supply bands along its top and bottom). All three share the schematic and the internal layout.

**`cdac_8b` is an ordinary subcell now.** Until 20 Oct its schematic held the
switch and its layout didn't, so the macro placed the switch beside it and
LVS compared `cdac_8b` flattened (`--exclude-hcell cdac_8b`). The 20 Oct
layout of `cdac_8b` has the switch and matches its schematic on its own, so the macro is
compared hierarchically and the option is gone from the macro's commands.

**Symbols:** `afe_sch.il` regenerates the schematics. `schViewToView` can't
overwrite a symbol in batch mode, so a symbol whose terminals are no longer
the schematic's is deleted, with the cell's base CDF, and generated again
(`m1SymDropStale` in `macro/schgen.il`). `netlist_spectre.sh` instantiates
the symbol, so the netlists' port order follows it.

`macro/export_macro.sh` writes the views for the digital flow
(`ASIC_ours/macros/sar_afe/README.md`).

**Extraction** (`run_pex.sh sar_adc sar_afe --gnd vssa --filter-source "C (CP)"`, rc_coupled):

- Devices: 656 MIM caps and 98 FETs (fingers and multipliers expanded).
- Parasitics: 16.3k C and 18.7k R (13.1k and 10.2k with the earlier array and its solid `vssa` plane).
- MOM caps: the trims' 36 MOM unit caps are extracted from their metal (1.00 fF each between the plates, plus the plates' strays); the netlist has no ideal capacitor. See below.

The netlist (~1.5 MB) is **not committed**; regenerate it. Its ports must match the schematic netlist's exactly, and the script checks this.

**AMS regression** (`AMS/run_afe_suite.sh sch|pex`, 20 Oct): the six firmware
tests run the chip's own `sar_adc` RTL around the macro. With both the
schematic and the extracted macro, all six pass, Spectre is clean, the
`SENSING_CHECK` counts are the same as before the rebuild, and the negative
control gives 23 FAILs.

The remaining `SENSING_CHECK` step failures don't point to an ADC defect:
- the suite clocks the ADC three times faster than the chip will;
- the triggers of two tests alias the test tone.

At the chip's ADC clock the macro matches an ideal model per sample: within
1 LSB as a schematic and 2 LSB extracted. In the extraction, a conversion
within 10 µs of the previous one carries a +3 % gain error that conversions
after a longer idle don't have (+0.65 %); the rebuild didn't change it.
Details are in `agriculture_soc_main/AMS/INTEGRATION.md`.

## Hee's `sar` core: two macro options, `layout` and `layout_hv` (7 Dec 2026)

`sar_adc/sar` is the whole ADC core in one cell: the two `cdac_8b`, the
comparator, the `RS_latch` and the `vref` decaps. Its pins are `clk`,
`ctlp<7:0>`, `ctln<7:0>`, `sample`, `trima<4:0>`, `trimb<4:0>`, `vp`, `vn`,
`latch_out` (to `sarlogic`'s `comp`), `vdda`, `vref` and `vssa`. It has two
layout views, which differ only in the sampling switch:

| Option | Hierarchy | Switch devices |
|---|---|---|
| `sar:layout` | `cdac_8b:layout` → `bootstrap_sw:layout` | 1.8 V `nfet/pfet_01v8_lvt` |
| `sar:layout_hv` | `cdac_8b:layout_hv` → `bootstrap_sw:layout_hv` | 5 V `nfet/pfet_g5v0d10v5` (Jaime's), Ms W = 5 µm |

Both are DRC clean (no real rules failing; only the 12 density/fill rules) and
LVS MATCH as of 7 Dec 2026. Extracted views: `sar:av_extracted` and
`sar:av_extracted_hv`.

**LVS of either option, or of a chip that contains one:**
- **Use the matching schematic view.** `sar` has one `schematic`; the option is
  chosen by the CDL view list. For `layout` netlist with `("auCdl" "schematic")`.
  For `layout_hv` use `("auCdl" "schematic_hv" "schematic")`, so that
  `bootstrap_sw` comes from `schematic_hv` and the rest from `schematic`. With
  the plain list, `layout_hv` mismatches on all seven switch devices
  (`*_g5v0d10v5` in the layout against `*_01v8_lvt` in the CDL).
  `run_lvs.sh` hard-codes `("auCdl" "schematic")`, so for `layout_hv` use
  the CDL Out form or edit `simViewList`.
- **Put one option in a chip, not both.** Both use the cell names `cdac_8b` and
  `bootstrap_sw`, so the GDS and CDL can hold only one version of each.
- **Expand m-factors.** The `vref` decaps are two `cap_mim_m3_1` with `m=30`.
  The CDL needs `*.EXPAND_ON_M_FACTOR`, as the CDL Out form writes it;
  otherwise LVS reports 58 "missing" capacitors at the `sar` level. `run_lvs.sh`
  doesn't write the line.
- **Black-box `sarcta__C0`** (`--blackbox sarcta__C0`), as for the comparator.

**Quantus on `layout_hv`** needs a `sarcta__C0:layout_hv` view (a copy of
`layout`, now in the library). The black-boxed cell is written into the
extracted view under the same view name as the layout being extracted. Without
it the run fails in its OUTPUT stage (LBRCXM-709) and leaves an empty
`av_extracted_hv`.

**Gain.** Each CDAC top plate has about 780 fF to `vssa` in the extraction,
nearly all of it in `carray_8b` (about 2.8 fF per 35 fF unit cap, from the
met2 `vssa` plate under each MIM). With Ctot ≈ 8.97 pF the conversion gain is
about +8.7%, the same in both options; the HV switch adds about 2 fF.

## The shuttle's decks and the solid-metal guideline (19 Nov 2026)

ChipFoundry's precheck runs its own KLayout deck on the chip (`sky130A_mr.drc`
of `cf-precheck`, once for FEOL and once for BEOL;
`ASIC_ours/openframe/signoff/run_precheck_native.sh` has the command lines), and
its design review asks for no solid metal wider than 30 µm. The PDK's Pegasus
deck checks neither, so the macro's GDS is also checked on its own. Two layout
items came out of that, both fixed by SKILL in batch, each with the smallest
change that clears it.

Since 20 Nov the capacitor array's half of this section is history: the array
from #135 replaced the slotted plane ([next section](#the-macro-on-the-teams-current-cells-20-nov-2026)).
The switch's half stands, and was made again on the resized switch.

**`MR_capm.SP.2` in `bootstrap_sw`.** The rule measures from a MIM capacitor's
bottom plate as the deck draws it (capm grown by 0.14 µm) to any met3 that does
not touch that plate, and wants 1.2 µm. The via stack that takes the boost
capacitors' top-plate net (`vbsh`) from its met4 strap down to met2 had its
met3 pad 0.75 µm from the plate of the nearest capacitor. The stack now has
2 × 2 cuts instead of 3 × 2:

| In `bootstrap_sw` | Before | After |
|---|---|---|
| `M2M3_C` and `M3M4_C` (standard vias, net `vbsh`) | origin (0.66, 19.13), 3 columns, x enclosure 0.1 | origin (0.435, 19.13), 2 columns, x enclosure 0.075 |
| Their pads on met2, met3 and met4 | x 0.06–1.26, y 18.68–19.59 | x 0.06–0.81, y 18.68–19.59 |
| The met3 patch under each via | (0.06, 18.675)–(1.26, 19.59) | (0.06, 18.675)–(0.81, 19.59) |

A standard via's parameters can't be changed in place, so the two vias were
deleted and created again, on the same net, in the same route objects and with
their patches as children. The stack has 0.6 Ω more, in series with the boost
switches.

**The met2 `vssa` plane of `carray_8b`.** The plane is the shield under the
capacitor array: one polygon of 156.31 × 156.825 µm, drawn on met2 drawing and
again as the `vssa` pin, over the unit cells' own met2 shields. It already had
seven slots open to its bottom edge, in the gaps between unit-cell columns, for
the bit lines' met2 risers; a 76.4 µm square of solid metal fitted in it. The
gap after every third column now has a slot from the bottom edge up to
y = 129.52 (the top of unit row 14), 1.0 µm wide, on the centre line of the gap:

| In `carray_8b` (both polygons, 36 points before and 56 after) | Slot |
|---|---|
| New, columns 2/3, 5/6 and 14/15 | x 24.91–25.91, x 51.31–52.31 and x 130.51–131.51, y 0–129.52 |
| The riser slot of columns 8/9 (x 76.51–79.91, y 0–94.32) | carries on as x 77.71–78.71 up to y = 129.52 |
| The riser slot of columns 11/12 (x 102.91–106.31, y 0–32.72) | carries on as x 104.11–105.11 up to y = 129.52 |

- The plane is still one polygon: six strips of at most 25.4 µm, joined by its top 27.305 µm, where `cdac_8b`'s `vssa` wiring meets it.
- The slots lie where only the cell-to-cell links cross (bottom-plate met3, and the top plate's met4 in five places). Every unit capacitor keeps its own met2 shield, and a slot stays 1.5 µm clear of it.
- Slots as wide as the gap (3.4 µm, as the riser slots are) were tried first. In the extraction they put 8.4 fF of each top plate onto the substrate; the 1.0 µm slots put 0.5 fF.

| Check | Before | After |
|---|---|---|
| ChipFoundry FEOL deck, each variant's GDS | 1 (`MR_capm.SP.2`) | 0 |
| ChipFoundry BEOL deck, each variant's GDS | 0 | 0 |
| Largest solid square on met2 | 76.4 µm | 27.3 µm |
| Largest solid square on li1 / met1 / met3 / met4 / met5 | 0.8 / 1.8 / 6.9 / 4.4 / 1.6 µm | the same |
| Pegasus DRC, real violations: `bootstrap_sw`, `carray_8b`, `cdac_8b`, `sar_afe` | 0 | 0, and the same density/fill rules |
| Pegasus LVS: the same cells, `sar_afe` with the black box and with the filter | MATCH | MATCH |

The largest solid square is measured in KLayout: a square of side s fits where
the merged layer, shrunk by s/2, is not empty.

**The extraction of `sar_afe`, before and after** (parasitic capacitance of a
net to all other nets, P side / N side):

| Net | Before | After |
|---|---|---|
| Top plates `vtopp` / `vtopn` | 860.7 / 859.6 fF | 854.7 / 854.5 fF (−0.7 / −0.6 %) |
| Bottom plate, bit 7 | 915.7 / 914.6 fF | 910.7 / 910.5 fF (−0.5 %) |
| Bit 6 | 460.8 / 460.5 fF | 458.9 / 458.7 fF (−0.4 %) |
| Bit 5 | 236.4 / 236.3 fF | 234.2 / 234.1 fF (−1.0 / −0.9 %) |
| Bit 4 | 126.5 / 126.6 fF | 125.8 / 125.9 fF (−0.6 %) |
| Bits 3 to 0 and the dummy | 74.2, 38.4, 24.6, 16.4 and 17.3 fF | within 0.2 % |

The devices are the same 656 MIM caps and 98 FETs, with the same sizes on the
same nets, and no net's total moves by more than 1 %. What the top plates lose
is capacitance to the plane (`vtopp` to `vss`: 184.7 to 178.4 fF).

**One mixed-signal run on the new extraction**, the chip's `sar_adc` RTL around
the extracted macro at the board's clock (100 ns, `adc_clkdiv` 4,
`adc_samplediv` 8, 52 conversions compared with the ideal model):

| Extraction | Code error | Gain error | Carry-over of the previous sample |
|---|---|---|---|
| Before the fixes | −1..+2 LSB | +2.35 % | +0.11 % |
| After | −1..+2 LSB | +2.10 % | +0.12 % |

Spectre finishes without errors and the firmware test passes in both. The fit
over 52 samples does not resolve much less than this difference: on the same
run, two extractions that differ only in the comparator's trim capacitors
gave +2.18 % and +2.35 %.

The extracted views of `bootstrap_sw` and `carray_8b` kept in the library
(`av_extracted`, `bsw_extracted`) are their owners' own and predate these fixes.

## The macro on the team's current cells (20 Nov 2026)

The macro was rebuilt on the cells as the team now has them. Two had been
redesigned since it was made, and they were in two different places on the
repository:

| Cell | Taken from | What is new in it |
|---|---|---|
| `carray_8b`, and `cdac_8b` around it | #135, merged as it is | The met2 `vssa` shield under the array is no longer one plane: met2 in the array falls from 23,246 to 8,827 µm², and the largest solid square from 76.4 to 4.8 µm. The outline and the pins of `cdac_8b` are where they were, and both cells' netlists are the same |
| `bootstrap_sw` (layout) and `inv_lvt` (schematic) | the `bootstrap-sw` branch, commit 7c1cf85, byte for byte | The enable inverter's devices go from 0.42/0.15 (n) and 0.55/0.35 (p) to 1/0.4 each, with the met1 around them. The switch's own devices, the boost capacitors, met2 to met4 and the outline are as before. `in` and `out` are where they were; `en`, `vdd` and `vss` differ by at most 1.05 µm at one end |

Nothing else changes. In #135 and in #138 the layouts of `inverter`,
`mim_cap_adc`, `comparator`, `comparator_core` and `sarct__trim_array` give
0 µm² in a flat XOR of the streamed GDS against main's.

Two things to know about those branches:

- **#135's own `sar_adc/bootstrap_sw` is still the earlier switch:** 0 µm² in
  a flat XOR against main's and the same netlist, although its last commit says
  the resized one was pulled in. The resized switch was only in
  `sky130_analog_lib/bootstrap_switch_lib` on `bootstrap-sw`, a library that
  main's `cds.lib` does not define. Here it is in `sar_adc`. Its schematic and
  symbol are the ones already there: the schematic's netlist is the same, and
  it points at `sar_adc/inv_lvt`, the cell that carries the new sizes.
- **#135's `sar` is this macro's layout as its author's own top level**, on the
  new array: pins `vp` and `vn`, the comparator on `vdda`, a `vssa` pin of its
  own on two of the met4 straps, and the pins moved out past the outline
  (x from −6.7 to 265.5 µm). It matches its schematic. `sar_afe` keeps the pins
  and supplies it had, which the chip's floorplan, power plan and RTL are built
  on. Whether the comparator moves to `vdda`, and whether `vssa` gets a pin of
  its own, is a question for the team that this rebuild does not answer.

**What still needed changing.** Only the switch. Its met2 to met4 are as
before, so ChipFoundry's FEOL deck still reported `MR_capm.SP.2` on the resized
layout, and the via-stack change of 19 Nov (previous section) was made on it by
the same script. The array needed nothing: the slots of 19 Nov went with the
plane they were cut in.

`macro/afe_lay.il` then generated the three layouts again, reading the new
cells' pins.

| Check | Macro of 19 Nov | Rebuilt |
|---|---|---|
| Pegasus DRC, real violations: `bootstrap_sw`, `carray_8b`, `cdac_8b`, `sar_afe`, `sar_afe_r`, `sar_afe_b` | 0 | 0, and the same density/fill rules |
| Pegasus LVS: `bootstrap_sw`, `carray_8b`, `cdac_8b`; the three macros with the black box; `sar_afe` with the filter | MATCH | MATCH |
| ChipFoundry FEOL / BEOL deck, each variant's GDS | 0 / 0 | 0 / 0 |
| Largest solid square on met2 | 27.3 µm | 4.8 µm |
| On li1 / met1 / met3 / met4 / met5 | 0.8 / 1.8 / 6.9 / 4.4 / 1.6 µm | 0.8 / 1.9 / 6.9 / 4.4 / 1.6 µm |
| Outline, and the 40 pin labels | | the same |
| LEF | | the same from its second line on, but for the `sample` pin's `ANTENNAGATEAREA`: 0.511 to 1.6 µm², the two inverters' gates |
| `.lib`, the `sample` pin | 57.43 fF | 78.67 fF; every other pin within 0.01 fF |

**The extraction of `sar_afe`, before and after** (parasitic capacitance of a
net to all other nets, P side; the N side is within 0.3 fF of it):

| Net | 19 Nov | Rebuilt | Of which to `vss` | Of which to `vref` |
|---|---|---|---|---|
| Top plate `vtopp` | 854.7 fF | 791.3 fF (−7.4 %) | 178.4 → 93.1 fF | 19.6 → 46.3 fF |
| Bottom plate, bit 7 | 910.7 fF | 830.8 fF (−8.8 %) | 572.5 → 403.6 fF | 5.9 → 96.4 fF |
| Bit 6 | 458.9 fF | 419.0 fF (−8.7 %) | 281.7 → 199.4 fF | 6.3 → 50.2 fF |
| Bit 5 | 234.2 fF | 215.9 fF (−7.8 %) | 140.6 → 101.3 fF | 5.1 → 26.6 fF |
| Bit 4 | 125.8 fF | 116.4 fF (−7.5 %) | 72.4 → 52.0 fF | 5.6 → 16.6 fF |
| Bits 3 to 0 | 74.2, 38.3, 24.6 and 16.4 fF | 70.0, 37.0, 24.0 and 16.1 fF (−5.7 to −1.9 %) | | |
| `sample` | 52.2 fF | 63.4 fF | | |

- **Devices:** the same 656 MIM caps and 98 FETs on the same nets; the four
  inverter devices have their new sizes.
- **Parasitics:** 16,305 C and 18,738 R (13,073 and 10,206). The shield is now
  many pieces of `vss` where it was one plane: 10,968 resistors on `vss`, from
  2,436.
- **Where the capacitance goes:** with the plane gone every plate sees less of
  `vss` and more of `vref`. For a top plate the two together are what
  attenuates the signal: 198 fF before, 139 fF now.

**One mixed-signal run on the rebuilt macro**, the same as on 19 Nov: the
chip's `sar_adc` RTL around the macro at the board's clock (100 ns,
`adc_clkdiv` 4, `adc_samplediv` 8, 52 conversions compared with the ideal
model):

| Macro | As | Code error | Gain error | Carry-over of the previous sample |
|---|---|---|---|---|
| 19 Nov | extraction | −1..+2 LSB | +2.10 % | +0.12 % |
| Rebuilt | extraction | −1..+2 LSB | +1.47 % | +0.26 % |
| Rebuilt | schematic | 0..+1 LSB | −0.01 % | −0.01 % |

Spectre finishes without errors and the firmware test passes in each. The gain
error falls by the factor the top plates' capacitance to `vss` and `vref` fell
by (198 to 139 fF is 0.70; +2.10 to +1.47 % is 0.70). A carry-over up to about
0.5 % is noise.

The other four settings of 19 Nov were run again as well
(`ASIC_ours/openframe/README.md`, "The ADC with the new cells"). The schematic
macro gives the same codes with the resized inverter as before it, conversion
for conversion, at each. With the extraction the gain error is 0.6 to 0.9 of a
percentage point lower at each, and the carry-over at a short sampling phase is
what it was: 1.4 % at 240 ns, and 2.5 % at 200 ns where it was 2.8 %.
`ASIC_ours/openframe/README.md` has the other settings.

**Not copied.** The extracted views of `bootstrap_sw` kept in `sar_adc`
(`av_extracted`, `bsw_extracted`) predate the resize; the resized switch's own
are in `bootstrap_switch_lib` on `bootstrap-sw`. Those of `carray_8b` and
`cdac_8b` came with #135 and are of the new array.

## The trim's MOM unit cap: black box for LVS, layout metal for extraction

The comparator's trim builds each bit's capacitance from `sarcta__C0`, a single-layer
met2 finger (MOM) unit cap, 1.58 x 4.7 um: 8/4/2/1/1 units per bit plus 2
dummies, all inside `sarct__trim_array`. Its schematic is an ideal 1.25 fF
capacitor, and no device rule extracts a capacitor from plain metal. The two
flows therefore treat it differently, and both LVS runs must MATCH.

**LVS (sign-off):** `run_lvs.sh ... --blackbox sarcta__C0` adds
`lvs_black_box sarcta__C0 -source_layout` to the deck, the same setting as
the cell's own LVS run. Every unit's two terminals must connect to the right nets on
both sides, so the bit wiring of the array is checked, where an ignored ideal
cap would skip it.

**Extraction:** `run_pex.sh ... --filter-source "C (CP)"`, and no black box.
`lvs_filter_device C (CP) -open -source` drops the ideal capacitor from the
schematic side, so the unit's fingers are ordinary metal on its two nets and
Quantus extracts their capacitance and resistance like any other wire. The
netlist then has no ideal capacitor to count twice. This comparison does not
check the array's wiring (an open finger is only a floating piece of metal to
it); the black-box run above does.

Until 18 Nov 2026 the extraction used the black box as well. The units were
then netlisted from the schematic as ideal 1.25 fF and their own metal was
left out. What the layout has instead (Quantus typical, the only corner the
PDK ships; pattern-based extraction, not a field solver):

| Per array | Ideal, as netlisted before | From the layout |
|---|---|---|
| Unit, plate to plate | 1.25 fF | 1.00 fF |
| Bits 4..0 | 10.0 / 5.0 / 2.5 / 1.25 / 1.25 fF | 8.03 / 4.00 / 2.01 / 1.00 / 1.00 fF |
| Common plate (`net2`/`net3`) to the supplies, dummies excluded | 2.3 fF | 3.8 fF |
| Switched plate of bit 4 to the supplies and other nets | 4.1 fF | 5.0 fF |

The comparator's trim step and range follow (extracted comparator alone,
Spectre, tt, 27 C, 1.8 V, common mode 0.9 V):

| | Ideal units | Layout units |
|---|---|---|
| One unit (code 1) | 4.0 mV | 2.8 mV |
| Full scale (code 31), `trima` / `trimb` | +49 / -48 mV | +36 / -35 mV |
| Decision delay, 10 mV overdrive, trim 0 / trim 31 both sides | 1.95 / 2.53 ns | 1.97 / 2.37 ns |

## The PDK LVS deck needs three fixes (`lvs_deck.sh`)

These are fixes to `$SKY130/Sky130_LVS/sky130.lvs.v0.0_1.1.pvl` as shipped.

1. **met2 pins never attach.** The deck has `attach met3_pin met2` where it should have `attach met2_pin met2`. Labels on met2 pins never attach, so a met2-pinned cell has 0 layout pins.
2. **MIM caps crash Pegasus 24.1.** MIM caps (`cap_mim_m3__base`) take l/w from `angle` edge layers, passed to the device as auxiliary layers. On Pegasus 24.1, any cell containing capm aborts with "Internal error during runset evaluation". This is the crash the analog team hit; it was bisected on 6 Oct.
   - The fix derives l = perimeter/4 and w = area/l, which is exact for square caps. Every MIM cap in the SAR is square.
   - A non-square cap fails the L/W check rather than passing.
3. **Parallel caps lose their l/w.** Parallel caps were merged with no rule for l/w, so both sides read `<missing>` and the cell fails; the bootstrap switch's 4 boost caps hit this. The fix is `lvs_reduce no -parallel_caps`.

**Use Pegasus 23.2.** Even with the fixes, 24.1 attaches each pin label to two
co-located nets and reports false opens. The team's `carray_8b` matches on 23.2 and
mismatches on 24.1, with the same GDS, CDL and deck. The scripts default to
`/opt/cadence/installs/PEGASUS232`; override it with `PEGASUS_BIN`.

## Batch CDL netlisting

`si -batch` fails with `OSSHNL-411 … SKILL error while formatting devices`
unless `si.env` defines the full set of variables the CDL Out form writes:
`shrinkFACTOR`, `checkScale`, `pinMAP`, `preserveDIO`, `checkDIOAREA`,
`checkDIOPERI`, `checkCAPPERI`, and so on. It also needs `CDS_Netlisting_Mode=Analog`.
`run_lvs.sh` writes all of them.

A schematic edited without Check-and-Save fails with `OSSHNL-109 … modified
since the last extraction`. The GUI netlister doesn't complain, but `si` does;
open the cell, run Check-and-Save, and save it (`rebind_moved.il` does this for
the comparator's cells).

## Quantus

The port ships `quantus/extraction/typical` and `extview.trp`, but no technology
library and no `corner.defs`. `run_pex.sh` assembles both in its run directory.

Extracted-view output also needs `-cdl_out_map_directory`, which is the LVS
run's `si` directory. The normal Spectre netlister then netlists the OA
extracted view, so devices come out with the model names the sky130 model files
define (`nfet_01v8`, `cap_mim_m3_1 l= w=`). Parasitics are plain
`capacitor`/`resistor`.

**The arrays' plate-to-plate parasitics in the extracted netlist (8 Dec 2026).**
Each unit capacitor has about 2.5 fF of parasitic between its two plates
beside the MIM device, and the extraction gives it to every unit alike: per
array 322.2 fF on bit 7 (128 units), 161.4 on bit 6, 81.9, 41.4, 21.6, 10.0,
5.4 and 3.0 fF on bits 5 to 0, the same figures in `sar_macro_hv` and
`sar_macro_z` and on both arrays. A caution for anybody who adds such sums up
from a `*.pex.scs`: the netlister wraps a capacitor statement whose node names
are long, also between the two nodes, so a parser that expects one space
there silently drops 3 to 4 % of the statements, and exactly those of the
long-named nets (the upper bits). That mistake was made here once and read as
an unevenness of the extraction; it is not one.

**Transistor sizes in the extracted view (8 Dec 2026).** Quantus measures each
MOS's `l` and `w` on the layout, but the Spectre netlist prints the finger
width from the property `fw`, and `fw`, `as`, `ad`, `ps` and `pd` are copied
from the schematic instance of the same name (`extview.trp`). For that copy
Quantus opens each cell's view called `schematic`, whatever view the LVS
netlist was made from. `bootstrap_sw` has two views: `schematic` (thin oxide,
the sampling transistor 1 um wide) and `schematic_hv` (the one the macro's LVS
uses, 2 fingers of 2.5 um). Every extracted netlist of a macro with the
thick-oxide switch therefore carried its sampling transistors at 2 x 1 um,
while the layout, the CDL and the LVS had 2 x 2.5 um: 2.5 times too much
on-resistance, 2.5 times too little charge injection and off-leakage.
`run_pex.sh` now runs `pex_props.il` between Quantus and the netlister: every
MOS of the extracted view is walked to its schematic instance through the
views the LVS netlister recorded (`ihnl/blockdirmap` of the LVS run), the five
properties are copied from there, and the run fails unless every MOS is then
netlisted at the finger width extracted from the layout. On `sar_macro_hv`
it changes 4 instances (2 switches x 2 fingers) of 632, on `sar_macro_z` 10
of 662; nothing else in the netlists moves. Extracted netlists made before
this date have the narrow switch.

## The macro on vdda, vssa and vref (28 Nov 2026)

**The supply change.** The macro's pins are `vdda` (1.8 V: switches and
comparator), `vssa` (the only ground) and `vref`; `vdd` and `vss` are gone.
The connectivity is that of the analog team's top cell `sar`, except that
each CDAC's `ctl_dum` is tied to `vssa` inside the macro. No wire moved: the
`vss` straps and bus are `vssa`, the `vdd` straps and bus are a second set
for `vdda`, and the outer `vdda` bus takes three vias into each inner `vdda`
strap it crosses (12 via3 cuts). Without those vias LVS reports the label
`vdda` on two nets and does not match, which is the check that `vdda` is one
net inside the macro.

**The comparator wrapper.** `afe_sch.il` used to write the schematic of
`sar_adc/comparator` and the macro instantiated it. The schematic that cell
has on main since the comparator verification suite connects the core with
inputs and trims crossed and the outputs straight, where the layout has the
outputs and trims crossed: it inverts the output (the suite's `RESULTS.md`
lists that as its first open issue), and LVS of `comparator` and of the macro
gave MISMATCH on that tree. The macro's schematic now holds `comparator_core`
itself, wired as the wrapper's layout wires it, and the script leaves the
wrapper alone. The fix of the wrapper's schematic is the analog team's.

**Antenna areas** (`macro/antenna.py`). For each signal pin and each layer,
the metal of that layer on every net, built from the layers up to it only,
that holds a gate of the pin, or the pin shape once the layer has reached it.
Side area is perimeter times thickness. Ratios to the gate area, the macro's
own metal only (the rule: 400, li1 75, without diffusion on the net):

| Pins | Gate area | Worst layer | Ratio |
|---|---|---|---|
| `ctlp`, `ctln` (16) | 0.1455 µm² | met3, 54 µm | **598** |
| `trima`/`trimb[0]`, `[1]` | 0.3 µm² | met3 | 211, 203 |
| `trima`/`trimb[2]`, `[3]`, `[4]` | 0.6, 1.2, 2.4 µm² | met3 | 109, 57, 22 |
| `sample` | 1.6 µm² | met1, 335 µm inside the CDACs | 146 |
| `outp`, `outn` (with 0.795 µm² of diffusion) | 0.6 µm² | met3 | 79 |
| `clk` | 1.8 µm² | met5 | 29 |

The export stops if a pin's gate or diffusion area in the layout is not the
schematic netlist's.

**Fill blocks.** `<layer> fill_block` on diffusion, li1 and met1 to met5
streams out as GDS 65/98, 67/98 and 68/98 to 72/98. Those are `DIFFBLOCK`,
`LIBLOCK` and `MET1BLOCK` to `MET5BLOCK` of the open PDK's Magic technology
file, which reads them, and the older 22/24, 62/24, 105/52, 107/24, 112/4 and
117/4, as its fill obstructions; the Pegasus deck calls the older set
unsupported. Per fill layer, on `sar_afe` (111,623 µm², of which 79,263 µm²
blocked):

| Layer | Own pattern, whole macro | Inside the blocks | A 700 µm window holding the macro: the rest must average | Rule's minimum |
|---|---|---|---|---|
| diffusion and tap | 0.1 % | 0.1 % | 39.3 % | 33 % |
| li1 | 0.1 % | 0.1 % | 41.7 % | 35 % |
| met1 | 1.9 % | 2.7 % | 41.2 % | 35 % |
| met2 | 17.7 % | 24.9 % | 37.0 % | 35 % |
| met3 | 17.8 % | 22.4 % | 37.4 % | 35 % |
| met4 | 20.9 % | 12.6 % | 39.3 % | 35 % |
| met5 | 0 % | 0 % | 53.7 % | 45 % |

The last two columns are for the open PDK's check (700 µm windows, 70 µm
steps); the blocked area is 16.2 % of such a window. Nothing here shows that
the filled chip meets them. If it does not, `fillLayers` in `afe_lay.il` is
the list to shorten, starting with the layers under the arrays' met2 shield.

**The DRC deck and fill blocks.** `Include/layer_def.drc.pvl` gives
`m1_fillblock` to `m5_fillblock` the layer numbers 1291 to 1295, which are
those of `met1_res` to `met5_res`. A metal fill block is then a resistor
marker too, and `m1.res` to `m5.res` flag it (12 flags each on the macro).
`run_drc.sh` runs with a copy of the deck's directory in which the five
layers have the unused numbers 1301 to 1305. A chip-level run with the deck
as shipped will show those five rules on the macro.

**Substrate taps at the top level.** A scan of every gate-only net at every
metal stage found two inside the macro: each dummy bit driver's input, on
51 µm of met3 until the met4 strap exists (ratio 568). Each now has a p+ tap
on its met1 stub. The comparator core's five n-diffusions were 18.1 to
19.5 µm from the nearest p-tap; a tap strip beside the core brings that to
2.55 to 5.75 µm, and no n-diffusion of the macro is beyond the 15 µm of the
open PDK's rule LU.2. The sampling switches have one 0.29 µm² p-tap each,
0.35 µm from the input's n+ source, with the boosted n-wells 7.3 µm away;
the top level has no room nearer than that tap, so a guard there is for the
switch's own layout.

| Check, each of the three variants | Result |
|---|---|
| Pegasus LVS, trim unit capacitor as a black box | MATCH, 35 ports |
| Pegasus DRC | no real violation; the 12 density and fill rules of 20 Nov |
| ChipFoundry FEOL and BEOL decks on the GDS | 0 and 0 |
| `check_views.py` | LEF, 4 liberty files, stub, CDL and GDS labels agree |
| Flat XOR with the GDS of 20 Nov | via3 0.48 µm², the taps (met1 9.7, psdm 7.6, tap 4.4, li1 3.5 µm² and contacts), the fill-block layers |
| Extraction of `sar_afe` | 98 FETs, 656 MIM caps, 16.3k C, 18.8k R; top plates 791.3 / 791.1 fF, as on 20 Nov |

Not run on this macro: the Innovus smoke test. The OpenFrame chip was placed,
routed and signed off with it on 28 Nov, and mixed-signal runs of the whole
chip with its schematic and extracted netlists were made then (board's reset
setting: 0..+1 LSB schematic, −1..+1 LSB and +1.36 % gain extracted;
calibration converges onto 0x80 in both; `ASIC_ours/openframe/README.md`,
"Result" under "Red-team review, fixes and rebuild").

## The chip's macros on the core: `sar_macro` and `sar_macro_hv` (7 Dec 2026)

The chip places the core `sar_adc/sar` through a thin top cell per switch
option, made by `macro/sar_macro.il`. The top cell places one layout view of
`sar` unchanged and adds, at its own level, only what place and route needs:

| Macro | Core view | Size (µm) | Analog inputs | Digital pins |
|---|---|---|---|---|
| `sar_macro` | `sar:layout` (1.8 V switch) | 293.795 × 569.32 | `vp`, `vn`, left edge (met3) | right edge (met3) |
| `sar_macro_hv` | `sar:layout_hv` (5 V switch) | 293.795 × 569.32 | left edge | right edge |
| `sar_macro_r`, `sar_macro_hv_r` | the same, mirrored | 293.795 × 569.32 | right edge | left edge |

What the top cell adds:
- **Placement of the core** at (6.7, 70.04): its left edge (the `vp`/`vn` pins)
  on x = 0, and its lowest shape (the bottom row of `vref` decaps) just above
  y = 0. 70.04 µm is a multiple of 0.68 µm, so the core's met3 pins stay on the
  `sky130_fd_sc_hd` met3 tracks (0.34 + 0.68 k).
- **A 2 µm strip right of the core.** Each of the core's met3 pins on its right
  edge carries on to the macro's edge. `latch_out`, a met1 pin on the core's
  edge, steps up to met3 on the nearest track (y = 283.9 µm in the macro).
- **Pins** over the core's pins, with their names. The six met4 supply straps
  (`vssa`, `vdda`, `vref` from each edge inward) carry on over the decap rows
  to the macro's top and bottom edges; in the rows the core has no metal under
  them, and the decoupling below runs its met1 to met3 there.
- **`vdda` decoupling (8 Dec 2026).** The core has well under 1 pF from `vdda`
  to `vssa`, and the chip's converters decide together: with the bond wire and
  the board in series, Spectre puts `vdda` at a core 43 mV low in the 5 ns after
  a decision (four transistor-level cores, 300 ns half period). The top cell
  adds about 245 pF of thin-oxide MOS capacitance in the core's two `vref` decap
  rows (macro y 0 to 70 and 499 to 569 µm), which hold only the core's met3,
  capm, via3 and met4: eight `nfet_01v8` pcells (l 4 µm, 62 fingers of 15.5 µm,
  30,752 µm² of gate), gate on `vdda`, source, drain and body on `vssa`. Per row
  two mirrored pairs share their gate bars and their body taps; met1 `vssa`
  plates cover the taps and the strips' ends and run out to the `vssa` straps,
  met2 `vdda` strips cover the gate bars and run out to the `vdda` straps, and a
  full-height via stack at each strap (clear of the core's met3) goes up into
  the strap. The outline, the pins and the core are unchanged; the generator
  stops if the rows hold anything of the core below met3, or met3 where the
  stacks go. Capacitance at 1.8 V (Spectre, the devices as netlisted): 244 pF
  tt 27 °C, 235 pF ss 100 °C, 251 pF ff 100 °C. From the extracted macro's
  pins: 247 pF at 10 MHz, and 2.0 Ω in series from 30 MHz to 300 MHz, with the
  extraction joining each supply at one place, so that one row sits behind the
  straps' full length (about 7 Ω of met4 there and back); fed at both edges, as
  the chip's grid does, the rows' own plates and strips leave about 0.3 to
  0.6 Ω (by hand: met1 plates 1.6 to 1.9 µm wide over 277 µm). Leakage: the PDK's
  models have no gate-tunnelling current (`igcmod = igbmod = 0`) and source,
  drain and body sit at `vssa`, so the simulated leakage is zero; for 4.1 nm of
  oxide at 1.8 V tunnelling is of the order of nA per macro. In closed loop
  (one extracted macro beside three schematic cores, all converting together
  through the bond and board model), the comparator's own supply node inside
  the extracted macro moves by at most 1.0 mV in the 5 ns after a decision,
  against 34 mV with the macro extracted before the decoupling.
- **met1 under the arrays (8 Dec 2026).** The met1 fill block keeps the chip's
  fill out of the arrays, where the core has almost no met1 (2.5 % of the
  blocked 80,808 µm²; 6 % as the deck's measure, met1 grown by 0.6 µm). With
  two macros 306 µm apart, 700 µm windows that hold parts of both fell to
  76.3 % against the deck's 80 % (`CDR.m1.local.min`, after the chip's fill).
  Every unit capacitor (`mim_cap_adc`, 648 with the dummies, on an 8.8 µm
  pitch) now gets the same met1 square: 4.4 µm, centred under the unit's own
  solid 4.8 µm `vssa` met2 shield, 0.2 µm inside it, tied to it by four via1
  cuts. The pattern is grounded, regular and the same in both arrays, and the
  shield (with the met3 bottom plate above it) lies between it and the top
  plate everywhere; the gaps between units, where top-plate met4 runs with
  nothing under it, get no met1. In the blocked area met1 rises to 18.1 %
  (31.1 % as the deck's measure), which puts the worst window at about 83 %.
  Extracted top-plate capacitance to fixed nets moves by 0.03 fF on each side
  (139.90 / 139.74 fF before, `sar_macro`), the same on both, so gain and
  matching do not change; `sample` gains 2.6 fF.
- **Fill blocks** over the two arrays with the gap between them, the inputs'
  corridor, and the comparator with the latch: diffusion, poly, li1 and met1
  to met5 `fill_block` (GDS 65/98, 66/98, 67/98, 68/98 to 72/98), and the same boxes on the
  older obstruction layers `cfom` and `cmm1` to `cmm5` `waffleDrop` (GDS 22/24,
  62/24, 105/52, 107/24, 112/4, 117/4), which are the only ones some releases
  of the open PDK's Magic read (`MACRO_OLD_FILLBLOCK=0` leaves them out).
  Pegasus reports the older layers as `diff.oldfill.2` and `m1.oldfill.2` to
  `m5.oldfill.2`, "not supported", which `run_drc.sh` files with the fill rules.
  Poly needs its own block: the PDK's fill deck (`Sky130_FILLGEN/fillgen.v08.pvl`)
  keeps poly fill out of `poly_fill_block` (66/98) and of drawn diffusion and
  poly, not out of the diffusion block. Until 8 Dec 2026 the macros had no poly
  block, so a chip fill run would have put poly fill over the arrays and the
  comparator.
- **The PR boundary** (the LEF's SIZE).

The schematic is the core's symbol with a pin per core pin, and the eight
decoupling devices (`DCAP0` to `DCAP7`, as placed).

**The boundary differs from `sar_afe`'s:** `vp`/`vn` for `vinp`/`vinn`, and one
output, `latch_out`, for `outp`/`outn`: the comparator decision (1 when the
`vp` side wins), through two inverters on each side to the core's SR latch,
held there, and driven out by an inverter on the latch's inverted output. The core's `trima` loads its `vn`
side, so raising `trima` lowers the decision threshold, the opposite of
`sar_afe`. Behavioural model: `agriculture_soc_main/ADC/sim/sar_macro_model.v`.

**The met5 bridge (an edit inside the core).** Each comparator input gate
(0.30 µm²) is wired to its array's top plate on met1/met2, so from the met4
etch on it carries the array's met4 top-plate grid: a partial side-area ratio
of 23,604 against a limit of about 2,700 (2600 + 400 per µm² of diffusion on the
net). `macro/sar_ant_bridge.il` takes each input to its top plate over a met5
bridge in the gap between the arrays instead: it removes the M1M2 via that joins
the array's met1 stub to the comparator's met2 riser, and adds a met1 strap and
a met1-to-met5 stack on the array side, the riser carried on with a
met2-to-met5 stack on the comparator side, and a 1.6 µm met5 bridge between
them (N at y 211, P at y 218.3 in the core's frame, clear of the comparator
clock's met5). No device changes, so the schematic is unchanged. It edits
`sar:layout` and `sar:layout_hv` alike, refuses to run twice, and before it
draws anything checks every new shape against the metal of other nets, at the
core's level and inside its cells, and stops with the offending object.

| Check (7 Dec 2026) | `sar:layout` | `sar:layout_hv` |
|---|---|---|
| Pegasus LVS of the core as committed (`--blackbox sarcta__C0`; `layout_hv` with `--sch-views schematic_hv`) | MATCH | MATCH |
| The same after the bridge | MATCH | MATCH |
| Pegasus DRC after the bridge, real violations | 0 | 0 |
| Antenna, each comparator input gate, partial side-area ratio: met4 / met5 | 23,604 → 13.3 / 47 | 23,604 → 13.3 / 47 |

| Check (8 Dec 2026, with the decoupling and the met1 under the arrays) | `sar_macro`, `sar_macro_r` | `sar_macro_hv`, `sar_macro_hv_r` |
|---|---|---|
| Pegasus LVS (`--blackbox sarcta__C0`; hv with `--sch-views schematic_hv`) | MATCH, 34 ports; 496 decoupling fingers against 8 devices, reduced to 1 : 1 | MATCH, 34 ports (the same) |
| Pegasus DRC, real violations | 0 (17 fill rules: 11 density rules and the 6 `oldfill.2` warnings; poly's local minimum is met now) | 0 (the same) |
| ChipFoundry FEOL / BEOL / off-grid decks on the exported GDS | 0 / 0 / 0 | 0 / 0 / 0 |
| Extraction (`run_pex.sh … --gnd vssa --filter-source "C (CP)"`) | 630 FETs, 716 MIM caps, 44.0k C, 33.8k R | 632 FETs, 718 MIM caps, 43.9k C, 33.8k R |
| Top-plate capacitance to `vssa`, `vdda` and `vref` (extracted; P / N) | 139.93 / 139.77 fF (139.90 / 139.74 without the met1 under the arrays) | 140.77 / 140.61 fF (140.74 / 140.58) |
| Antenna (partial side-area model), the decoupling's gate net, li1 / met1 / met2 / met3 / met4 | 0.007 / 0.025 / 0.030 / 0.016 / 0.064 (limits 75 / 400 / 400 / 400 / 6,832); no other net changes, and `vssa` at met4 (19,378 against 12,688 before) now passes on the devices' diffusion; the met1 under the arrays changes no ratio | the same |
| `check_views.py` | LEF, 4 liberty files, stub, CDL and GDS labels agree | the same |

**Two macros on one chip.** Both options use the cell names `sar`, `cdac_8b`,
`bootstrap_sw` (and others) with different contents. The export renames every
cell below a macro's top `<macro>__<cell>`, in the GDS and in the CDL. Across
the four exported macros no cell name occurs twice (534 cells), and no CDL
subckt either. A test top holding `sar_macro` and `sar_macro_hv` 60 µm apart,
with a `vssa` strap of each joined on met5, is LVS MATCH cell for cell. The
join matters: the substrate is one region under both macros, and with the two
grounds apart Pegasus reports "Stamping conflict in SCONNECT", gives the
substrate to one of them, and the other macro's cells each get an extra pin.
The chip's power grid joins them in metal.

**Regenerate** (from a directory whose `cds.lib` includes `analog/cadence/cds.lib`;
`macro/sar_ant_bridge.il` is already applied to the committed core):
```
MACRO_DIR=$PWD/macro MACRO_VIEW=layout    virtuoso -nograph -replay macro/sar_macro.il
MACRO_DIR=$PWD/macro MACRO_VIEW=layout_hv virtuoso -nograph -replay macro/sar_macro.il
MACRO_DIR=$PWD/macro MACRO_VIEW=layout    MACRO_VARIANT=r virtuoso -nograph -replay macro/sar_macro.il
MACRO_DIR=$PWD/macro MACRO_VIEW=layout_hv MACRO_VARIANT=r virtuoso -nograph -replay macro/sar_macro.il
./run_lvs.sh sar_adc sar_macro --blackbox sarcta__C0
./run_lvs.sh sar_adc sar_macro_hv --blackbox sarcta__C0 --sch-views schematic_hv   # and the _r cells
./run_drc.sh sar_adc sar_macro                                                     # each cell
./netlist_spectre.sh sar_adc sar_macro_hv runs/sar_macro_hv.sch.scs spectre cmos_sch cmos.sch schematic_hv schematic veriloga
./run_pex.sh sar_adc sar_macro --gnd vssa --filter-source "C (CP)"
LVS_SCH_VIEWS=schematic_hv ./run_pex.sh sar_adc sar_macro_hv --gnd vssa --filter-source "C (CP)"
AFE_NAME=sar_macro    SCH=runs/pex/sar_macro/sar_macro.sch.scs macro/export_macro.sh --cell sar_macro --cell sar_macro_r
AFE_NAME=sar_macro_hv SCH=runs/sar_macro_hv.sch.scs            macro/export_macro.sh --cell sar_macro_hv --cell sar_macro_hv_r
```
`run_pex.sh` netlists the schematic with the plain view list, so for the hv macro
the schematic netlist the export reads comes from `netlist_spectre.sh` with
`schematic_hv` first.

The timing arc clk → `latch_out` in the liberty files (rising edge of `clk`),
rise / fall: 3.1 / 2.9 ns at tt 25 °C, 3.0 / 2.8 ns at tt 100 °C, 5.1 / 4.7 ns
at ss 100 °C 1.60 V and 2.0 / 1.8 ns at ff 100 °C 1.95 V: Spectre delays of
the core's schematic (comparator, buffers, latch and output driver) with the
inputs at a 0.9 V common mode, 5 mV apart, into 20 fF, times 1.6 for the
wiring an extraction adds.
**Below an input common mode of about 0.8 V the decision takes tens of ns**,
which a library cannot express; the inputs' common mode must stay above that.

**Trim sense.** The core's `trima` loads its `vn` side, so raising `trima`
lowers the threshold on vp − vn: the opposite of `sar_afe`. With the tape-out
branch's `sarlogic`, the chip connects `.trima(trimb)`, `.trimb(trima)` at the
macro. The macros keep the core's pin names and sense.

Not done: the Innovus smoke test of these views.

**How long `sample` may stay high (8 Dec 2026).** This is the thick-oxide
bootstrapped switch as it is in `sar_macro_hv` and in every macro built on it.
While `sample` is high the boosted gate of each sampling switch leaks down, on
hot silicon fast enough to matter. Spectre on the netlist of `sar_macro_hv`'s
schematic, sf and ff (in this model library the first letter is the PMOS),
1.6 to 1.95 V; a conversion after a long sampling against the same conversion
after the usual 1.6 µs, and a second set in which `vp` moves by 100 mV halfway
through the sampling. The extracted netlist of `sar_macro_hv` gives the same
gate drives to 0.05 V and the same conversion errors to 0.005 LSB at the eight
points run on it (70 and 300 µs at sf 125 °C, 150 and 300 µs at ff 125 °C, 300
and 600 µs at sf 85 °C, 0.6 and 1.2 ms at ff 85 °C):

| | sf 125 °C | ff 125 °C | sf 85 °C | ff 85 °C |
|---|---|---|---|---|
| Gate drive (gate minus input) of a switch with its input at the supply: 1.62 V when `sample` rises, falling by | 8.6 mV/µs | 4.5 | 2.3 | 1.1 |
| An input at the supply that moves is still followed after | 80 µs | 200 µs | 350 µs | 600 µs |
| ... and no longer after | 120 µs | 350 µs | 600 µs | 1.2 ms |
| A steady input: conversion within 0.05 LSB of the usual one up to | 600 µs | 600 µs | 5 ms | 5 ms |

When the drive is down to about 0.7 V the gate collapses to about 0.3 V under
the supply and stays there: the switch is then a plain NMOS that still passes
inputs below about two thirds of the supply (slowly, between 120 and 600 µs at
sf 125 °C) and nothing above. A plate that was on its input when the switch
died holds it and drifts by 1.1 mV per ms at 125 °C (0.2 at 85 °C): 0.10 LSB
after 1.2 ms, 0.20 after 2.4 ms, 0.43 after 5 ms with the input at the supply.
So a sampling longer than the second row does not take the input "at its
falling edge" for inputs in the upper part of the range: it holds what the
input was when the switch died. The logic holds `sample` for one period of
the sampling divider in a conversion (1.6 µs at reset, 51 µs with
`adc_samplediv` at 255 and a 10 MHz clock): below every limit. A calibration
holds it for 41 periods (66 µs at reset, 262 µs at 32, 2.1 ms at 255): past the
limit on hot silicon from 32 on, which is harmless as long as the calibration's
inputs do not move while it runs (it compares two plates that already hold
the same voltage).

## The macro with an on-chip zero: `sar_macro_z` (8 Dec 2026)

`sar_macro_z` is `sar_macro_hv` with a zero input made inside the chip, so that
the converter's offset can be measured, and its comparator trimmed, without a
switch on the board. Outline, pins and supplies are `sar_macro_hv`'s; two
digital pins are added (`ASIC_ours/macros/sar_macro_z/README.md` has the pins
and the rule for the logic). It also holds a sample better over a long
conversion than `sar_macro_hv`, and reads inputs at ground with less error at
the sf corner; both follow from where the zero is made.

**Where the zero is made, and why.** A zero needs the two capacitor arrays
on one voltage. The obvious place is the top plates. Three kinds of switch
there were simulated on the team's netlists (Spectre, 15 conversions each at
tt/ss/ff/fs/sf, -40/27/125 °C, 1.6/1.8/1.95 V, against `sar_macro_hv` with the
same inputs; the difference is that of the residue left on the top plates after
the last bit, plus the code difference):

| Switch on the top plates | Zero | Normal conversions against `sar_macro_hv` |
|---|---|---|
| Thick-oxide PMOS to `vdda` and between the plates | within 0.07 mV | within 0.08 LSB, except with both inputs near `vdda`: up to -7.9 LSB at 125 °C (-0.3 to -1 LSB at 27 °C on fast silicon). The zero conversion itself reads 119 to 126 at 125 °C |
| Two of the team's NMOS switches, from the `vn` pad | within 0.21 mV | within 0.04 LSB, except at sf with the P input at 0 V: +1.0 to +1.3 LSB |
| The same joined by a floating node; with a third in series; a tenth of the width | 0.4 mV; 0.3 mV; -6.7 mV at ss 125 °C | the same exception: +0.8 to +1.1; +0.7 to +0.9; +0.30 to +0.38 LSB |

The causes are in the core's own switching. Every conversion moves the top
plates by up to a quarter of the reference around the sampled value, so a
plate goes above the supply when both inputs are near it, and a PMOS there
(channel and well diode) conducts. And at the first bit the P plate dips
before it rises: the MSB driver lifts 128 unit capacitors through its PMOS
more slowly than bit 6's NMOS drops 64, so with the P input at 0 V the plate
is at -0.4 V (tt) to -0.65 V (sf) for some tens of ns, and any NMOS on it with
its gate at 0 V conducts. The core's own sampling switch does so too:
`sar_macro_hv` reads 2 for an ideal 0 there at sf (round 4's "charge injection
at the bottom of the range"). So nothing is added to the top plates.

**The circuit.** Three more of the team's thick-oxide bootstrapped switches
(`bootstrap_sw:layout_hv`, the cell the core holds twice, as it is) in series
with the inputs, at the macro's own level:

| Instance | From | To | Enable |
|---|---|---|---|
| `XMA` | pin `vp` | `vpi`, the P array's own sampling switch | pin `samplep` |
| `XMN` | pin `vn` | `vni`, the N array's own sampling switch | pin `sample` |
| `XMB` | pin `vn` | `vpi` | pin `samplez` |

`sample` also drives the core, as before. With `samplep` the macro converts
vp − vn. With `samplez` both arrays sample the `vn` pad through their own
sampling switches: 0 V differential at the pad's common mode, with the
sampling switches' own injection mismatch in the result, as with a board
short. In hold, a second open switch stands between each array's switch and
the pad.

**The core copy.** The core's input wires must stop short of the macro's edge.
`macro/sar_z_core.il` makes `sar_adc/sar_z`, a copy of `sar:layout_hv` in
which, per input, the met3 line from the left edge to x = 24.3, its pin and
label, and the six vias onto the met1 stub at the array's `vin` pin are
removed and the stub (x 23.7 to 26.898) becomes the pin. Schematic and symbol
are copies of `sar`'s. Nothing right of x = 23.7 changes; the analog team's
cells are not touched.

**The layout** (`macro/sar_macro_z.il`: `sar_macro.il` on `sar_z`, plus the
zero; the core's frame, the macro adds (6.7, 70.04)):
- `XMA` in the free block above the comparator (between the `sample` met3 at
  y 253.5 and `ctlp<7>` at y 293.9), `XMN` its mirror image below the
  comparator (about y = 214.655, the middle of the gap between the arrays),
  `XMB` above `XMA` (over `ctlp<4>`, y 353.5). All mirrored in x, in and out
  pins towards the arrays.
- The macro's `vp` and `vn` pins are met3 on the left edge where
  `sar_macro_hv` has them. Four met3 wires run along the gap between the
  arrays, which is empty on every layer: the two pad wires on the inner
  tracks (4.0 µm from the top-plate lines), `vpi` and `vni` on the outer ones
  (2.8 µm), then up or down at x 198 to 200 to the switches. `vn` reaches
  `XMB` on met4 over the P-side wires.
- `samplep` and `samplez`: met3 tracks from the right edge (y 317.22 and
  415.14 µm in the macro), met2 up to the `en` pins. `XMN`'s `en` hangs on
  the core's own `sample` line to the N array.
- `vdda` and `vssa` of the three switches: met1 to the right-hand straps.
- Fill blocks (diffusion to met4) over the three switches, and deliberately
  not on met5: the macro adds no met5, the LEF's met5 obstruction is
  `sar_macro_hv`'s and covers the three switches (no route can cross them), so
  only the chip's met5 fill can lie over them: a few fF on each switch's 269 fF
  boost capacitor, alike on the three (the core's own two switches have the
  met5 block). A later regeneration can extend the two layers if the met5
  density of a build allows it.
- Before drawing, the script checks each of its 161 shapes, grown by the
  layer's spacing, against all metal of other nets through the hierarchy and
  stops with the offending object.

| Check | `sar_macro_z` | `sar_macro_z_r` |
|---|---|---|
| Pegasus LVS (`--blackbox sarcta__C0 --sch-views schematic_hv`) | MATCH, 36 ports | MATCH, 36 ports |
| The same GDS against a source netlist with `XMB`'s input moved from `vn` to `vp` (negative control) | MISMATCH | |
| Pegasus DRC, real violations | 0 (the 17 fill rules of `sar_macro_hv`) | 0 (the same) |
| ChipFoundry FEOL / BEOL / off-grid decks on the exported GDS | 0 / 0 / 0 | 0 / 0 / 0 |
| Extraction (`run_pex.sh … --gnd vssa --filter-source "C (CP)"`) | 662 FETs, 733 MIM caps, 45.2k C, 34.3k R | |
| `check_views.py` | LEF, 4 liberty files, stub, CDL and GDS labels agree | the same |

The schematic check reports two warnings, "shorted output" on `XMA` and `XMB`:
the two switches' outputs are on one net by design (never enabled together).

**Extracted capacitances** (to all other nets; `sar_macro_hv` in brackets):

| Net | Total | Of which |
|---|---|---|
| Top plates, P / N, to everything but their own bottom plates | 147.5 / 147.6 fF (146.4 / 146.3) | to `vssa`, `vdda`, `vref`: 138.4 / 138.3 (140.7 / 140.6); to `vpi` / `vni`: 4.1 / 4.1 |
| `vpi` / `vni` | 61.4 / 45.1 fF | to the pad wire beside it 21.6 / 21.9, to `vref` 25.1 / 16.5 |
| `vp` / `vn` pins | 45.1 / 63.9 fF (17.5 / 17.5) | |
| `sample`, `samplep`, `samplez` wire | 71.2, 9.7, 9.3 fF (`sample` 68.5) | |

The top plates gain 1.1 fF of 9.8 pF: 0.014 LSB at full scale.

**What the simulations show** (Spectre, the netlist of the macro's schematic
against `sar_macro_hv`'s; `LSB` = 2 × supply / 256):

| | Result |
|---|---|
| Normal conversions, 12 inputs × 45 combinations | within +0.14 LSB of `sar_macro_hv` (largest at ff 125 °C, P input at 0 V, where this macro leaks less); at sf with the P input at 0 V -0.37 to -0.61 LSB at -40 and 27 °C: `sar_macro_hv` reads 2 LSB high there, this macro 1.4 to 1.6 |
| Zero conversions (`vn` at 0.8 to 1.46 V, `vp` anywhere), 45 combinations | code 127; plates within 0.30 mV of each other at the first decision; within 0.65 mV (0.06 mV typical) of a conversion with both pads on that voltage |
| A known offset (28 mV in series with the comparator input, bench only), 5 combinations | the zero conversion reads it (code 129, 130 at 1.6 V) and agrees with `sar_macro_hv` with its pads shorted within 0.02 LSB |
| The calibration sequence with that offset, zero set and the pads 0.6 V apart, 3 combinations | ends on the same trim code as `sar_macro_hv` with its pads shorted (18 at tt, 20 at ss -40 °C 1.6 V, 16 at ff 125 °C 1.95 V); conversions after it read 128 |
| 15 kΩ in each input and 2 pF at each pin, 4 combinations | within 0.16 LSB of `sar_macro_hv` (sf, P input at 0 V: -0.37) |
| A long conversion (half period 3.2 µs), ideal residue known | at ff 125 °C `sar_macro_hv` is 0.5 to 0.75 LSB off after the hold, this macro under 0.05; at ff 85 °C 0.14 to 0.2 against under 0.02 |

**Extracted conversions** (Spectre APS on the Quantus netlists of both macros,
extracted with the corrected flow, see "Transistor sizes in the extracted
view" above; the same controller; 15 kΩ in series with each input and 2 pF at
each pin; `sar_macro_hv`'s "zero" is a conversion with both pads on `vn`'s
voltage; codes are `sar_macro_z` / `sar_macro_hv`, then the difference of
code × LSB + residue):

| Corner | Normal, ideal 170 | Zero, pads 1.07 to 1.30 V apart (`vp` at 0 V) | Bottom of the range (`vp` 0 V, `vn` at the supply) | Below mid-scale, ideal 85 |
|---|---|---|---|---|
| tt 27 °C 1.8 V | 171 / 171, -0.010 LSB | 128; plates 0.155 mV apart (`sar_macro_hv`, pads shorted: 0.202) | 0 / 0, +0.020 LSB | 84 / 84, -0.017 LSB |
| ss -40 °C 1.6 V | 171 / 171, -0.062 | 128; 0.122 mV (0.319) | 0 / 0, +0.061 | 84 / 84, -0.053 |
| ff 125 °C 1.95 V | 171 / 171, -0.005 | 128; 0.171 mV (0.190) | 0 / 0, +0.098 | 84 / 84, -0.006 |
| sf -40 °C 1.6 V | 171 / 171, -0.001 | 128; 0.139 mV (0.211) | 0 / 0, -0.204 | 84 / 84, -0.016 |

On the extracted netlists every normal conversion is within 0.25 LSB of
`sar_macro_hv` and every zero within 0.2 mV. The codes are one off the ideal on
both macros alike: the extraction's gain error of about +1.5 % (top-plate
parasitic), which also puts both 1.4 to 1.6 LSB below the nominal ideal at the
bottom of the range. There, at sf, this macro is 0.20 LSB below `sar_macro_hv`
because it draws less through its off switches when the bit drivers pull the P
plate to -0.64 V: against each macro's own tt value scaled by the supply
`sar_macro_hv` is 7.7 mV (0.62 LSB) high and this macro 4.9 mV (0.39 LSB).
"Toward the ideal, never further" is a statement about the schematic tables
(stiff sources, no gain error); on the extracted netlists the statement is
"within 0.25 LSB". An independent review ran its own extracted set and found
the same residues to 0.004 mV. Tables made before 8 Dec 17:20 (in earlier
versions of this file: tt and ss, stiff sources) came from netlists with the
sampling transistors 2.5 times too narrow in both macros.

**Order of the three sampling edges** (schematic, tt, ss -40 °C 1.6 V,
ff 125 °C 1.95 V, sf -40 °C 1.6 V, fs 125 °C 1.6 V; seven conversions each;
`samplep`/`samplez` falling 1, 2 and 5 ns after and before `sample`): the
effect is a step, not a slope: 1, 2 and 5 ns give the same shift to 0.05 mV.
With the two enables after `sample` (the array's own switch opens first) the
converter's offset moves by +0.20 to +0.73 mV, the same in normal and zero
conversions to 0.10 mV. With them before, by -0.24 to -1.26 mV, 0.8 mV of it
dependent on the input; zero and normal conversions agree to 0.21 mV. With one
before and one after, the zero misses the normal conversions' offset by up to
2.0 mV (0.14 LSB). No code changed except one conversion on a code edge.
The request to the build: the three falling edges within 5 ns at the macro's
pins, both enables on the same side of `sample`, best after it.

**The sampling phase** (schematic; each conversion against the same one at the
reset value's 1.6 µs; ss -40 and 125 °C 1.6 V, tt; five conversions each, one a
zero after a full-scale conversion):

| Source | Sampling | `sar_macro_hv` | `sar_macro_z` |
|---|---|---|---|
| stiff | 0.4 µs | 0.07 to 0.20 LSB off on slow silicon, 0.00 at tt | 0.23 to 0.45 at ss -40 °C, 0.39 to 1.20 at ss 125 °C, 0.00 at tt; a zero's plates 1.4 to 4.2 mV apart |
| stiff | 0.8 µs | 0.00 | 0.00; zero within 0.35 mV |
| 15 kΩ + 2 pF at each pin | 0.4 µs | 9 to 31 LSB off | 10 to 38 LSB off |
| 15 kΩ + 2 pF | 0.8 µs | 1.1 to 4.2 LSB off | 1.4 to 6.0 LSB off; zero 1.0 to 1.5 mV |

So: 0.8 µs (`adc_samplediv` ≥ 4 at 10 MHz) is enough with a low-impedance
source, for both macros; with 15 kΩ in the source the reset value 8 is needed,
for both; this macro, with two switches in series, is the further from
settled whenever the time is short (its time constant with a 15 kΩ source is
about 11 % longer). The independent review's 24 runs with a 150 Ω source: at
0.4 µs on slow silicon -0.40 to -0.74 LSB for `sar_macro_hv` and -0.89 to
-1.47 LSB for this macro, a zero after a full-scale conversion up to 9.1 mV
off; at 0.8 µs both within 0.01 LSB and the zero within 0.05 mV.

**Antenna** (`ASIC_ours/openframe/signoff/antenna_adc.py` on the exported GDS
alone): 186 net-layer pairs, 20 over their limit, and they are the 20 of
`sar_macro_hv` checked the same way: the four of the array's termination driver
(met2 35,971, met3 34,369, with 5.76 µm² of diffusion: the known item of the
thick-oxide macro) and the sixteen `ctl` pins' met3 on their bare gates
(946.7), which a chip closes when the driving cell's diffusion joins. No net of
the zero is over: `sample` has 2.4 µm² of gate, `samplep` and `samplez` 0.8 µm²
each with 97 µm² of met3 side area (ratio 121), and `vp`, `vn`, `vpi`, `vni`
carry no gate.

**What stays as it is.** The first-bit dip of the P plate is the core's; this
macro only limits what it draws. A zero conversion needs the `vn` pad where a
normal conversion works. The switches are the team's cell at its own
conditions (thick oxide, boosted gate at most the input plus the supply); the
comparator sees the plates exactly as in `sar_macro_hv`.

**Regenerate** (after the core is as committed):
```
virtuoso -nograph -replay macro/sar_z_core.il
MACRO_DIR=$PWD/macro virtuoso -nograph -replay macro/sar_macro_z.il
MACRO_DIR=$PWD/macro MACRO_VARIANT=r virtuoso -nograph -replay macro/sar_macro_z.il
./run_lvs.sh sar_adc sar_macro_z --blackbox sarcta__C0 --sch-views schematic_hv     # and sar_macro_z_r
./run_drc.sh sar_adc sar_macro_z
./netlist_spectre.sh sar_adc sar_macro_z runs/sar_macro_z.sch.scs spectre cmos_sch cmos.sch schematic_hv schematic veriloga
LVS_SCH_VIEWS=schematic_hv ./run_pex.sh sar_adc sar_macro_z --gnd vssa --filter-source "C (CP)"
AFE_NAME=sar_macro_z SCH=runs/sar_macro_z.sch.scs macro/export_macro.sh --cell sar_macro_z --cell sar_macro_z_r
```

## `sar_macro_zb`: `sar_macro_z` with the bottom of the range repaired (8 Dec 2026)

`sar_macro_zb` is `sar_macro_z` plus one transistor, for the error the section
above calls "the first-bit dip": with vp below vn the P array's MSB bottom
plate (128 units) rises through its driver's 0.55 µm PMOS while bit 6's (64)
falls through an NMOS, the P top plate dips by about a quarter of the
reference, and with the P input near 0 V it goes below ground, where the off
sampling switch conducts into it. Outline, the 36 pins and the rule for the
logic are `sar_macro_z`'s (`ASIC_ours/macros/sar_macro_zb/README.md`).

**The circuit.** A `pfet_01v8`, 1.0 / 0.15 µm, from `vref` to the P array's MSB
bottom plate, gate on `ctlp<7>`: a second pull-up beside the driver's own PMOS,
on that one plate only. The N array needs none: its MSB plate falls through an
NMOS.

**The cells** (ours; the team's are not edited):

| Cell | What | Made by |
|---|---|---|
| `cdac_8b_b` | a copy of `cdac_8b:layout_hv` (schematic, symbol) with one more pin, `vbottom<7>`: a pin shape and label on the last 0.9 µm of the MSB driver's existing met2 output line. No conductor added or moved | `macro/sar_zb_core.il` |
| `sar_zb` | `sar_z` with `cdac_8b_b` as its P array (the N array is still `cdac_8b`) and that net out as the met2 pin `vb7p` | the same |
| `sar_macro_zb`, `sar_macro_zb_r` | `sar_macro_z` on `sar_zb`, plus the transistor `PMB` | `macro/sar_macro_zb.il` (`BOOST_W`, default 1.0; 0 leaves the transistor out) |

**The layout** (the core's frame): `PMB` stands at (209.0, 295.6), right of the
P array and just above the core's `ctlp<7>` line, in the block the zero's
switches leave free. Gate: met1 down onto the `ctlp<7>` met3 line with a via
stack. Drain: met2 up 1.5 µm, then met3 9 µm left to the `vb7p` pin at the
array. Source and well: met1 to the right-hand `vref` strap, with three via
stacks. A fill block (diffusion to met4) over it. The script checks each shape
against other nets' metal before drawing, as `sar_macro_z.il` does.

**The width** (schematic; the P plate's lowest point with the P input at 0 V,
its highest with both inputs at the supply):

| `PMB` | sf -40 °C 1.6 V, lowest; reading | tt, lowest | fs 125 °C 1.95 V, highest |
|---|---|---|---|
| none (`sar_macro_z`) | -0.71 V; 1.6 LSB high | -0.51 V | supply + 0.49 V |
| 0.6 µm | -0.60 V; 0.1 LSB | -0.07 V | + 0.76 V |
| 1.0 µm | -0.43 V; 0.02 LSB | -0.02 V | + 0.85 V |
| 1.4 µm | -0.29 V; 0.02 LSB | -0.02 V | + 0.94 V |

1.0 µm clears the conduction at the worst corner with margin for what the
wiring adds to the plate's rise; more width only raises the last column.

| Check | `sar_macro_zb` | `sar_macro_zb_r` |
|---|---|---|
| Pegasus LVS (`--blackbox sarcta__C0 --sch-views schematic_hv`) | MATCH, 36 ports (`cdac_8b_b` matched as a cell, 16 ports) | MATCH, 36 ports |
| The same GDS against a source netlist with `PMB`'s gate on `ctlp<6>` (negative control) | MISMATCH | |
| Pegasus DRC, real violations | 0 (the 17 density and fill rules of `sar_macro_z`) | 0 (the same) |
| ChipFoundry FEOL / BEOL / off-grid decks on the exported GDS | 0 / 0 / 0 | 0 / 0 / 0 |
| Extraction | 663 FETs, 733 MIM caps, 45.3k C, 34.3k R; every MOS at its extracted width | |
| `signoff/antenna_adc.py` on the macro alone | 190 net-layer pairs, 20 over: the four of the array's termination driver and the sixteen bare `ctl` pins, as `sar_macro_z` (`ctlp<7>` now has 0.30 µm² of gate instead of 0.145) | the same |
| `check_views.py` | LEF, 4 liberty files, stub, CDL and GDS labels agree | the same |
| LEF and liberty against `sar_macro_z`'s | the LEF differs in `ctlp[7]`'s antenna figures only; the liberty in `ctlp[7]`'s capacitance (0.0130 pF for 0.0107) and one pin by 0.0001 pF | |

**What the simulations show.** Schematic (the netlist of the Virtuoso
schematic against `sar_macro_hv`'s; 15 conversions × tt/ss/ff/fs/sf ×
-40/27/125 °C × 1.6/1.8/1.95 V; the first letter of `sf` and `fs` is the
PMOS):

| | `sar_macro_hv` | `sar_macro_z` | `sar_macro_zb` |
|---|---|---|---|
| Worst error against the ideal | +2.85 LSB (sf 125 °C 1.6 V, P input at 0 V) | +2.86 LSB there | 0.14 LSB anywhere |
| Normal conversions against `sar_macro_hv` | | within +0.14 LSB, and 0.4 to 0.6 LSB lower at sf -40 and 27 °C with the P input at 0 V | within +0.13 / -0.07 LSB, and 1.8 to 2.85 LSB lower at sf with the P input at 0 V (the ideal) |
| Zero conversions | | code 127; plates within 0.30 mV | the same |
| P plate, lowest | -0.71 V | -0.74 V | -0.43 V (sf -40 °C 1.6 V); -0.02 V at tt |
| P plate, highest | supply + 0.49 V | + 0.49 V | + 0.85 V (fs 125 °C 1.95 V, both inputs at the supply; + 0.62 V at tt 125 °C; + 0.45 V at tt 27 °C as `sar_macro_hv`) |

The peak in the last row: at fs 125 °C 1.95 V with both inputs at the supply
the P plate is above supply + 0.7 V for 13 to 17 ns and above + 0.5 V for 28
to 37 ns of such a conversion; `sar_macro_hv` is above + 0.3 V for 0.77 µs of
it and never above + 0.5 V. The plate is the gate of a thin-oxide comparator
transistor; nothing on it conducts upward (no PMOS, no well on the plate).

Extracted (Spectre APS on the Quantus netlists of the three macros as
extracted, 15 kΩ in each input and 2 pF at each pin; `sar_macro_hv`'s "zero"
is a conversion with both pads on `vn`'s voltage). `sar_macro_zb` against
`sar_macro_z` / against `sar_macro_hv`, in LSB (code × LSB + residue); the
codes are the same on all three in every cell of the table but one, noted:

| Corner | Normal (171) | Zero, pads over 1 V apart | Below mid-scale (84) | Bottom of the range (P input 0 V, N at the supply) | P plate's lowest point there |
|---|---|---|---|---|---|
| tt 27 °C 1.8 V | 0.000 / -0.010 | 128; plates 0.155 mV apart, as `sar_macro_z` | 0.000 / -0.017 | 0.000 / +0.020 | -0.006 V (`sar_macro_z` -0.328 V) |
| ss -40 °C 1.6 V | 0.000 / -0.062 | 128; 0.123 mV | 0.000 / -0.053 | 0.000 / +0.061 | -0.005 V (-0.451 V) |
| ff 125 °C 1.95 V | 0.000 / -0.005 | 128; 0.171 mV | -0.017 / -0.023 | -0.018 / +0.079 | -0.007 V (-0.153 V) |
| sf -40 °C 1.6 V | 0.000 / -0.001 | 128; 0.139 mV | 0.000 / -0.016 | -0.381 / -0.585 | -0.322 V (-0.636 V) |
| sf 125 °C 1.6 V | not run | 128; as `sar_macro_z` to 0.001 mV | -0.001 / -0.020 | -1.153 / -1.149 | -0.030 V (-0.497 V) |
| fs 125 °C 1.95 V, inputs at the supply | +0.009 against `sar_macro_hv` | both pads at the supply: 128, 0.001 LSB apart | 1.90 V / 1.95 V: -0.125 against `sar_macro_hv` (code 124 with +5.8 mV against 125 with -7.5 mV) | | highest: supply + 0.73 V (`sar_macro_hv` + 0.43 V) |

Where nothing conducts the booster changes no residue by more than 0.02 LSB,
and at tt and ss by less than 0.005 mV. The cells that differ are the ones
it is for, the bottom of the range at sf: the P plate stays at -0.32 V
(-40 °C) and -0.03 V (125 °C) instead of -0.64 and -0.50 V, and the residue
is on the same macro's tt value scaled by the supply:

| Bottom of the range at sf, 1.6 V: distance from the macro's own tt value × 1.6 / 1.8 | `sar_macro_hv` | `sar_macro_z` | `sar_macro_zb` |
|---|---|---|---|
| -40 °C | +7.7 mV (0.62 LSB) | +4.9 mV (0.39 LSB) | +0.1 mV (0.01 LSB) |
| 125 °C | +15.0 mV (1.20 LSB) | +14.8 mV (1.18 LSB) | +0.4 mV (0.03 LSB) |

What must be read with it: the extraction has a gain error of about +1.5 %
(top-plate parasitic), which makes every code below mid-scale read low, by up
to 2 LSB at the bottom of the range. The error the booster removes has the
other sign, so in `sar_macro_hv` and `sar_macro_z` on sf silicon it hides part
of the gain error for conversions with the P input near 0 V. Against the
NOMINAL ideal at that conversion the three are at -1.36 / -1.57 / -1.95 LSB
(-40 °C) and -0.78 / -0.77 / -1.93 LSB (125 °C): this macro is the furthest,
by the amount it repairs, and it is the same at every corner (-1.96 at tt,
-1.88 at ss, -1.99 at ff, where the other two are within 0.1 LSB of it). On
the schematic tables, which have no gain error, it is the one that is right.
A gain error is constant and a two-point calibration removes it; the error at
a P input near ground depends on process and temperature (none at tt, ss and
ff) and nothing in firmware can remove it.

**Regenerate** (after `sar_z_core.il`):
```
MACRO_DIR=$PWD/macro virtuoso -nograph -replay macro/sar_zb_core.il
MACRO_DIR=$PWD/macro virtuoso -nograph -replay macro/sar_macro_zb.il
MACRO_DIR=$PWD/macro MACRO_VARIANT=r virtuoso -nograph -replay macro/sar_macro_zb.il
./run_lvs.sh sar_adc sar_macro_zb --blackbox sarcta__C0 --sch-views schematic_hv     # and sar_macro_zb_r
./run_drc.sh sar_adc sar_macro_zb
./netlist_spectre.sh sar_adc sar_macro_zb runs/sar_macro_zb.sch.scs spectre cmos_sch cmos.sch schematic_hv schematic veriloga
LVS_SCH_VIEWS=schematic_hv ./run_pex.sh sar_adc sar_macro_zb --gnd vssa --filter-source "C (CP)"
AFE_NAME=sar_macro_zb SCH=runs/sar_macro_zb.sch.scs macro/export_macro.sh --cell sar_macro_zb --cell sar_macro_zb_r
```

## Substrate tie strips: `sar_macro_zs` and `sar_macro_zbs` (8 Dec 2026)

`sar_macro_zs` is `sar_macro_z`, and `sar_macro_zbs` is `sar_macro_zb`, with
two bars of substrate tie on `vssa`, one down each side of the macro
(`ASIC_ours/macros/sar_macro_zs/README.md`). No device, no pin, nothing on
met2 or above: the schematic, the CDL, the LEF and the behavioural model are
the parent's.

**Why.** The circuit band (y 75 to 494 µm) has the decoupling rows above and
below it, with body ties on `vssa` along their full width. Left of the outer
`vssa` strap (x 0 to 7.7 µm) and right of the other (x 285.3 to 293.8 µm)
nothing was drawn below met3: on those two sides the nearest substrate ties
of a chip are the standard-cell rows' own, 10 µm outside the macro, on the
digital ground.

**What.** `macro/sar_guard.il`, loaded by `sar_macro_z.il` and
`sar_macro_zb.il` and run with `MACRO_GUARD=1` (the cell's name then gets an
`s`): in each margin one bar, 3 µm wide (x 2 to 5 µm and 288.8 to 291.8 µm),
y 1.0 to 568.3 µm, of tap, p-implant, licon (five across, a row every
2.4 µm), li1, mcon and met1, joined in met1 to the two `vssa` strap stacks
that each decoupling row already has. With the rows' ties this is a ring of
ties on the macro's own ground round the band. `latch_out` leaves the core on
met1 across the right-hand bar: the script finds every met1 crossing (at any
level of the hierarchy) and interrupts the bar's met1 and mcon 1 µm either
side of it; tap and li1 run on underneath. It stops if a margin holds
anything below met1, or if the strap stacks are not where it expects them.
Without the switch both generators make their cells as before (same shape
counts: 19,713 and 19,734).

| Check (8 Dec 2026) | `sar_macro_zs`, `sar_macro_zs_r` | `sar_macro_zbs`, `sar_macro_zbs_r` |
|---|---|---|
| Pegasus LVS (`--blackbox sarcta__C0 --sch-views schematic_hv`) | MATCH, 36 ports, both | MATCH, 36 ports, both |
| The generator with `GUARD_NEG=1` (one joint drawn a strap too far, into the `vdda` stack): LVS | MISMATCH | |
| Spectre netlist of the schematic against the parent's, names apart | 0 differing lines | 0 differing lines |
| Pegasus DRC, real violations | 0 (the parent's 17 density and fill rules), both | 0 (the same), both |
| ChipFoundry FEOL / BEOL / off-grid decks on the exported GDS | 0 / 0 / 0, both | 0 / 0 / 0, both |
| Extraction | 662 FETs, 733 MIM caps, 46.1k C, 42.6k R (parent 45.2k C, 34.3k R) | 663 FETs, 733 MIM caps, 46.2k C, 42.6k R (45.3k C, 34.3k R) |
| Extracted capacitances against the parent's | top plates unchanged to 0.01 fF; `vp`, `vn` +0.26 fF; each digital pin that crosses the right bar +0.12 fF; `latch_out` +0.20 fF; `vref` +64 fF to `vssa` | the same |
| `signoff/antenna_adc.py` on the macro alone | 186 net-layer pairs, 20 over: the parent's items and ratios | 190 pairs, 20 over: the parent's |
| `check_views.py`; LEF and liberty against the parent's | AGREE; the LEF is the parent's but for the name; 32 pin capacitances of the liberty differ, by at most 0.26 fF | the same |
| Extracted conversions, tt 27 °C 1.8 V and sf -40 °C 1.6 V, 15 kΩ sources, four each (171, a zero, 84, the bottom of the range) | codes, residues and plate minima equal `sar_macro_z`'s to 0.001 mV | equal `sar_macro_zb`'s to 0.001 mV |

The 64 fF between `vref` and `vssa` is 1.2 % of what `vref` already has to
ground (5.3 pF). The extractor places it on the two bars (about 17 fF on each
bar's met1 and as much on its li1); the only `vref` metal that runs along the
bars is the `vref` strap on met4, 15 µm away behind the `vssa` and `vdda`
straps, so the figure is doubtful as physics; its sign is harmless (more
decoupling of the reference). An earlier version of the bars with a contact
every 0.6 µm in both directions passed the same checks and gave the same
capacitances but put 33k more resistors into the extracted netlist; the mesh
was thinned for that reason alone.

**What is not proven, and cannot be here: the benefit.** The flow has no
model of the substrate, so nothing above says that less of the logic's
switching reaches the comparator with the bars than without, or how much, or
that the bars do not bring more of it onto `vssa` at the edge nearest the
logic. What is proven is that the cells are their parents electrically and
that they are clean. A measurement needs silicon: the on-chip zero's code
spread with the processor busy against idle, on a converter with the bars
and on one without.

**Not built.** An n-well ring on `vdda` outside the ties: it collects minority
carriers, not the bounce of a digital ground, and it would put the analog
supply's well at the macro's edge. A deep n-well under the n-channel devices:
they are inside the analog team's cells; a deep well changes every one of
their bodies and adds its enclosure and spacing rules to the whole band.

**Regenerate** (after the parent's cells):
```
MACRO_GUARD=1 MACRO_DIR=$PWD/macro virtuoso -nograph -replay macro/sar_macro_z.il      # sar_macro_zs; MACRO_VARIANT=r for _r
MACRO_GUARD=1 MACRO_DIR=$PWD/macro virtuoso -nograph -replay macro/sar_macro_zb.il     # sar_macro_zbs
./run_lvs.sh sar_adc sar_macro_zs --blackbox sarcta__C0 --sch-views schematic_hv
./run_drc.sh sar_adc sar_macro_zs
LVS_SCH_VIEWS=schematic_hv ./run_pex.sh sar_adc sar_macro_zs --gnd vssa --filter-source "C (CP)"
AFE_NAME=sar_macro_zs SCH=runs/sar_macro_zs.sch.scs macro/export_macro.sh --cell sar_macro_zs --cell sar_macro_zs_r
```

## `sar_macro_g`: the macro with a common-mode lift (8 Dec 2026)

`sar_macro_g` is `sar_macro_hv` for a sensor near ground: after sampling, both
top plates are lifted by 64/256 or 127/256 of `vref` on the core's own
arrays, so that the comparator sees its usual common mode
(`ASIC_ours/macros/sar_macro_g/README.md` has the pins, the ranges and the
proofs). The analog team's cells are not edited. What is ours:

| Cell | What | Made by |
|---|---|---|
| `sarg_nor2` | NOR of the two device pcells of the team's `inverter`, twice, in its 4.14 µm row; `a` and `y` on the edges as the inverter's pins, `b` on met2 over its contact | `macro/sar_g_lay.py`, `macro/sar_macro_g.il` (schematic) |
| `sarg_dly` | a delay stage: an inverter of the sampling switch's thick-oxide devices (1/0.5 µm) and a thick-oxide MOS capacitor (5 × 4 µm); stages abut | the same |
| `sar_g` | a COPY of `sar:layout_hv`; ten control lines are cut right of the arrays and taken through `sarg_nor2` / `inverter` rows under their own lines; six delay stages and the decode between the `sample` line and `ctlp<7>`; met2 trunks; fill blocks (diffusion, poly, li1, met1) over the thick-oxide row. Its schematic is `sar`'s instances as `sar` connects them, plus the gates | the same |
| `sar_macro_g`, `sar_macro_g_r` | `sar_g` under the top cell of `sar_macro_hv` | `macro/sar_macro.il` with `MACRO_CORE=sar_g MACRO_VIEW=layout MACRO_NAME=... MACRO_FILL_SKIP='^X'` (the gates' instances are named `X...`: the fill block over the comparator stays as it was) |

`macro/sar_g_lay.py` writes SKILL at fixed coordinates (rectangles, the PDK's
device pcells and standard single-cut vias) and, before it writes, checks
its met1, met2 and met3 shapes against each other by net and against the
core's metal in the strip (a `gv`-style dump of the hv macro's GDS as the
third argument). `export_macro.py` knows the pins `lift<1:0>` and, per pin, the
supply of the lines the lift gates take (`RELATED_POWER_PIN`).

| Check (8 Dec 2026) | `sar_macro_g` | `sar_macro_g_r` |
|---|---|---|
| Pegasus LVS (`--blackbox sarcta__C0 --sch-views schematic_hv`) | MATCH, 36 ports; a netlist with one gate on the wrong trunk: MISMATCH | MATCH, 36 ports |
| Pegasus LVS of `sarg_nor2`, `sarg_dly` | MATCH | |
| Pegasus DRC, real violations | 0 (the 17 density and fill rules of `sar_macro_hv`); the leaf cells 0 | 0 (the same) |
| ChipFoundry FEOL / BEOL / off-grid decks on the exported GDS | 0 / 0 / 0 | 0 / 0 / 0 |
| Extraction (`LVS_SCH_VIEWS=schematic_hv run_pex.sh sar_adc sar_macro_g --gnd vssa --filter-source "C (CP)"`) | 738 FETs, 718 MIM caps, 48.4k C, 35.0k R | |
| `signoff/antenna_adc.py` on the macro alone | no net of the lift over its limit. Over: the four XI9 items of the arrays (as in `sar_macro_hv`; the script's known-item patterns must admit the new cell names) and the six control lines the lift does not gate (946.7 at met3 on the macro alone; the same script on `sar_macro_hv` alone gives the four XI9 items and all sixteen control lines; on the chip the route completes them) | the same |
| Antenna trace of the export, the gated control pins, worst layer | 77 (met1 or met3), against 896 for an ungated line; `lift<0>` 165, `lift<1>` 114 | |
| `check_views.py` | LEF, 4 liberty files, stub, CDL and GDS labels agree; size and all 34 pins of `sar_macro_hv` identical in the LEF, plus `lift[0]`, `lift[1]` | the same |

## `sar_macro_zg`: the zero of `sar_macro_z` on the lift's core (8 Dec 2026)

`sar_macro_zg` has both additions of the two sections above: the three series
switches of the on-chip zero, round the core with the common-mode lift
(`ASIC_ours/macros/sar_macro_zg/README.md` has the pins, the rules it inherits
from both parents and the proofs). No cell of the analog team and no existing
cell or generator of ours is edited. What is new:

| Cell | What | Made by |
|---|---|---|
| `sar_zg` | a COPY of `sar_g:layout` whose two input wires end at the arrays (the met3 line from the left edge, its pin and six vias removed per input; the met1 stub at the array becomes the pin): the edit `sar_z` makes on the plain core. Schematic and symbol are copies of `sar_g`'s | `macro/sar_zg_core.il` |
| `sar_macro_zg`, `sar_macro_zg_r` | `sar_zg` under the top cell of `sar_macro_z` (decoupling, met1 under the arrays, fill blocks, the three switches `XMA`, `XMN`, `XMB`) | `macro/sar_macro_zg.il` (`MACRO_VARIANT=r` the mirrored cell; `MACRO_GUARD=1` the tie strips of `sar_guard.il`: run once, LVS MATCH with Extraction Clean and DRC without a real violation; no such cell is kept) |

**What had to move.** `XMN` and `XMB` stand where `sar_macro_z` has them: both
places are empty in `sar_g` on every layer. The lift's delay row and decode
stand where `sar_macro_z` has `XMA`, and the strip right of the arrays has
room for exactly one more switch: above `XMB`, under the core's three met3
supply lines (core frame y 421.8). `XMA` is there as `XMB`'s mirror image about
the `vdda` run the two share. Its ground run is 2 µm further out than the
mirror image would put it: at the mirror image's place the core has its own
vias from the vssa met3 line into the strap (the first DRC run found the cut
spacing, `CDR.via3.2`). `vp` goes up a met4 riser (x 202.0 in the core's
frame) beside `vn`'s, over the met3 stubs of the P array's input wire, which
is carried on from `XMB` to `XMA`. `samplep` keeps its pin and reaches `XMA`'s
enable by a met2 riser at x 282.8, right of everything the lift has on met2
(a column that is free on met2 over the whole height), and a met2 line above
`XMA`. As in
`sar_macro_z.il`, every shape of the zero (154) is checked against all other
metal through the hierarchy before anything is drawn; the lift's own wires in
the core carry no net name, so of those only its two supply trunks under the
straps may be met, by the stacks of the same supply.

| Check (8 Dec 2026) | `sar_macro_zg` | `sar_macro_zg_r` |
|---|---|---|
| Pegasus LVS (`--blackbox sarcta__C0 --sch-views schematic_hv`): "Run Result: MATCH" AND "Extraction Clean" | both, 38 pins | both, 38 pins |
| The same layout against the netlist with one connection moved (enables of `XMA` and `XMB` swapped; `XMA`'s input on `vn`; one gate of the lift on the wrong trunk; the two `lift` pins swapped) | MISMATCH, four of four | |
| The layout with one substrate tie added on `vdda`, the netlist unchanged | MATCH, but "Extraction Clean" is gone and the extraction report has "Stamping conflict in SCONNECT": the comparison cannot see a tie or well on the wrong net, the pass line above can | |
| The delivered GDS against the delivered CDL (the black box under its prefixed name) | MATCH and Extraction Clean | the same |
| Pegasus DRC, real violations | 0 (the 17 density and fill rules of the parents) | 0 (the same) |
| ChipFoundry FEOL / BEOL / off-grid decks on the exported GDS | 0 / 0 / 0 | 0 / 0 / 0 |
| Extraction (`LVS_SCH_VIEWS=schematic_hv run_pex.sh sar_adc sar_macro_zg --gnd vssa --filter-source "C (CP)"`) | 770 FETs, 733 MIM caps, 49.8k C, 35.4k R; every MOS at its extracted finger width | |
| `signoff/antenna_adc.py` on the macro alone | 10 over the limit, the parents' own (the four of the arrays' termination driver, the six control pins the lift does not gate); none of the zero or the lift | the same |
| `check_views.py` | LEF, 4 liberty files, stub, CDL and GDS labels agree | the same |

The schematic's Spectre netlist equals `sar_macro_g`'s with `sar_macro_z`'s
three switches round the core, statement for statement.

**A note on every extracted netlist of these macros.** About 2.7 pF of
parasitic capacitance (1.5 pF of it to vssa, 96 fF to each array's MSB bottom
plate, 45 to 47 fF to each top plate and to `sample`, 16 to 25 fF to each
input wire in the gap between the arrays) hangs on the PIN node of one supply
(the node with the bare name, no sub-node number), and which supply differs
by core: `vref` in `sar_macro_hv` and `sar_macro_z`, `vdda` in `sar_macro_g`
and `sar_macro_zg`. The devices are on the right nets in all four. It looks
like the capacitance to the substrate, which the extraction does not stamp
(its log: "Lvs stamped by ptap layers pwell_all are not mapped"); the cause
has not been found. With both supplies driven by ideal sources it changes no
result. A simulation with an impedance in the reference would see it on
`vref` in two of the netlists and not in the other two.

**Regenerate** (after `sar_g` is as committed):
```
virtuoso -nograph -replay macro/sar_zg_core.il
MACRO_DIR=$PWD/macro virtuoso -nograph -replay macro/sar_macro_zg.il
MACRO_DIR=$PWD/macro MACRO_VARIANT=r virtuoso -nograph -replay macro/sar_macro_zg.il
./run_lvs.sh sar_adc sar_macro_zg --blackbox sarcta__C0 --sch-views schematic_hv     # and sar_macro_zg_r
./run_drc.sh sar_adc sar_macro_zg
./netlist_spectre.sh sar_adc sar_macro_zg runs/sar_macro_zg.sch.scs spectre cmos_sch cmos.sch schematic_hv schematic veriloga
LVS_SCH_VIEWS=schematic_hv ./run_pex.sh sar_adc sar_macro_zg --gnd vssa --filter-source "C (CP)"
AFE_NAME=sar_macro_zg SCH=runs/sar_macro_zg.sch.scs macro/export_macro.sh --cell sar_macro_zg --cell sar_macro_zg_r
```

## `sar_macro_s`: single-ended modes and the late bit 6 (9 Dec 2026)

`sar_macro_s` is `sar_macro_g` with two single-ended modes in place of the
quarter lift (the N array lifted by half of `vref` and held still, the P array
alone searching: a code of `vref`/256), and with bit 6 of the P array set
through a delay line, which cures the array's error at the bottom of the input
range (`ASIC_ours/macros/sar_macro_s/README.md` has the modes, the ranges, the
cause of that error and the proofs). The analog team's cells are not edited;
the leaf cells are `sar_macro_g`'s (`sarg_nor2`, `sarg_dly`, the team's
`inverter`). What is new:

| Cell | What | Made by |
|---|---|---|
| `sar_s` | a COPY of `sar:layout_hv`; fifteen control lines (all but `ctlp<7>`) are cut right of the arrays and taken through gate rows under their own lines; the lift's six delay cells and decode as in `sar_g`; eleven more delay cells in two rows above them delay the setting of `ctlp<6>`; five met2 trunks | `macro/sar_macro_s.il` (schematic; options `SARS_CORE`, `SARS_D6`), `macro/sar_s_lay.py` (layout; it imports `sar_g_lay.py`) |
| `sar_macro_s`, `sar_macro_s_r` | `sar_s` under the top cell of `sar_macro_hv` | `macro/sar_macro.il` with `MACRO_CORE=sar_s MACRO_VIEW=layout MACRO_NAME=... MACRO_FILL_SKIP='^X'` |

`export_macro.py` knows the cell (every gated line's supply in
`RELATED_POWER_PIN`, and its own note on `lift` in the liberty header).

| Check (8 and 9 Dec 2026) | `sar_macro_s` | `sar_macro_s_r` |
|---|---|---|
| Pegasus LVS (`--blackbox sarcta__C0 --sch-views schematic_hv`) | MATCH, 36 ports; a netlist with the delayed copy's gate on the wrong trunk: MISMATCH | MATCH, 36 ports |
| Pegasus DRC, real violations | 0 (the 17 density and fill rules of `sar_macro_hv`) | 0 (the same) |
| ChipFoundry FEOL / BEOL / off-grid decks on the exported GDS | 0 / 0 / 0 | 0 / 0 / 0 |
| Extraction with the finger-width pass | 819 FETs, 718 MIM caps, 51.4k C, 35.9k R; every MOS at its extracted finger width | |
| `signoff/antenna_adc.py` on the macro alone | over: the four XI9 items of the arrays and `ctlp<7>`, the one line not gated (946.7), as on `sar_macro_hv`; nothing of the new nets | the same |
| `check_views.py` | LEF, 4 liberty files, stub, CDL and GDS labels agree; LEF pins and obstructions identical to `sar_macro_g`'s | the same |
| The gates, evaluated from the schematic netlist over 4096 states against the table | 0 wrong; a trunk swapped in the expectation: 576 wrong | |


## `comparator_bin`: the comparator with 32 trim levels (9 Dec 2026)

Each comparator trim array of the team's `comparator` carries 8, 4, 2, 1 and 1
units of `sarcta__C0` on its five bits, so the logic's 32 codes give 17
levels. `comparator_bin` is a copy of `comparator` whose arrays carry 8, 4, 2,
1 and 3/4: 32 distinct, strictly monotonic levels, in the same footprint, with
the same 17 pins in the same places and the same trim sense (`trima` loads the
`vn` input's drain, so raising it lowers the threshold on `vp - vn`). A macro
takes it by re-pointing its comparator instance. The team's cells are not
edited.

| Cell | What | Made by |
|---|---|---|
| `sarcta__C0b` | a copy of `sarcta__C0` with its middle (`cn`) finger cut from y 3.93 to 2.985 um: 0.756 fF extracted against the unit's 1.001; schematic 0.9375 fF (3/4 of the unit's 1.25) | `macro/macro_trim_cells.il` |
| `sarct__trim_array_bin` | a copy of `sarct__trim_array` whose bit-0 unit (slot 8, x 4.48) is `sarcta__C0b` | the same |
| `trim_bin` | a copy of `trim` (the five switches, unchanged) holding that array | the same |
| `comparator_bin` | a copy of `comparator` with both trims re-pointed to `trim_bin` | the same |

The generator checks the parents before it draws (the unit's finger, the 18
slots, and which unit each bit's switch reaches, traced from the trim cell's
own met2 stubs onto the units' `cn` pins) and counts again on the copy.
`macro/macro_trim_count.py` counts the units per bit on the layout side of an
LVS run (Pegasus' netlist from the GDS, the units as black boxes).

**Why 3/4 and not 1/2.** An off switch leaves `C.Cs / (C + Cs)` of its unit on
the comparator's node, `Cs` being the bottom plate's junction and wiring. Per
unit that is largest on the single-finger bits 1 and 0 (bit 4's eight fingers
share their diffusion), so on the extracted comparator the team's bits act as
9.0 : 4.5 : 2.2 : 1 (bits 4 to 1), today and here. A half unit cut the same way
on bit 0's own 1 um switch acts as 0.41 of bit 1 (steps 1.5 to 4.2 mV at tt,
hardly better than today's 4.4); on a 0.5 um switch it acts as 0.49 and the
steps are 1.9 to 3.9 mV, the bit-2, -3 and -4 carries then being the widest. A
3/4 unit on the team's switch acts as 0.67 to 0.70 of bit 1 and shares those
carries' excess: the evenest steps this array allows, with no device changed.
The generator can build the half unit on a 0.5 um switch instead
(`MT_FRAC=0.5 MT_YTOP=2.01 MT_W0=0.5`: the switch keeps its bottom edge and two
li1 pieces join it to the routing); that variant was simulated only as an edit
of the extracted netlist and is not offered.

**The common mode sets the scale.** The trim is a capacitive imbalance in a
dynamic comparator: what it cancels grows with the input pair's overdrive.
From a common mode of 0.9 V to 1.2 V every figure below about doubles, today's
included (and the decision is 2.7 times faster). The comparator alone predicts
the closed loop: on the schematic comparator, with a 28.1 mV offset in front of
`vp`, the logic must end on code 20 at 0.9 V and on 18 at 1.2 V, the codes the
closed-loop calibrations of `sar_macro_z` and `sar_macro_zg` ended on (on the
extracted comparators the loop's thresholds sit about 0.6 mV higher, below).

| Check (9 Dec 2026) | Result |
|---|---|
| Pegasus LVS, `trim_bin` and `comparator_bin` (`--blackbox sarcta__C0 --blackbox sarcta__C0b`) | MATCH and Extraction Clean |
| A copy with bit 0's and bit 1's units exchanged in the layout only (`MT_NEG=1`, scratch) | LVS MISMATCH; the count shows 1 and 0.75 on bits 0 and 1 |
| Units per bit, counted on the LVS layout netlist | 8 / 4 / 2 / 1 / 0.75 and 2 dummies, on each side |
| Pegasus DRC, real violations | 0 (12 density and fill rules, as every small cell) |
| Extraction, units as metal (`run_pex.sh --filter-source "C (CP)"`, no black box): bits to the common plate | 8.038 / 4.001 / 2.008 / 1.001 / 0.756 fF (the team's: 8.03 / 4.00 / 2.01 / 1.00 / 1.00) |
| Pins, shapes, outline against `comparator` (layout, schematic, symbol) | the same; only the two trim masters differ |
| Spectre netlist of the schematic (`netlist_spectre.sh`) | 5 subckts |

LVS treats each unit as a black box: it checks the wiring (which bit each unit
hangs on, and that a short unit sits where the schematic has it, since the two
unit cells are different black boxes), not the units' metal. The metal is what
the extraction measures, and the count is what checks the number of units per
bit.

The comparator alone, extracted (today's comparator through a scratch exact
copy, so that nothing is written into the team's cell), every instance finding
its own threshold by bisection on the logic's 32 complementary codes
(`trima` = 31 - k, `trimb` = k), half period 20 ns; then the shared logic's own
calibration (`sarlogic`, unchanged, in Icarus) against each measured law, the
comparator's offset swept over the range every 0.1 mV, noise-free. "Ends
inside": calibrations that ended at 0 or 31 for an offset inside the range (all
of them within the first step of the edge, where 0 is the right answer);
"wrong": an end stop for an offset more than a step inside. (a) is today's
extracted comparator with a second extracted array on each side
(16-8-4-2-1 units), at five points only.

| Corner, common mode | Comparator | Threshold at the logic's codes 31 / 0, mV | Steps min / max / mean, mV | Monotonic | Distinct thresholds (> 0.05 mV apart) | Bit 0 / bit 1 | Decision at threshold +/- 10 mV, ns: balance / ends | The logic's calibration: threshold left, mV (mean of its size) | Ends inside | Wrong |
|---|---|---|---|---|---|---|---|---|---|---|
| ss -40 C 1.8 V, CM 0.9 V | today | +24.1 / -26.9 | -0.02 / 3.05 / 1.65 | 8 flat steps | 24 | 1.00 | 3.73 / 3.69 | -3.03 .. -0.00 (1.33) | 31 | 0 |
| ss -40 C 1.8 V, CM 0.9 V | comparator_bin | +23.7 / -26.6 | 0.90 / 2.22 / 1.62 | strict | 32 | 0.67 | 3.71 / 3.67 | -2.15 .. -0.00 (0.87) | 21 | 0 |
| ss -40 C 1.8 V, CM 0.9 V | (a) 16-8-4-2-1 | +28.8 / -31.2 | 1.61 / 3.22 / 1.94 | strict | 32 | 0.49 | 5.56 / 5.46 | -3.17 .. -0.00 (1.01) | 19 | 0 |
| ss 27 C 1.8 V, CM 0.9 V | today | +30.1 / -33.8 | -0.02 / 3.83 / 2.06 | 8 flat steps | 24 | 1.00 | 3.21 / 3.17 | -3.76 .. -0.00 (1.66) | 38 | 0 |
| ss 27 C 1.8 V, CM 0.9 V | comparator_bin | +29.6 / -33.3 | 1.15 / 2.76 / 2.03 | strict | 32 | 0.68 | 3.19 / 3.16 | -2.71 .. -0.00 (1.08) | 26 | 0 |
| ss 27 C 1.8 V, CM 0.9 V | (a) 16-8-4-2-1 | +36.3 / -39.4 | 2.10 / 4.05 / 2.44 | strict | 32 | 0.51 | 4.73 / 4.65 | -4.05 .. -0.01 (1.27) | 23 | 0 |
| ss 125 C 1.8 V, CM 0.9 V | today | +37.0 / -41.5 | -0.02 / 4.69 / 2.53 | 8 flat steps | 24 | 1.00 | 2.93 / 2.90 | -4.67 .. -0.01 (2.06) | 47 | 0 |
| ss 125 C 1.8 V, CM 0.9 V | comparator_bin | +36.3 / -40.9 | 1.42 / 3.34 / 2.49 | strict | 32 | 0.69 | 2.91 / 2.89 | -3.31 .. -0.00 (1.34) | 32 | 0 |
| ss 125 C 1.8 V, CM 0.9 V | (a) 16-8-4-2-1 | +44.7 / -48.7 | 2.61 / 5.00 / 3.01 | strict | 32 | 0.50 | 4.26 / 4.20 | -4.97 .. -0.00 (1.57) | 29 | 0 |
| tt -40 C 1.8 V, CM 0.9 V | today | +28.5 / -31.9 | -0.02 / 3.66 / 1.95 | 8 flat steps | 24 | 1.00 | 2.11 / 2.09 | -3.64 .. -0.01 (1.60) | 37 | 0 |
| tt -40 C 1.8 V, CM 0.9 V | comparator_bin | +28.1 / -31.5 | 1.07 / 2.54 / 1.92 | strict | 32 | 0.69 | 2.10 / 2.08 | -2.53 .. -0.00 (1.03) | 25 | 0 |
| tt 27 C 1.8 V, CM 0.9 V | today | +34.6 / -38.8 | -0.02 / 4.44 / 2.37 | 8 flat steps | 24 | 1.00 | 1.94 / 1.92 | -4.39 .. -0.01 (1.95) | 44 | 0 |
| tt 27 C 1.8 V, CM 0.9 V | comparator_bin | +34.1 / -38.3 | 1.32 / 3.05 / 2.33 | strict | 32 | 0.69 | 1.93 / 1.91 | -3.03 .. -0.01 (1.26) | 30 | 0 |
| tt 27 C 1.8 V, CM 0.9 V | (a) 16-8-4-2-1 | +41.5 / -45.2 | 2.44 / 4.54 / 2.80 | strict | 32 | 0.51 | 2.84 / 2.79 | -4.48 .. -0.00 (1.45) | 27 | 0 |
| tt 125 C 1.8 V, CM 0.9 V | today | +41.3 / -46.4 | -0.02 / 5.37 / 2.83 | 8 flat steps | 24 | 1.00 | 1.85 / 1.84 | -5.37 .. -0.01 (2.34) | 54 | 0 |
| tt 125 C 1.8 V, CM 0.9 V | comparator_bin | +40.6 / -45.7 | 1.56 / 3.66 / 2.78 | strict | 32 | 0.69 | 1.85 / 1.83 | -3.62 .. -0.00 (1.50) | 37 | 0 |
| ff -40 C 1.8 V, CM 0.9 V | today | +33.9 / -38.0 | -0.02 / 4.47 / 2.32 | 8 flat steps | 24 | 1.00 | 1.32 / 1.30 | -4.40 .. -0.00 (1.94) | 44 | 0 |
| ff -40 C 1.8 V, CM 0.9 V | comparator_bin | +33.4 / -37.5 | 1.29 / 2.98 / 2.29 | strict | 32 | 0.69 | 1.31 / 1.30 | -2.98 .. -0.00 (1.23) | 30 | 0 |
| ff 27 C 1.8 V, CM 0.9 V | today | +40.1 / -45.0 | -0.02 / 5.22 / 2.74 | 8 flat steps | 24 | 1.00 | 1.28 / 1.26 | -5.18 .. -0.00 (2.29) | 52 | 0 |
| ff 27 C 1.8 V, CM 0.9 V | comparator_bin | +39.4 / -44.3 | 1.51 / 3.54 / 2.70 | strict | 32 | 0.69 | 1.27 / 1.26 | -3.54 .. -0.00 (1.45) | 35 | 0 |
| ff 125 C 1.8 V, CM 0.9 V | today | +46.7 / -52.3 | -0.02 / 6.05 / 3.19 | 8 flat steps | 24 | 1.00 | 1.27 / 1.26 | -6.05 .. -0.00 (2.67) | 60 | 0 |
| ff 125 C 1.8 V, CM 0.9 V | comparator_bin | +46.0 / -51.6 | 1.76 / 4.17 / 3.15 | strict | 32 | 0.70 | 1.26 / 1.25 | -4.17 .. -0.00 (1.69) | 41 | 0 |
| ff 125 C 1.8 V, CM 0.9 V | (a) 16-8-4-2-1 | +55.8 / -60.9 | 3.32 / 5.40 / 3.77 | strict | 32 | 0.50 | 1.82 / 1.79 | -5.33 .. -0.00 (1.93) | 37 | 0 |
| ss -40 C 1.6 V, CM 0.9 V | today | +23.7 / -26.2 | -0.02 / 3.00 / 1.61 | 8 flat steps | 24 | 1.00 | 3.70 / 3.66 | -2.95 .. -0.00 (1.30) | 30 | 0 |
| ss -40 C 1.6 V, CM 0.9 V | comparator_bin | +23.4 / -25.9 | 0.88 / 2.17 / 1.59 | strict | 32 | 0.68 | 3.68 / 3.64 | -2.11 .. -0.00 (0.85) | 21 | 0 |
| ss -40 C 1.6 V, CM 0.9 V | (a) 16-8-4-2-1 | +28.3 / -30.3 | 1.59 / 3.15 / 1.89 | strict | 32 | 0.50 | 5.57 / 5.48 | -3.11 .. -0.00 (0.99) | 18 | 0 |
| ff 125 C 1.95 V, CM 0.9 V | today | +47.0 / -53.1 | -0.02 / 6.25 / 3.23 | 8 flat steps | 24 | 1.00 | 1.29 / 1.28 | -6.25 .. -0.00 (2.71) | 63 | 0 |
| ff 125 C 1.95 V, CM 0.9 V | comparator_bin | +46.3 / -52.3 | 1.78 / 4.20 / 3.18 | strict | 32 | 0.69 | 1.28 / 1.27 | -4.20 .. -0.00 (1.71) | 42 | 0 |
| ss -40 C 1.8 V, CM 1.2 V | today | +54.4 / -60.3 | -0.02 / 6.88 / 3.70 | 8 flat steps | 24 | 1.00 | 0.87 / 0.86 | -6.82 .. -0.01 (3.00) | 69 | 0 |
| ss -40 C 1.8 V, CM 1.2 V | comparator_bin | +53.5 / -59.4 | 2.08 / 4.93 / 3.64 | strict | 32 | 0.68 | 0.87 / 0.86 | -4.92 .. -0.00 (1.95) | 45 | 0 |
| tt 27 C 1.8 V, CM 1.2 V | today | +67.1 / -74.7 | -0.05 / 8.54 / 4.57 | 8 flat steps | 24 | 1.00 | 0.73 / 0.73 | -8.54 .. -0.00 (3.76) | 85 | 0 |
| tt 27 C 1.8 V, CM 1.2 V | comparator_bin | +66.0 / -73.7 | 2.54 / 5.88 / 4.51 | strict | 32 | 0.70 | 0.73 / 0.72 | -5.86 .. -0.00 (2.42) | 59 | 0 |
| tt 27 C 1.8 V, CM 1.2 V | (a) 16-8-4-2-1 | +79.2 / -85.5 | 4.69 / 8.52 / 5.31 | strict | 32 | 0.50 | 1.03 / 1.02 | -8.45 .. -0.01 (2.74) | 52 | 0 |
| ff 125 C 1.8 V, CM 1.2 V | today | +82.5 / -92.2 | -0.05 / 10.64 / 5.63 | 8 flat steps | 24 | 1.00 | 0.64 / 0.64 | -10.64 .. -0.00 (4.70) | 106 | 0 |
| ff 125 C 1.8 V, CM 1.2 V | comparator_bin | +81.2 / -91.0 | 3.10 / 7.42 / 5.56 | strict | 32 | 0.69 | 0.64 / 0.64 | -7.34 .. -0.01 (2.99) | 74 | 0 |
| ss -40 C 1.6 V, CM 1.2 V | today | +53.1 / -58.6 | -0.05 / 6.64 / 3.60 | 8 flat steps | 24 | 1.00 | 0.89 / 0.88 | -6.59 .. -0.01 (2.91) | 66 | 0 |
| ss -40 C 1.6 V, CM 1.2 V | comparator_bin | +52.4 / -57.8 | 2.03 / 4.86 / 3.56 | strict | 32 | 0.68 | 0.88 / 0.87 | -4.82 .. -0.00 (1.89) | 45 | 0 |
| ff 125 C 1.95 V, CM 1.2 V | today | +83.1 / -93.2 | -0.05 / 10.84 / 5.69 | 8 flat steps | 24 | 1.00 | 0.65 / 0.64 | -10.79 .. -0.00 (4.75) | 107 | 0 |
| ff 125 C 1.95 V, CM 1.2 V | comparator_bin | +81.8 / -91.9 | 3.15 / 7.52 / 5.60 | strict | 32 | 0.68 | 0.65 / 0.64 | -7.51 .. -0.00 (3.02) | 76 | 0 |

What the table says:

- **32 distinct thresholds, strictly monotonic, at every corner and both
  common modes.** Today's 8-4-2-1-1 gives 17 unit counts; in effect 24 distinct
  thresholds: 8 steps flat (some 0.02 to 0.05 mV down), 7 small ones of 0.5 to
  1.6 mV where a big bit's excess shows, and 16 of the full size.
- **Steps 1.3 to 3.1 mV at tt, 0.9 V** (today up to 4.4), **2.5 to 5.9 mV at
  1.2 V** (today up to 8.5); over the corners 0.88 to 4.2 mV at 0.9 V (today up
  to 6.3) and 2.0 to 7.5 mV at 1.2 V (today up to 10.8). The range is today's
  within 2 %. Bit 0 acts as 0.67 to 0.70 of bit 1 at every point.
- **The logic's search ends within one step BELOW the offset, never within
  half a step**, with either comparator: it keeps the largest code at which the
  `vp` side still wins, so the threshold left is between minus one step and
  zero. With `comparator_bin` that is at most 3.0 mV at tt 0.9 V (today 4.4)
  and 5.9 mV at 1.2 V (today 8.5), 7.5 mV at worst (ff 125 C 1.95 V, 1.2 V;
  today 10.8); the mean is a third lower. It never ended at
  an end stop more than a step inside the range. The logic serves both
  comparators unchanged.
- **Each side alone is strictly monotonic too** (one array swept, the other
  at 0, tt 27 C, 0.9 V): steps 0.54 to 2.1 mV on each side. Today's is not:
  8 and 9 steps of 0 to -0.15 mV.
- **Nothing is slower**: the decision delay is today's within 0.02 ns (the
  short unit is 0.25 fF less load on each internal node). At the lowest common
  mode the rules allow, fs -40 C with a 400 ns half period and 0.5 mV beyond
  each instance's own threshold: 144 to 152 ns at 0.70 V (today 145 to 153;
  (a) 207 to 219); at 0.65 V no comparator, today's included, brings an
  output through `vdd`/2 within the 400 ns (the sign at the end is right):
  `BOARD.md` A5's floor, unchanged.
- **(a) does not buy twice the range**: the second array doubles the internal
  nodes' capacitance (22.7 to about 43 fF), which dilutes every unit; the range
  grows about 20 %, the steps stay today's size, and the decision is 47 % slower
  (at the low common mode above too: 207 to 219 ns against 145 to 153). It
  would not fit either: by my estimate from the core's layout, 31 units and
  their switches need about 8 um more at each end of the comparator, where the
  core's trim routes run.

**In the macro, closed loop.** `sar_macro_zg`'s schematic netlist (the one its
builder proved equal to the Virtuoso schematics) with its comparator replaced
by the EXTRACTED today's comparator or `comparator_bin`, a bench offset in
series with the comparator's `vp` input, and the same bench's Verilog-A copy of
`sarlogic` with the trims crossed as on the chip: a calibration with the zero
set (both plates on the `vn` pad), then conversions.

| Corner (plates during the calibration) | Bench offset | Today's comparator: code (comparator alone predicts) | `comparator_bin`: code (predicts) | Conversions afterwards |
|---|---|---|---|---|
| tt 27 C 1.8 V (1.2 V) | +28.1 mV | 22 (22) | 22 (22) | all within one code; see below |
| | -13.7 mV | 12 (12) | 12 (13, on a 0.62 mV margin) | |
| | +6.1 mV | 16 (18, on a 0.30 mV margin) | 17 (17) | |
| | -31.3 mV | 8 (8) | 8 (8) | |
| ss -40 C 1.6 V (1.067 V) | +28.1 / -13.7 mV | 26 / 10 | 26 / 10 | within one code |
| ff 125 C 1.95 V (1.3 V) | +28.1 / -13.7 mV | 20 / 14 | 20 / 14 | exact |

Six of the eight tt calibrations end on the code the comparator alone
predicts; the two others were on margins of 0.30 and 0.62 mV and ended one
level lower: in the loop the thresholds sit at least 0.6 mV above the
comparator-alone ones at 1.2 V (not explained; the plates' source impedance
during the calibration is a guess). The conversions read what the residual
says: today's comparator at +6.1 mV kept code 16 (its codes 17 and 18 are one
level), a residual of 8.1 mV, and then reads 157 for 156 and 132 for 131.

**Noise.** Transient noise to 10 GHz, tt 27 C, 0.9 V, the inputs held at four
levels round each comparator's code-15/16 threshold, 148 decisions each,
probit fit: 566 uV rms today, 556 uV rms on `comparator_bin`, the same within
the fit's precision (about 10 %). The calibration's 4-of-7 vote works on steps
of 1.3 mV and more, against this noise.

**Not proven here.** Only Quantus' typical corner exists, so the units'
capacitance has no process spread in these figures; no Monte Carlo (the units'
mismatch, the comparator's own offset); the closed-loop runs are of
`sar_macro_zg` with the comparator replaced in its netlist, not of a macro
built on `comparator_bin` (that is the `sar_macro_zg2` builder's); the shift
of 0.6 mV between the comparator alone and the loop is not explained.

**For a converter built on `comparator_bin`** (the first peripheral keeps
today's comparator; the logic serves both unchanged): the behavioural model's
trim law is the sum over the code's set bits of 9.09 / 4.49 / 2.21 / 1 / 0.69
times a bit-1 shift of about 2.2 mV at tt and 0.9 V (4.2 at 1.2 V), a side;
firmware's dither (`sw/sensing_adc.h`) must step the code with the two codes
complementary instead of today's units (one code is 1.3 to 3.1 mV at tt,
0.9 V); `BOARD.md` C3 holds (same range, "reject 0 or 31"), the step is 1.3 to
3.1 mV instead of up to 4.4, and the residual after a calibration is within
one step below (true of today's converters as well).


## `sar_macro_zg2`: `sar_macro_zg` with helper drivers for the top bits (9 Dec 2026)

`sar_macro_zg2` is `sar_macro_zg` on a core whose two capacitor arrays drive
bits 7, 6 and 5 harder, against the kick at the start of every sampling
(`ASIC_ours/macros/sar_macro_zg2/README.md`: the sizes, the measurements, what
is partial, the proofs). No cell of the analog team and no existing cell or
generator of ours is edited (`export_macro.py` gets one table line). What is
new:

| Cell | What | Made by |
|---|---|---|
| `cdac_8b_k` | a COPY of the team's `cdac_8b` (`layout_hv`, schematic, symbol) with devices ADDED in the empty column x 163.1 .. 172.7 of the cell (between the capacitor array and the drivers; empty on every layer but the crossing met2 bottom-plate lines, which the script checks): per bit 7 / 6 / 5 an `nfet_01v8` (L 0.15) and a `pfet_01v8` (L 0.18: leaks 13 x less from `vref` when hot than L 0.15 at the same drive) pcell in parallel with the bit's own inverter, and a 3 x 60 um p-tap on the cell's own `vssa` (the termination driver's antenna item). No pin added or moved | `macro/sar_zg2_core.il` (`ZG2_HELP`, `ZG2_PL`, `ZG2_PMODEL`, `ZG2_TAPS`) |
| `sar_zg2` | a COPY of `sar_zg` (layout, schematic, symbol) whose arrays `I0`, `I1` are `cdac_8b_k` and whose comparator `I2` is `comparator_bin` (the binary trim, another builder's cell; `ZG2_CMP`, "none" keeps `comparator`; the same terminals and place are checked) | `macro/sar_zg2_core.il` |
| `sar_macro_zg2`, `sar_macro_zg2_r` | `sar_zg2` under `sar_macro_zg`'s top cell, with: the tie strips of `sar_guard.il` ON by default (the name does not change); the `vdda` decoupling fingers 14.5 um (latch-up spacing to their tap rows; 15.5 um in `sar_macro_zg`); a met5 fill block over the zero's three switches; `cdac_8b_k` counted as an array for the comparator's fill block; INPUT CLAMPS: per input a `diode_pw2nd_05v5` (pin to `vssa`, inside a closed p-tap ring joined to the left guard strip) and a `diode_pd2nw_05v5` (pin to `vdda`, its well with a tap strip of its own and a via stack to the `vdda` strap), pcells 10 x 2 um, between the `vssa` strap and the arrays, drawn after the guard strips | `macro/sar_macro_zg2.il` (a copy of `sar_macro_zg.il` with those changes; `MACRO_VARIANT=r`, `MACRO_GUARD=0`, `MACRO_CLAMPS=0`, `MACRO_CORE`, `MACRO_NAME`) |

**Per helped bit** (cell frame): the pfet in the column between the `vdda` and
the `vref` rails (x0 = 170.55), its top tap and source strips joined to the
`vref` rail in met1; the nfet left of the `vdda` rail (x0 = 164.3), its top tap
and sources joined in met1 to a `vssa` strap (x 167.85 .. 168.3) that meets the
cell's `vssa` met2 at y 140.3; an M1M2 via on every drain strip, a met2 bar
across them and a met2 riser down onto the bit's bottom-plate line; the gate's
met1 bar (below the device) carried left to a via, a met2 riser up to a met2
jumper above the devices that runs right to an M1M2 via on the bit's `ctl`
met1 line at x 176.6. Every planned shape, grown by its layer's spacing, is
checked against everything in the cell before drawing (it may touch only
top-level metal of its own net).

LVS: `--blackbox sarcta__C0 --blackbox sarcta__C0b` (the binary trim's 3/4
unit). `export_macro.py` counts a junction diode's area as diffusion on its
junction net (the clamps), so that its antenna cross-check of the layout
against the schematic netlist holds for cells with diodes.

**A trap met on the way** (a note for whoever copies `sar_macro_zg.il` onto
another core): its comparator fill block is the box of every core cell that
is not named `cdac_8b`; an array copy under another name widens that box over
the whole strip right of the arrays, lift gates included. `sar_macro_zg2.il`
treats every cell named `cdac_8b*` as an array.

## `sar_macro_zg3`: `sar_macro_zg2` with a low-threshold comparator input pair (9 Dec 2026, an option)

`sar_macro_zg3` is `sar_macro_zg2` with ONE change, the comparator's input pair on the PDK's `nfet_01v8_lvt`
(`ASIC_ours/macros/sar_macro_zg3/README.md`: the trade against `sar_macro_zg2`, the proofs). No cell of the
analog team and no existing cell or generator of ours is edited (`export_macro.py` gets one table line).

| Cell | What | Made by |
|---|---|---|
| `comparator_binl` | a COPY of `comparator_bin` (layout, schematic, symbol) whose NM2 / NM3 (gates `vn` / `vp`, W 1 um L 0.3 um) are re-mastered to `sky130_fd_pr_main/nfet_01v8_lvt` at the same place, orientation and parameters; the pcell differs from `nfet_01v8`'s by its lvtn rectangle only (0.18 um round the diffusion, 0.365 um from the neighbouring standard gates) | `macro/sar_macro_zg3.il` (`R2_NEG=1`: the scratch control `comparator_binlx`, lvt in the layout only) |
| `sar_zg3` | a COPY of `sar_zg2` with `I2` re-pointed to `comparator_binl` (17 connections kept) | the same |
| `sar_macro_zg3`, `sar_macro_zg3_r` | COPIES of `sar_macro_zg2` / `_r` with the core `XCORE` re-pointed to `sar_zg3` (36 connections kept) | the same |

The copies keep every other shape and instance of the zg2 cells as committed: the flattened XOR of the GDS
against `sar_macro_zg2`'s is the lvtn layer at the pair alone. Regenerate after `sar_macro_zg2`; LVS as for it.
