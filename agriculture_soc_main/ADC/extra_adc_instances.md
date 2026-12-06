## Adding extra ADC + integration

Another ADC shall be added to current subsystem.
The motivating factor is for 2 (or more) ADC topologies to be compared in their performance. The firmware shall be able to read both and determine this.

To mitigate risk, the system shall not treat them as distinct functional units; instead, the ADCs shall operate in sync (or rather, synchronise between themselves) such that a "capture" signal from SW shall make all relevant ADCs capture.

### Proposed design delta

Only the ADC should need to be duplicated (more specifically, sarlogic, sar_afe, u_latch). The clock divider in sar_adc is not duplicated: all instances run on the same sar_clk. The control FSM (wrapper_control_2) should not need to be duplicated. The data fifo should not need to be duplicated but SHALL be widened from 8 to 8 * NUM_ADC_INSTANCES bits (to account for the extra data).

The APB interface should not need to be duplicated. Currently, the adc data return only occupies 8/32 bits of measurement_lo - bits 15:8 can be used for ADC2, and so on: instance i occupies bits 8*i+7:8*i, up to a total of 4 instances. One read of measurement_lo returns (and pops) all instances' results of the same capture.

### Synchronisation

The ADC instances (sar_adc) shall behave functionally as the same unit. They shall start conversion at the exact same time (controlled by the same signal).

With the current sarlogic, the instances cannot drift apart: a conversion always takes 10 sar_clk periods and a calibration 42, independent of the comparator's decisions, and all instances share reset, en, cal and sar_clk, so they already run in lockstep. The barrier below is therefore a **safeguard**, not a fix for an observed problem: it keeps the instances aligned should a future sarlogic (or a different one per topology) take a different, or data-dependent, number of cycles. In that general case, an ADC that finishes early may write its output and, if the enable signal is held, go on to the next conversion while the others are still converting. The instances' results would then be out of sync: one capture would hold results of different conversions.

It is thus expected that all ADCs, regardless of current procedure, shall both start at the same cycle, and write their result to the fifo at the same cycle.

Internal to the ADC:
* **Barrier:** each ADC instance must contain a barrier - all (enabled) instances MUST be ready to start before any can start. sarlogic starts a conversion from two states: sWait (from idle) and sDone (back-to-back, when en is still high as the previous conversion completes). "Ready" is therefore state == sWait or state == sDone, not sWait alone.
* **Hold:** if an ADC finishes early, it MUST NOT de-assert its valid or discard its result until all (enabled) others are ready.
* Current sarlogic keeps both rules via the same mechanism. A future change to either must keep both.
* sarlogic must be modified to provide this: its state is not visible at its ports (it cannot be decoded from valid/sample/ctlp, e.g. mask stays 0x80 after a calibration), so it gains an output `ready` (state == sWait || state == sDone). The sarlogic that is built is the analog team's Cadence functional view analog/cadence/sar_adc/sarlogic/functional/verilog.v; its symbol gets the new pin. (analog/cadence/notech/SoC/adc_digital_lib/sarlogic is an older copy without result_q or back-to-back starts; no simulation or synthesis file list outside analog/ reads it.)
* The ADC shall otherwise share all other input pins - reset, en, cal, sar_clk, and the analog inputs vinp/vinn and the reference vref.
* Its output adc_valid becomes "all enabled adcs have output valid".
* The divider's `sample` input (which selects sample_div while sampling) becomes the OR of the enabled instances' `sample`. In lockstep all are equal, so OR, AND and "instance 0" all give the same result; OR is the safe choice if they ever were not, since it can only lengthen a sampling phase, never cut one short.

In the control FSM:
* No functional change should be needed, except it needs to be aware of the redefined adc_valid.
    * By consequence, all adc data will be written to the fifo at once.
    * Also by consequence, timeout becomes "any (enabled) ADC stuck": there is still a single timeout counter, and one enabled instance that never completes holds the combined valid low.

### Instance enable mask

A firmware register enables each instance individually, so that a faulty instance can be taken out without losing the others (a stuck instance would otherwise stall sampling on all of them via the combined valid).

* New register `adc_inst_en` (RW, 0x11C): bit i enables instance i. Bits >= NUM_ADC_INSTANCES read 0 and ignore writes. Reset: all NUM_ADC_INSTANCES bits set.
* New register `adc_inst_num` (RO, 0x120): NUM_ADC_INSTANCES, so firmware can discover how many lanes are populated.
* A disabled instance contributes nothing to the controls:
    * its en is held low, so it stays (or, if mid-conversion, finishes and returns) in sWait;
    * it is excluded from the barrier (it counts as ready), from the combined valid, and from the OR of sample;
    * its lane of the fifo data reads 0.
* If no instance is enabled the combined valid is 0, so a capture times out (err_adc_timeout) rather than storing an empty sample.
* Like adc_clkdiv, change it only while the ADC is idle (status[3:2] = 0).

### Design notes:
A parameter NUM_ADC_INSTANCES shall be used to define the number of instances. value must be between 1-4. NUM_ADC_INSTANCES = 1 must reproduce the current design's behaviour and register map (apart from the two new registers).

The above value will control how many instances are created, as well as the widths of the output data (SAMPLE_WIDTH = 8 * NUM_ADC_INSTANCES in adc_apb_wrapper_rev2).

sar_adc shall use the instance index to instantiate different versions of u_afe, selected per instance with a generate-if on the loop index (a `define is global to the file and cannot select per instance). It is expected that the pins of u_afe remain the same.

**Stub - the second topology's macro:** which macro each instance uses is not yet known. The existing sar_afe, sar_afe_r and sar_afe_b are placement variants (mirrored/rotated) of the *same* circuit, not different topologies. Until the new macro(s) exist, every instance uses sar_afe, and the per-index selection is a single stub point in sar_adc to be filled in. Any new macro needs its LEF/lib/GDS/port file and a behavioural model for simulation (sar_afe_model.v defines only `sar_afe`).

### Other things that change

* **Analog load (note for the analog team):** sharing vinp/vinn means each input samples 8.19 pF per instance (up to 32.8 pF for 4) through the same pad, and all instances draw on vref at the same moments. The sampling time set by adc_samplediv (reset 8) was sized for one instance and may need to grow.
* **Backend (brief):** the duplicated macros, latches and sarlogic get generate-scoped instance names, so sar_adc.sdc, adc_inputs.tcl, the power intent (connect_supply_net on each u_afe), check_macro_supplies.py, the LEC/ATPG scripts and the floorplan must follow. Each sarlogic and latch belongs next to its own macro; sar_clk and en fan out to all of them.
* **Other places that assume one 8-bit sample:** the SENSING_CHECK and SENSING_DEBUG blocks in adc_apb_wrapper_rev2, sar_ams_shim (AMS flow), sensing_ip.h (lane layout, the two new registers) and the sensing testbenches.
