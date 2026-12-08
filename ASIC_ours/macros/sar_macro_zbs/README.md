# sar_macro_zbs: sar_macro_zb with substrate tie strips on its two open sides

`sar_macro_zb` (`../sar_macro_zb/README.md`) with two bars of substrate tie on the
macro's own ground, `vssa`, one down each side of the circuit. No device is
added and no pin: the outline (293.795 × 569.32 µm), the 36 pins and their
places, the schematic, the CDL, the timing libraries' pins and the behavioural
model are `sar_macro_zb`'s. The LEF is `sar_macro_zb`'s but for the cell's name, so the
cell drops into the same place.

Everything `sar_macro_zb`'s README says about its added transistor holds for
this cell unchanged: what it repairs at the bottom of the input range, that
without a gain calibration it reads up to 1.15 LSB further from the nominal
value than `sar_macro_hv` there on silicon with a slow PMOS and a fast NMOS,
and the P plate's peak of the supply + 0.85 V for 13 to 17 ns with both
inputs at the supply.

| Cell | Analog inputs | Digital pins |
|---|---|---|
| `sar_macro_zbs` | left edge | right edge |
| `sar_macro_zbs_r` | the same, mirrored: right edge | left edge |

## Why

The band that holds the converter (the capacitor arrays, the comparator, the
switches) has the decoupling rows above and below it, each with body ties on
`vssa` along its full width. To the left and to the right it had nothing: the
margins outside the two outer `vssa` straps were empty below met3, and on the
chip the nearest substrate ties on those sides are the standard-cell rows'
own, 10 µm outside the macro, on the DIGITAL ground. Flip-flops of the
sensing peripherals stand 10 to 20 µm from the right-hand side.

## What is added

| | |
|---|---|
| Two bars | x 2.0 to 5.0 µm and 288.8 to 291.8 µm (3 µm wide, 2 µm inside the outline), y 1.0 to 568.3 µm: the macro's full height |
| Layers | tap and p-implant (a p-tap in the substrate), licon, li1, mcon, met1. Nothing on met2 or above |
| Contacts | about 1,180 licon and as many mcon per bar (five across, a row every 2.4 µm) |
| Joined to | the met1-to-met4 stacks on the two outer `vssa` straps that the decoupling rows already have, at the top and at the bottom, in met1 |
| One exception | `latch_out` leaves the core on met1 across the right-hand bar (y 283.5 to 284.0 µm): the bar's met1 and mcon are interrupted for 2.5 µm there, its tap and li1 run on underneath |

With the rows' own ties this closes a ring of substrate ties on `vssa` round
the whole band. The generator (`analog/cadence/pv/macro/sar_guard.il`, called
by the parent's generator with `MACRO_GUARD=1`) stops if a margin holds
anything below met1.

## What is proven, and what is not

Proven (reports named in `analog/cadence/pv/README.md`): the cell is its
parent electrically and it is clean.

| Check | Result |
|---|---|
| Pegasus LVS (`--blackbox sarcta__C0 --sch-views schematic_hv`) | MATCH, 36 ports, both cells. The same generator with one joint drawn a strap too far (into the `vdda` stack): MISMATCH |
| Schematic | its Spectre netlist equals `sar_macro_zb`'s but for the cell's name (0 differing lines): every schematic-level table of `sar_macro_zb` holds as it stands |
| Pegasus DRC | 0 real violations, the 17 density and fill rules of `sar_macro_zb`, both cells |
| ChipFoundry FEOL / BEOL / off-grid decks on the exported GDS | 0 / 0 / 0, both cells |
| `signoff/antenna_adc.py` on each GDS alone | 190 net-layer pairs, 20 over the limit: `sar_macro_zb`'s items with `sar_macro_zb`'s ratios |
| LEF against `sar_macro_zb`'s | identical but for the name, both cells |
| Liberty against `sar_macro_zb`'s | 32 pin capacitances differ, by at most 0.26 fF: 0.26 fF on `vp` and `vn` (they cross the left bar on met3), 0.12 fF on each digital pin that crosses the right bar, 0.20 fF on `latch_out` |
| Extraction | the same devices (663 FETs, 733 MIM caps); 46.2k C, 42.6k R against 45.3k C, 34.3k R; the top plates' capacitances unchanged to 0.01 fF; `vref` has 64 fF more to `vssa` (1.2 % of its 5.3 pF), which the extractor places on the two bars |
| Extracted conversions (15 kΩ sources) | tt 27 °C 1.8 V and sf -40 °C 1.6 V, four conversions each (code 171, a zero with the pads more than 1 V apart, code 84, the bottom of the range): codes, residues and the plates' lowest points equal `sar_macro_zb`'s to 0.001 mV |

NOT proven, and not provable here: that the strips help. This flow has no
model of the substrate (no substrate extraction, no resistivity), so no
simulation can show how much less of the logic's noise reaches the comparator
with them, or that they do not bring more of it onto `vssa` at the edge
nearest the logic. They are the textbook step (a tie ring on the block's own
ground), built so that it costs nothing electrically and can be compared in
silicon: the on-chip zero's code spread with the processor busy against idle,
on a converter with the strips and one without.

Not built, and why: an n-well ring on `vdda` outside the tie ring (it collects
minority carriers, which is not the kind of disturbance a digital ground
makes, and it puts the analog supply's well at the macro's edge); a deep
n-well under the n-channel devices (they are inside the analog team's cells,
which are not edited; a deep well would change every one of their bodies and
add the largest rule surface there is to a finished band).
