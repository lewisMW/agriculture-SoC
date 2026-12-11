// =====================================================================
// of_adc_value_mon.sv -- a known voltage on every converter's input, a different
// one for each converter, stepped after every sample; for run_board_sim.sh
// (BOARD_ADCV=1), RTL or gate level.
//
// The ADC macros' behavioural model (agriculture_soc_main/ADC/sim/sar_macro_model.v)
// cannot read a voltage from a digital wire: its vp/vn pins are ignored and it
// makes its own input. This module sets each model to its dc mode (vp - vn =
// vdc) and gives converter i its own voltage: base_i at the start, then after
// each sample (the model's sample input falls: the switches open and the input
// is held) base_i + k * step_i for the k-th, folded back into +-FOLD (1.25 V:
// codes 39 to 217). At each
// sample it prints
//   [ADCV] <time> adc<i> vd <vp - vn held, V> ideal <the ideal code, x.xx>
// where the ideal code is 128 + 128 x (vd + the comparator's offset + the trim
// pins' threshold shift) x (1 + cpar) / VREF, from the model's own parameters
// and the codes on its trim pins at that moment. sim/board_value_check.py then
// checks every code the program printed against the ideal code of that
// converter's sample: the right number, from the right converter, from a fresh
// sample.
// The paths are run_gl_sim.sh's (openframe_gl_paths.vh, OF_ADC_MODEL_<i>), as the
// frame model uses them: the same file at RTL and at gate level.
// Plusargs: +of_adcv_base<i>=<V> +of_adcv_step<i>=<V> (defaults below).
// =====================================================================
`timescale 1ns/1ps
`include "openframe_gl_paths.vh"

module of_adc_value_mon;
`define AV_F nanosoc_tb.u_nanosoc_chip_pads
  localparam real FOLD = 1.25;          // |vd| stays below this: codes 39 to 217
  real base [0:3], step [0:3], v;
  integer k [0:3];
  initial begin
    // four different voltages and steps: no two converters ever read alike, and every
    // converter's codes cross all four quarters of the range within a few samples (a
    // trigger converts twice and the FIFO keeps the first: the printed samples are every
    // other one, 2 x step apart), so that every DAC bit is decided both ways
    base[0] = -1.05; base[1] = -0.45; base[2] = 0.15; base[3] = 0.95;
    step[0] =  0.31; step[1] =  0.29; step[2] = 0.33; step[3] = 0.27;
    if ($value$plusargs("of_adcv_base0=%f", v)) base[0] = v;
    if ($value$plusargs("of_adcv_base1=%f", v)) base[1] = v;
    if ($value$plusargs("of_adcv_base2=%f", v)) base[2] = v;
    if ($value$plusargs("of_adcv_base3=%f", v)) base[3] = v;
    if ($value$plusargs("of_adcv_step0=%f", v)) step[0] = v;
    if ($value$plusargs("of_adcv_step1=%f", v)) step[1] = v;
    if ($value$plusargs("of_adcv_step2=%f", v)) step[2] = v;
    if ($value$plusargs("of_adcv_step3=%f", v)) step[3] = v;
    k[0] = 0; k[1] = 0; k[2] = 0; k[3] = 0;
    #2;                                 // after the models' and the frame model's own initial blocks
`ifdef OF_ADC_MODEL_0
    `AV_F.`OF_ADC_MODEL_0.mode = 2; `AV_F.`OF_ADC_MODEL_0.vdc = base[0];
`endif
`ifdef OF_ADC_MODEL_1
    `AV_F.`OF_ADC_MODEL_1.mode = 2; `AV_F.`OF_ADC_MODEL_1.vdc = base[1];
`endif
`ifdef OF_ADC_MODEL_2
    `AV_F.`OF_ADC_MODEL_2.mode = 2; `AV_F.`OF_ADC_MODEL_2.vdc = base[2];
`endif
`ifdef OF_ADC_MODEL_3
    `AV_F.`OF_ADC_MODEL_3.mode = 2; `AV_F.`OF_ADC_MODEL_3.vdc = base[3];
`endif
    $display("[ADCV] dc inputs: converter 0 %.3f V, 1 %.3f V, 2 %.3f V, 3 %.3f V; steps %.3f %.3f %.3f %.3f V a sample",
             base[0], base[1], base[2], base[3], step[0], step[1], step[2], step[3]);
  end

  function real fold (input real x);
    real y;
    begin
      y = x;
      while (y > FOLD)  y = y - 2.0 * FOLD;
      while (y < -FOLD) y = y + 2.0 * FOLD;
      fold = y;
    end
  endfunction

  // one converter: at each sample, report the held input and its ideal code; returns the next voltage.
  // (Each converter's block below names its model's path directly: a path of a gate netlist is an
  // escaped identifier, which does not pass through a macro's argument.)
  task take (input integer i, input real vsp, input real vsn, input real shift, input real cpar,
             input real vref, output real next);
    real vd, ideal;
    begin
      vd = vsp - vsn;
      ideal = 128.0 + 128.0 * (vd + shift) * (1.0 + cpar) / vref;
      $display("[ADCV] %0t adc%0d vd %.5f ideal %.2f", $time, i, vd, ideal);
      k[i] = k[i] + 1;
      next = fold(base[i] + k[i] * step[i]);
    end
  endtask
`ifdef OF_ADC_MODEL_0
  always @(negedge `AV_F.`OF_ADC_MODEL_0.sample) begin : g_w0
    real nx;
    #1;
    take(0, `AV_F.`OF_ADC_MODEL_0.vsp, `AV_F.`OF_ADC_MODEL_0.vsn, `AV_F.`OF_ADC_MODEL_0.vos + `AV_F.`OF_ADC_MODEL_0.vt(`AV_F.`OF_ADC_MODEL_0.trima) - `AV_F.`OF_ADC_MODEL_0.vt(`AV_F.`OF_ADC_MODEL_0.trimb),
         `AV_F.`OF_ADC_MODEL_0.cpar, `AV_F.`OF_ADC_MODEL_0.vref_v, nx);
    `AV_F.`OF_ADC_MODEL_0.vdc = nx;
  end
`endif
`ifdef OF_ADC_MODEL_1
  always @(negedge `AV_F.`OF_ADC_MODEL_1.sample) begin : g_w1
    real nx;
    #1;
    take(1, `AV_F.`OF_ADC_MODEL_1.vsp, `AV_F.`OF_ADC_MODEL_1.vsn, `AV_F.`OF_ADC_MODEL_1.vos + `AV_F.`OF_ADC_MODEL_1.vt(`AV_F.`OF_ADC_MODEL_1.trima) - `AV_F.`OF_ADC_MODEL_1.vt(`AV_F.`OF_ADC_MODEL_1.trimb),
         `AV_F.`OF_ADC_MODEL_1.cpar, `AV_F.`OF_ADC_MODEL_1.vref_v, nx);
    `AV_F.`OF_ADC_MODEL_1.vdc = nx;
  end
`endif
`ifdef OF_ADC_MODEL_2
  always @(negedge `AV_F.`OF_ADC_MODEL_2.sample) begin : g_w2
    real nx;
    #1;
    take(2, `AV_F.`OF_ADC_MODEL_2.vsp, `AV_F.`OF_ADC_MODEL_2.vsn, `AV_F.`OF_ADC_MODEL_2.vos + `AV_F.`OF_ADC_MODEL_2.vt(`AV_F.`OF_ADC_MODEL_2.trima) - `AV_F.`OF_ADC_MODEL_2.vt(`AV_F.`OF_ADC_MODEL_2.trimb),
         `AV_F.`OF_ADC_MODEL_2.cpar, `AV_F.`OF_ADC_MODEL_2.vref_v, nx);
    `AV_F.`OF_ADC_MODEL_2.vdc = nx;
  end
`endif
`ifdef OF_ADC_MODEL_3
  always @(negedge `AV_F.`OF_ADC_MODEL_3.sample) begin : g_w3
    real nx;
    #1;
    take(3, `AV_F.`OF_ADC_MODEL_3.vsp, `AV_F.`OF_ADC_MODEL_3.vsn, `AV_F.`OF_ADC_MODEL_3.vos + `AV_F.`OF_ADC_MODEL_3.vt(`AV_F.`OF_ADC_MODEL_3.trima) - `AV_F.`OF_ADC_MODEL_3.vt(`AV_F.`OF_ADC_MODEL_3.trimb),
         `AV_F.`OF_ADC_MODEL_3.cpar, `AV_F.`OF_ADC_MODEL_3.vref_v, nx);
    `AV_F.`OF_ADC_MODEL_3.vdc = nx;
  end
`endif
endmodule
