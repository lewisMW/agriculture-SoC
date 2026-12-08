`timescale 1ns/1ps
// =====================================================================
// of_adc2nd_aux_mon.sv -- what the control pins of the second sensing
// peripheral's improved macros do in a chip run at RTL. run_adc2nd.sh
// loads it when the build has such a macro (it reads the cells from
// ADC/sar_adc_2nd.v) and judges the lines. For converter i (0 or 1):
//   OF_ADC2ND_Z<i> converter i's macro has the zero (sar_macro_z, _zb, _zg or
//                  _zg2). One line per sampling that went through samplez
//                  (the zero). An ERROR line for a sampling with both
//                  enables in turn or with neither, and if samplep and
//                  samplez are ever high together.
//   OF_ADC2ND_G<i> converter i's macro has the lift (sar_macro_g, _zg or _zg2).
//                  One line per change of lift[1:0]. An ERROR line if it
//                  changes while converter i is not waiting.
//   (sar_macro_zg on a converter: both, on the same instance.)
//   OF_ADC2ND_TRIMS  both converters: one line each time the codes on the
//                  macro's trima / trimb pins at a sampling differ from those
//                  at the converter's previous sampling ("trims a/b"), for the
//                  firmware's dither (run_adc2nd.sh judges the sequence by the
//                  macro's comparator).
// Negative controls (the run must then FAIL):
//   OF_ADC2ND_NEG_ZERO   converter 0's macro given samplep with every
//                        sampling and samplez never (the zero bit without effect)
//   OF_ADC2ND_NEG_ZERO1  the same on converter 1's macro
//   OF_ADC2ND_NEG_LIFT   the lift pins of converter 1's macro held at 00
//   OF_ADC2ND_NEG_LIFT0  the lift pins of converter 0's macro held at 00
// =====================================================================
module of_adc2nd_aux_mon;
`define A2ND nanosoc_tb.u_nanosoc_chip_pads.u_openframe.u_nanosoc_chip.u_system.u_ss_expansion.u_region_exp.u_ss_accelerator.g_adc2nd.sensor2_wrapper.u_adc
`ifdef OF_ADC2ND_Z0
  wire    s = `A2ND.u_afe.sample, sp = `A2ND.u_afe.samplep, sz = `A2ND.u_afe.samplez;
  reg     seen_p = 1'b0, seen_z = 1'b0;
  integer n_s = 0;
  always @(sp or sz) begin
    if (sp === 1'b1 && sz === 1'b1) $display("[ADC2ND] ERROR at %0t: samplep and samplez are high together", $time);
    if (sp === 1'b1) seen_p = 1'b1;
    if (sz === 1'b1) seen_z = 1'b1;
  end
  always @(negedge s) if ($time > 0) begin
    n_s = n_s + 1;
    if (seen_z && !seen_p)      $display("[ADC2ND] converter 0: sampling %0d through samplez (the zero), ended at %0t", n_s, $time);
    else if (seen_z && seen_p)  $display("[ADC2ND] ERROR at %0t: converter 0's sampling %0d had both enables in turn", $time, n_s);
    else if (!seen_p)           $display("[ADC2ND] ERROR at %0t: converter 0's sampling %0d had neither enable", $time, n_s);
    seen_p = 1'b0; seen_z = 1'b0;
  end
`ifdef OF_ADC2ND_NEG_ZERO
  initial begin
    force `A2ND.afe0_samplep = `A2ND.inst_sample[0]; force `A2ND.afe0_samplez = 1'b0;
    $display("[ADC2ND] NEGATIVE CONTROL: converter 0's macro gets samplep with every sampling, samplez never");
  end
`endif
`endif
`ifdef OF_ADC2ND_Z1
  wire    s1 = `A2ND.\g_adc[1] .u_afe.sample, sp1 = `A2ND.\g_adc[1] .u_afe.samplep, sz1 = `A2ND.\g_adc[1] .u_afe.samplez;
  reg     seen_p1 = 1'b0, seen_z1 = 1'b0;
  integer n_s1 = 0;
  always @(sp1 or sz1) begin
    if (sp1 === 1'b1 && sz1 === 1'b1) $display("[ADC2ND] ERROR at %0t: converter 1's samplep and samplez are high together", $time);
    if (sp1 === 1'b1) seen_p1 = 1'b1;
    if (sz1 === 1'b1) seen_z1 = 1'b1;
  end
  always @(negedge s1) if ($time > 0) begin
    n_s1 = n_s1 + 1;
    if (seen_z1 && !seen_p1)      $display("[ADC2ND] converter 1: sampling %0d through samplez (the zero), ended at %0t", n_s1, $time);
    else if (seen_z1 && seen_p1)  $display("[ADC2ND] ERROR at %0t: converter 1's sampling %0d had both enables in turn", $time, n_s1);
    else if (!seen_p1)            $display("[ADC2ND] ERROR at %0t: converter 1's sampling %0d had neither enable", $time, n_s1);
    seen_p1 = 1'b0; seen_z1 = 1'b0;
  end
`ifdef OF_ADC2ND_NEG_ZERO1
  initial begin
    force `A2ND.\g_adc[1] .afe1_samplep = `A2ND.inst_sample[1]; force `A2ND.\g_adc[1] .afe1_samplez = 1'b0;
    $display("[ADC2ND] NEGATIVE CONTROL: converter 1's macro gets samplep with every sampling, samplez never");
  end
`endif
`endif
`ifdef OF_ADC2ND_G1
  wire [1:0] lf = `A2ND.\g_adc[1] .u_afe.lift;
  always @(lf) if ($time > 0) begin
    #0.1;
    if (`A2ND.inst_wait[1] !== 1'b1) $display("[ADC2ND] ERROR at %0t: lift changed to %b while converter 1 was not waiting", $time, lf);
    else                             $display("[ADC2ND] converter 1: lift %b at %0t", lf, $time);
  end
`ifdef OF_ADC2ND_NEG_LIFT
  initial begin
    force `A2ND.\g_adc[1] .u_afe.lift = 2'b00;
    $display("[ADC2ND] NEGATIVE CONTROL: the lift pins of converter 1's macro held at 00");
  end
`endif
`endif
`ifdef OF_ADC2ND_TRIMS
  wire [4:0] ta0 = `A2ND.u_afe.trima, tb0 = `A2ND.u_afe.trimb;
  wire [4:0] ta1 = `A2ND.\g_adc[1] .u_afe.trima, tb1 = `A2ND.\g_adc[1] .u_afe.trimb;
  reg  [9:0] tl0 = 10'bx, tl1 = 10'bx;
  integer    nt0 = 0, nt1 = 0;
  always @(negedge `A2ND.u_afe.sample) if ($time > 0) begin
    nt0 = nt0 + 1;
    if ({ta0, tb0} !== tl0) $display("[ADC2ND] converter 0: trims %0d/%0d from sampling %0d at %0t", ta0, tb0, nt0, $time);
    tl0 = {ta0, tb0};
  end
  always @(negedge `A2ND.\g_adc[1] .u_afe.sample) if ($time > 0) begin
    nt1 = nt1 + 1;
    if ({ta1, tb1} !== tl1) $display("[ADC2ND] converter 1: trims %0d/%0d from sampling %0d at %0t", ta1, tb1, nt1, $time);
    tl1 = {ta1, tb1};
  end
`endif
`ifdef OF_ADC2ND_G0
  wire [1:0] lf0 = `A2ND.u_afe.lift;
  always @(lf0) if ($time > 0) begin
    #0.1;
    if (`A2ND.inst_wait[0] !== 1'b1) $display("[ADC2ND] ERROR at %0t: converter 0's lift changed to %b while converter 0 was not waiting", $time, lf0);
    else                             $display("[ADC2ND] converter 0: lift %b at %0t", lf0, $time);
  end
`ifdef OF_ADC2ND_NEG_LIFT0
  initial begin
    force `A2ND.u_afe.lift = 2'b00;
    $display("[ADC2ND] NEGATIVE CONTROL: the lift pins of converter 0's macro held at 00");
  end
`endif
`endif
endmodule
