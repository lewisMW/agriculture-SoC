## Adding extra ADC + integration

Another ADC shall be added to current subsystem.
The motivating factor is for 2 (or more) ADC topologies to be compared in their performance. The firmware shall be able to read both and determine this.

To mitigate risk, the system shall not treat them as distinct functional units; instead, the ADCs shall operate in sync (or rather, synchronise between themselves) such that a "capture" signal from SW shall make all relevant ADCs capture.

### Proposed design delta

Only the ADC should need to be duplicated (more specifically, sarlogic, sar_afe, u_latch). The clock divider in sar_adc is not duplicated: all instances run on the same sar_clk. The control FSM (wrapper_control_2) should not need to be duplicated. The data fifo should not need to be duplicated but SHALL be widened from 8 to 8 * NUM_ADC_INSTANCES bits (to account for the extra data).

The APB interface should not need to be duplicated. Currently, the adc data return only occupies 8/32 bits of measurement_lo - bits 15:8 can be used for ADC2, and so on: instance i occupies bits 8*i+7:8*i, up to a total of 4 instances. One read of measurement_lo returns (and pops) all instances' results of the same capture.

### Synchronisation

The ADC instances (sar_adc) shall behave functionally as the same unit. They shall start conversion at the exact same time (controlled by the same signal).

With the current sarlogic a conversion always takes 10 sar_clk periods and a calibration 42, independent of the comparator's decisions. Since calibration is selected per instance (adc_cal, below), instances DO take different amounts of time within one capture: one may calibrate while the others convert. An ADC that finishes early would then write its output and, if the enable signal is held, go on to the next conversion while the others are still running. The instances' results would be out of sync: one capture would hold results of different conversions. The barrier below prevents this; it also covers a future sarlogic (or a different one per topology) whose timing depends on the data. When every instance runs the same procedure they stay in lockstep and the barrier never holds anyone back.

It is thus expected that all ADCs, regardless of current procedure, shall both start at the same cycle, and write their result to the fifo at the same cycle.

Internal to the ADC:
* **Barrier:** each ADC instance must contain a barrier - all (enabled) instances MUST be ready to start before any can start. sarlogic starts a conversion from two states: sWait (from idle) and sDone (back-to-back, when en is still high as the previous conversion completes). All enabled instances must be in the *same* one of the two: all in sWait, or all in sDone. A mix must not start: an instance in sWait drops its valid on the edge where one in sDone raises its own, so the combined valid would never be high and the capture would time out.
* **Hold:** if an ADC finishes early, it MUST NOT de-assert its valid or discard its result until all (enabled) others are ready.
* Current sarlogic keeps both rules via the same mechanism. A future change to either must keep both.
* sarlogic must be modified to provide this: its state is not visible at its ports (it cannot be decoded from valid/sample/ctlp, e.g. mask stays 0x80 after a calibration), so it gains two outputs, `in_wait` (state == sWait) and `in_done` (state == sDone). An instance's en is then en & (in_wait & all enabled in_wait | in_done & all enabled in_done); with one instance this is en in both states, i.e. unchanged. The sarlogic that is built is the analog team's Cadence functional view analog/cadence/sar_adc/sarlogic/functional/verilog.v; its symbol gets the new pins, these two and the synchronous reset `srst` (Instance reset, below). (analog/cadence/notech/SoC/adc_digital_lib/sarlogic is an older copy without result_q or back-to-back starts; no simulation or synthesis file list outside analog/ reads it.)
* The ADC shall otherwise share all other input pins - the system reset, en, sar_clk and the reference vref. The analog inputs are shared per pair of instances (Analog inputs, below). cal and an instance reset are per instance (sections below).
* Below, an instance is **active** when it is enabled and not held in its own reset. Only active instances take part in the barrier, valid and sample.
* Its output adc_valid becomes "all active adcs have output valid".
* The divider's `sample` input (which selects sample_div while sampling) becomes the OR of the active instances' `sample`. In lockstep all are equal; when one calibrates while the others convert, the calibrating one keeps sampling (sarlogic holds sample high in sCal) and the divider stays on sample_div for it. OR is the safe choice: it can only lengthen a phase, never cut a sampling phase short. The cost is that the others' bit decisions run at the sample_div rate while a calibration is in progress.

In the control FSM:
* No functional change should be needed, except it needs to be aware of the redefined adc_valid.
    * By consequence, all adc data will be written to the fifo at once.
    * Also by consequence, timeout becomes "any (active) ADC stuck": there is still a single timeout counter, and one active instance that never completes holds the combined valid low.
    * After a capture in which the instances ran different procedures they meet in sWait, not sDone, so the conversion that wrapper_control_2's held adc_en normally starts back to back (its "stale conversion" case) may not start. The FSM already handles an ADC that does not restart: the next trigger then runs one extra conversion first, and stores the one after it. No sample is stale and nothing hangs.

### Instance enable mask

A firmware register enables each instance individually, so that a faulty instance can be taken out without losing the others (a stuck instance would otherwise stall sampling on all of them via the combined valid).

* New register `adc_inst_en` (RW, 0x11C): bit i enables instance i. Bits >= NUM_ADC_INSTANCES read 0 and ignore writes. Reset: all NUM_ADC_INSTANCES bits set.
* New register `adc_inst_num` (RO, 0x120): NUM_ADC_INSTANCES, so firmware can discover how many lanes are populated.
* A disabled instance contributes nothing to the controls:
    * its en is held low, so it stays (or, if mid-conversion, finishes and returns) in sWait;
    * it is excluded from the barrier (it counts as ready), from the combined valid, and from the OR of sample;
    * its lane of the fifo data reads 0.
* If no instance is active the combined valid is 0, so a capture times out (err_adc_timeout) rather than storing an empty sample.
* Like adc_clkdiv, change it only while the ADC is idle (status[3:2] = 0).

### Per-instance calibration

* `adc_cal` (RW, 0x10C) becomes one bit per instance. Bit i is a level: while it is set, every conversion instance i starts is a calibration (a trigger runs two), so firmware clears it after the calibration. With one instance this is bit 0, as before. Reset 0.
* Instances can be calibrated separately (e.g. after one is reset, below) while the others keep converting. A capture in which only some calibrate takes as long as a calibration (42 sar_clk); the converting instances' lanes hold their conversion results, the calibrating ones read 0 (as a calibration does today).

### Instance reset

There was no way to reset one converter without resetting the whole sensing peripheral (sar_adc's reset is PRESETn).

* New register `adc_inst_rst` (RW, 0x124), a level: bit i set holds instance i's sarlogic in reset until firmware clears it. Reset 0. Bits >= NUM_ADC_INSTANCES read 0 and ignore writes.
* Only that sarlogic is reset (its state, valid, result and calibration trim). The shared clock divider, the other instances, the FSM, the FIFO and the registers are untouched; the latch and the macro hold no state.
* While held, the instance is not active: it is out of the barrier, valid and sample, and its lane reads 0. This is required, not a convenience: an instance in reset sits in sInit, neither sWait nor sDone, and would otherwise stall the barrier for all. It also makes the reset safe at any time; one put in reset during a capture reads 0 in that sample.
* It is sarlogic's new **synchronous** reset input `srst`, not its asynchronous `rstn`: rstn stays the system reset alone, so the reset tree and the scan configuration are unchanged. srst acts at the next rising edge of sar_clk (the divider keeps running), within one ADC clock period of the register write.
* On release the instance reaches sWait one sar_clk later and joins the others at their next common start (the barrier).
* Its calibration trim is back at the reset value: calibrate it (its adc_cal bit) after the release. While it is held, its trim read-back (0x130/0x134) reads 31/0, which is not a calibration end stop; after the release 15/16.
* srst comes from a PCLK flop: the same timing relation to sar_clk as en and cal (half a PCLK period).

### Verification

Wrapper/sens_multi_adc_tb.sv (make multi in Wrapper/; NUM_ADC_INSTANCES = 1..4), with the SVA of verif/sensing_assertions.sv:
* MA-1 the registers (adc_inst_num, adc_inst_en, adc_cal, adc_inst_rst: reset values, width, byte lane 0).
* MA-2 lock step: every lane of every sample is its instance's result of that capture; the instances finish on the same edge.
* MA-3 the enable mask; MA-4 no instance enabled (timeout, recovery).
* MA-5 the barrier: each instance in turn calibrates while the others convert. The others wait with valid and result held; the capture holds all results of that capture; they are in step afterwards.
* MA-6 instance reset: held while idle, released, and asserted in the middle of a capture.
* SVA on every sar_clk edge: no active instance starts without all the others (sar_multi_sva); per instance, sarlogic's own properties (sar_sva binds to every sarlogic).
* NUM_ADC_INSTANCES = 1 keeps the single-ADC behaviour: the existing benches (ADC, FSM, wrapper, closure) run unchanged against it.

### Analog inputs: two input pairs

(Added 7 Dec.) The instances no longer all share one pair of analog inputs. There are two pairs, and each pair feeds two instances, so that two signals can be converted at once (or one signal by two topologies each).

* The analog inputs are buses through the whole hierarchy: `ADC_VINP[1:0]` / `ADC_VINN[1:0]` from nanosoc_chip down (nanosoc_system, nanosoc_ss_expansion, nanosoc_region_exp, accelerator_subsystem, adc_apb_wrapper_rev2), and `vinp[1:0]` / `vinn[1:0]` on sar_adc (and on its FPGA stand-in sar_adc_fpga, where they stay unused).
* Pair k feeds instances 2k and 2k+1: instance i takes `vinp[i/2]` / `vinn[i/2]`. Pair 0 feeds instances 0 and 1, pair 1 feeds instances 2 and 3. The mapping is fixed, whatever NUM_ADC_INSTANCES is: with 1 or 2 instances pair 1 is unused, with 3 it feeds instance 2 alone.
* The width stays 2 for every NUM_ADC_INSTANCES (an unused pair is left unconnected inside sar_adc), so the port list does not depend on the parameter.
* Pads (OpenFrame chip, rtl/openframe_project_wrapper.v): pair 0 is `analog_io[16]` (VINP[0]) / `analog_io[17]` (VINN[0]) on the top edge, as before; pair 1 is `analog_io[12]` (VINP[1]) / `analog_io[13]` (VINN[1]) on the right edge, two pads that were unused. Both pads of pair 1 keep the setting they had: analog mode, digital buffers off.
* Other tops with only one pair of analog pads (ASIC_ours/nanosoc_chip_pads) drive both pairs from it (`{2{pad}}`): there every instance shares one input, as before.
* No logic, register or firmware change: the inputs carry no logic. The benches that tie the inputs off now tie `2'b00`.
* In the layout each pair has its own fixed, matched routing (adc_inputs.tcl): its own met5 trunk, and per instance two stems of matched resistance (matching within one ADC). signoff/run_signal_reff.sh reports, per ADC, the effective resistance from the pins of that ADC's pair to its macro.

### Design notes:
A parameter NUM_ADC_INSTANCES shall be used to define the number of instances. value must be between 1-4. NUM_ADC_INSTANCES = 1 must reproduce the current design's behaviour and register map (apart from the three new registers).

The above value will control how many instances are created, as well as the widths of the output data (SAMPLE_WIDTH = 8 * NUM_ADC_INSTANCES in adc_apb_wrapper_rev2).

sar_adc shall use the instance index to instantiate different versions of u_afe, selected per instance with a generate-if on the loop index (a `define is global to the file and cannot select per instance). It is expected that the pins of u_afe remain the same.

**Update (8 Dec 2026): the macros now exist.** Even instances are `sar_macro` (1.8 V sampling switch), odd instances `sar_macro_hv` (5 V thick-oxide switch): each input pair feeds one of each (`ASIC_ours/macros/sar_macro*`). They are the analog team's core, which holds the comparator's SR latch, so `u_latch` (`sar_comp_latch`) is gone: the macro's `latch_out` drives sarlogic's `comp`. The core's trim sense is the opposite of `sar_afe`'s, so the trims cross at the macro. A generate-if on the loop index would rename the macro (`g_adc[i].genblk1.u_afe`), so `sar_adc.v` keeps the loop `g_adc` for each sarlogic and puts the macro of instance i > 0 in a block named with the escaped identifier `\g_adc[i]`: synthesis still names it `g_adc[i].u_afe`, a simulation reaches it as `u_adc.\g_adc[i] .u_afe`. `SAR_ADC_MIRROR_<i>` selects the mirrored cell (`sar_macro_r`, `sar_macro_hv_r`) per instance. The paragraph below is the state before.

**Stub - the second topology's macro:** which macro each instance uses is not yet known. The existing sar_afe, sar_afe_r and sar_afe_b are placement variants (mirrored/rotated) of the *same* circuit, not different topologies. Until the new macro(s) exist, every instance uses sar_afe, and the per-index selection is a single stub point in sar_adc to be filled in. Any new macro needs its LEF/lib/GDS/port file and a behavioural model for simulation (sar_afe_model.v defines only `sar_afe`).

### Other things that change

* **Analog load (note for the analog team):** sharing an input pair means each input samples 9.65 pF per instance of its pair (8.86 pF of capacitor array and 0.79 pF of extracted top-plate parasitic; 19.3 pF for the two instances of a pair, 4 instances on 2 pairs) through the same pad, and all instances draw on vref at the same moments. The sampling time set by adc_samplediv (reset 8) was sized for one instance and may need to grow.
* **Backend (brief):** (with the macros of 8 Dec there is no u_latch; the rest holds) instance 0 keeps its names (u_logic, u_latch, u_afe), so NUM_ADC_INSTANCES = 1 changes no instance name. Instances 1..N-1 are g_adc[i].u_logic, g_adc[i].u_latch and g_adc[i].u_afe, so for them sar_adc.sdc, adc_inputs.tcl (one route per input pair: pads 16/17 for instances 0-1, pads 12/13 for 2-3), the power intent (connect_supply_net on each u_afe), check_macro_supplies.py, the LEC/ATPG scripts and the floorplan must follow. Each sarlogic and latch belongs next to its own macro; sar_clk and en fan out to all of them.
* **Other places that assume one 8-bit sample:** the SENSING_CHECK and SENSING_DEBUG blocks in adc_apb_wrapper_rev2, sar_ams_shim (AMS flow), sensing_ip.h (lane layout, adc_cal per instance, the three new registers) and the sensing testbenches.

### A second peripheral for two more converters (8 Dec 2026)

Two more converters were wanted, each on a pad pair of its own, without changing the four that exist. They are
not instances 4 and 5 of this peripheral: a sample word and the FIFO hold four lanes, and a fifth and sixth
converter would have needed a lane-source register and changes to `sar_adc.v` and both wrappers. They are a
**second sensing peripheral** beside the first: the same logic a second time, with two converters, its own
registers, FIFO, state machine, RTC and ADC clock, at offset `0x1000` of the subsystem's address range (the same
register map from there). Nothing of the first peripheral changes.

* **Its sources are copies.** `Wrapper/mk_2nd.py` writes `ADC/sar_adc_2nd.v` (module `sar_adc_2nd`) from
  `sar_adc.v` and `Wrapper/adc_apb_wrapper_2nd.v` (module `adc_apb_wrapper_2nd`) from
  `Wrapper/adc_apb_wrapper_rev1.v`, by a short list of substitutions that is all that differs: the module names;
  the macro of each converter (from 9 Dec `sar_macro_zg` on both; before, converter 0 `sar_macro_z` and converter 1 `sar_macro_g`; a table in the script); converter 1 on input pair 1 of its
  module and not on pair 0, so each converter has a pair of its own; and a parameter for the reset value of
  `adc_inst_en`. Why not parameters of the one module: converter 0's macro is an instance at module level
  (`u_afe`), and Verilog can make its cell follow a parameter only inside a generate block, whose name becomes
  part of the instance name; the macro would no longer be `<sar_adc>/u_afe`, the name the constraints and the
  physical flow know (and the first peripheral's macro would be renamed with it).
* **Names.** In the subsystem the second peripheral is `g_adc2nd.sensor2_wrapper`; inside it everything has the
  first's names: `u_adc`, `u_adc/u_logic`, `u_adc/u_afe`, `u_adc/g_adc[1].u_logic`, `u_adc/g_adc[1].u_afe`,
  `u_adc/sar_clk_reg`.
* **Inputs.** The analog bus through the hierarchy is four pairs wide: pairs 0 and 1 the first peripheral's,
  as before; pair 2 the second peripheral's converter 0 and pair 3 its converter 1.
* **Reset.** As the first, except that `adc_inst_en` resets to 0: neither converter takes part in anything
  until a program enables it. Polling resets on as in the first, so until then each poll ends in the
  conversion time-out (status bit 6) and stores nothing.
* **The bus.** `Wrapper/sens_apb_split.v` selects the second peripheral in its 4 kbyte window and returns its
  answer to the bridge there. The first peripheral is connected to the bridge as before: it has no register in
  that window and takes no notice of an access to the second.
* **The RTC tick** of both is the first peripheral's (one divider in the subsystem); the second's
  `rtc_prescale` register is a plain register with no effect. Its RTC control is the first team's
  (`agriculture_soc_main/README.md`, "Its RTC is the first team's"). Its interrupt is the subsystem's
  `EXP_IRQ[1]`.
* **An improved macro** for one of its converters goes in by its cell name in the script's table. Its extra
  control inputs come from the second peripheral's own `pll_control` register (0x100, which otherwise drives
  only a behavioural stand-in): bits [1:0] for converter 0's macro, bits [9:8] for converter 1's (with a
  `sar_macro_zg` in the table, three bits a converter: bit 0 converter 0's zero and bits [3:2] its lift, bits
  [9:8] converter 1's lift and bit 10 its zero; `sar_macro_zg` takes both controls below, each as written). `sar_macro_z`
  (the zero on the input side) takes bit 0 of its pair: `samplep` follows `sample` while it is 0, `samplez`
  while it is 1, and `sample` itself is not gated; `sar_macro_g` (the common-mode lift) takes both as
  `lift[1:0]`. The register bits are not wired to the macro. A macro must not see its control move during a
  conversion (for `sar_macro_z` the two enables must never be high together, not for a gate delay), and a
  program cannot know when a polled conversion runs. So each converter takes its bits into flops of its own
  on the ADC clock, the clock of its SAR state machine, and only on an edge where it waits and does not
  start; while a converter has not yet taken a changed bit, no conversion of the peripheral starts (one ADC
  clock period from an idle ADC, two after a conversion; the ADC runs a second conversion after each
  trigger, and the bit is taken when that has ended). A conversion triggered after the bits were written
  therefore always runs with them, and none sees them change. `samplep` and `samplez` are `sample` and one
  flop each through one gate: the three are launched by the same edge of the same clock. Bench:
  `make -C Wrapper aux2nd` and `aux2nd-neg`.
* **Verification** (`make -C Wrapper check2nd second second-neg multi2nd equiv2nd lec2nd`, listed in
  `agriculture_soc_main/README.md`): the copies are proven against the originals by Conformal and by running
  the two wrappers side by side; the pair, behind the bus split, by `Wrapper/sens_2nd_tb.sv`, in which the
  first peripheral is compared in every cycle with the first peripheral alone.
