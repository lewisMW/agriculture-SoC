// =====================================================================
// of_adc_input_mon_gl.sv -- of_adc_input_mon.sv for a GATE-LEVEL run
// (sim/run_gl_sim.sh with a netlist), plus a watch on every converter's trim
// pins. For ../sw/testcodes/of_adc_dither on the routed netlist; also at RTL
// (OF_RTL_SIM: the amux register by its RTL name): run_adc_dither.sh uses it at
// both levels and fails a run whose watch does not end in "YES".
// +of_adc_vos<i>=<V> gives converter i a comparator offset (vp side; +of_adc_vos3
// as before), so that converters with different offsets calibrate to different
// trims: a swap between converters then shows in the printed calibration.
//
// Inputs, as of_adc_input_mon.sv gives them at RTL (the macros' behavioural
// model in its external-input mode, +sar_macro_mode=3; every converter the
// same input, common mode 0.9 V): channel 0 VINP - VINN = 0.30 LSB, channel 1
// 0.55 LSB, channel 2 zero, channel 3 +1.000 V; +of_adc_vos3=<V> gives
// converter 3 a comparator offset; +of_adc_ch<n>=<V> replaces channel n.
// The channel follows the peripheral's amux register (0x104, [1:0]): at gate
// level the flops' output nets of the flat netlist, by name.
// The models' instance paths come from run_gl_sim.sh's openframe_gl_paths.vh
// (OF_ADC_MODEL_<i>), as the frame model uses them.
//
// The trim watch: at every rising edge of each converter's comparator clock it
// takes the codes on the macro's trima and trimb pins (the model's inputs, which
// its offset law uses for that decision) and records which codes and which bits
// were seen. At the end it prints, per converter and pin, the codes seen (a
// 32-bit mask), how many distinct codes, and the bits never seen at 1 or never
// seen at 0; then one line
//   "[TRIMMON] every trim bit of every converter seen at 0 and at 1: YES"
// or "...: NO (<pin> bit <n> never <v>, ...)". Every change of a pin's code at a
// clock edge is printed too (the first 4000), "[TRIMMON] <time> adc<i> trima <c> trimb <c>".
// =====================================================================
`timescale 1ns/1ps
`include "openframe_gl_paths.vh"

module of_adc_input_mon_gl;
`define AIG_F nanosoc_tb.u_nanosoc_chip_pads
`ifdef OF_RTL_SIM
`define AIG_AMUX0 nanosoc_tb.u_nanosoc_chip_pads.u_openframe.u_nanosoc_chip.u_system.u_ss_expansion.u_region_exp.u_ss_accelerator.sensor_wrapper.amux_reg[0]
`define AIG_AMUX1 nanosoc_tb.u_nanosoc_chip_pads.u_openframe.u_nanosoc_chip.u_system.u_ss_expansion.u_region_exp.u_ss_accelerator.sensor_wrapper.amux_reg[1]
`else
`define AIG_AMUX0 nanosoc_tb.u_nanosoc_chip_pads.u_openframe.\u_nanosoc_chip_u_system/u_ss_expansion_u_region_exp_u_ss_accelerator_sensor_wrapper_amux_reg[0]
`define AIG_AMUX1 nanosoc_tb.u_nanosoc_chip_pads.u_openframe.\u_nanosoc_chip_u_system/u_ss_expansion_u_region_exp_u_ss_accelerator_sensor_wrapper_amux_reg[1]
`endif

  real lsb, vcm, vd [0:3], vos3, v, vos [0:2];
  integer ch, nlines;
  wire [1:0] amux = {`AIG_AMUX1 , `AIG_AMUX0 };

  task apply (input integer c);
    real p, n;
    begin
      p = vcm + 0.5 * vd[c];
      n = vcm - 0.5 * vd[c];
      `AIG_F.`OF_ADC_MODEL_0.vext_p = p;  `AIG_F.`OF_ADC_MODEL_0.vext_n = n;
      `AIG_F.`OF_ADC_MODEL_1.vext_p = p;  `AIG_F.`OF_ADC_MODEL_1.vext_n = n;
      `AIG_F.`OF_ADC_MODEL_2.vext_p = p;  `AIG_F.`OF_ADC_MODEL_2.vext_n = n;
      `AIG_F.`OF_ADC_MODEL_3.vext_p = p;  `AIG_F.`OF_ADC_MODEL_3.vext_n = n;
      $display("[ADCIN] channel %0d: VINP - VINN = %.6f V at %0t", c, vd[c], $realtime);
    end
  endtask

  initial begin
    lsb = 1.8 / 128.0;
    vcm = 0.9;
    vd[0] = 0.30 * lsb; vd[1] = 0.55 * lsb; vd[2] = 0.0; vd[3] = 1.0;
    if ($value$plusargs("of_adc_ch0=%f", v)) vd[0] = v;
    if ($value$plusargs("of_adc_ch1=%f", v)) vd[1] = v;
    if ($value$plusargs("of_adc_ch2=%f", v)) vd[2] = v;
    if ($value$plusargs("of_adc_ch3=%f", v)) vd[3] = v;
    vos3 = 0.0;
    if ($value$plusargs("of_adc_vos3=%f", vos3)) ;
    vos[0] = 0.0; vos[1] = 0.0; vos[2] = 0.0;
    if ($value$plusargs("of_adc_vos0=%f", v)) vos[0] = v;
    if ($value$plusargs("of_adc_vos1=%f", v)) vos[1] = v;
    if ($value$plusargs("of_adc_vos2=%f", v)) vos[2] = v;
    nlines = 0;
    #2;                                                 // after the models' own initial blocks
    `AIG_F.`OF_ADC_MODEL_0.vos = vos[0];
    `AIG_F.`OF_ADC_MODEL_1.vos = vos[1];
    `AIG_F.`OF_ADC_MODEL_2.vos = vos[2];
    `AIG_F.`OF_ADC_MODEL_3.vos = vos3;
    $display("[ADCIN] gate level: converter 3 comparator offset %.4f V", vos3);
    $display("[ADCIN] comparator offsets: converter 0 %.4f V, 1 %.4f V, 2 %.4f V, 3 %.4f V", vos[0], vos[1], vos[2], vos3);
    apply(0);
  end

  always @(amux) begin
    ch = amux;
    if (amux !== 2'bxx && ^amux !== 1'bx && $realtime > 1.0) apply(ch);
  end

  // ---- the trim watch ----
  reg [31:0] seen_a [0:3], seen_b [0:3];
  reg [4:0]  one_a [0:3], zero_a [0:3], one_b [0:3], zero_b [0:3];
  reg [4:0]  last_a [0:3], last_b [0:3];
  integer    edges [0:3], xs [0:3];
  integer    i;
  initial for (i = 0; i < 4; i = i + 1) begin
    seen_a[i] = 0; seen_b[i] = 0; one_a[i] = 0; zero_a[i] = 0; one_b[i] = 0; zero_b[i] = 0;
    last_a[i] = 5'bxxxxx; last_b[i] = 5'bxxxxx; edges[i] = 0; xs[i] = 0;
  end

  task take (input integer k, input [4:0] a, input [4:0] b);
    begin
      edges[k] = edges[k] + 1;
      if (^a === 1'bx || ^b === 1'bx) xs[k] = xs[k] + 1;
      else begin
        seen_a[k][a] = 1'b1; seen_b[k][b] = 1'b1;
        one_a[k] = one_a[k] | a; zero_a[k] = zero_a[k] | ~a;
        one_b[k] = one_b[k] | b; zero_b[k] = zero_b[k] | ~b;
      end
      if (a !== last_a[k] || b !== last_b[k]) begin
        nlines = nlines + 1;
        if (nlines <= 4000) $display("[TRIMMON] %0t adc%0d trima %0d trimb %0d", $time, k, a, b);
        last_a[k] = a; last_b[k] = b;
      end
    end
  endtask

  always @(posedge `AIG_F.`OF_ADC_MODEL_0.clk) take(0, `AIG_F.`OF_ADC_MODEL_0.trima, `AIG_F.`OF_ADC_MODEL_0.trimb);
  always @(posedge `AIG_F.`OF_ADC_MODEL_1.clk) take(1, `AIG_F.`OF_ADC_MODEL_1.trima, `AIG_F.`OF_ADC_MODEL_1.trimb);
  always @(posedge `AIG_F.`OF_ADC_MODEL_2.clk) take(2, `AIG_F.`OF_ADC_MODEL_2.trima, `AIG_F.`OF_ADC_MODEL_2.trimb);
  always @(posedge `AIG_F.`OF_ADC_MODEL_3.clk) take(3, `AIG_F.`OF_ADC_MODEL_3.trima, `AIG_F.`OF_ADC_MODEL_3.trimb);

  function integer popc (input [31:0] m);
    integer j;
    begin popc = 0; for (j = 0; j < 32; j = j + 1) popc = popc + m[j]; end
  endfunction

  final begin : report
    integer k, j, bad;
    bad = 0;
    for (k = 0; k < 4; k = k + 1) begin
      $display("[TRIMMON] adc%0d: %0d clock edges (%0d with X on a trim pin); trima codes seen %08h (%0d distinct), trimb codes seen %08h (%0d distinct)",
               k, edges[k], xs[k], seen_a[k], popc(seen_a[k]), seen_b[k], popc(seen_b[k]));
      for (j = 0; j < 5; j = j + 1) begin
        if (!one_a[k][j])  begin bad = bad + 1; $display("[TRIMMON] adc%0d trima bit %0d never 1", k, j); end
        if (!zero_a[k][j]) begin bad = bad + 1; $display("[TRIMMON] adc%0d trima bit %0d never 0", k, j); end
        if (!one_b[k][j])  begin bad = bad + 1; $display("[TRIMMON] adc%0d trimb bit %0d never 1", k, j); end
        if (!zero_b[k][j]) begin bad = bad + 1; $display("[TRIMMON] adc%0d trimb bit %0d never 0", k, j); end
      end
    end
    if (bad == 0) $display("[TRIMMON] every trim bit of every converter seen at 0 and at 1: YES");
    else          $display("[TRIMMON] every trim bit of every converter seen at 0 and at 1: NO (%0d pin bits stuck, listed above)", bad);
  end
endmodule
