# sar_afe: the ADC's analog front end as a hard macro

This macro is the analog half of the 8-bit SAR ADC. It contains the analog team's two
capacitor DACs (`cdac_8b`: an 8-bit MIM-capacitor array, its bit-driver
inverters and the bootstrapped sampling switch) and their comparator. The digital half is the SAR state machine (`sarlogic`) plus an SR
latch. That part is ordinary RTL and goes into the chip netlist next to the
macro (see [Connecting the SAR logic](#connecting-the-sar-logic)).

There are three placement variants of the same circuit, so an ADC can sit
anywhere along the bottom of the core with short analog inputs:

| Cell | Size (µm) | Analog inputs | Digital pins | For a macro at the chip's |
|---|---|---|---|---|
| `sar_afe` | 260.0 × 429.32 | left edge (met3) | right edge (met3) | **bottom-left**: inputs from the left pad row |
| `sar_afe_r` | 260.0 × 429.32 | right edge (met3) | left edge (met3) | bottom-right: inputs from the right pad row |
| `sar_afe_b` | 429.32 × 260.0 | bottom edge (met3) | top edge (met2) | bottom, mid-chip: inputs from the bottom pad row |

`sar_afe_r` is `sar_afe` mirrored, and `sar_afe_b` is `sar_afe` rotated by 90°.
Inside they are the same layout, so they have the same parasitics and the same
`.lib` timing. Only the edge pins and the supply straps differ.

Everything here is generated from the Virtuoso library `analog/cadence/sar_adc`
by `analog/cadence/pv/macro/export_macro.sh`. Don't edit these files;
regenerate them (see [Regenerating](#regenerating)).

| File (`CELL` = one of the three) | Use |
|---|---|
| `CELL.lef` | Innovus: append to `lef_file_list`, after the tech LEF |
| `CELL__<corner>.lib` | Genus and Innovus. There is one file per corner of `nanosoc_chip_pads.mmmc`: `ss_100C_1v60`, `ff_100C_1v95`, `tt_100C_1v80`, plus `tt_025C_1v80`. |
| `CELL.gds` | `write_stream -merge`. Every subcell is renamed `CELL__<name>`, so nothing collides with the standard-cell, SRAM or IO GDS, or with another variant. |
| `CELL.v` | Port list only, for simulation and LEC. **Don't read it into Genus**: the cell comes from the `.lib`. |
| `CELL.cdl` | LVS source netlist, with subcells renamed as in the GDS. Chip LVS can also black-box the macro, because it is signed off on its own. |

## The macro (`sar_afe`)

From bottom to top: the supply buses, the N-side `cdac_8b`, a 12 µm gap,
the P-side `cdac_8b` (mirrored, so both cells' input and top-plate corners
face the gap), and the supply buses again. `vinp`/`vinn` come in from the
left edge straight to each CDAC's input corner. The comparator sits to
the right of the CDACs, level with the gap, rotated so its inputs face them.
Every digital line runs to the right edge, so the SAR logic belongs to the
macro's right.

- **LEF settings:** `CLASS BLOCK`, origin at the bottom-left corner, `SYMMETRY X Y`.
- **Coordinates:** all values below are in µm from the macro origin.

| Pins | Layer | Position |
|---|---|---|
| `vinp`, `vinn` | met3 | left edge, y = 221.81 and 207.51 (0.4 wide) |
| `ctlp[0..7]` | met3 | right edge, y = 328.10, 329.46, 336.94, 319.94, 353.26, 311.78, 302.94, 294.10 |
| `sample` | met3 | right edge, y = 253.30 |
| `trima[i]`, i = 0..4 | met3 | right edge, y = 236.98 + 1.36·i |
| `outn` | met3 | right edge, y = 217.94 |
| `outp` | met3 | right edge, y = 211.82 |
| `clk` | met3 | right edge, y = 207.06 |
| `trimb[i]`, i = 0..4 | met3 | right edge, y = 192.10 − 1.36·i |
| `ctln[0..7]` | met3 | right edge, y = 101.66, 100.30, 92.82, 109.14, 75.82, 117.30, 126.14, 134.98 |
| `vssa` | met4 | full-height straps (y 0–429.32), x 1–5 and 255–259 |
| `vdda` | met4 | full-height straps, x 7–11, 19–23, 237–241 and 249–253 |
| `vref` | met4 | full-height straps, x 13–17 and 243–247 |

- **Signal pins:** 0.6 × 0.4 µm met3 stubs touching the edge. The digital pins are centred on the `sky130_fd_sc_hd` met3 tracks (0.34 + 0.68·k from the macro origin), so place the macro at a y that is a multiple of 0.68 µm from the core's track origin, and at an x that is a multiple of 0.46 µm. The `ctl` pins come straight across from each CDAC's bit drivers, so they are in the CDAC's driver order, not bit order; P&R connects them by name.
- **Supplies** (since 28 Nov 2026; there is no `vdd` pin and no `vss` pin any more):
  - `vdda` is the macro's 1.8 V supply: the bootstrapped sampling switches and the comparator. On the OpenFrame chip it is `vccd2`.
  - `vref` is the CDAC reference: the bit-driver inverters set the DAC levels from it. It is meant to be a separate, heavily decoupled reference: a pad of its own with an off-chip capacitor.
  - `vssa` is the macro's only ground: the CDACs, the comparator and every substrate tap. On the OpenFrame chip it is `vssd2`. The dummy bit driver's input of each CDAC is tied to it inside the macro.
  - The straps are where they were: the outer pair that was `vss` is `vssa`, and the inner pair that was `vdd` (the comparator's feed comes from the right-hand one) is a second pair of `vdda` straps.
  - Each strap pair is joined inside the macro by a met3 bus below and above the CDACs, and the two `vdda` pairs to each other where the outer `vdda` bus crosses the inner straps. Connect every strap all the same: the buses are 1 µm wide.
- **Obstructions:** li1 through met4 are obstructed over the whole macro, except at the pins. met5 is obstructed over x 0–235.32, y 3.5–425.82: 89 % of the macro, the extent of the macro's met5 shapes, its met5 fill-block shapes included, grown by 2 µm (since the views of 28 Nov; until then only the comparator's clock, x 210.49–234.63, y 204.18–209.78). Only a 24.68 µm strip along the digital-pin edge and 3.5 µm at the top and bottom are free on met5, so the chip's met5 stripes must stay off the macro: power it with a block ring, as the OpenFrame chip does (`ASIC_ours/openframe/Cadence/scripts/power_plan.tcl`).
- **Antenna areas:** per signal pin the LEF has the gate and diffusion area (from the transistor-level netlist, checked against the layout) and, per layer, the metal area, metal side area and cut area that the macro itself hangs on the pin's gates (`ANTENNAPARTIALMETALAREA`, `ANTENNAPARTIALMETALSIDEAREA`, `ANTENNAPARTIALCUTAREA`, traced from the GDS). The 16 `ctlp`/`ctln` pins are over the rule on their own: 54 µm of met3 on a 0.1455 µm² gate, a side-area ratio of 598 against 400. They need a diode each from the router (`route_design_antenna_diode_insertion`, which the chip flow sets). The trims reach 211 and `sample` 146.
- **Fill blocks:** the GDS has fill-block shapes on diffusion, li1 and met1 to met5 (GDS 65/98, 67/98, 68/98 to 72/98) over three boxes: the CDACs with the gap between them (x 23–208.19, y 5.5–423.82), the corridor of the inputs (x 0–23, y 203.01–226.31) and the comparator (x 208.19–233.32, y 189.62–239.69). The shuttle's fill stays out of them. They are 71 % of the macro, and the density rules still count them: see [28 Nov 2026](#28-nov-2026-vdda-vssa-and-vref-antenna-areas-fill-blocks).
- **Pin capacitances:** in the `.lib`. Each value is the gate capacitance plus the wire capacitance from the Quantus extraction. `ctlp`/`ctln` are 9–10 fF and the trims 10–12 fF. `clk` is 28 fF, and `sample` 57 fF: it runs inside each `cdac_8b` to its switch.
- **Sampling load:** `vinp` and `vinn` each sample **8.19 pF** of CDAC through the bootstrapped switch. The input pad and sensor must drive that.

### `sar_afe_r` and `sar_afe_b`

- **`sar_afe_r`:** every pin of `sar_afe` at x → 260 − x. The analog inputs are on the right edge and the digital pins on the left edge. The met5 obstruction is x 24.68–260, y 3.5–425.82.
- **`sar_afe_b`** (429.32 × 260):
  - **Analog inputs:** `vinp`/`vinn` are met3 stubs on the bottom edge, at x = 207.51 and 221.81.
  - **Digital pins:** met2 stubs on the top edge:
    - `ctlp[0..7]` at x 76.06–135.22 on the left;
    - `sample`, `trima`, `outn`, `outp`, `clk` and `trimb` in the middle, x 176.02–242.66;
    - `ctln[0..7]` at x 294.34–353.50 on the right.
  - **Supplies:** the supply pins are full-width **horizontal** met4 bands along the top and bottom edges. Counted from each edge: `vssa` y 1–5 / 255–259, `vdda` y 7–11 / 249–253, `vref` y 13–17 / 243–247, `vdda` again y 19–23 / 237–241.
  - **Powering it:** use a block ring whose left/right sides are met5 and whose top/bottom sides are met4, so that each band's ends can be joined across the inner rings. This is the reverse of the ring for the other two variants.
  - **met5 obstruction:** x 3.5–425.82, y 0–235.32.

## Placing it on the chip

On the OpenFrame chip (`ASIC_ours/openframe`) `sar_afe` sits in the top right
corner of the core inside a block ring, with its analog inputs from the top
edge's pads; this section was written for the pad-ring chip.

The pad-ring chip's floorplan of October (`ASIC_ours/Cadence/scripts/floorplan.tcl` on
`sky130-flow-fixes`) has a 2920 × 3520 µm core with the four SRAMs in its
upper corners, which leaves the free space along the bottom of the core.

- **The ADC:** put `sar_afe` at the bottom-left of the core, in R0, a few µm inside the core edges, for example:
  ```tcl
  set c [get_db current_design .core_bbox]
  set x [expr {[lindex $c 0 0] + 0.46 * 44}]
  set y [expr {[lindex $c 0 1] + 0.68 * 30}]
  place_inst <adc>/u_afe [list $x $y] r0 -fixed
  create_place_halo -insts <adc>/u_afe -halo_deltas {9.6 9.6 9.6 9.6}
  create_route_halo -insts <adc>/u_afe -space 4.8 -bottom_layer met1 -top_layer met4
  ```
- **The SAR logic:** goes to its right, nearest the `outp`/`outn`/`clk` pins (y ≈ 207–218 above the macro origin).
- **Analog input pads:** the two belong at the bottom of the left pad row, level with `vinp`/`vinn` (about 207–222 µm above the macro's bottom edge), so the inputs run straight in on met3.
  - In `nanosoc_io_plan.io` the bottom of that row is `uPAD_VDDIO_1`, `VSSIO_1`, `VDD_1`, `VSS_1`, then `P0_15` and `P1_00`. Take the analog pads from there.
  - The VDDA/VSSA pads already in `nanosoc_chip_pads.v` aren't in the IO plan yet; they belong next to the macro too.
- **Extra ADCs:** `sar_afe_b` along the bottom edge takes its inputs from the bottom pad row; `sar_afe_r` at the bottom-right takes them from the right pad row.

## Hooking it into `ASIC_ours/Cadence`

1. **`config.tcl`** (for each variant used):
   ```tcl
   set sar_afe_dir [file normalize ../../macros/sar_afe]
   lappend lef_file_list $sar_afe_dir/sar_afe.lef
   lappend lib_search_path_list $sar_afe_dir
   lappend syn_lib_list sar_afe__tt_025C_1v80.lib
   ```
2. **`nanosoc_chip_pads.mmmc`**: add the matching corner to each library set:
   - `sar_afe__ss_100C_1v60.lib` → `default_libset_max`
   - `sar_afe__ff_100C_1v95.lib` → `default_libset_min`
   - `sar_afe__tt_100C_1v80.lib` → `typical_libset`
3. **`floorplan.tcl`**: place it as above.
4. **`power_plan.tcl`**:
   ```tcl
   connect_global_net VDDA -type pg_pin -pin_base_name vdda -inst_base_name <adc>/u_afe
   connect_global_net VREF -type pg_pin -pin_base_name vref -inst_base_name <adc>/u_afe
   connect_global_net VSSA -type pg_pin -pin_base_name vssa -inst_base_name <adc>/u_afe
   ```
   - Add the instance to `power_stripes_all_macros`, so the met4 stripes go around it. Keep the met5 stripes off it as well: met5 is obstructed over most of the macro.
   - Then join the strap ends with `route_special -connect {block_pin ...} -block_pin use_lef`, or with a block ring.
   - **UPF:** the macro has three supply pins of its own and none on the standard cells' supply: `vdda`, `vssa`, and `vref` on its own reference supply.
5. **Stream-out**: add `sar_afe.gds` (and any other variant's GDS) to the `-merge` list.
6. **The ADC's RTL and the two analog pads.** `sar_adc` and the analog-input
   plumbing to `nanosoc_chip` (`ADC_VINP`/`ADC_VINN`) are already in the RTL.
   What's left is in the pad-ring flow's files:
   - **`constraints.sdc`:** after its `create_clock` lines, add
     `source $::env(ACCELERATOR_DIR)/ADC/sar_adc.sdc`
     (the ADC's generated clocks, the latch's loop break and the clock-domain crossing; header of that file).
   - **`nanosoc_chip_pads.v`:**
     - two ports, `inout wire ADC_VINP, ADC_VINN`;
     - two wires, `pad_adc_vinp` and `pad_adc_vinn`;
     - `.ADC_VINP(pad_adc_vinp), .ADC_VINN(pad_adc_vinn)` on `u_nanosoc_chip`;
     - two pads: `sky130_ef_io__analog_pad uPAD_ADC_VINP (.P_PAD(ADC_VINP), .P_CORE(pad_adc_vinp));`, and the same for VINN.
   - **Libraries:** add `sky130_ef_io__analog_stubs.lib` to `IO_PAD_DRIVER` and to each MMMC corner.
   - **IO plan:** place the two pads facing the macro's analog edge; for `sar_afe` that is the bottom of the left pad row.
   - **Innovus:** don't buffer these two nets.

### Checked in Innovus

This check was made on the macro with `vdd` and `vss` pins and has **not been
repeated on the views of 28 Nov** (three supply pins, antenna areas in the
LEF, met5 obstructed over most of the macro); `smoke.tcl` is updated for them.
The OpenFrame chip was placed, routed and signed off with the views of 28 Nov
(`ASIC_ours/openframe/README.md`).

The hook-up was checked on the Cadence box on 20 Oct 2026, with Innovus 22.1
and the `sky130_fd_sc_hd` PDK this flow uses (`analog/cadence/pv/macro/innovus_smoke/`).

**Setup:**
- One die (core 1500 × 800 µm) with all three variants along its bottom: `sar_afe` at the bottom-left, `sar_afe_b` in the middle, `sar_afe_r` at the bottom-right.
- Each macro's digital pins are buffered to top-edge IOs. `vinp`/`vinn` go to IOs on the die edge the macro's analog side faces.
- Power: core rings, met4 stripes kept off the macros, met5 stripes across them (the LEF of the time allowed it), block rings, `route_special` to the block pins, and separate `VDDA` and `VREF` nets.

**Results:**
- NanoRoute routed all 186 signal nets with **0 DRC and 0 process-antenna violations**.
- No supply pin of any macro is left unconnected (`VDDA` and `VREF` reach every macro's straps).
- `check_connectivity` lists only the harness's own items: the buffers' `VNB` body pins, stripe ends at the macros' met5 obstruction, and ring segments the harness leaves open.

To rerun: `MACRO_OUT=<this dir> innovus -stylus -no_gui -batch -files smoke.tcl`.

## Connecting the SAR logic

`sar_adc` (`agriculture_soc_main/ADC/sar_adc.v`) is the synthesisable ADC that
replaces `dummy_adc` in `adc_apb_wrapper_rev2.v`, with the same digital ports
(`clk rstn en cal valid result`) plus `vinp`/`vinn`:

```
sar_adc
 ├ clock divider   PCLK → ADC clock (CLK_DIV)
 ├ sarlogic        the FSM (analog/cadence/sar_adc/sarlogic, the analog team's 10-cycle version)
 │                 sample, ctlp[7:0], ctln[7:0], trima/trimb[4:0], clkc → sar_afe
 ├ SR latch        two sky130_fd_sc_hd__nand2, dont_touch:
 │                   q  = NAND(outn, qn)    q is comp
 │                   qn = NAND(outp, q)
 └ sar_afe         this macro (clkc → clk)
```

**The latch must be a NAND (active-low) latch.** The comparator resets both
outputs **high** whenever its `clk` is low. On the rising edge exactly one
output falls: `outn` falls when the comparator's vp > vn, which sets `comp`.
The NAND latch holds that decision through the reset, so `sarlogic` samples a
stable `comp`. The instance names for the physical flow (`u_afe`, `u_latch`,
`u_logic`) are in `sar_adc.v`'s header. The constraints and the pad hook-up
are step 6 above.

## Status (20 Oct 2026)

- **Built on the team's 20 Oct `cdac_8b`,** which carries the bootstrapped switch itself and passes LVS and DRC on its own (with PR 2's inverter poly fix).
- **LVS: MATCH** for all three cells.
  - Pegasus 23.2 with the patched PDK deck.
  - The trim's MOM unit cap `sarcta__C0` is black-boxed. `cdac_8b` is now an ordinary subcell; it no longer has to be compared flattened. See `analog/cadence/pv/README.md`.
- **DRC:** no real violations. Density and fill rules come from chip-level fill.
- **Parasitic extraction:** Quantus RC, 98 FETs and 656 MIM caps, 12.9k C and 10.6k R. Its ports are identical to the schematic netlist's.
- **Simulation:** the six firmware tests run in Xcelium AMS with the chip's `sar_adc` RTL and this macro, as its schematic and as its Quantus extraction.
  - All six pass, with Spectre clean, and the negative control fails as it should.
  - At the chip's ADC clock the codes match an ideal model sample by sample: within 1 LSB as a schematic and 2 LSB extracted, on all 112 samples.
  - The step check still flags the same few samples as before the rebuild, because the suite clocks the ADC three times faster than the chip and two tests alias the test tone. See `agriculture_soc_main/AMS/INTEGRATION.md`.
- **Open items:**
  - The timing arcs and corner scaling are estimates until the comparator is characterised.
  - **Back-to-back conversions, extracted:** a +3 % gain error at the chip's clock for a conversion within 10 µs of the previous one; after a longer idle it is +0.65 %, and the schematic has +0.3 %. The 20 Oct rebuild didn't change it, so neither the old top-plate route nor the supply wiring is the cause. The switch's boost recharge is the leading candidate (`agriculture_soc_main/AMS/INTEGRATION.md`).
  - **Calibration diverges.** `sarlogic` assumes that raising `trima` raises the `vinp` side, but the macro lowers it. The fix goes in `sarlogic`, or as a `trima`/`trimb` cross in `sar_adc`.
  - **Two conversions per trigger.** `wrapper_control_2` holds `en` until the synchronised `valid` arrives. Harmless, but it doubles the ADC's power.
  - **`vref` decoupling:** how much, and whether on-chip or through a pad, is still to be decided.

### 19 Nov 2026: two layout fixes for the shuttle's checks

The views were regenerated after two fixes in the leaf cells. The coordinates
and the before/after tables are in `analog/cadence/pv/README.md`.

- **`MR_capm.SP.2`:** ChipFoundry's FEOL deck had one violation, in `bootstrap_sw`. The via stack on the boost capacitors' top-plate strap is narrowed from 3 × 2 to 2 × 2 cuts, so that its met3 pad is 1.2 µm from the nearest capacitor's bottom plate.
- **Solid metal:** the met2 `vssa` shield plane of `carray_8b` has five more slots, each 1.0 µm wide, in the gap after every third unit-cell column. The largest solid met2 square is now 27.3 µm (76.4 µm before), under the 30 µm guideline. On the other metal layers the largest is 6.9 µm (met3).
- **The LEF is unchanged.** All three are identical to the previous files from their second line on (the first holds the date): outline, pins, obstructions and antenna areas. Nothing changes for place and route.
- **`.lib`:** the `sample` pin goes from 57.60 to 57.43 fF and `clk` from 27.65 to 27.64 fF. The arcs are unchanged.
- **Checks:** on each variant's GDS the FEOL and BEOL decks give 0 violations. Pegasus DRC has no real violation, with the same density/fill rules as before. LVS matches for `bootstrap_sw`, `carray_8b`, `cdac_8b` and the three macros with the black box, and for `sar_afe` with the trim's ideal capacitor filtered (the extraction's comparison).
- **Extraction:** 98 FETs and 656 MIM caps as before, 13.1k C and 10.2k R. The top plates' parasitic capacitance falls by 0.7 % on the P side (860.7 to 854.7 fF) and 0.6 % on the N side, each bottom plate's by at most 1.0 %, and no net's total moves by more than 1 %.
- **Simulation:** one mixed-signal run with the new extraction at the board's clock (100 ns, `adc_clkdiv` 4, `adc_samplediv` 8, 52 conversions against the ideal model) gives a code error of −1..+2 LSB, a gain error of +2.10 % and a carry-over of +0.12 %. The extraction before the fixes gave −1..+2 LSB, +2.35 % and +0.11 % on the same run.

### 20 Nov 2026: rebuilt on the team's current cells

The views were regenerated on the capacitor array of #135 and the resized
sampling switch of the `bootstrap-sw` branch. What came from where, and the
tables, are in `analog/cadence/pv/README.md`.

- **The array** (`carray_8b`, and `cdac_8b` around it) no longer has a solid met2 `vssa` plane, so the slots of 19 Nov are gone with it. The largest solid square of metal in the macro is 6.9 µm (met3); on met2 it is 4.8 µm.
- **The switch** has a larger enable inverter (1/0.4 µm devices). Its met2 to met4 are as before, so `MR_capm.SP.2` was still there and the via-stack change of 19 Nov was made on it again.
- **The LEF** is the same from its second line on, but for one figure: the `sample` pin's `ANTENNAGATEAREA` goes from 0.511 to 1.6 µm² (the two inverters' gates). Outline, pins and obstructions are unchanged, so nothing changes for place and route.
- **`.lib`:** the `sample` pin goes from 57.43 to 78.67 fF. Every other pin is within 0.01 fF, and the arcs are unchanged.
- **Checks:** Pegasus DRC has no real violation in `bootstrap_sw`, `carray_8b`, `cdac_8b` and the three macros. LVS matches for the same cells (the macros with the black box, `sar_afe` also with the trim's ideal capacitor filtered). On each variant's GDS ChipFoundry's FEOL and BEOL decks give 0 violations.
- **Extraction:** 98 FETs and 656 MIM caps as before, 16.3k C and 18.7k R. The top plates' parasitic capacitance falls from 854.7 to 791.3 fF, and the part of it to `vss` and `vref`, which attenuates the signal, from 198 to 139 fF.
- **Simulation:** at the board's clock and the reset setting (100 ns, `adc_clkdiv` 4, `adc_samplediv` 8) the extracted macro gives a code error of −1..+2 LSB, as before, and a gain error of +1.47 % where the 19 Nov macro had +2.10 %. The schematic macro gives 0..+1 LSB.
- **The back-to-back item** in the list above is explained (`ASIC_ours/openframe/README.md`, "Mixed-signal runs with the clock registers"): it was a constant gain error from the top plates' parasitic capacitance, now +1.5 %, plus a carry-over of the previous sample when the sampling phase is as short as 240 ns. The sampling phase is 480 ns or more by default since 19 Nov.

### 28 Nov 2026: vdda, vssa and vref; antenna areas; fill blocks

The macro was rebuilt with a new supply arrangement, and three items of the
design review went in with it. The method and the tables are in
`analog/cadence/pv/README.md`.

- **Supplies:** pins `vdda` (1.8 V, now the comparator's supply too), `vssa` (the only ground) and `vref`. The pins `vdd` and `vss` are gone. No wire moved: the straps that were `vss` are `vssa`, the straps that were `vdd` are a second pair of `vdda` straps, and 12 via3 cuts join the two `vdda` pairs inside the macro. Outline and signal pins are unchanged.
- **The comparator in the netlists:** the macro's schematic and CDL hold `comparator_core` directly, connected as the layout of its wrapper `comparator` connects it. The wrapper's schematic on main inverts the output and does not match its layout; the macro no longer uses it, and the wrapper's layout, which the macro places, is as it was on 20 Nov (XOR).
- **Antenna areas** in the LEF, per pin and layer, traced from the GDS. The `ANTENNAGATEAREA` of `trima`/`trimb[2..4]` (0.6, 1.2, 2.4 µm²) and of `clk` (1.8 µm²) is corrected: the old figures (0.3 and 1.5) missed the devices' multipliers. The 16 `ctlp`/`ctln` pins need a diode each from the router.
- **Fill blocks** over the CDACs, the inputs' corridor and the comparator, on diffusion, li1 and met1 to met5. The blocked area is 79,263 µm² and holds only the macro's own pattern: 0.1 % on diffusion and li1, 2.7 % on met1, 24.9 % on met2, 22.4 % on met3, 12.6 % on met4, nothing on met5. For a 700 µm density window that holds the whole macro, the rest of the window must then average 39.3 % on diffusion (the rule's minimum is 33 %), 41.7 % on li1, 41.2 % on met1, 37.0 % on met2, 37.4 % on met3, 39.3 % on met4 (35 %) and 53.7 % on met5 (45 %). **Whether the filled chip reaches that is not known** until the shuttle's fill has been run on it.
- **Substrate taps** drawn by the macro's top level: one on each dummy bit driver's input, which was tied to `vssa` only through 51 µm of met3 and met4 (an antenna ratio of 568 inside the macro), and a strip beside the comparator core, whose n-diffusions were 18 to 19.5 µm from the nearest tap (now 2.6 to 5.8 µm; the open PDK's latch-up rule wants 15 µm).
- **Checks, all three variants:** Pegasus LVS MATCH (trim unit capacitor as a black box, 35 ports); Pegasus DRC no real violation, the same 12 density and fill rules as before; ChipFoundry's FEOL and BEOL decks 0 violations; `check_views.py`: LEF, liberty, stub, CDL and GDS labels agree.
- **Against the GDS of 20 Nov,** flat XOR: 0.48 µm² of via3, the taps (tap 4.4, psdm 7.6, li1 3.5, met1 9.7 µm² and their contacts) and the fill-block layers. Nothing else.
- **Extraction:** 98 FETs and 656 MIM caps, 16.3k C and 18.8k R. The top plates have 791.3 / 791.1 fF to all other nets, of which 139.5 / 139.3 fF to `vssa` and `vref`: the figures of 20 Nov.
- **Not run on these views:** the Innovus smoke test (its script is updated for the new supplies and now checks process antennas). The OpenFrame chip was placed, routed and signed off with them on 28 Nov, and mixed-signal runs of the whole chip with this macro's schematic and extracted netlists were made then: at the board's reset setting codes within 0..+1 LSB of ideal (schematic) and −1..+1 LSB with a gain error of +1.36 % (extracted), and calibration converging onto 0x80 from +20 and −20 mV, schematic and extracted (`ASIC_ours/openframe/README.md`, "Result" under "Red-team review, fixes and rebuild"). The results quoted above for 20 Nov are for the macro with `vdd` and `vss`.

## Regenerating

On the Cadence box, from `analog/cadence/pv` (`source ~/.bashrc` first):

```
for c in sar_afe sar_afe_r sar_afe_b; do
  ./run_drc.sh sar_adc $c
  ./run_lvs.sh sar_adc $c --blackbox sarcta__C0
done
./run_pex.sh sar_adc sar_afe --gnd vssa --filter-source "C (CP)"   # no black box: the trim's unit caps come from the layout
./macro/export_macro.sh            # writes this directory, all three cells, and checks the views against each other
```

The layouts come from `macro/afe_lay.il` (`AFE_VARIANT=l|r|b`) and the
schematics from `macro/afe_sch.il`, which generates a cell's symbol again
when its pins have changed. The supplies are named in one table at the top of
`macro/export_macro.py`; the export stops at a pin that does not fit it.
