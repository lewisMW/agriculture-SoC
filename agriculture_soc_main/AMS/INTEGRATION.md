# Executive Summary

**9 Dec 2026: the chip end to end, mixed-signal: a program from the board's flash, the converters at
transistor level, sensors at the pads (`ASIC_ours/openframe/sim/run_ams_chip.sh`).** Every earlier bench here
stops at the converter or runs a host-loaded program; this one runs the whole chain the board runs: the boot ROM
copies the program from the SPI flash, the program starts the converters as `BOARD.md` F1 says and prints on
UART2, and every code it prints is checked against the voltage its conversion sampled.

- **How it is put together.** `run_ams_chip.sh` is `run_board_sim.sh` (the board run: flash boot, UART2 decoder,
  the board's pins) in Xcelium's mixed-signal mode. The AMS options go in through `XRUN_OPTS` WITHOUT `-ams`
  (that flag forces every file to Verilog-AMS and breaks the `.sv` sources; with `.vams` sources, an analog
  control file and connect rules, xrun runs AMS and keeps SystemVerilog). The macros are bound to their Spectre
  netlists (schematic: `spice/`; extracted: the layout's, given by `AMS_CHIP_PEX_DIR`). At RTL the macros have
  no supply pins: `ams_chip_prep.py` wraps each netlist so its supplies are SPICE globals, joined to the board's
  `vccd2` and pad 15's core node by a tap; and the wrapper's four `assign`s from the analog pads are replaced, in
  a generated copy, by 0-V aliases (`of_ams_chip_alias`): an assign is a digital driver and would carry logic,
  not a voltage. At gate level the netlist's own connections are used: `vp`/`vn` on `analog_io[16/17/12/13]`,
  `vref` on `analog_io[15]`, `vdda`/`vssa` on `vccd2`/`vssd2`. The elaborator's connect-module report
  (`-ieinfo`) shows none on the analog path at gate level (RTL: one on pad 15's unused port, 0.18 uA).
- **The board** (`of_ams_chip_board.vams`, in the frame model under `OF_AMS_CHIP`) on the core side of the
  pads: the pads' 150 ohm, A1's series resistor and clamp diodes, A9's 10 kohm, A2's 100 nF, A3's reference
  network, A5's VINN bias, A6's tie, A7's zero switch driven by the chip's own GPIO (P0[0], P0[1], a pull-down
  on the board), S1's vccd2; sensors as sources (a differential driver, single-ended sources of any resistance,
  a ratiometric divider from the reference pin, ramps, steps, sines, an open line), scenarios in
  `ams_chip_prep.py --list`. Its monitor prints each sampling instant's voltages (pads, pins, sensors,
  reference) and each conversion's result word.
- **The check** (`ams_chip_check.py`): each printed code is tied, digit for digit, to the first conversion of
  a trigger (the one the FIFO keeps), in order; then |code + 0.5 - ideal| <= 1 LSB against the pads
  (the chip) and against the sensors (the board), the extraction's gain (U2) taken out.
- **Results, 9 Dec (build 7's tree, tt 27 C; each run a board run from the flash):** RTL with schematic
  macros, two differential drivers and a step: 12 codes within 0.29 LSB of their pads; RTL, the documented
  sequence (calibration through the zero switches by GPIO, the second calibration waited out, the zero, RTC
  polling) with a ramping 10 kohm sensor and a stepped ratiometric divider: trims 15/15, zero 128/128, 14 codes
  within 0.61 LSB of their sensors, the ramp's codes monotonic; the routed netlist at unit delay with schematic
  macros: the same 12 codes; the routed netlist with ALL FOUR macros EXTRACTED: 12 codes within 0.45 LSB with
  U2's gain taken out. Spectre X (`-spectre_args +preset=cx`) gives the extracted macros' codes of APS digit for
  digit, about four times faster.
- **Cost (9 Dec, a loaded machine):** RTL about 1 to 1.5 s of wall time a simulated ms plus about 20 s a
  trigger of four schematic macros (a calibration, 66 us held, about 2 min); the routed netlist at unit delay
  about 5 s a ms; extracted macros 6 to 8 min a conversion of four with APS; the routed netlist with its SDF
  and the memories as gate netlists about 6 min a simulated ms. Save and restart work for these runs
  (`save -simulation`, `xrun -r`): a long run is continued from snapshot to snapshot.
- **Not applied, and why:** the SDF's interconnect delays into the macros' pins (the pins are SPICE ports):
  at most 0.23 ns (trimb), 0.21 ns (sample), 0.11 ns (ctln); `sim/ams_chip_net.py` puts them back as
  continuous-assignment delays in a copy of the netlist.


**9 Dec 2026: the second sensing peripheral's logic with its real macros
(`sar_macro_zg2`) at transistor level.** Until now the macro had been proven
in Spectre with a controller model in place of the logic, and the logic with a
digital model in place of the macro.

- **Files.** `sar_ams_shim_2nd.vams` (around `ADC/sar_adc_2nd.v`: both
  converters, each on its own input pair behind the pad's 150 ohm; the
  reference as on the chip: a 1.8 V source of 100 ohm, 10.1 uF at pad 14, the
  pad's 150 ohm, the macros' own 48 pF each; `vdda` 1 ohm and 10 pF plus the
  macros' own decoupling), `tb_ams_next_pair.v` + `run_ams_next_pair.sh` (the
  logic's own ports), `sar_ams_shim_2nd_as_shim.vams` +
  `tb_ams_next_wrapper.v` + `run_ams_next_wrapper.sh` (the wrapper over APB),
  `ams_next_mknet.py` (bench-only variants of converter 0's macro: a
  comparator offset, the extracted comparator, a pin tied off, the extracted
  netlist; bound to `sar_macro_zg2_r`, which `sar_adc_2nd` takes for
  converter 0 with `SAR_ADC_2ND_MIRROR_0`), `ams_next_rtlcopy.py`,
  `ams_next_amsmon.py` (re-judges a log's AMSMON lines with a known gain),
  `spice/sar_macro_zg2.sch.scs` (the delivered schematic netlist through
  `prefix_subckts.py`).
- **The check, extended.** At the end of each converter's sampling the ideal
  code 128 + 128 (1 + gain) vd / VREF, vd = vp - vn (with or without a lift:
  the same formula inside rule 8's ranges), 0 for a zero; a conversion fails
  beyond 1.0 LSB (`code - ofs + 0.5 - x`); `ofs` is the lifted zero's code
  after a calibration at another common mode (rule 13, BOARD C1); `gain` is 0
  for a schematic and BOARD U2's +1.46 % for an extraction (the gain firmware
  converts with), not a wider tolerance. Inputs at code centres: a code is
  right within one code, as the macro's own tables count. Two monitors more:
  every control edge of both macros within 5 ns after a rising edge of the
  shared `sar_clk` and every decision after a falling edge (the connect
  modules' 0.2 ns ramps put the digital edges 0.13 to 0.28 ns late), and the
  reference at the macros' pin at every decision.
- **The generated `sar_adc_2nd.v` does not elaborate in the mixed-signal flow
  as it is**: converter 1's `samplep`, `samplez`, `lift` are nets declared in
  the generate block `\g_adc[1]` (xmelab `*E,FGINNS` with a SPICE-bound
  macro), and converter 0's `lift` pins are the flop `afe0_lift` itself
  (`*E,CUVRSP`: a variable on a SPICE inout port). The benches compile a copy
  (`ams_next_rtlcopy.py`: three module-level nets with their assigns and a
  wire; every edit asserted, the diff printed). Synthesis and plain RTL read
  the generated file; the cure belongs in `Wrapper/mk_2nd.py`. And with
  `SAR_AMS` both wrappers instantiate `sar_ams_shim`: a chip simulation with
  the second peripheral (`ADC2ND` = 1) would build it from the first
  peripheral's shim (`sar_adc`, `sar_macro`/`sar_macro_hv`, its zero and lift
  bits unconnected) without an error.
- **Measured (tt 27 C, schematic netlists, the chip's ADC timing: 400 ns half
  period, 1.6 us sampling).** Plain and zero: 15/0, 18 conversions checked,
  every code `floor(ideal)` (250 / 5 at full scale), zeros 127, shorted
  twins 127. Lifts: 11/0, 14 checked: lift 1x and 01 with the inputs near
  ground exact, zeros with either lift (`vn` at 0, 0.2, 0.3, 0.6 V) 127, one
  converter lifted while the other is not. Calibration by the logic's own
  search, both at once (zero bits set, `vn` pads at 1.2 V, converter 0 with
  lift 1x set during it), converter 0 with the builder's case (the extracted
  `comparator_bin`, +28.1 mV at its vp input): **trim 22** (the macro's own
  bench: 22), converter 1 (no offset) 15; afterwards plain and zero at 1.2 V
  exact, and **rule 13 exactly**: the lifted zero (`vn` at 0 V) reads 129 on
  converter 0 and the lifted equal inputs read the same 129 (converter 1:
  128 / 128); 49.2 mV lifted reads 132 = 131 + 1: 18/0. Every control edge on
  its `sar_clk` edge (552 edges, 532 decisions); the reference at every
  decision within 0.019 mV of its idle value.
- **Negative controls, each fails by name** (`+short`: the first conversions
  of a segment): a +28.1 mV comparator offset on converter 0 without a
  calibration (`NET0=sch:os=28.1:cmp=...`): `AMSMON FAIL lane 0 CONV` 202 for
  200.5, 252 for 250.5; converter 0's zero switch control tied off
  (`+neg_zero`: `samplez` 0, `samplep` = `sample`): `lane 0 ZERO` 63, the
  zero reads its input; `lift<1>` tied to `vssa` inside converter 0's macro
  (`NET0='sch:tie=lift\<1\>=vssa'`): `lane 0 LIFT` 63 for 131.5 while its lift
  01 still reads 160; the two converters' `ctlp`/`ctln` exchanged
  (`+neg_words`): `CONV` on both lanes (255 / 0); the two converters' zero
  and lift bits exchanged at the logic (`+neg_aux`): `lane 0 ZERO` 63 and
  `lane 1 CONV` 127, then `lane 1 ZERO` 184 and `lane 0 CONV` 127;
  converter 0's `samplep` never raised (`+neg_samplep`): `lane 0 CONV` 63
  and 192. The untouched converter reads right in every control.
- **On the extracted macro** (`NET0=pex=<the review's extraction of
  sar_macro_zg2>`: converter 0 extracted, converter 1 schematic; APS 8
  threads; `AMS_GAIN0=0.0146`, the inputs at the centres of that gain's codes;
  about 90 s of wall time a conversion slot): tt: plain 200 and 250 (full
  scale), its zero 128, lift 1x near ground 131, lift 01 160, all the ideal
  (10/0); the logic's calibration with +28.1 mV in the extracted comparator
  (`pex=...:os=28.1`, `+cal +calonly`) ends at trim 22, as the review's
  Spectre run on the same extraction; with that offset and trim 22 set
  through the override (`+ovr0=22 +short`): plain at 1.2 V 128, and rule 13
  on the extraction: the lifted zero and the lifted equal inputs both 129
  (at the reset trim the same converter read 202 for 200.5: the offset).
  sf -40 C, 1.6 V (`CORNER=sf TEMP=-40 VDD=1.6`, the connect rules at
  1.6 V): 200, 250, zero 128, 110, lift 1x 131, lift 01 160, all the ideal
  (10/0, 861 s); fs 125 C, 1.95 V: the same codes (10/0, 820 s), the
  reference at the decisions at most 0.53 mV under its idle value (0.035
  code; the macro's README: 0.63 mV for two macros on one pad there).
- **The wrapper over its bus** (`run_ams_next_wrapper.sh`, both macros
  schematic unless said): register 0x100 (bit 0 / [3:2] converter 0's zero /
  lift, bit 10 / [9:8] converter 1's), a trigger (0x108), the FIFO (0x00C):
  every sample right (plain 200 / 60; zero bit 0: 127; zero bit 10 with
  converter 0 lifted 1x: 131 / 127; both lifts 01: 160 / 110; both zeros with
  lifts: 127 / 127). The dither of the firmware header (`sw/sensing_adc.h`
  on comparator_bin: trima_ovr = 31 - k, trimb_ovr = k, k = 16 - 3 .. 16 + 3
  through 0x138 / 0x13C / 0x140), both converters with the extracted
  comparator and no added offset, inputs a quarter code apart at a common
  mode of 0.9 V: converter 0's seven codes are exactly the codes the fitted
  law of `comparator_bin` (the model's TRIM_LAW 2) predicts, its decision
  flipping between k 15 and 16 where the law says; converter 1 one code off
  at one k (0.4 mV from the law's threshold, the fit's own error); the means
  differ by 0.286 code for the 0.25 code step (30/0, 887 s).
- **The ADC clock dividers through the registers** (`+div_slow`,
  `+div_odd`: 0x110 / 0x114 written while the ADC is idle, a trigger at each
  setting, both converters on different inputs; a monitor measures the ADC
  clock at the divider's flop and classifies its half periods by
  `sarlogic`'s state register): (16, 0), (32, 32), (5, 9), (4, 8): the
  sampling state 2 x `adc_samplediv` (or `adc_clkdiv`) PCLK cycles to 1 ns,
  every bit-decision half period `adc_clkdiv` cycles, every pulse of each
  macro's comparator clock the half period in force (none shorter), every
  code the ideal, every control edge on its clock edge. The slowest setting,
  (32, 32), costs about 95 s of wall time a trigger (140 us simulated).
  Characterisation (`+div_mid`, not a check: the rule forbids it):
  `adc_clkdiv` written from 16 to 4 during a conversion ends the half period
  in progress when its count reaches 4 (never earlier: the divider compares
  with >=), so the shortest half period is the smaller setting (400 ns), no
  runt or glitch on the ADC clock or the comparator clocks; the codes were
  right (bits 7..4 decided at 1600 ns, bits 3..0 at 400 ns).
- **A trigger with 0x10C set runs two calibrations**, and the status bits
  read idle after the first: the wrapper's state machine holds `en` until
  `valid`, so `sarlogic` restarts at its done edge (the same for every
  conversion: "two conversions per trigger"). The second calibration
  re-searches the trim from its first trial for 42 ADC clock periods (41 at
  `adc_samplediv`: 66.4 us at the reset values). Read in that window (as "read
  with the converter idle" lets firmware do once status [3:2] is 0), 0x134
  gave 16 / 16 where both calibrations end on 22 / 15; the conversion after
  it reads right (the state machine waits for the stray calibration). The
  benches wait for both converters back in `sWait` (`W_IDLE`); `+cal` keeps
  the early read as a labelled characterisation. The firmware and document
  rule is the integration agent's (the coordinator's decision of 13:00).
- **Build 7's macros extracted, in the committed pair bench: the first run of
  build 7's extracted macros under the real logic (`sar_adc.v`, `sarlogic`).**
  `run_macro_pair_ams.sh` unchanged with an amsd file binding `sar_macro`
  and `sar_macro_hv` to their Quantus extractions of the layout whose GDS
  build 7 carries (md5 9380a21c / e4801eff): tt, 300 ns half period
  (`CLK_DIV=10`), `NCONV=3`, no calibration, APS 8 threads, 622 s (2524
  bsim4, 178,758 capacitors). 21 PASSED, 1 FAILED: A1, A2 (the two kinds read
  the same code on each pair, all six pairs) and A3 pass; A4 fails on the
  third conversion, all four converters +1.04 / +1.06 LSB at 42 codes above
  mid-scale: the arrays' known +1.5 % gain (BOARD U2). The same AMSMON lines
  with U2's +1.46 % in the ideal code (`ams_next_amsmon.py e0.out 0.0146`,
  the tolerance unchanged): 0 of 12 beyond 1.0 LSB, -0.45 .. +0.48 LSB. Not
  run on the extraction: `+cal`, corners. The runner's exit status is
  xrun's, not the verdict (the verdict line is the criterion). Hence the
  shim's check takes the gain as a parameter, `AMS_GAIN` (default 0: the
  check as before; `AMS_GAIN=0.0146 run_macro_pair_ams.sh` for extracted
  netlists), so that a run on extracted netlists fails for a real error:
  the same run with it, 22 PASSED, 0 FAILED (708 s), the same codes.
- **Not shown by these runs:** noise and mismatch; converter 1 on its
  extraction (B binds converter 0 only; E binds all four of build 7);
  corners other than tt, sf -40 C 1.6 V and fs 125 C 1.95 V, and the
  calibration away from tt; the wrapper away from tt and the schematic
  (except the dither's extracted comparators); the chip's own gate delays
  between `sample`, `samplep` and `samplez` (here the three fall together);
  the firmware level: the suite's nanosoc bench has no second peripheral
  (`ADC2ND` = 0), and with `ADC2ND` = 1 the shared shim name above would
  give it the first peripheral's logic.
- **Cost under the round's load (load 20 to 30, 32 cores).** About 20 s of
  wall time a conversion of both schematic macros (a1a: 10 conversions and
  the reset one in 397 s with elaboration); about 90 s with one extracted
  macro (2 to 3 min at sf -40 C and fs 125 C); about 3.5 min a conversion of
  build 7's four extracted macros; the lock waits (0 to 22 min) were often
  longer than the runs.

**8 Dec 2026, fix round: the mixed-signal benches check every conversion.**

- **Per-conversion check (AMSMON, `sar_ams_shim.vams`).** For each converter
  the shim takes its pair's differential input at the instant the converter's
  sample signal falls, the ideal code 128 + 128 x vd / VREF, and at valid
  prints `AMSMON ... CONV code ... err` (`CAL` for calibration samples, not
  checked) and `AMSMON FAIL` when |code + 0.5 - ideal| > `AMS_TOL_LSB` (1.0).
  The pair bench fails on any (A4), the firmware suite gives each test a
  verdict (Spectre without errors, the firmware's pass line, no SENSING_CHECK
  FAIL, no AMSMON FAIL), needs the negative control NOT CLEAN and exits non-zero
  ("SUITE_DONE: n not clean"). Measured: pair bench with calibration at a
  300 ns half period 53/0, every conversion -0.34..+0.60 LSB; a 20 mV
  comparator offset in one converter fails A4 (10 of 24); the suite: negative
  control caught, six tests clean, 182 conversions, 0 AMSMON FAIL. The counts
  match `AMSMON` anywhere in a line: xmsim's progress dots can come first.
- **Netlists with the decoupling.** `spice/sar_macro.sch.scs` and
  `spice/sar_macro_hv.sch.scs` netlisted again from the frozen library: the
  macros' eight DCAP devices (nfet_01v8, vdda to vssa) are in; nothing else
  changed.
- **The suite's second pair** runs at 0.7 x the first pair's frequency
  (`FIN1_HZ` by defparam), inside the same step bound.
- **The wrapper bench** (`run_wrapper_ams.sh`) runs at the chip's ADC timing
  (dividers 40 and 80 by defparam: 400/800 ns at its 100 MHz PCLK) and fails
  unless AMSMON checked at least one conversion and none failed: WRAPPER 11/0,
  4 conversions within -0.21..+0.17 LSB (at the old 40 ns half period one
  conversion failed the check).
- **The plain-digital model** (`ADC/sim/sar_macro_model.v`) now defaults to the
  core's trim law, 2.1 mV a trim unit and ceil(code/2) units a side (+/-34 mV
  at the stop; `+sar_macro_trim_law=0` gives the old linear 5 mV a code), and
  its latch starts unknown, as the silicon's, until the first decision.

**8 Dec 2026: the converters are built on the macros of the analog team's core,
`sar_macro` (1.8 V sampling switch) and `sar_macro_hv` (thick-oxide switch),
with the comparator's latch inside them; `sar_afe`, the NAND latch and its
nand2 cells are no longer in the chip. Everything below this entry is about
`sar_afe`.**

- **Binding:** the new macros have no Verilog-AMS view. Each is bound whole to
  its schematic netlist, `spice/sar_macro.sch.scs` and `spice/sar_macro_hv.sch.scs`
  (`analog/cadence/pv/netlist_spectre.sh`; for `sar_macro_hv` the view list
  starts with `schematic_hv`). The two macros contain cells of the same name with
  different contents (`bootstrap_sw`, `cdac_8b`, ...), so `prefix_subckts.py`
  renames every cell below a macro `<macro>__<cell>`, as the exported GDS and
  CDL do, and adds the mirrored cells (`sar_macro_r`, `sar_macro_hv_r`) as
  aliases. `amsd_sky130_macro_lv_sch.scs` binds `sar_macro` alone (one
  converter: the nanosoc simulation and the wrapper bench);
  `amsd_sky130_macro_sch.scs` binds both (two or more converters). xmelab
  refuses a binding for a cell the design does not instantiate, hence two
  files; a build with a mirrored cell adds its two lines.
- **Shim:** `sar_ams_shim.vams` drives two input pairs (instance i converts pair
  i/2) with different sines (`VAMP_V`/`FIN_HZ`, `VAMP1_V`/`FIN1_HZ`), passes the
  trim override and read-back ports through, and lets a bench hold both pairs at
  the common mode (`in_zero`) for a calibration.
- **Four converters at transistor level** (`run_macro_pair_ams.sh`,
  `tb_macro_pair_ams.v`; sar_macro and sar_macro_hv on each pair, `sar_adc.v`
  as synthesised): every code within 3 LSB of the ideal code of its pair's input
  at its sampling instant, the two converters of a pair within 2 LSB of each
  other, pair 1 following its own input. Without calibration 44/0; with a
  calibration of all four on equal inputs first (`+cal`) 50/0, every trim at
  15, every code equal to the ideal or 1 LSB off. With the trims connected
  straight at the macros (a copy of `sar_adc.v`) the calibration runs to 31 and
  the codes read 6 to 7 LSB high: 28 checks fail.
- **Wrapper bench** (`run_wrapper_ams.sh`, one converter on `sar_macro`'s
  netlist): WRAPPER 11/0.
- **Firmware suite:** `run_macro_suite.sh sch` replaces `run_afe_suite.sh`
  (marked superseded): the self-checking firmware tests with the macro bound to
  its netlist, a pin check of both netlists before anything runs, and `NEG=1`
  for a negative control that inverts `latch_out` inside each macro.
- **ADC timing in the firmware suite.** The nanosoc bench clocks the
  peripheral at 100 MHz (the trace's bus events are 10 ns apart, and a
  conversion takes 990 ns at the dividers' reset values 4 and 8 and 9640 ns at
  40 and 80, about 2 x sample divider + 20 x clock divider periods of 10 ns,
  to within one period), ten times the
  chip's 10 MHz, and none of the six tests writes the divider registers
  (0x110, 0x114). At the reset values the macro therefore ran with a 40 ns
  sar_clk half period, against the 300 ns it is specified for and the 400 ns
  the chip has. `run_macro_suite.sh` now sets the wrapper's reset values from
  the command line (`-defparam ...sensor_wrapper.ADC_CLK_DIV=40`,
  `ADC_SAMPLE_DIV=80`, no source edited): the ADC sees exactly the chip's
  timing at its reset values, 400 ns half period and 800 ns while sampling.
  All six tests pass at that timing, plain digital and AMS.
- **Input frequency in the firmware suite.** SENSING_CHECK fails a step of
  more than 48 LSB between consecutive samples. The shim's sine (+/-0.4 V a
  side, +/-56.9 codes) can move by up to 113.8 x sin(pi f dt) codes between
  samples dt apart, and the tests' longest gaps between samples are 108.8 us
  (fifo_drain), 284.8 us (sensing_driver, a pause after the first 20 samples)
  and 1187 us (adc_autonomous, a pause in autonomous sampling); pslverr's is
  17.6 us. At 5 kHz the model itself fails fifo_drain and sensing_driver (11
  each). The suite now gives each test the highest round frequency at which
  that bound stays under 40 LSB: fifo_drain 1 kHz (37.9), sensing_driver
  350 Hz (35.0), adc_autonomous 90 Hz (37.8); the others keep 5 kHz. It sets
  them through the shim's FIN_HZ parameter from the command line; the
  shim's default stays 5 kHz.
- **Measured (8 Dec, one converter, sar_macro's schematic, at the chip's ADC
  timing):** the negative control's code goes to the rail (SENSING_CHECK
  FAIL; the firmware still says it passed). All six tests pass with Spectre
  at 0 errors and SENSING_CHECK clean. Against the model (`cmp_codes.py`, the
  same timing and input) every code is the model's or 1 LSB above it: 16/16
  in fifo_drain, 37/37 in sensing_driver, 21/21 in adc_autonomous (fit:
  offset +0.04..+0.38 LSB, gain -0.20..+0.57 %, 0.3 LSB rms after the fit).
- **The 0x3F codes.** At the bench's 40 ns half period fifo_drain read 0x3F
  twice where the model gives 75 and 70 (-12 and -7 LSB; AMS minus model
  -12..+1 LSB over its 16 samples), the trough signature seen on the old macro.
  At the chip's timing, with the same 5 kHz input, which reaches the troughs
  (codes down to 0x47): fifo_drain and sensing_driver are 53/53 within 0..+1
  LSB of the model, no 0x3F. So the 0x3F codes come from clocking the
  converter about ten times faster than the chip; they are not a property of
  the macro at its specified timing. (SENSING_CHECK at 5 kHz: 11 and 11, the
  model's own counts.)
- At the specified minimum, a 300 ns half period, in the four-converter pair bench
  (`tb_macro_pair_ams.v`, `-defparam tb_macro_pair_ams.CLK_DIV=10`, with
  calibration) every code of the four converters is the ideal or 1 LSB above
  it, 52/0. There is no extracted netlist of the new macros in `spice/`
  and no behavioural configuration.
- **Plain-digital model:** `ADC/sim/sar_macro_model.v` (all four cells) in
  place of `ADC/sim/sar_afe_model.v`. `cmp_codes.py` pairs its codes with an
  AMS run's as before.

**28 Nov 2026: the macro's supply pins become `vdda`, `vssa` and `vref`; it
has no `vdd` and no `vss`. The files here are changed for that, and so are the
committed schematic netlist and the Verilog-AMS view. Every result below this
entry is still that of the macro with `vdd`/`vss`; the mixed-signal runs on the
new macro are in `ASIC_ours/openframe/README.md` ("Result" under "Red-team
review, fixes and rebuild").**

- **The change:** the comparator moves onto `vdda` (with the bootstrapped switches), and the macro's ground and substrate become a pin of its own, `vssa`. `vref` is as before. On the chip `vdda` is the frame's `vccd2`, `vssa` its `vssd2` and `vref` the net of pad 15; the standard cells, the comparator latch among them, stay on `vccd1`/`vssd1`.
- **`sar_adc.v`:** the `u_afe` instance connects `vdda`, `vssa`, `vref` (under `SAR_AMS` or `USE_POWER_PINS`). In synthesis and plain RTL the module has no supply ports at all: the macro's pins are connected by the power intent and the power plan, not through the hierarchy.
- **`sar_ams_shim`:** drives those three. Per rail the arrangement is unchanged: an ideal source, `RSUP` (1 Ω) in series, `CDEC` (10 pF) to ground. There are now two rails and not three: the `vdd` branch is gone, so the comparator's supply current flows through `vdda`'s `RSUP` and `CDEC`, which the switches share. `vssa` is the simulation's ground. Parameter `VDD_V` is gone.
- **Regenerated:** `AMS/spice/sar_afe.sch.scs` (committed, ports `vdda`, `vref`, `vssa` since bd63df3) and the `sar_afe` Verilog-AMS view in `analog/cadence/sar_adc/sar_afe/verilogams` (dated 28 Nov). `AMS/spice/sar_afe.pex.scs` is not committed: make it with `analog/cadence/pv/run_pex.sh sar_adc sar_afe --gnd vssa --filter-source "C (CP)"`. `run_afe_suite.sh` reads the supply pins of the view it is about to simulate and stops before anything runs unless they are `vdda`, `vssa`, `vref` with no `vdd` or `vss`.
- **Run on the new macro (28 Nov, whole chip, recorded in the OpenFrame README):** at the board's reset setting, codes within 0..+1 LSB of ideal with the schematic netlist and -1..+1 LSB (gain +1.36 %) with the extracted one; calibration with +20, 0 and -20 mV across the inputs converges onto 0x80, schematic and extracted; the input common mode (schematic: correct from 0.55 V at the typical corner and from 0.7 V slow and cold, up to 1.55 V). The bench's 100 ns clock in those runs came from a local edit of the testbench's clock generator that is not committed (`ASIC_ours/openframe/TODO.md`).
- **Not repeated on the new netlists (no run is recorded):** the six-test suite in all three configurations with the negative control, and the per-sample comparison with the ideal model at `ADC_CLK_DIV` 12.
- **Plain-digital model (`ADC/sim/sar_afe_model.v`):** with supply pins (`USE_POWER_PINS`, gate-level simulation) it now reads them. Without `vdda` = 1, `vssa` = 0 and `vref` = 1 its outputs are X, and the first comparator clock prints `sar_afe_model: ERROR` and ends the simulation. `+sar_afe_no_vdda`, `+sar_afe_no_vssa` and `+sar_afe_no_vref` take a supply away in any simulation, to show that a test notices.

**20 Oct 2026: the macro is rebuilt on the CDAC owner's final `cdac_8b`, with its own
`vref`. Accuracy is unchanged: within 1 LSB as a schematic and 2 LSB
extracted at the chip's ADC clock.**

- **Cells:** the team's `cdac_8b` now carries the bootstrapped switch and passes LVS against its own schematic. Its bit drivers run from a separate `vref` (the CDAC reference, to be heavily decoupled) and the switch from `vdda`. `carray_8b` has `vtop` on its right edge and its whole `vssa` plane as the pin. The inverter keeps PR 2's poly fix.
- **Floorplan:** N at the bottom and P above it, mirrored, so both cells' input and top-plate corners face a 12 µm gap; the macro no longer places switches of its own. 260 × 429.32 µm. See `ASIC_ours/macros/sar_afe/README.md`.
- **`vref`:** a macro pin of its own, with straps and buses. `sar_adc`, `ADC/sim/sar_afe_model.v`, the `sar_afe` Verilog-AMS view and both netlists carry it, and the shim supplies it with its own decoupling (`CDEC_REF`, 10 pF like the other rails for now). The behavioural `cdac_8b` still has one supply, which the macro's Verilog-AMS view takes from `vref`.
- **LVS:** MATCH for all three cells, with `cdac_8b` as an ordinary subcell (no more `--exclude-hcell`). **DRC:** no real violations.
- **Extraction:** 98 FETs, 656 MIM caps, 12.9k C, 10.6k R.

Results, 20 Oct, on the exact tree of the rebuilt stack:
- **Suite** (`ADC_CLK_DIV` 4, as the suite runs it): with the schematic macro (75 BSIM4, 692 C) and the extracted macro (98 BSIM4, 13.6k C), 6/6 firmware PASS and Spectre 0 errors and 0 warnings. The `SENSING_CHECK` counts are exactly those of 18 Oct (schematic: adc_autonomous 1, fifo_drain 6, sensing_driver 8; extracted: adc_trigger 1, adc_autonomous 1, fifo_drain 7, sensing_driver 8). The negative control gives 23 FAILs in both.
- **At the chip's ADC clock** (`ADC_CLK_DIV` 12, per sample against the ideal model, 112 samples of adc_trigger, adc_autonomous and fifo_drain):
  - Schematic: −1..+1 LSB; fit gain +0.30 %, offset +0.09 LSB.
  - Extracted: −2..+2 LSB; fit gain +2.55 %, offset +0.06 LSB.
  - Split by the time since the previous conversion, as on 19 Oct: within 10 µs (90 samples) +3.03 %, after a longer idle (22) +0.65 %; on 19 Oct +3.0 % and +0.4 %. The rebuild re-routed the top plate, rewired every supply and separated `vref`, and the effect didn't move, so it isn't in that wiring. The switch's boost recharge is still the leading candidate.

**18 Oct 2026: the macro is rebuilt for the chip's bottom-left corner,
on the team's own cells.** *(Superseded by the 20 Oct entry above for the
cells, the floorplan and the supplies.)*

- **Floorplan** (the team's sketch):
  - The two `cdac_8b` are stacked on the left, used exactly as their owner drew them.
  - The two bootstrap switches and the comparator sit in a column to their right.
  - The analog inputs enter from the left edge, and every digital pin is on the right edge, facing the SAR logic.
  - `sar_afe_r` (mirrored) and `sar_afe_b` (rotated, inputs at the bottom) are the same layout. See `ASIC_ours/macros/sar_afe/README.md`.
- **Cells:**
  - PR #130 (the CDAC owner's): `cdac_8b`, `carray_8b` with a real `vssa` pin, the `inverter` with its licon.8 fix, and the 10-cycle `sarlogic`.
  - The switch owner's switch, with its schematic back on `inv_lvt`.
  - The comparator owner's comparator and trim, with the n-well fix.
- **New supply pin `vdda`:** the CDAC reference (the bit-driver inverters) and the switches, as the team's `cdac_8b` schematic has it. The `sar_afe` Verilog-AMS view and both netlists carry it, and the shim supplies it.
- **LVS:** MATCH for all three cells. The team's `cdac_8b` is compared flattened: its schematic contains the switch, its layout doesn't.
- **DRC:** only `cdac_8b`'s own two rules remain.
- **Extraction:** 98 FETs, 656 MIM caps, 13.9k C, 10.4k R.

Results, 18 Oct, on the exact `stack/ams-integration` tree (shim → `sar_adc` → `sar_afe` bound to its netlist; `ADC_CLK_DIV` 4, as the suite runs it):
- **Schematic macro:** 6/6 firmware PASS, Spectre 0 errors and 0 warnings, 75 BSIM4 and 692 capacitors. `SENSING_CHECK` reports adc_autonomous 1, fifo_drain 6 and sensing_driver 8, and is clean on the rest. These are the same counts the old macro gave with the same RTL, so the rebuild changes nothing here. The negative control gives 23 FAILs.
- **Extracted macro:** 6/6 firmware PASS, Spectre 0 errors and 0 warnings, 98 BSIM4 and 14.6k capacitors, with no behavioural front-end cells. `SENSING_CHECK` reports adc_trigger 1, adc_autonomous 1, fifo_drain 7 and sensing_driver 8 (13 Oct: 0/0/9/5), and is clean on rtc_time and pslverr. The negative control gives 23 FAILs.
- **What the FAILs mean:** they are not an ADC defect; see the next section.

**18–19 Oct 2026: the AMS suite runs the chip's own ADC RTL. At the chip's
ADC clock the macro matches an ideal model to 1 LSB as a schematic and 2 LSB
extracted.**

- **Same RTL as the chip:**
  - `sar_ams_shim` now instantiates `agriculture_soc_main/ADC/sar_adc.v`, the synthesisable ADC that replaces `dummy_adc` in `adc_apb_wrapper_rev2`. It contains the clock divider, the analog team's 10-cycle `sarlogic` (PR #130), the NAND comparator latch (two sky130 nand2) and `sar_afe`.
  - The shim only provides the supplies (now with `vdda`) and the sine. The behavioural `sar` and `sr_latch` are no longer used.
  - Plain-digital simulation uses `ADC/sim/sar_afe_model.v` instead of `dummy_adc`. It is an ideal charge-redistribution model driven by the same 5 kHz sine.
- **A reference code for every sample:**
  - The digital timing is identical in all three configurations, so each FIFO sample can be compared at the same time stamp (`EXTRA_DEFINES=+define+SENSING_DEBUG`).
  - `AMS/cmp_codes.py IDEAL_LOG AMS_LOG ...` pairs the samples and fits the error as offset, gain and lag.
  - The behavioural views (`run_afe_suite.sh beh`) give exactly the model's codes on all 170 samples of four tests.
- **Schematic macro, as the suite runs it** (`ADC_CLK_DIV` 4 at the 100 MHz FAST_SIM clock):
  - 6/6 firmware PASS. Spectre reports 0 errors and 0 warnings; the inventory is 75 BSIM4 and 692 capacitors.
  - `SENSING_CHECK` reports adc_autonomous 1, fifo_drain 6 and sensing_driver 8, and is clean on the other three. The negative control gives 23 FAILs.
  - Against the model the codes are 33 LSB low to 8 LSB high (mean about 9 LSB low), and read 0x3F where the model gives 0x47 to 0x60.
- **Schematic macro at the chip's ADC clock** (`ADC_CLK_DIV` 12: a 240 ns sar_clk period, as 33 MHz / 8 on the chip):
  - It is within ±1 LSB of the model on all 147 samples of adc_autonomous, fifo_drain and sensing_driver.
  - So the 0x3F trough and the low codes come from running the ADC three times faster than the chip will. For these large errors this supersedes the bootstrap-recharge explanation of 6 and 13 Oct.
  - At `ADC_CLK_DIV` 12, sensing_driver_test fails its own "FIFO empty after clear" check, because the firmware assumes a conversion takes no more cycles than at 4.
  - To reproduce, add `-defparam nanosoc_tb.u_nanosoc_chip_pads.u_nanosoc_chip.u_system.u_ss_expansion.u_region_exp.u_ss_accelerator.sensor_wrapper.ADC_CLK_DIV=12` to `XRUN_EXTRA_SRC`.
- **Extracted macro at the chip's ADC clock** (19 Oct, same tree and settings; adc_trigger, adc_autonomous and fifo_drain):
  - Firmware PASS, Spectre 0 errors and 0 warnings. `SENSING_CHECK` is clean on adc_trigger and adc_autonomous. fifo_drain's 11 FAILs are the aliasing ones, the same 11 as the model's.
  - Against the model the codes are −2 to +2 LSB on all 112 samples, with no 0x3F anywhere. The trough samples (0x46 to 0x5d) are within 1 LSB.
  - **Back-to-back conversions carry a +3.0 % gain error.** That covers adc_trigger, adc_autonomous and the start of fifo_drain, 90 samples. The codes spread up to 2 LSB away from mid-scale. Conversions after an idle (fifo_drain's 22 sparse samples) show +0.4 %, and the schematic shows +0.3 % either way.
  - So something in the layout recovers slowly between conversions about 2 µs apart. `sarlogic` gives every conversion the same one-cycle sample phase, so only the history differs.
  - Ruled out: the `vdda` wiring (about 190 Ω to the bit drivers, a 2 mV drop), and a static top-plate capacitance, which the idle samples would show too.
  - One candidate is the switch's boost recharge. The next step is a standalone run of the extracted macro with back-to-back conversions, probing the boost nodes, the top plates and the bit-driver supplies.
- **`SENSING_CHECK` on fifo_drain and sensing_driver:**
  - The model and the behavioural views fail it too, with 11 and 12 FAILs.
  - These tests trigger about every 108 µs and 42 µs, which aliases the 5 kHz sine, so consecutive samples are up to 113 LSB apart.
  - With a 500 Hz sine (`-defparam ...sensor_wrapper.u_adc.FIN_HZ=500`) the model passes both tests. The schematic at `ADC_CLK_DIV` 4 then fails sensing_driver twice, at the 0x3F trough.
  - The step check is therefore weak in both directions. Comparing each sample with the model's code is the stronger check.
- **Open, found while wiring the RTL:**
  - **Calibration diverges.** `sarlogic` assumes that raising `trima` raises the `vinp` side, but the macro lowers it (see "`Trima` trims the `Vn` side" below). The fix goes in `sarlogic`, or as a `trima`/`trimb` cross in `sar_adc`.
  - **Two conversions per trigger.** `wrapper_control_2` holds `en` until the synchronised `valid` arrives. Harmless, but it doubles the ADC's power.

**13 Oct 2026: the macro is rebuilt on the team's latest cells and handed to
the digital flow.**

- **Cells:** `sar_afe` now uses the comparator owner's own LVS-clean comparator and trim (`Erick_dev`, 9 Oct) and the CDAC owner's cap array, MIM cap and inverter layouts (PR #130, 12 Oct).
- **MOM caps:** the trim's MOM unit cap is compared as a black box in LVS. The netlists therefore carry 36 `sarcta__C0` units (1.25 fF each) where the 6 Oct netlists had 10 ideal trim caps.
- **LVS:** MATCH 34/34 at every level.
- **DRC:** only two leaf-cell items remain, both with their owners: comparator n-well spacing and inverter licon.8.
- **Hand-off:** the pins were reworked for P&R. vinp/vinn are met4 pins on the top edge, and vdd/vss are full-height met4 straps. The hand-off views (GDS, LEF, a Liberty file per corner, and the Verilog port list) are in `ASIC_ours/macros/sar_afe`; see its README.

Results, 13 Oct, with the same suite and checks as 6 Oct:
- **Schematic macro:** 6/6 firmware PASS. `SENSING_CHECK` reports fifo_drain 7 and sensing_driver 6 and is clean on the other four tests, which is identical to 6 Oct.
- **Extracted macro:** 6/6 firmware PASS. Spectre reports 0 errors and 0 warnings on every test. The inventory is 98 BSIM4 and 14.4k capacitors (MIM, MOM units and parasitics), with no behavioural front-end cells. `SENSING_CHECK` reports fifo_drain 9 and sensing_driver 5 and is clean on the rest, which is identical to 6 Oct. The negative control gives 23 FAILs.

**6 Oct 2026: the whole analog front end is one macro, `sar_adc/sar_afe`.**
`sar.vams` now instantiates `sar_afe`. This is the analog content that used
to sit in `sar`: two `cdac_8b` (bootstrapped switch, `carray_8b`, bit drivers)
and the `comparator`. `sarlogic` and `sr_latch` stay digital. The AMS flow now
makes a single swap, `config cell=sar_afe use=spice`, to one of two
*generated* netlists. There are no hand-written wrappers left:

| Config | Netlist bound to `sar_afe` | Made by |
|---|---|---|
| (none) | behavioural views | — |
| `amsd_sky130_afe_sch.scs` | `spice/sar_afe.sch.scs`: schematic, transistor level | `analog/cadence/pv/netlist_spectre.sh sar_adc sar_afe` |
| `amsd_sky130_afe_pex.scs` | `spice/sar_afe.pex.scs`: Quantus RC extraction of the LVS-clean macro layout (not committed, ~1.5 MB) | `analog/cadence/pv/run_pex.sh sar_adc sar_afe` |

Run all 6 firmware tests with `SENSING_CHECK` using
`AMS/run_afe_suite.sh sch|pex|beh`. `NEG=1` first runs a negative control
(outp/outn swapped at the macro ports), which must produce FAILs. The macro's
layout, schematic and LVS/DRC/PEX flow are described in
`analog/cadence/pv/README.md`.

Results, 6 Oct:
- **Schematic macro:** 6/6 firmware PASS. `SENSING_CHECK` is clean on
  adc_trigger, adc_autonomous, rtc_time and pslverr. fifo_drain (7) and
  sensing_driver (6) show the known bootstrap-recharge jumps on back-to-back
  conversions (the 0x3F signature). The negative control gives 23 FAILs.
- **Extracted macro (the M1 sign-off):** 6/6 firmware PASS. Spectre reports
  0 errors and 0 warnings on every test; the inventory is 98 BSIM4, 13.6k C
  and 11.4k R, with no behavioural front-end cells. `SENSING_CHECK` is clean
  on the same four tests; fifo_drain (9) and sensing_driver (5) show the same
  recharge jumps as the schematic run. The negative control gives 23 FAILs
  while the firmware still says "Test Passed!". The suite takes about 50 min
  (about 20x the schematic).
- Remaining analog finding, unchanged: the bootstrap switch's boost caps
  don't recharge between back-to-back conversions (see the bootstrap-sw
  section below and the 0x3F trough). It is the open item for M3, not a
  regression. **18 Oct:** superseded. The suite clocks the ADC three times
  faster than the chip, and at the chip's rate there is no such failure (see
  the top).

What changed under the AMS flow on 6 Oct:
- main merged in. The inverter's views now use (out, in, vdd, vss), so the
  leaf-level `amsd_sky130_all.scs` + `spice/sky130_cells.scs` no longer bind
  correctly. They are marked superseded and kept for history only.
- The comparator owner's Comparator/Trim moved into `sar_adc` as `comparator_core`/`trim`.
  The 6 Oct runs used a local LVS repair of the 28 Sep cells. The owner's own
  fix of 9 Oct replaced that repair, which was never merged (see 13 Oct).
- `sar_adc/comparator` has a schematic and layout that wrap the core under
  the behavioural pin names. Two crosses are now *in the design*, not in AMS
  glue: outp ← Out_N (the latch pulls the winner low), and trima ← Trimb
  (the trim that lowers vp loads net3).

**3 Sep 2026 — rerouted to the consolidated `sar_adc` library.** The AMS flow
(`sar_ams.flist`, `analog_views/`, `run_wrapper_ams.sh`) now reads every
behavioural cell from `analog/cadence/sar_adc` (the CDAC owner's clean-up), with the
integration fixes ported into that library's views (commit "sar_adc: port the
AMS-integration fixes", cherry-pickable onto `analog-sky130-clean-up`). Renames
to know: `cap_array_8b` → `carray_8b`, `capacitor_adc` → `mim_cap_adc`. The
subckt in `spice/sky130_cells.scs` was renamed to `carray_8b` by hand (AMSD
needs `config cell=` to match the subckt name; `portmap` does not rename);
regenerating from `sar_adc/carray_8b` produces the same name (update
`netlist_sky130.il` to `doNL("sar_adc" ...)` for `inverter`/`carray_8b`).
Verified 3 Sep: all four demo Acts bit-identical to the 4 Aug baseline.
Gotchas found on the way: `xrun -ams` cannot parse SystemVerilog (`-ams` and
`-sv` are mutually exclusive), so the generated `bootrom.sv` must stay
Verilog-2001; and non-interactive shells on the Cadence box need
`LANG=en_US.UTF-8` or `filelist_compile.py` dies on the `©` in flist headers.
The per-branch notes below predate this and refer to the old
`notech`/`sky130_analog_lib` paths.

Branch fix-ups:

## analog-sky130-dev — cap_array_8b, cdac_8b, inverter (54e94e6)

- cap_array_8b MSB is one cap short. Layout has 127 unit caps on vbottom<7> (CC7.18 missing); schematic says m=128. Causes ~−1 LSB DNL at code 128. Fix one side so they agree.
- Don't rename inverter pins (GND IN OUT VDD) — the behavioural view has been renamed to match.
- cap_array_8b needs a cu parameter, or drop #(.cu(cu)) from cdac_8b. Currently elaboration fails without it. Dropping it is cleaner — it has no physical meaning in layout.
- Confirm sky130 cdac_8b is not meant to be swapped wholesale. It has no sampling switch and different pin names. We swap leaf cells only.
- DRC density violations (CDR/CDRW) are expected standalone — no action.

## bootstrap-sw — bootstrap_sw, inv_lvt (0d8dd22)

- Port out is declared dir=input — should be output. AMS binding uses port directions.
- Back-to-back conversions produce alternating samples 60–90 LSB low. RTC-spaced conversions are clean. Suspect the 4×53 fF boost caps can't recharge in the trigger interval. Characterise in bootstrap_sw_tb (probe vbsh/vbsl under rapid en), then publish a minimum conversion interval or strengthen the precharge. But also, not yet ruled out: wrapper FSM re-asserting adc_en too early. **18 Oct:** neither; the suite clocks the ADC three times faster than the chip (see the top).
- Un-nest bootstrap_switch_lib — it currently sits inside sky130_analog_lib/. Make it a sibling or merge the cells in.
- Add a switch_adc cell = one bootstrap_sw instance, pins p n ctrl vdd vss (ctrl→en, p→in, n→out). Removes a wrapper from our glue.
- Re-Check&Save to clear stale "floating net" results in the OA — the live data is fine, they mislead.

## Erick_branch — Comparator, Trim (5845df0)

- Trim instances bind to a library named SoC that doesn't exist. Netlisting fails (OSSHNL-366). Re-bind I0/I1 to sky130_analog_lib. Cannot be fixed in cds.lib — Cadence rejects two library names sharing a directory.
- Output polarity is inverted. Latch pulls the winner low, so Vp > Vn → Out_P LOW; sr_latch/sarlogic expect outp = 1. With natural wiring the SAR rails (0x00/0xff). Fix by renaming pins or adding output inverters.
- Trima trims the Vn side, not Vp (I0 → net2 = NM2 drain). Calibration pushes offset the wrong way. Swap.
- Trim uses ideal capacitor c=1.25f, not sky130 devices. Extraction measured ~1.10 fF in-context. Use sarcta__C0/sarct__trim_array or update the value.
- Rename Comparator → comparator, pins to lowercase (Vp→vp, Out_P→outp, Trima→trima…). Spectre subckt names are case-insensitive, so you can't keep both spellings.
- Keep Comparator_tb_AMS — right place for offset/trim characterisation.

## Everyone

- One flat sky130_analog_lib. No nested libraries, no SoC references.
- Rule for swappable cells: every view of a cell shares the same name, ports and parameters. All our wrappers exist where that's broken.
- Commit an in-repo cds.lib so netlisting works from a clean checkout.

## Integration (us, after the above merge)

- Confirm all 8 cells in one library, DRC clean, LVS MATCH.
- Regenerate netlists: virtuoso -nograph < AMS/netlist_sky130.il.
- Acceptance test: regenerated sky130_cells.scs contains no hand-written wrappers — no aliases, no injected cu, no outp/outn cross.
- Rebase ams-integration, drop the now-unneeded compensations.
- Re-run all 6 tests with EXTRA_DEFINES=+define+SENSING_CHECK. Clean iff no SENSING_CHECK FAIL in the log.
- Expect: mid-code DNL improves, cross removed, calibration direction correct, fifo_drain/sensing_driver stop failing.

## Two traps to know

- A passing firmware test does not mean the ADC works. The tests only check the FIFO is non-empty — a run with every code 0x00 still printed Test Passed!. Always grep SENSING_CHECK FAIL, and for swaps check Spectre's circuit inventory shows bsim4/capacitor and no worklib__<cell>__vams__*.
- The amsd block must be a source file (XRUN_EXTRA_SRC), never -analogcontrol. Passed the wrong way it's silently ignored — the run passes and the design is still fully behavioural.

Full detail, with the file-by-file coupling table, is in agriculture_soc_main/AMS/INTEGRATION.md.

# Demo

## Setup

```bash
cd ~/agriculture-SoC
git fetch origin
git checkout sky130-ams-integration
```

Not needed for the demo as sky130_cells.scs is committed, but you can regenerate netlists with:
```bash
cd ~/agriculture-SoC && git fetch origin
# 1. Extract the analog branches. PIN THE COMMITS — branch tips move and the
#    generated netlists change with them. These are the exact commits that
#    produced the committed AMS/spice/sky130_cells.scs:
#      54e94e6  analog-sky130-dev : cap_array_8b, cdac_8b, inverter
#      0d8dd22  bootstrap-sw      : bootstrap_sw, inv_lvt
#      5845df0  Erick_branch      : Comparator, Trim
for c in 54e94e6 0d8dd22 5845df0; do
  d=/tmp/$c; rm -rf $d; mkdir -p $d
  git archive $c analog | tar -x -C $d
done

# 2. The team's Comparator binds Trim to a phantom "SoC" library — give it its own
#    directory (Cadence refuses two lib names on one path)
L=/tmp/5845df0/analog/cadence/sky130/SoC/sky130_analog_lib
rm -rf /tmp/soclib && mkdir -p /tmp/soclib
cp -r $L/data.dm $L/.oalib /tmp/soclib/ && ln -s $L/Trim /tmp/soclib/Trim

# 3. cds.lib (note: '#' comments only — '//' silently breaks DEFINEs).
#    Comparator/Trim are on 5845df0; cap_array_8b/cdac_8b/inverter are on
#    54e94e6 — point sky130_analog_lib at whichever you are netlisting.
mkdir -p /tmp/oaread && cd /tmp/oaread
cat > cds.lib <<'EOF'
INCLUDE $SKY130/cds.lib
DEFINE sky130_analog_lib /tmp/5845df0/analog/cadence/sky130/SoC/sky130_analog_lib
DEFINE SoC /tmp/soclib
DEFINE bootstrap_switch_lib /tmp/0d8dd22/analog/cadence/sky130/SoC/sky130_analog_lib/bootstrap_switch_lib
EOF

# 4. Netlist
virtuoso -nograph < ~/agriculture-SoC/agriculture_soc_main/AMS/netlist_sky130.il
```

## The demo — four acts, ~6 minutes

```bash
cd ~/agriculture-SoC/nanosoc
export SOCLABS_PROJECT_DIR=$PWD ARM_IP_LIBRARY_PATH=/opt/arm
source env/dependency_env.sh
```

### Act 1 — digital baseline (~10 s). Same SoC, dummy ADC.

```bash
make -C nanosoc_tech run_xr TESTNAME=adc_trigger_test ACCELERATOR=yes TOOL_CHAIN=gcc
```
Point at: Test Passed! — Cortex-M0 boots, runs compiled C, reads the peripheral.

### Act 2 — behavioural AMS (~15 s). Spectre now in the loop.

```bash
make -C nanosoc_tech run_xr TESTNAME=adc_trigger_test ACCELERATOR=yes TOOL_CHAIN=gcc \
     SAR_AMS_INCLUDE=yes
```
Point at: spectre completes with 0 errors — a real SAR algorithm with an analog solver, driven by firmware.

### Act 3 — real sky130 silicon (~20 s). The headline.

```bash
make -C nanosoc_tech run_xr TESTNAME=adc_trigger_test ACCELERATOR=yes TOOL_CHAIN=gcc \
     SAR_AMS_INCLUDE=yes \
     XRUN_EXTRA_SRC=$ACCELERATOR_DIR/AMS/amsd_sky130_all.scs \
     AMS_ACF=$ACCELERATOR_DIR/AMS/acf_sky130.scs \
     EXTRA_DEFINES=+define+SENSING_DEBUG
```
Point at two things in the log:

Circuit inventory:  bsim4 75   capacitor 36   resistor 52
                    (no worklib__*__vams__*_behavioral)
— proof it's actual transistors and MIM caps, not models.

fifo_push data=0x75 … 0x7e … 0x86 … 0x9e … 0xab … 0xb7 … 0xb5 …
— the CPU reading codes that trace the input sine.

### Act 4 — the verification story (~4½ min). This is the part that impresses engineers.

```bash
bash $ACCELERATOR_DIR/AMS/run_sky130_suite.sh
```
Runs a deliberately-broken configuration first, then all 6 firmware tests.

Point at, in order:
1. Negative control: 23 SENSING_CHECK FAIL lines — and the firmware still says Test Passed!. The tests only check the FIFO is non-empty, so a dead ADC passes. That's why the checker exists.
2. Then 4 tests clean, and fifo_drain_test / sensing_driver_test fail with 6 checks each — alternating samples 60–90 LSB low. A real design finding: the bootstrap switch's boost caps can't recharge between back-to-back conversions. RTC-spaced conversions are fine. (**18 Oct:** superseded. The suite clocks the ADC three times faster than the chip; at the chip's rate these samples are within 2 LSB of the ideal model. See the top.)

That's the strongest thing you have to show: the flow found a genuine analog defect through a firmware test.

# sky130 AMS integration guide

How to get the three analog branches into a state where the SAR ADC simulates
at device level from the nanosoc firmware tests, and what each branch owner
needs to fix first.

Status at time of writing: **it already works**, but only because the AMS glue
compensates for structural problems on the analog branches. The goal of the
polish is to remove every compensation, so the swap becomes a plain view
selection.

Verified working configuration (2026-08-04): all 6 firmware tests run against
sky130 devices for the sampling switch, capacitor array, bit drivers, comparator
and trim arrays. Spectre 0 errors / 0 warnings on every test. Codes track the
input sine and agree with the behavioural model to 1-2 LSB.

---

## 0. The one rule that makes this tidy

**All views of a cell must share a name, a port list and a parameter list.**

Every hand-written wrapper in `AMS/spice/sky130_cells.scs` exists because that
rule is broken somewhere. The acceptance test for the polish is simple:

> After the branches are fixed, regenerating `sky130_cells.scs` must produce a
> file containing **only Cadence-generated content and no hand-written
> wrappers**.

Two Cadence facts that constrain the naming, both learned the hard way:

- **Spectre subcircuit names are case-insensitive.** `Comparator` and
  `comparator` are the same cell, so a wrapper named one around the other is a
  self-reference (`amsspice: *Error: Recursive subcircuit call loop found`).
- **Cadence refuses two library names pointing at the same directory**
  (`path already belongs to LIB ...`), so a mis-bound library reference cannot
  be papered over with an alias in `cds.lib`. It has to be fixed in the data.

---

## 1. Branch `analog-sky130-dev` — cap_array_8b, cdac_8b, inverter

### Bugs

1. **`cap_array_8b` MSB is one unit cap short.** The layout-derived CDL of
   2026-08-04 contains **127** unit caps on `vbottom<7>` (`CC7.18` is absent);
   per-bit counts are 1/2/4/8/16/32/64/**127** + 1 dummy = 255 instead of 256.
   The *schematic* netlists to `m=128`. Schematic and layout therefore disagree.
   Effect: MSB weight 127C instead of 128C, i.e. roughly **-1 LSB DNL at the
   mid-code (128) transition** plus a small gain error.
   *Action:* decide which is correct, fix the other, and confirm LVS passes.

2. **`cap_array_8b` LVS has never completed** — the run directory exists but no
   `.lvsResults` was committed. It is very likely failing on (1).
   *Action:* run to clean.

3. **`cdac_8b` has layout but no DRC or LVS run at all.**
   *Action:* run both.

4. DRC on `inverter` and `cap_array_8b` reports only `CDR.*`/`CDRW.*` **density**
   rules (1 result each). That is expected for a small cell in isolation and is
   resolved by chip-level fill — no action beyond confirming it at chip level.

### Interface work needed for clean swapping

5. **Do not change the `inverter` pin names.** They are `GND IN OUT VDD`, and
   the behavioural `adc_primitives_lib/inverter` veriloga has been renamed to
   match (see §4). Renaming either side now re-breaks the pair.

6. **`cap_array_8b` needs a `cu` parameter, or `cdac_8b` must stop passing one.**
   The behavioural `cdac_8b` instantiates `cap_array_8b #(.cu(cu))`, but the
   sky130 view has no parameters, which fails elaboration with
   `*E,CUTMIP: Too many module instance parameter assignments`.
   *Action, pick one:*
   - add an unused `cu` CDF parameter to the sky130 `cap_array_8b`, **or**
   - drop `#(.cu(cu))` from `cdac_8b` and let the behavioural view use its own
     default (preferred — the parameter has no physical meaning in layout).
   Until then the AMS glue injects `parameters cu=1f` by hand.

7. **The sky130 `cdac_8b` is not interchangeable with the behavioural one** and
   probably should not be. It contains no sampling switch, and its pins are
   `out<7:0>/bottom<7:0>/top/dummy/vdd/vss` versus the behavioural
   `vin/vout/sample/ctl/ctl_dum/vdd/vss`. The flow deliberately swaps **leaf
   cells only** and keeps the behavioural `cdac_8b` as the structural parent.
   *Action:* confirm that is the intent, and if so note it in the library so
   nobody tries to bind `cdac_8b` wholesale.

---

## 2. Branch `bootstrap-sw` — bootstrap_sw, inv_lvt

### Bugs

1. **Port `out` is declared `dir=input`.** All three signal pins (`en`, `in`,
   `out`) are inputs; `out` is the switch output. Harmless in pure SPICE, but
   the AMS elaborator uses port directions when binding, so it must be fixed.

2. **No DRC or LVS run on `bootstrap_sw` or `inv_lvt`**, although layout exists
   for `bootstrap_sw`.
   *Action:* run both.

3. **Design finding — back-to-back conversions fail.** (**18 Oct:**
   superseded; see the top. The suite clocks the ADC three times faster than
   the chip, and at the chip's rate back-to-back conversions are within 2 LSB
   of the ideal model.) With the real switch
   bound, conversions triggered back-to-back produce **alternating samples
   60-90 LSB low**, recovering on the next conversion:

   ```
   fifo_drain_test:     0x91 -> 0x52 -> 0x9a -> 0x3f -> 0x99 -> 0x56 -> 0x8c
   sensing_driver_test: 0x81 -> 0x3f ...  0xa5 -> 0x67 ...  0x97 -> 0x59
   ```

   RTC-spaced conversions (`adc_autonomous_test`, 16 samples per burst) are
   completely clean, so it is specific to the short trigger interval used by
   `fifo_drain_test` and `sensing_driver_test` (16 triggers with only the
   firmware's `settle()` between them).

   Most likely cause: `M2` precharges the boost node `vbsl` to `vss` while
   `enb` is high, and the 4 x 53.28 fF boost capacitors need longer to recharge
   than the trigger interval allows. A partly-restored boost gives `Ms` weak
   gate drive, high `ron`, and an incompletely charged CDAC — hence a low code,
   with the next conversion correct again.

   *Not yet separated from a second candidate:* the wrapper FSM re-asserting
   `adc_en` before the analog has settled. The way to tell them apart is to
   probe `vbsh`/`vbsl` in `bootstrap_sw_tb` (the Maestro TB already exists)
   while pulsing `en` rapidly.

   *Action:* characterise, then either publish a **minimum conversion interval**
   for the block or strengthen the precharge / enlarge the boost network.

4. Stale checker results are stored in the OA data listing floating `vdd`,
   `vss`, `enb` and several internal nets. The live database is fine — every
   device terminal resolves — so these are leftovers from an earlier
   Check&Save. *Action:* re-Check&Save to clear them, so nobody else loses time
   investigating.

### Structural work

5. **`bootstrap_switch_lib` is nested inside `sky130_analog_lib/`.** A library
   inside another library is a trap and complicates every `cds.lib`.
   *Action:* move the cells into `sky130_analog_lib`, or make the library a
   sibling directory.

6. **Add a `switch_adc` cell** whose schematic is a single `bootstrap_sw`
   instance, with pins named exactly `p n ctrl vdd vss` to match
   `adc_analog_lib/switch_adc` (mapping `ctrl->en`, `p->in`, `n->out`). That
   turns the swap into a native view selection and deletes the alias wrapper
   the AMS glue currently carries.

---

## 3. Branch `Erick_branch` — Comparator, Trim

### Bugs

1. **`Trim` instances are bound to a library named `SoC`.** Netlisting fails
   with `OSSHNL-366 ... invalid placed master 'SoC/Trim/symbol'`, because
   `Trim` actually lives in `sky130_analog_lib`. This cannot be fixed from
   `cds.lib` (see §0). *Action:* re-bind the two instances (`I0`, `I1`) to
   `sky130_analog_lib`.

2. **Output polarity is inverted relative to the behavioural convention.** The
   latch precharges `Out_P`/`Out_N` high (`PM4`/`PM0` on `Clk` low) and pulls
   the **winner** low during evaluate, so `Vp > Vn` drives `Out_P` **LOW**. The
   behavioural comparator, `sr_latch` and `sarlogic` all expect `outp = 1` when
   `vp > vn`. With the natural mapping the SAR inverts every bit decision and
   walks to a rail — measured codes were `0xff, 0x00, 0x00, ...`.
   *Action:* fix in the schematic, either by swapping the pin names or by adding
   output inverters. Until then the AMS glue crosses `outp`/`outn`, which is a
   testbench-side compensation and easy to misread later.

3. **`Trima` trims the `Vn` side, not `Vp`.** `I0` (Trima) attaches to `net2`,
   which is `NM2`'s drain — the `Vn` input branch. The behavioural model applies
   `trima` to the `vp` side. Conversion still works, but calibration pushes the
   offset the wrong way. *Action:* swap so `Trima` acts on `Vp`.

4. **`Trim` uses ideal capacitors.** The cells are spectre `capacitor c=1.25f`
   devices, not sky130 MIM/MOM. 1.25 fF is the design-intent value; extraction
   of `sarct__trim_array` measured **~1.10 fF/cap in-context** (about 12 % lower,
   because in-array fringe terminates on neighbouring bottom plates). This sets
   comparator offset-trim resolution directly.
   *Action:* use `sarcta__C0`/`sarct__trim_array`, or update the value to the
   extracted one.

5. **No DRC or LVS results for `Comparator` or `Trim`**, although both have
   layout. *Action:* run both.

### Interface work

6. **Rename `Comparator` to `comparator` and its pins to lowercase** so it
   matches `adc_analog_lib/comparator`:
   `Vp/Vn/Clk/Vdd/Vss -> vp/vn/clk/vdd/vss`, `Out_P/Out_N -> outp/outn`,
   `Trima/Trimb -> trima/trimb`. That deletes the alias wrapper.
   **Note:** because Spectre subckt names are case-insensitive you cannot keep
   both spellings — pick `comparator`.

7. `Comparator_tb_AMS` is a good addition — keep it. It is the right place to
   characterise offset and trim range, which the CPU tests cannot do.

---

## 4. What we hold on our side (do not merge until 1-3 are in)

Already on `ams-integration` (commit `439751b`):

- `sar.vams` netlist fixes (four real bugs: `.trim`->`.trima` on two instances,
  `compn_out`->`comp_outn`, `reg`->`wire` on FSM-driven outputs, missing `rstn`
  input declaration).
- `accelerator_subsystem.v` — APB wires were declared *after* the instance using
  them; Xcelium rejects this (23 errors) where other tools tolerated it.
- Firmware build fixes: `TOOL_CHAIN ?=` so `TOOL_CHAIN=gcc` works;
  `BOOTROM_TOOL_CHAIN ?= ds5` so a gcc build does not silently overflow the
  1 KB boot ROM (a gcc bootloader is ~3.1 KB and `bootrom_gen.py` truncates
  without complaint); stale `adc_trigger_test.hex` removed from git.
- `xr` simulator target and the `AMS`/`SAR_AMS_INCLUDE` hooks.
- `dependency_env.sh` honours a preset `ARM_IP_LIBRARY_PATH` (it is `/opt/arm`
  on the Cadence machine, not the committed macOS path).

Uncommitted, and **coupled to the branch fixes above**:

| file | coupling |
|---|---|
| `adc_primitives_lib/inverter/veriloga.va` | ports renamed to `GND/IN/OUT/VDD` to match §1.5 |
| `adc_analog_lib/switch_adc/verilog.vams` | gained `vdd`/`vss` to match §2.6 |
| `adc_top_lib/cdac_8b/verilog.vams` | instantiations updated for both of the above |
| `AMS/spice/sky130_cells.scs` | wrappers disappear as §1.6, §2.6, §3.2, §3.6 land |
| `AMS/sar_ams_shim.vams` | `RSRC=0` now the real switch provides impedance |
| `Wrapper/adc_apb_wrapper_rev2.v` | `SENSING_CHECK` analog-plausibility checker |
| `makefile`, `makefile.simulate` | `SAR_AMS_FLIST`, `XRUN_EXTRA_SRC` hooks |

---

## 5. Which AMS files are actually necessary

Answering directly: **most stay, but `sky130_cells.scs` should end up purely
generated, and the staged configs become optional.**

Keep, permanently:

- `netlist_sky130.il` — the OA -> Spectre netlisting procedure. This becomes
  *more* important after the merge, not less: with one library it is a single
  command, and it is the only thing that keeps the netlists honest. Nobody
  should hand-write analog netlists again.
- `spice/sky130_cells.scs` — keep committed (so the flow works without a
  Virtuoso licence) but it must become 100 % generated. Right now it carries a
  `bootstrap_sw` subckt wrapper, a `switch_adc` alias, a `comparator` alias with
  a deliberate `outp`/`outn` cross, and an injected `parameters cu=1f`. Each of
  those maps to a numbered action above; when they are all done, regenerate and
  the file should contain only Cadence output plus the two `subckt` wrappers for
  cells that were netlisted as top-level.
- `sar_ams_shim.vams` — testbench glue (supplies, differential stimulus, ADC
  clock divider). Not replaceable by any branch fix; it is the analog testbench.
- `sar_ams.flist` — source list.
- `analog_views/*.vams` — symlinks giving the OA `veriloga.va` files a `.vams`
  extension, because `xrun` will not recognise `.va`. Needed as long as any cell
  stays behavioural.
- `acf.scs` and `acf_sky130.scs` — two analysis/solver profiles. Both needed:
  device-level requires `errpreset=conservative`, behavioural does not.
  (Ablation showed `gmin` and `maxstep` are *not* needed, and
  `max_minstep_nonconv` actively does not help — do not re-add them.)
- `run_wrapper_ams.sh` — standalone wrapper-level TB, much faster than a CPU
  test for flow debugging.

Optional / prunable after the polish:

- `amsd_sky130_inv.scs`, `amsd_sky130_cdac.scs`, `amsd_sky130_full.scs` — the
  staged abstraction ladder (inverter only / + CDAC / + switch). Only
  `amsd_sky130_all.scs` is needed for the end goal. They are tiny and they are
  how you bisect when a swap breaks, so I would keep at least one intermediate,
  but there is no need for all three long-term.

---

## 6. Final integration steps (after 1-3 are merged)

1. **Confirm one flat library.** `sky130_analog_lib` should contain
   `inverter`, `cap_array_8b`, `cdac_8b`, `bootstrap_sw`, `inv_lvt`,
   `switch_adc`, `comparator`, `Trim` — every one with schematic + symbol +
   layout, DRC clean apart from density, and LVS MATCH. No nested libraries, no
   references to a `SoC` library.

2. **Commit an in-repo `cds.lib`** that defines the libraries relative to the
   repo root, so netlisting works from a clean checkout without hand-editing.

3. **Regenerate the netlists** on the Cadence machine:
   ```
   virtuoso -nograph < agriculture_soc_main/AMS/netlist_sky130.il
   ```
   Then reassemble `AMS/spice/sky130_cells.scs`. **Acceptance test:** no
   hand-written wrappers left except the `subckt` wrappers for top-level-
   netlisted cells. In particular the `outp`/`outn` cross must be gone.

4. **Rebase `ams-integration`** and drop the compensations that the branch fixes
   made unnecessary (the alias wrappers, the injected `cu`, possibly the
   `switch_adc` `vdd`/`vss` additions if a native `switch_adc` cell exists).

5. **Re-run the suite with checks on:**
   ```
   make -C nanosoc_tech run_xr TESTNAME=<test> ACCELERATOR=yes TOOL_CHAIN=gcc \
        SAR_AMS_INCLUDE=yes \
        XRUN_EXTRA_SRC=$ACCELERATOR_DIR/AMS/amsd_sky130_all.scs \
        AMS_ACF=$ACCELERATOR_DIR/AMS/acf_sky130.scs \
        EXTRA_DEFINES=+define+SENSING_CHECK
   ```
   for `adc_trigger_test adc_autonomous_test fifo_drain_test rtc_time_test
   pslverr_test sensing_driver_test`. A run is clean iff the log contains no
   `SENSING_CHECK FAIL` line.

6. **Expected changes after the fixes**, useful as a sanity check:
   - MSB cap fixed -> mid-code DNL improves; codes shift slightly near 128.
   - Polarity fixed -> the `outp`/`outn` cross is removed and codes stay correct.
   - Trim side fixed -> calibration moves offset in the intended direction.
   - Boost recharge fixed -> `fifo_drain_test` and `sensing_driver_test` stop
     reporting `SENSING_CHECK FAIL`.

---

## 7. Two things worth remembering about this flow

**A passing firmware test does not mean the ADC works.** The sensing tests only
assert that the FIFO becomes non-empty; a run with every code stuck at `0x00`
still printed `Test Passed!`. That is why `SENSING_CHECK` exists, and it was
verified against a deliberately broken configuration (23 failures caught while
the firmware still reported success). Always check for `SENSING_CHECK FAIL`, and
for cell swaps also check the Spectre **circuit inventory** in the log: the
device primitives (`bsim4`, `capacitor`) must appear and the corresponding
`worklib__<cell>__vams__*_behavioral` entries must be gone.

**The `amsd` block must be passed to `xrun` as a source file** (via
`XRUN_EXTRA_SRC`), never through `-analogcontrol`. Supplied the wrong way it is
silently ignored: the run passes, and the design is still entirely behavioural.
`-analogcontrol` carries only the analysis statement.
