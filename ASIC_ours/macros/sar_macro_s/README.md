# sar_macro_s: the ADC macro with single-ended modes

Corner names (`tt`, `ss`, `ff`, `fs`, `sf`) are the sections of the PDK's ngspice library, whose first letter is
the PMOS: `fs` is SLOW NMOS with fast PMOS, `sf` fast NMOS with slow PMOS (`../../openframe/BOARD.md`, "Corner
names"; added 11 Dec).

`sar_macro_s` is `sar_macro_g` (the macro with a common-mode lift made on the
core's own capacitor arrays, `../sar_macro_g/README.md`) with two
**single-ended modes** in place of the quarter lift. In them the N array is
lifted by half of the reference and then stands still; only the P array
searches. A ground-referred sensor then gets a code of `vref`/256 (7 mV)
instead of `vref`/128 (14 mV), from 0 V up to the reference. It also cures the
array's error at the bottom of the input range (bit 6 of the P array is set a
little late, see below). The outline, the pins and the LEF's pin and
obstruction geometry are those of `sar_macro_g`, so the cell can take its place
without any other change to a floorplan. `sar_macro_s_r` is the mirrored cell.

## The modes

| `lift[1:0]` | Mode | Code | Inputs it is for |
|---|---|---|---|
| `00` (reset) | the macro is `sar_macro_hv` | 128 + 128·(vp − vn)/vref | as `sar_macro_hv` |
| `10` | both plates lifted by 127/256 of `vref` (`sar_macro_g`'s `1x`) | 128 + 128·(vp − vn)/vref | a differential signal near ground: both inputs from 0 V |
| `01` | single-ended, full range | 256·(vp − vn)/vref | a sensor on `vp` from 0 V to `vref`, its ground on `vn` |
| `11` | single-ended, zero at code 64 | 64 + 256·(vp − vn)/vref | the same sensor up to 0.75·`vdda` − 0.1 V, when the zero must not sit at the end of the scale (an offset of either sign stays visible; the way to read and subtract the converter's zero) |

- `lift[0]` selects single-ended, `lift[1]` lifts the P array (by a half in
  mode `10`, by a quarter in mode `11`).
- **No change to the chip's logic.** In the single-ended modes the macro
  ignores `ctln`: the N array's drivers are held inside the macro. The logic
  runs its usual search and delivers the code of the table.
- **Static while a conversion runs**; discard the first conversion after a
  change.
- `vn` is sampled too: a code is the difference to `vn`, the sensor's ground,
  which must be within 0.1 V of the chip's.
- What `sar_macro_g` had and this cell has not: the quarter lift of both
  plates (`sar_macro_g`'s mode `01`), which is the mode for a *differential*
  signal at a common mode between about 0.45 V and 0.70 V.

## How it works

A control bit at 1 puts its bottom plate at 0 V. While `sample` is high and
for a fixed delay after it has fallen (`hold`), gates inside the macro force
some control bits; when they let go, the bottom plates move and the top plate
rises.

| `lift` | P array sampled as / then | N array sampled as / then |
|---|---|---|
| `10` | 0xFF / as driven (0x80 first): +127 units | 0xFE / as driven (0x7F first): +127 units |
| `11` | 0xC0 / as driven: +64 units | 0xFF / held at 0x7F whatever `ctln` does: +128 units |
| `01` | as driven (0x80) | 0xFF / held at 0x7F: +128 units |

    hold = sample | (sample delayed by six stages)        se = lift0
    hla  = hold & (lift1 | lift0)    hl6 = hold & lift1    hlhp = hold & lift1 & !lift0
    P:  (ctlp<6> & ctlp<6> delayed) | hl6           ctlp<5:0> | hlhp
    N:  (ctln<7> & !se) | hla   ctln<6:1> | se   (ctln<0> | se) & !hlhp

In the single-ended modes the N plate stands at vn + `vref`/2 for the whole
conversion, and the search moves the P plate towards it. So:

- the comparator always has one input near 0.9 V: it works with the sensor at
  ground, at the normal clock, and its last decisions are always taken at a
  common mode of vn + `vref`/2, wherever `vp` is. The one-code error that the
  comparator shows near `vdda` (`../sar_macro_g/README.md`, the extracted
  table) is not met in these modes;
- in mode `01` nothing is added to the P plate: it starts at its input and
  ends at the N plate's level. So mode `01` gives up no range at the top, and
  **firmware cannot overstress the comparator through `vp`** (with a lift on
  the P side, a lift set for an input above its range puts up to 2.7 V on the
  comparator's 1.8 V gates);
- only one array converts, so a code is half as large, and the comparator's
  offset and noise count twice in codes: an offset of a few millivolts is a
  code here. Use mode `11` to see it and subtract it (its zero is at code 64).

**Bit 6 set late.** When the first decision is 0, the chip's logic clears bit
7 and sets bit 6 in the same instant. In the array, bit 6's bottom plate then
falls in about 10 ns, while bit 7's (128 units on one small inverter) is first
dragged below ground through the array and needs more than 60 ns to rise. The
top plate of an input near ground goes 0.5 to 0.7 V below ground meanwhile,
the sampling switch's junction conducts, and the plate comes back up to 37 mV
too high: the plain converter's error at the bottom of its range, and 4 to 5
codes of a single-ended mode at the sf corners. Here bit 6 of the P array is
set through eleven delay cells (about 40 ns at the slow cold corner) and
cleared at once: pc<6> = (ctlp<6> & ctlp<6> delayed) | hl6. Bit 7's plate has
a head start, the top plate stays above the level at which it gains charge
(−0.34 V at sf 125 °C, −0.57 V at sf −40 °C, where it was −0.54 V and −0.69 V),
and the error is gone. Bit 6's own trial has 800 ns, so the delay costs
nothing. It acts in every mode.

At the start of the next sampling the control word resets, and, as in every
macro built on this array, the P plate then stands above its old sample for
about 10 ns (bit 7's small driver cannot hold its bottom plate while the other
bits' plates rise): by up to 0.6 V after a code near 255. In mode `01` a sensor
near the supply gives such a code, so the plate then reaches `vdda` + 0.6 V for
those nanoseconds in every conversion (2.53 V at 1.95 V); the comparator is in
reset then. `sar_macro_hv` does the same after a high code with its input near
the supply.

The delay line, the gate cells (`sarg_nor2`, `sarg_dly`, the analog team's
`inverter`), the supplies and the way the lines are cut and gated under their
own met3 are `sar_macro_g`'s; fifteen of the sixteen control lines are gated
here (all but `ctlp<7>`) instead of ten, and the delay of bit 6 is two rows of
the same delay cell above the lift's delay row. The analog team's cells are used
untouched.

## Ranges and rules

| `lift` | `vp` | `vn` | Notes |
|---|---|---|---|
| `01` | 0 V to `vref` (at most `vdda`) | 0 to 0.1 V | codes 0 to 255; a `vp` below `vn` reads 0 |
| `11` | 0 V to 0.75·`vdda` − 0.1 V | 0 to 0.1 V | codes 64 to about 240; down to code 0 for `vp` below `vn` |
| `10` | as `sar_macro_g`'s `1x`: 0 V to `vdda`/2 − 0.4 V | the same | common mode at most `vdda`/2 − 0.5 V |
| `00` | as `sar_macro_hv` | | |

- **Static while a conversion runs**; discard the first conversion after a
  change of mode. The first sampling after a change starts from plates in the
  old mode's state: after a conversion of code 0 in a single-ended mode, a
  change to mode `10` takes all 255 units of the P array down at once, and the
  P plate sits at its junction's clamp (−0.7 to −0.8 V in simulation) for the
  nanoseconds until the sampling switch has closed. Within one mode the lowest
  plate of the sweep is −0.57 V.
- **`vn` is the sensor's ground**, within 0.1 V of the chip's. The comparator
  works at vn + `vref`/2 and its offset grows with that level: with `vn` at
  0.2 V or more a code is 1 low at the hot sf corner; from `vdda`/2 upwards
  the N plate would pass `vdda`.
- **`adc_clkdiv` 4** (8 at most), as for any lift: the N plate stands
  `vref`/2 above an input at ground and droops through its open switch when
  hot.
- Calibration: as for `sar_macro_hv`, with both inputs at a common mode of
  0.8 V or more; not in place with the inputs near ground (the calibration
  keeps `sample` high, where no lift acts). Or keep the reset trim and subtract
  a zero reading taken in mode `11`.
- The gain is that of the other macros (the top plates' parasitic: about
  +1.5 % on the extraction), so the last codes are reached about 1.5 % below
  `vref`. Convert with it: vp − vn = (code + 0.5 − Z)·`vref`/256/(1 + 0.0157),
  Z = 0 in mode `01` and 64 in mode `11`.

## What it costs

| | |
|---|---|
| Against `sar_macro_g` | the quarter lift of both plates is gone; five more control lines are gated and bit 6 has its delay (61 gates and delay cells instead of 35) |
| Comparator offset and noise | twice as large in codes in the single-ended modes |
| Rejection of a common disturbance | `vn` is sampled like `vp`, so what is common to both at the sampling instant cancels as before; what couples to one top plate during the conversion no longer does |
| Hold | as with any lift: `adc_clkdiv` 4, 8 at most |
| Bit 6 of the P array | set about 10 to 40 ns after the logic asks for it (of the 800 ns its trial has) |
| Reference | one array's worth of switching per conversion in the single-ended modes, plus the N array's lift |
| Fill, antenna, `sample` | as `sar_macro_g`: the gates lie under no fill block (the same window: x 213.9 to 279.0 µm, y 143.6 to 425.7 µm from the macro's origin); `ctlp<7>` is the one control line that is not gated (946.7 at met3 on the macro alone, as each of the sixteen on `sar_macro_hv`) |

## Proof

Sign-off of 8 and 9 Dec 2026; the run directories are named in the round's
status file. Simulation: Spectre closed loop round the macro with a Verilog-A
copy of the chip's SAR logic and clock divider, 400 ns half period
(`adc_clkdiv` 4), 1.6 µs sampling, trim at its reset value; test inputs in the
middle of a code, so that an error beyond half a code changes the code; one
conversion discarded after each change of mode. Corners ss, ff, fs, sf, tt at
−40 and 125 °C, 1.6 and 1.95 V (`vdda` = `vref`), and tt 27 °C 1.8 V: 21
combinations. In the single-ended modes a code is 6.25 to 7.6 mV.

| What | Result |
|---|---|
| **Mode `01`, schematic**: `vp` from the middle of code 0 (3 mV) to `vdda` − 16 mV, `vn` at 0 and 0.1 V | exact in 315 of 315 conversions over the 21 combinations |
| **Mode `11`, schematic**: `vp` from 3 mV to 0.75·`vdda` − 0.1 V, `vn` at 0 and 0.05 V | exact in 231 of 231 |
| the single-ended modes with `vn` above the stated 0.1 V | `vn` 0.2 V: 143 of 147 (the four wrong: one code low, 16 mV above `vn`, at the four sf corners); 0.3 V: 61 of 63; 0.4 V: 9 of 21 |
| **Mode `10`, schematic** (`sar_macro_g`'s sets `half` and `hspec`) | 461 of 462; the one wrong (sf 125 °C 1.95 V) is at a common mode of `vdda`/2 − 0.2 V, above the stated limit |
| **Mode `00` against `sar_macro_hv`**, mid-scale and the whole range | 294 of 294 right. `sar_macro_hv` itself has 290 of these right: its four wrong ones (full-scale negative at sf reads 2 or 3) are the error that the late bit 6 cures |
| bit 6 set late: mode `01` at codes 0, 1, 3, 7, 28, 64, 100, 128, sf 125 °C 1.95 V and sf −40 °C 1.6 V, with 0 / 3 / 9 / 11 delay cells | conversions wrong of 8: 5 and 6 (up to 5 codes) / 5 (up to 2 codes; sf 125 °C only) / 0 and 0 / 0 and 0; lowest P plate −0.54 and −0.69 V / −0.52 V / −0.40 and −0.61 V / −0.34 and −0.57 V |
| the gates, evaluated from the netlist for every `lift` setting, `sample`, the delayed `sample` and 256 control-word pairs (4096 states) | the words the two arrays receive are those of the table in "How it works"; with one trunk swapped in the expectation: 576 states wrong |
| top plates, lowest and highest value in any run of the sweep | single-ended modes: −0.57 V and 2.65 V; modes `10` and `00`: −0.88 V (the N plate, plain mode, as `sar_macro_hv`) and 2.82 V (the lift's release, as `sar_macro_g`) |
| **Layout**: Pegasus LVS of `sar_macro_s` and `sar_macro_s_r` | MATCH, 36 ports; a netlist with the delayed copy's gate on the wrong trunk: MISMATCH |
| Pegasus DRC | no real violation; the 17 density and fill rules of `sar_macro_hv` |
| ChipFoundry FEOL / BEOL / off-grid decks on the two GDS | 0 / 0 / 0 |
| The exported GDS against `sar_macro_hv`'s, flattened, layer by layer | every shape that differs lies in the strip right of the arrays (x 212.69 to 293.795 µm, y 143.6 to 425.7 µm); removed from `sar_macro_hv`: the met3 of the fifteen cut lines only |
| LEF against `sar_macro_g`'s | pins and obstructions identical line for line, both cells; only the antenna figures differ |
| Antenna (`signoff/antenna_adc.py`, the macro alone) | over the limit: the four XI9 items of the arrays, with `sar_macro_hv`'s ratios, and `ctlp<7>` (946.7 at met3); nothing of the lift, of the single-ended modes or of bit 6's delay. The script must be told the new cell names to count the five as known |
| Extraction (`run_pex.sh` with the finger-width pass) | 819 FETs, 718 MIM capacitors, 51.4k C, 35.9k R; every MOS at its extracted finger width |

### Extracted closed loop

The whole macro's extraction; post-layout solver; expected code from the
extraction's own transfer (gain 1.0157); `vn` at ground unless said.

| Corner | Mode | `vp` in the middle of code | Codes read | |
|---|---|---|---|---|
| fs −40 °C 1.6 V | `01` | 0, 1, 7, 200 | 0, 1, 7, 200 | 4 of 4 |
| fs −40 °C 1.6 V | `11` | 64, 63 (3 mV below `vn`), 70, 200 | 64, 63, 70, 200 | 4 of 4 |
| fs −40 °C 1.6 V | `10` | both inputs at ground ± half a code, ± 3.5 codes | 128, 127, 131, 124 | 4 of 4 |
| ss −40 °C 1.6 V | `01` | 0, 1, 7, 254 | 0, 1, 7, 254 | 4 of 4 |
| sf −40 °C 1.6 V | `01` | 0, 1, 7, 254 | 0, 1, 7, 254 | 4 of 4 |
| tt 27 °C 1.8 V | `01` | 128, 254, 1, 200 | 128, 254, 1, 200 | 4 of 4 |
| ff 85 °C 1.95 V | `01` | 1, 128, 254, 200 | 1, 128, 254, 200 | 4 of 4 |
| sf 85 °C 1.95 V | `01` | 1, 128, 0, 254 | 1, 128, 0, 254 | 4 of 4 (without the late bit 6: 3 for 1) |
| ss −40 °C 1.8 V | `00` | common mode 0.9 V: 128, 127, 160, 96 | 128, 127, 160, 96 | 4 of 4 |
| ff 125 °C 1.95 V | `01` | 0, 1, 128, 254 | 0, 1, **129**, 254 | 3 of 4 |
| sf 125 °C 1.95 V | `01` | 1, 128, 254, 28 | 1, **129, 255, 29** | 1 of 4 |
| sf 125 °C 1.95 V | `11` | 64, 65, 128, 200 | 64, 65, **129, 201** | 2 of 4 |

**At 125 °C the single-ended modes read one code (7.6 mV) high on the
extraction when `vp` is more than about 0.2 V above `vn`**; they are right
there from −40 to 85 °C, and right at 125 °C next to ground. The plates at
every decision (a run of the extraction before bit 6 was delayed, sf 125 °C
1.95 V) show two small things that together pass half a code: the N plate
loses 2 mV over a conversion through its open sampling switch when `vn` is at
ground, and the extracted comparator, with the reset trim, decides "higher"
while the P plate is still 1.3 to 3.6 mV below the N plate (the schematic
comparator does not). One trim unit moves the code by half a code to a code at
that corner, so a calibrated converter would be within one code there, not
half. In the plain converter's units this is half an LSB.

Not simulated: noise; mismatch (Monte Carlo); the reference pin's network; the
single-ended modes with a reference below the supply; the hold at slower
clocks in the single-ended modes (the rule is taken over from `sar_macro_g`).

## Files

| File | Use |
|---|---|
| `sar_macro_s.lef`, `sar_macro_s__<corner>.lib`, `sar_macro_s.gds`, `sar_macro_s.cdl`, `sar_macro_s.v` | as for the other macros (`../sar_macro/README.md`); `_r` the mirrored cell |

`bench/`: the Spectre closed-loop bench (`loop.py` round a netlist of
`netlist_spectre.sh` or `run_pex.sh`, with `sarctl_w.va`, a Verilog-A copy of
the chip's SAR logic and divider, 64 conversions a run; `points.py` the test
points; `sweep.py` the job lines of the 21-corner sweep; `tab.py` the summary;
`logic.py` the static check of the gates; `minmax.py`, `window.py` the top
plates' extremes and a time window of a kept run).

Behavioural model: none yet. The rules for one are in the round's status file
(the codes of the table at the top; `vn` sampled; the single-ended modes
ignore `ctln`).

Regenerate (from `analog/cadence/pv`, in a directory whose `cds.lib` includes
`analog/cadence/cds.lib`; `sar_macro_g.il` first, for the gate cells):

```
MACRO_DIR=$PWD/macro virtuoso -nograph -replay macro/sar_macro_s.il        # schematic of sar_s
python3 macro/sar_s_lay.py sar_s_lay.il strip.txt && virtuoso -nograph -replay sar_s_lay.il
MACRO_DIR=$PWD/macro MACRO_CORE=sar_s MACRO_VIEW=layout MACRO_NAME=sar_macro_s MACRO_FILL_SKIP='^X' \
    virtuoso -nograph -replay macro/sar_macro.il                           # and MACRO_NAME=sar_macro_s_r MACRO_VARIANT=r
./run_lvs.sh sar_adc sar_macro_s --blackbox sarcta__C0 --sch-views schematic_hv
./run_drc.sh sar_adc sar_macro_s
./netlist_spectre.sh sar_adc sar_macro_s runs/sar_macro_s.sch.scs spectre cmos_sch cmos.sch schematic_hv schematic veriloga
LVS_SCH_VIEWS=schematic_hv ./run_pex.sh sar_adc sar_macro_s --gnd vssa --filter-source "C (CP)"
AFE_NAME=sar_macro_s SCH=runs/sar_macro_s.sch.scs macro/export_macro.sh --cell sar_macro_s --cell sar_macro_s_r
```

`strip.txt` (optional) is a dump of `sar_macro_hv`'s met1 to met3 shapes right
of the arrays, against which the layout script checks its own metal before it
writes anything.

## Not done, and what would come next

- The chip's `signoff/antenna_adc.py` needs this cell's name in its known-item
  patterns; the behavioural model and the firmware header need the two new
  transfer formulas.
- No Innovus smoke test of these views alone (the LEF's geometry is
  `sar_macro_g`'s).
- The one code at 125 °C: the N plate's leak is the sampling switch's (the
  analog team's cell); a zero reading taken in mode `11` at the working
  temperature removes the comparator's part.
- The N side of the plain mode has the mirror image of the error that the late
  bit 6 cures on the P side (its plate still reaches −0.88 V at sf): the same
  delay on `ctln<6>`'s clearing would cure it.
