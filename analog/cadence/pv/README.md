# Physical verification and extraction (`analog/cadence/pv`)

This directory holds batch DRC, LVS and parasitic extraction for the `sar_adc`
cells and the ADC macro. It also produces the netlists the AMS flow simulates
and the macro's hand-off views for the digital flow. Everything runs headless
on the Cadence box; run `source ~/.bashrc` first to get the licence and tool paths.

| Script | Does |
|---|---|
| `run_lvs.sh <LIB> <CELL>` | strmout → GDS, `si` → CDL, then Pegasus LVS. Exits 0 only on MATCH. `--rc` also writes the Quantus input. `--cdl-only` only netlists. `--blackbox SUBCELL` compares a subcell by its pins only, and `--exclude-hcell SUBCELL` compares it flattened into its parent (see below). `--sch-views "schematic_hv"` puts schematic views before `schematic` in the netlister's view list (the core's `layout_hv` option); the CDL starts with `*.EXPAND_ON_M_FACTOR` (`--no-expand-m` leaves it out). |
| `run_drc.sh <LIB> <CELL>` | strmout + Pegasus DRC. `violations.txt` separates REAL rules from density/fill rules (CDR/CDRW), which only chip fill can meet. Runs with the deck's fill-block layers kept apart from its res layers. |
| `run_pex.sh <LIB> <CELL>` | LVS `--rc` → Quantus (`rc_coupled`, ground `vss`) → OA view `av_extracted` → `<CELL>.pex.scs`. Takes `--blackbox`, `--exclude-hcell` and `--filter-source` too. Run it on our own cells only: Hee's and Jaime's cells already have an `av_extracted` view of their own, which it would overwrite. |
| `netlist_spectre.sh <LIB> <CELL> <OUT> [views]` | Spectre netlist of a cell as `subckt <CELL> … ends`, with its children. |
| `lvs_deck.sh` | Prints the PDK LVS deck with our fixes applied (below). The deck itself isn't committed; the script generates it from `$SKY130`. |
| `rebind_moved.il` | After Erick's cells are copied from `sky130_analog_lib` into `sar_adc`, points their references at the copies and runs Check-and-Save. |
| `macro/` | SKILL that generates the ADC macro and its two placement variants: schematics (`schgen.il`, `afe_sch.il`), the comparator wrapper (`cmp_lay.il`) and the layouts (`afe_lay.il`, `AFE_VARIANT=l\|r\|b`). For the chip's macros on the analog team's core: `sar_macro.il` (the thin top cells `sar_macro`, `sar_macro_hv` and their mirrored variants) and `sar_ant_bridge.il` (the met5 bridge on the core's top-plate routes, an edit inside the core); see the last section. |
| `macro/export_macro.sh` | Writes the hand-off views (GDS, LEF, Liberty, Verilog, CDL) of a macro and its variants to `ASIC_ours/macros/<name>`: `sar_afe*` by default, `AFE_NAME=sar_macro` or `sar_macro_hv` for the macros on the core. `export_macro.py` writes the views from one supply table, `antenna.py` traces each pin's antenna areas from the GDS, `check_views.py` checks the views against each other, and `gds_prefix.py` renames every cell below the macro's top `<macro>__<cell>` (the CDL likewise), so several macros can share one chip. |
| `macro/innovus_smoke/` | Innovus smoke test of those views with `sky130_fd_sc_hd`: all three variants along the bottom of one die. |

Outputs go to `runs/` (gitignored).

## Results (20 Oct 2026, Pegasus 23.2, patched deck)

| Cell | Owner | Version | LVS | Real DRC (density/fill excluded) |
|---|---|---|---|---|
| `inverter` | Hee | 19 Oct + poly fix | MATCH | clean |
| `mim_cap_adc` | Hee | PR #130 | MATCH | clean |
| `carray_8b` | Hee | 19 Oct (`vtop` on the right edge, `vssa` plane as the pin) + plane slots (19 Nov) | MATCH, 324 unit caps | clean |
| `cdac_8b` | Hee | 20 Oct (switch inside, `vref` pin) | MATCH | clean |
| `bootstrap_sw` | Jaime | moved into `sar_adc`; Hee's 20 Oct schematic on `inv_lvt`; narrower via stack (19 Nov) | MATCH | clean |
| `trim` | Erick | `Erick_dev` (9 Oct) | MATCH 7/7, `sarcta__C0` black-boxed | clean |
| `comparator_core` | Erick | `Erick_dev` (9 Oct) + n-well fix | MATCH 17/17, `sarcta__C0` black-boxed | clean |
| `comparator` (wrapper) | — | generated | MATCH 17/17 | none of its own |
| `RS_latch` | Erick | 4 Dec (vss source strap + met1 rail) | MATCH, 8 FETs; extracted (426 C, 95 R) | clean |
| **`sar_afe`**, `sar_afe_r`, `sar_afe_b` (ADC macro) | — | generated | **MATCH, all three** | clean |

The fixes to the team's cells are commits on their branches in the PR stack:
- **Inverter:** a poly rectangle at (0.345, 1.875)–(0.675, 2.145) encloses the input contact (licon.8/8a). Hee's 19 Oct inverter still needs it; with it, `cdac_8b` is clean too.
- **Comparator:** an n-well rectangle at (1.75, 11.885)–(16.05, 13.245) merges the six Vdd PMOS wells.
- **Bootstrapped switch (19 Nov):** the via stack from the boost capacitors' top-plate strap (met4) down to met2 has 2 × 2 cuts instead of 3 × 2. See [below](#the-shuttles-decks-and-the-solid-metal-guideline-19-nov-2026).
- **Capacitor array (19 Nov):** the met2 `vssa` plane has five more slots, so that no solid met2 square above 30 µm fits. See below as well.

Two earlier fixes are no longer needed: Hee's 19 Oct `carray_8b` makes the
whole `vssa` plane its pin, and his 20 Oct `bootstrap_sw` schematic points its
inverter back at `inv_lvt` himself.

### The ADC macro

`sar_afe` is the ADC's analog front end as one hard macro, 260 × 429.32 µm,
for the chip's bottom-left corner. From bottom to top:
- **Supply buses:** one met3 bus per supply, joining that supply's left and right straps.
- **Hee's two `cdac_8b`:** each is a `carray_8b`, its 9 bit-driver inverters and Jaime's bootstrapped switch. N sits at the bottom and P above it, mirrored, so both cells' input and top-plate corners face a 12 µm gap. The analog inputs come in from the left edge straight to those corners.
- **Supply buses** again.

Erick's comparator sits to the right of the CDACs, level with the gap, rotated
so its inputs face them. `macro/afe_lay.il` generates the layouts and
`macro/afe_sch.il` the schematics; the layout script reads the leaf cells'
pin positions from their layouts.

- **Digital pins** (ctlp/ctln, sample, clk, trima/trimb, outp/outn): met3 stubs on the right edge, on the `sky130_fd_sc_hd` met3 tracks. Each CDAC's `ctl` pins (on its right edge) run straight across.
- **Analog inputs** (vinp/vinn): met3 stubs on the left edge.
- **Supplies:** eight full-height met4 straps. From each edge inward they are `vss`, `vdda` (the switches), `vref` (the CDAC reference: Hee's bit drivers) and `vdd` (the comparator). Each CDAC's supply pins, on its outer edge, drop onto the buses; its `vssa` is tied to `vss`.
- **met5:** used only by the comparator's clock.
- **Variants:** `sar_afe_r` is `sar_afe` mirrored (inputs on the right), and `sar_afe_b` is `sar_afe` rotated by 90° (inputs at the bottom, digital pins as met2 on the top edge, supply bands along its top and bottom). All three share the schematic and the internal layout.

**`cdac_8b` is an ordinary subcell now.** Until 20 Oct its schematic held the
switch and its layout didn't, so the macro placed the switch beside it and
LVS compared `cdac_8b` flattened (`--exclude-hcell cdac_8b`). Hee's 20 Oct
layout has the switch and matches its schematic on its own, so the macro is
compared hierarchically and the option is gone from the macro's commands.

**Symbols:** `afe_sch.il` regenerates the schematics. A supply pin added
later (`vdda` on 18 Oct, `vref` on 20 Oct) is added to the existing symbols by
`m1SymAddPin` (`macro/schgen.il`), because `schViewToView` can't overwrite a
symbol in batch mode.

`macro/export_macro.sh` writes the views for the digital flow
(`ASIC_ours/macros/sar_afe/README.md`).

**Extraction** (`run_pex.sh sar_adc sar_afe --filter-source "C (CP)"`, rc_coupled):

- Devices: 656 MIM caps and 98 FETs (fingers and multipliers expanded).
- Parasitics: 13.1k C and 10.2k R (12.2k and 10.3k before the 19 Nov slots in the `vssa` plane).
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
change that clears it:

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
2. **MIM caps crash Pegasus 24.1.** MIM caps (`cap_mim_m3__base`) take l/w from `angle` edge layers, passed to the device as auxiliary layers. On Pegasus 24.1, any cell containing capm aborts with "Internal error during runset evaluation". This is the crash Hee and Jaime hit; it was bisected on 6 Oct.
   - The fix derives l = perimeter/4 and w = area/l, which is exact for square caps. Every MIM cap in the SAR is square.
   - A non-square cap fails the L/W check rather than passing.
3. **Parallel caps lose their l/w.** Parallel caps were merged with no rule for l/w, so both sides read `<missing>` and the cell fails; the bootstrap switch's 4 boost caps hit this. The fix is `lvs_reduce no -parallel_caps`.

**Use Pegasus 23.2.** Even with the fixes, 24.1 attaches each pin label to two
co-located nets and reports false opens. Hee's `carray_8b` matches on 23.2 and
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
Erick's cells).

## Quantus

The port ships `quantus/extraction/typical` and `extview.trp`, but no technology
library and no `corner.defs`. `run_pex.sh` assembles both in its run directory.

Extracted-view output also needs `-cdl_out_map_directory`, which is the LVS
run's `si` directory. The normal Spectre netlister then netlists the OA
extracted view, so devices come out with the model names the sky130 model files
define (`nfet_01v8`, `cap_mim_m3_1 l= w=`). Parasitics are plain
`capacitor`/`resistor`.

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
