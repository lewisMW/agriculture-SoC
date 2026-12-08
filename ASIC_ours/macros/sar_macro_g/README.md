# sar_macro_g: the ADC macro for a sensor near ground

`sar_macro_g` is `sar_macro_hv` (the analog team's core `sar_adc/sar` with the
thick-oxide sampling switch) with one thing added: after sampling, both
capacitor arrays' top plates can be lifted by a quarter or by half of the
reference, so that the comparator works at its usual common mode when the
inputs sit near ground. The outline (293.795 × 569.32 µm) and every pin of
`sar_macro_hv` are where they were; two pins are new. `sar_macro_g_r` is the
mirrored cell.

## Why

The comparator has an n-channel input pair on the sampled top plates. Below an
input common mode of about 0.65 V it is slow, and below about 0.60 V it does
not decide at the worst corner (fs, −40 °C). A ground-referred sensor on
`sar_macro` or `sar_macro_hv` therefore needs the other input biased at 1.2 V
or more and a slow ADC clock (`BOARD.md`). With the lift, both inputs may sit
at ground at the normal clock.

## The two new pins

| `lift[1:0]` | Both top plates rise by | Inputs it is for |
|---|---|---|
| `00` (reset) | nothing: the macro is `sar_macro_hv` | as `sar_macro_hv` |
| `01` | 64/256 of `vref` (0.45 V) | `vp` from 0 V; `vn` from 0.3 V; common mode 0.3 V to 0.75·`vdda` − 0.35 V; each input at most 0.75·`vdda` − 0.1 V |
| `10` or `11` | 127/256 of `vref` (0.89 V) | both inputs from 0 V (both at ground included) to `vdda`/2 − 0.1 V; common mode at most `vdda`/2 − 0.35 V |

The table is for `vref` = `vdda`. In volts:

| `lift` | | `vdda` 1.60 V | 1.80 V | 1.95 V |
|---|---|---|---|---|
| `1x` | each input | 0 to 0.70 V | 0 to 0.80 V | 0 to 0.875 V |
| `1x` | common mode | 0 to 0.45 V | 0 to 0.55 V | 0 to 0.625 V |
| `01` | `vp` | 0 to 1.10 V | 0 to 1.25 V | 0 to 1.36 V |
| `01` | `vn` | 0.3 to 1.10 V | 0.3 to 1.25 V | 0.3 to 1.36 V |
| `01` | common mode | 0.3 to 0.85 V | 0.3 to 1.00 V | 0.3 to 1.11 V |

**With a reference below the supply** the step shrinks with `vref` (127/256 or
64/256 of it), while the limits are distances from ground and from `vdda`:
after the lift the top plates' common mode must lie between 0.75 V (the
comparator's floor, with room) and `vdda` − 0.35 V, and each plate at most at
`vdda` − 0.1 V. So "both inputs at ground" in mode `1x` needs
0.496·`vref` ≥ 0.75 V: **`vref` of 1.5 V or more**; with a 1.3 to 1.4 V
reference the lifted plates sit at the comparator's floor.

- Inputs, 1.8 V logic, active high, on the right edge (met3, on the
  `sky130_fd_sc_hd` tracks): `lift[0]` at y 340.34 µm, `lift[1]` at y 347.14 µm.
- **Static while a conversion runs.** Change them only while the converter is
  idle, and discard the first conversion after a change (the first sampling
  after a change starts from plates that were not lifted).
- No timing relation to `sample` or `clk` is asked of the chip's logic: the
  edge that lifts is made inside the macro from `sample`.
- **The code does not change:** code = 128 + 128·(vp − vn)/vref as for the
  other macros. A lifted conversion and a plain one of the same inputs give the
  same code wherever both work.
- **Do not set a lift for inputs above its range: that is stress, not only a
  wrong code.** The top plates then go above `vdda` while the comparator
  decides (inputs at 1.8 V with `lift` = 1x put 2.7 V on its 1.8 V input gates
  in every conversion). Use a lift only on a channel whose sensor cannot exceed
  the range. Every other mistake with these pins costs a wrong code only.
- **With a lift keep the normal ADC clock (`adc_clkdiv` 4).** The slow clocks
  that `BOARD.md` advises for a sensor near ground on the plain macros
  (`adc_clkdiv` 16 to 32) are wrong here: the open sampling switch of an input
  at ground has its gate and its source at ground and now the whole lift
  across it, so that plate leaks back towards its input while the other does
  not, and hot (ff, 125 °C) a code is 1 LSB off at a half period of 1.6 µs or
  more.
- In mode `01` the sensor belongs on `vp` and the bias on `vn`: with `vn` below
  0.3 V the N plate dips below ground when it is lifted (its bit 6 falls before
  its bit 7 has risen) and the code reads up to 2 LSB low at the sf corner.
- Calibration: as for `sar_macro_hv`, with both inputs at a common mode where
  the plain comparator works (0.8 V or more). The lift does nothing while
  `sample` is high, so its setting does not matter during calibration.

## How it works

The conversion starts, as always, from the control words 0x80 (P) and 0x7F
(N); a control bit at 1 puts its bottom plate at 0 V (the bit drivers invert).
While `sample` is high, gates inside the macro force some bits of the two
control words, so that the arrays are sampled in another state:

| `lift` | Sampling state P / N | Released to | What moves at the release |
|---|---|---|---|
| `01` | 0xC0 / 0xBF | 0x80 / 0x7F | P: bit 6 up. N: bit 7 up, bit 6 down. +64 units each |
| `1x` | 0xFF / 0xFE | 0x80 / 0x7F | P: bits 6..0 up. N: bit 7 up, bit 0 down. +127 units each |

When the gates let go, the bottom plates named in the last column move and
both top plates rise by the same step. Nothing is added to the top plates and
no capacitor is added, so the gain, the codes and the kT/C noise are those of
`sar_macro_hv`.

The gates let go a fixed delay after `sample` has fallen at the macro's pin:

    hold = sample | (sample delayed by six stages)
    hla  = hold & (lift1 | lift0)     hlh = hold & lift1     hlq = hold & lift0 & !lift1
    P:  ctlp<6> | hla      ctlp<5:0> | hlh
    N:  ctln<7> | hla      ctln<6> & !hlq      ctln<0> & !hlh

Each delay stage is an inverter of the sampling switch's own thick-oxide
devices (1/0.5 µm, the sizes of the switch's pull-down) loaded by a thick-oxide
MOS capacitor, so the delay follows the switch's turn-off over process, supply
and temperature. This is why the lift is in the macro and not in the chip's
logic: there, the lift edge and the sampling edge leave the same clock edge,
and a switch that opens 2 ns after the plates start to move costs 1 to 2 LSB
(`adc-cm` study, 8 Dec 2026).

## What is new in the layout

The strip right of the capacitor arrays held nothing of the core below met3
except the comparator and the latch. In a copy of the core (`sar_g`) ten
control lines are cut there and taken through two-cell rows under their own
met3 lines; three met2 trunks carry `hlq`, `hla` and `hlh`; the delay line and
the decode sit between the `sample` line and `ctlp<7>`. The gates run from
`vdda` and `vssa` (met2 trunks under the core's own met4 straps). The analog
team's cells are used untouched: `cdac_8b`, `comparator`, `RS_latch` and the
buffers inside the copy, and `inverter` for every inverter of the lift. New
cells: `sarg_nor2` (the inverter's two device pcells, twice) and `sarg_dly`.
The fill blocks, the decoupling and the met1 under the arrays are
`sar_macro_hv`'s.

## What it costs

| | |
|---|---|
| Gain, codes | none: no capacitor added; `lift` = 00 gives `sar_macro_hv`'s code |
| Input range | the lift takes from the top what it gives at the bottom: inputs up to `vdda`/2 − 0.1 V (`1x`) or 0.75·`vdda` − 0.1 V (`01`) |
| Comparator offset, trim | the comparator works where it always did (common mode about 0.9 V), so its offset and its trim range are those found by a calibration at that common mode |
| Lift mismatch | both plates rise by the same step within 0.23 mV (0.016 LSB) at every corner simulated: an offset, not a gain error |
| Noise | not simulated; nothing is added to the top plates |
| Reference | the release draws about 8 pC more from `vref` per conversion (estimate: 23 pC without) |
| Control pins | the gated lines pass two gates (well under 1 ns) and load the chip with a gate and 10 to 20 µm of met1 instead of 80 µm of met3 |
| Hold time | with a lift and one input at ground, the lifted plate droops through the open switch when hot: `adc_clkdiv` 4 only (see the proof table) |
| `sample` | one more thick-oxide inverter and one gate on the pin. The pin now reaches a thick-oxide gate (1.0 of its 2.7455 µm² of gate area in the LEF, which carries no oxide class, so it is counted as thin); its antenna ratio inside the macro is 84.5 of 400. A chip-level check that takes the whole figure as thin gate understates the ratio on the thin gates by 2.7455/1.7455 = 1.57: for the net into `sample` read the limit as 254 |
| Fill | the delay row lies under fill blocks; the 16 `sarg_nor2` and 13 of the 15 inverters of the lift (x 221 to 278 µm, y 170 to 425 µm) lie under none, so they are the first devices of a converter macro that the chip's fill can reach. They are static gates; the DRC and LVS of the first filled chip with this macro are the check: no marker and no extra device in the window x 213.9 to 279.0 µm, y 143.6 to 425.7 µm from the macro's origin (x 14.8 to 79.9 µm in the mirrored cell). A marker there is cured by a fill block over the strip (one regeneration; it takes about 57 × 255 µm out of the fill of diff, poly, li1 and met1) |
| Top-plate excursions | see below |

**Top plates.** Releasing seven bit drivers at once makes the P plate overshoot
for about 10 ns (the one driver that holds bit 7 down is slow against seven
that pull up): up to the input plus 0.86·`vref`. The comparator is in reset
then (its channel at `vdda`), and the sampling switch is a 5 V device. At the
start of each sampling the plates come back down while the switch closes; with
an input at ground a plate dips below ground for a few ns (figures below). The
plain macro makes excursions of the same kind when its control words reset
after a full-scale code.

## Proof

Sign-off of 8 Dec 2026; the run directories are named in the round's status
file. Simulation: Spectre closed loop round the macro with a Verilog-A copy of
the chip's SAR logic and clock divider, 400 ns half period (`adc_clkdiv` 4),
1.6 µs sampling; test inputs at code centres, so that an error beyond 0.5 LSB
changes the code; corners ss, ff, fs, sf, tt at −40 and 125 °C, 1.6 and 1.95 V
(`vdda` = `vref`), and tt 27 °C 1.8 V: 21 combinations.

| What | Result |
|---|---|
| **`lift` = 1x, schematic**, both inputs between 0 V and `vdda`/2 − 0.09 V, both at ground included (set `half`) | exact in 294 of 294 conversions over the 21 combinations |
| the same points with `lift` = 00 at fs −40 °C (the control) | 63 or 192: the comparator does not decide |
| `lift` = 1x at the top of its range (set `hspec`) | 251 of 252; the one wrong (−1 LSB at sf 125 °C 1.95 V) is at a common mode of `vdda`/2 − 0.2 V; at `vdda`/2 − 0.25 V exact everywhere. The stated limit, `vdda`/2 − 0.35 V, leaves 0.1 V more |
| `lift` = 01 up to a common mode of 0.75·`vdda` − 0.2 V (set `qspec`) | exact in 294 of 294; the stated limit leaves 0.15 V |
| reference below the supply (the reviewer's runs: fs −40 °C, `vdda` 1.8 V, `lift` = 1x, both inputs near ground) | exact with `vref` 1.5, 1.4 and 1.3 V; 2 of 10 wrong with 1.2 V |
| hold: `lift` = 1x at a half period of 1.6 µs and 3.2 µs (`adc_clkdiv` 16, 32), set `half` | ff 125 °C, 1.6 and 1.95 V: 1 of 14 and 3 of 14 conversions 1 LSB off (one input at ground, the other 0.4 V or more away); fs 125 °C and tt 85 °C: exact; at 400 ns exact at every corner |
| 1 kΩ and 10 kΩ in series with each input and 5 pF at the pin; a sampling time of 0.8 µs | no code changes (tt; ss, fs, sf −40 °C 1.6 V) |
| `lift` = 01 below its range | common mode 0.20 V: 1 LSB wrong at fs and ss −40 °C 1.6 V; `vn` at ground with `vp` high: 1 to 2 LSB low at sf (the N plate dips below ground at the release) |
| **`lift` = 00 against `sar_macro_hv`**, mid-scale and the whole range (sets `off`, `ref`) | the same code in 294 of 294 conversions (4 of them wrong in both: full-scale negative at sf reads 2 or 3) |
| top of the ranges against `sar_macro_hv` with its plates at the same level (`halfhi`, `quarthi`, `refhi`) | the same −1 LSB at sf and at ss −40 °C 1.95 V when the comparator's common mode is within 0.15 V of `vdda`: the comparator's, not the lift's |
| the race (10 corners) | the sampling switch is off 0.33 to 1.33 ns after the `sample` pin; the first lifted driver's input moves 6.5 to 21.8 ns after it: margin 6.1 ns or more, ratio 9.6 to 42 |
| the step on the two plates | equal within 0.23 mV (0.016 LSB) at those corners |
| the gates of the lift, evaluated from the netlist for every `lift` setting, `sample`, the delayed `sample` and 256 control-word pairs (4096 states) | the words the two arrays receive are those of the table in "How it works"; with one trunk swapped in the expectation: 576 states wrong |
| top plates, lowest and highest value in any lifted run inside the ranges | −0.39 V and 2.81 V (`sar_macro_hv` in its own runs: −0.88 V and 3.10 V) |
| **Layout**: Pegasus LVS of `sar_macro_g` and `sar_macro_g_r` | MATCH, 36 ports; a netlist with one gate on the wrong trunk: MISMATCH |
| Pegasus DRC | no real violation; the 17 density and fill rules of `sar_macro_hv` |
| ChipFoundry FEOL / BEOL / off-grid decks on the two GDS | 0 / 0 / 0 |
| The exported GDS against `sar_macro_hv`'s, flattened, layer by layer | every shape that differs lies in the strip right of the arrays (x from 212.69 µm); removed from `sar_macro_hv`: the met3 of the ten cut lines only |
| LEF against `sar_macro_hv`'s | the same size; all 34 pins identical (direction, layer, rectangles); `lift[0]`, `lift[1]` added |
| Antenna (`signoff/antenna_adc.py`, the macro alone) | no net of the lift is over its limit. Over the limit are the four XI9 items of the arrays, with `sar_macro_hv`'s ratios (the script must be told the new cell names to count them as known), and the six control lines that are not gated (946.7 at met3; on `sar_macro_hv` alone all sixteen are). The ten gated lines fall from 896 to 77 |
| Extraction (`run_pex.sh` with the finger-width pass `pex_props.il`) | 740 FETs, 718 MIM capacitors, 48.4k C, 35.0k R; every MOS netlisted at its extracted finger width (the sampling transistors at 2 × 2.5 µm) |
| **Extracted closed loop** (the whole macro's extraction with the sampling transistors at their drawn 2 × 2.5 µm; post-layout solver; expected code from the extraction's own transfer, gain 1.0157 as `sar_macro_hv`'s) | fs −40 °C 1.6 V (the lifted plates at 0.79 V), `lift` = 1x, inputs (6 mV, 0), (0, 6 mV), (44 mV, 0), (0, 44 mV): 128, 127, 131, 124: 4 of 4 as expected. The control in the same run set, `lift` = 00: the first two inputs read 224 and 31 (the comparator does not decide), and at a common mode of 0.8 V the same macro reads 128 and 127. Runs made before the extraction flow had its finger-width pass (`pex_props.il`) used sampling transistors of 2 × 1.0 µm and are withdrawn. Further corners (ss and sf −40 °C, ff 125 °C), a 1.5 V reference, the ranges' limits and mid-scale against the extracted `sar_macro_hv`: in the round's status file |
| Not simulated | noise; mismatch (Monte Carlo); the reference pin's network at the release (estimate above) |

## Files

| File | Use |
|---|---|
| `sar_macro_g.lef`, `sar_macro_g__<corner>.lib`, `sar_macro_g.gds`, `sar_macro_g.cdl`, `sar_macro_g.v` | as for the other macros (`../sar_macro/README.md`); `_r` the mirrored cell |

`bench/`: the Spectre closed-loop bench the proofs below the layout come from
(`loop.py` round a netlist of `netlist_spectre.sh` or `run_pex.sh`, with
`sarctl_g.va`, a Verilog-A copy of the chip's SAR logic and divider; `points.py`
the test points at code centres; `sweep.py` the job lines of the 21-corner
sweep; `tab.py` the summary; `edges.py`, `minmax.py`, `dec.py` the race margin,
the top plates' extremes and the plates at each decision from a kept run).

Behavioural model: `sar_macro_g` in
`agriculture_soc_main/ADC/sim/sar_macro_model.v` (the lift, and as an option
the comparator's common-mode law, with which a plain macro's model fails where
the silicon would).

Regenerate (from `analog/cadence/pv`, in a directory whose `cds.lib` includes
`analog/cadence/cds.lib`):

```
MACRO_DIR=$PWD/macro virtuoso -nograph -replay macro/sar_macro_g.il        # schematics of the gates and of sar_g
python3 macro/sar_g_lay.py sar_g_lay.il all && virtuoso -nograph -replay sar_g_lay.il
MACRO_DIR=$PWD/macro MACRO_CORE=sar_g MACRO_VIEW=layout MACRO_NAME=sar_macro_g MACRO_FILL_SKIP='^X' \
    virtuoso -nograph -replay macro/sar_macro.il                           # and MACRO_NAME=sar_macro_g_r MACRO_VARIANT=r
./run_lvs.sh sar_adc sar_macro_g --blackbox sarcta__C0 --sch-views schematic_hv
./run_drc.sh sar_adc sar_macro_g
./netlist_spectre.sh sar_adc sar_macro_g runs/sar_macro_g.sch.scs spectre cmos_sch cmos.sch schematic_hv schematic veriloga
LVS_SCH_VIEWS=schematic_hv ./run_pex.sh sar_adc sar_macro_g --gnd vssa --filter-source "C (CP)"
AFE_NAME=sar_macro_g SCH=runs/sar_macro_g.sch.scs macro/export_macro.sh --cell sar_macro_g --cell sar_macro_g_r
```

## Not done, and what would come next

- The chip's `signoff/antenna_adc.py` needs the new cell names in its known-item
  patterns before it can pass on a chip that holds this macro.
- No Innovus smoke test of these views alone; the chip build is the test.
- Mode `01` with `vn` at ground: release the N array's bit 6 a few ns after its
  bit 7 (two more delay stages), and the "vn from 0.3 V" rule goes.
- A single-ended mode: with the N array frozen during the conversion the P
  array alone spans the input, so that a ground-referred sensor gets 7 mV per
  code instead of 14 mV (twice the codes on the same input range).
- The overshoot of the P plate at the release can be halved by releasing its
  bits 6..0 in two groups.
