# inverter_V2 verification (`sar_adc/inverter_V2`)

`inverter_V2` is the inverter used by `RS_latch` and by the output stages of `comparator_core_v2` and `comparator_core_v3`.

## Device sizes

| Device | Model | W per finger | Fingers | Total W | L |
|---|---|---|---|---|---|
| NM0 | nfet_01v8 | 0.42 µm | 4 | 1.68 µm | 0.15 µm |
| PM0 | pfet_01v8 | 0.55 µm | 4 | 2.2 µm | 0.15 µm |

The PMOS/NMOS width ratio is 1.31. In the layout, the four gate fingers of each device are strapped together and connected to `in`.

## Views

| View | Contents |
|---|---|
| schematic, symbol | Pins `in`, `out`, `vdd`, `vss` |
| layout | 4-finger NMOS and PMOS |
| av_extracted | Quantus rc_coupled extraction of the layout (typical): 8 FETs, 204 C, 60 R |
| veriloga | Ideal behavioral model, threshold at vdd/2 and 10 ns transition |

## Physical verification (pv/ scripts, Pegasus 23.2)

| Check | Command | Result |
|---|---|---|
| DRC | `pv/run_drc.sh sar_adc inverter_V2` | 0 real rules fail. 10 density/fill rules fail, which is expected for a standalone block |
| LVS | `pv/run_lvs.sh sar_adc inverter_V2` | MATCH |
| PEX | `pv/run_pex.sh sar_adc inverter_V2` | av_extracted, ports identical to the schematic |
| LVS of the user | `pv/run_lvs.sh sar_adc RS_latch` | MATCH with these sizes |

## Testbench

```
source ../bashrc
export SKY130=<sky130_release_0.1.0 dir>
./run_tb.sh          # schematic
./run_tb.sh --pex    # av_extracted
```

`tb_inverter.scs` runs the following:

1. **DC sweep** of a bare inverter. It gives the switching point VM (where `out = in`), the peak gain, and VIL/VIH (the points where gain = −1). The noise margins are NML = VIL − VOL and NMH = VOH − VIH.
2. **Transient.** The DUT input is driven through a copy of `inverter_V2`, so the input edge is realistic. The DUT drives either 10 fF (the sr_latch input) or four copies of itself (FO4). Delays are measured at 50 %, and edges from 20 % to 80 %.
3. **Energy** of the 10 fF DUT over one rise and one fall, taken from its own supply.
4. **Leakage** of two idle inverters, one with input low and one with input high.

Conditions: 1.8 V, 27 °C, corners tt/ss/ff/sf/fs (`sky130.lib.spice`).

### Results: schematic

| Corner | VM (mV) | Gain | VIL / VIH (mV) | NML / NMH (mV) | 10 fF tpLH / tpHL (ps) | 10 fF tr / tf (ps) | FO4 tpLH / tpHL (ps) | FO4 tr / tf (ps) | E/cycle 10 fF (fJ) | Leakage 2 inv (nW) |
|---|---|---|---|---|---|---|---|---|---|---|
| tt | 853 | -15.3 | 727 / 949 | 727 / 851 | 40 / 35 | 40 / 25 | 60 / 46 | 83 / 42 | 42 | 0.5 |
| ss | 875 | -20.4 | 778 / 951 | 778 / 849 | 59 / 53 | 58 / 34 | 84 / 66 | 117 / 53 | 43 | 0.019 |
| ff | 830 | -10.9 | 668 / 953 | 668 / 847 | 30 / 25 | 30 / 21 | 47 / 35 | 64 / 36 | 42 | 20 |
| sf | 703 | -17.1 | 562 / 789 | 562 / 1011 | 55 / 28 | 59 / 27 | 104 / 39 | 125 / 40 | 42 | 0.036 |
| fs | 1010 | -13.9 | 903 / 1130 | 903 / 670 | 33 / 41 | 32 / 29 | 45 / 55 | 62 / 52 | 43 | 65 |

### Results: av_extracted (post-layout)

| Corner | VM (mV) | Gain | VIL / VIH (mV) | NML / NMH (mV) | 10 fF tpLH / tpHL (ps) | 10 fF tr / tf (ps) | FO4 tpLH / tpHL (ps) | FO4 tr / tf (ps) | E/cycle 10 fF (fJ) | Leakage 2 inv (nW) |
|---|---|---|---|---|---|---|---|---|---|---|
| tt | 854 | -15.3 | 727 / 950 | 727 / 850 | 52 / 45 | 47 / 32 | 75 / 59 | 105 / 53 | 46 | 0.54 |
| ss | 875 | -20.4 | 778 / 951 | 778 / 849 | 74 / 66 | 67 / 42 | 105 / 83 | 146 / 67 | 46 | 0.058 |
| ff | 832 | -10.8 | 668 / 956 | 668 / 844 | 40 / 34 | 37 / 26 | 59 / 45 | 82 / 46 | 46 | 20 |
| sf | 704 | -17.1 | 562 / 790 | 562 / 1010 | 69 / 37 | 68 / 33 | 120 / 50 | 154 / 50 | 46 | 0.075 |
| fs | 1011 | -13.9 | 903 / 1131 | 903 / 669 | 43 / 53 | 38 / 36 | 57 / 70 | 79 / 67 | 46 | 65 |

## Comments

* **Switching point.** At tt, VM is 853 mV, close to VDD/2 even though the width ratio is only 1.31. Across the corners it ranges from 703 mV (sf) to 1010 mV (fs). The noise margins stay at 560 mV or more at every corner.
* **Rise vs. fall.** The rising edge is 1.5–2× slower than the falling edge, and worst at sf. The worst-case FO4 tpLH is 120 ps post-layout, which is negligible against the comparator's 500 ns evaluation phase at 1 MHz.
* **Layout parasitics** add about 25–30 % to the delays. They add 4 fJ per cycle (42 → 46 fJ) and do not move VM.
* **Possible change.** A PMOS of 4 × 1 µm (4 µm total) would balance the edges and put VM at about 0.9 V. The cost is about 1.8× the PMOS area and input capacitance.
* **Layout pin labels** are `GND`/`IN`/`OUT`/`VDD`, while the schematic uses `vss`/`in`/`out`/`vdd`. LVS still matches (it pairs GND with vss by structure) and the extracted ports use the schematic names. Renaming the `GND` label to `vss` would make the names match exactly.
