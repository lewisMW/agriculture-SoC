## Adding extra ADC + integration

Another ADC shall be added to current subsystem.
The motivating factor is for 2 (or more) ADC topologies to be compared in their performance. The firmware shall be able to read both and determine this.

To migitate risk, the system shall not treat them as distinct functional units; instead, the ADCs shall operate in sync (or rather, synchronise between themselves) such that a "capture" signal from SW shall make all relevant ADCs capture.

### Proposed design delta

Only the ADC should need to be duplicated (more specifically, sarlogic, sar_afe, u_latch). The control FSM (wrapper_control_2) should not need to be duplicated. The data fifo should not need to be duplicated but SHOULD be extended from 8 - 32 bits (to account for the extra data).

The APB interface should not need to be duplicated. Currently, the adc data return only occupies 8/32 bits - bits 15:8 can be used for ADC2, up to a total of 4 instances.

### Synchronisation

The ADC instances (sar_adc) shall behave functionally as the same unit. They shall start conversion at the exact same time (controlled by the same signal).

However, because each ADC may take different amounts of time to finish one process (they should take the same amount for conversion but not calibration, simplified here in the general case), they may thus write its output, and if the enable signal is held, may go to the next conversion even if the first one is not finished. This will corrupt fifo state. 

It is thus expected that all ADCs, regardless of current procedure, shall both start at the same cycle, and write its result to the fifo at the same cycle.

Internal to the ADC:
* Each ADC instance must contain a barrier - all instances MUST be in sWait before they can start.
* If an ADC finishes early, it MUST not de-assert its valid and discard its result until all others are ready.
* The ADC shall otherwise share all other input pins - reset, en, cal, sar_clk.
* Its output adc_valid becomees "all adcs have output valid"

In the control FSM:
* No functional change should be needed, except it needs to be aware of the redefined adc_valid.
    * By consequence, all adc data will be written to the fifo at once.
    * Also by consequence, timeout becomes "any adc has reached timeout"

### Design notes:
A parameter NUM_ADC_INSTANCES shall be used to define the number of instances. value must be between 1-4. 

The above value will control how many instances are created, as well as the widths of the output data. 

sad_adc shall use this to instantiate different versions of u_afe (can use a define). It is expected that the pins of u_afe remain the same.