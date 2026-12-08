// of_adc2nd_dead.sv -- a negative control for the second sensing peripheral's chip-level programs on
// the RTL: converter 1 of the second peripheral is dead (its comparator's output, as the ADC logic
// sees it, is held 0), the RTL twin of the gate-level control netlist with that net tied 0. The
// program's "sample2" words then carry a lane that no conversion of that converter's model produced:
// sim/adc_lane_check.py must say so and the run must FAIL. Used as
//   XRUN_OPTS="<this file> -top of_adc2nd_dead" RTL=1 ... run_gl_sim.sh - <run dir> of_adc2nd_test
// (with SW_DEFS=OF_ADC2ND_QUICK for the short program). Needs a chip with the second peripheral.
`timescale 1ns/1ps
module of_adc2nd_dead;
  initial begin
    force nanosoc_tb.u_nanosoc_chip_pads.u_openframe.u_nanosoc_chip.u_system.u_ss_expansion.u_region_exp.u_ss_accelerator.g_adc2nd.sensor2_wrapper.u_adc.inst_comp[1] = 1'b0;
    $display("[ADC2ND] CONTROL: converter 1 of the second peripheral is dead (its comparator's output held 0 at the ADC logic)");
  end
endmodule
