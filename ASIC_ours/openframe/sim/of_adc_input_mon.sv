// =====================================================================
// of_adc_input_mon.sv -- the converters' inputs as a board's analog multiplexer
// would set them, for sim/run_adc_dither.sh (RTL of the wrapper only: it reaches
// into the design by name).
//
// A second top module beside the SoC Labs testbench. The ADC macros' behavioural
// model (agriculture_soc_main/ADC/sim/sar_macro_model.v) runs in its external-
// input mode (+sar_macro_mode=3): this module writes each macro's vext_p/vext_n.
// The input follows the peripheral's input-select register (amux, 0x104, [1:0];
// a behavioural stand-in on the chip, so firmware can use it as a board's mux
// select). Every converter sees the same input; common mode 0.9 V:
//   channel 0  VINP - VINN = 0.30 LSB   (LSB = 1.8 V / 128)
//   channel 1  0.55 LSB                 (a quarter of an LSB above channel 0)
//   channel 2  0                        (the board's zero switch)
//   channel 3  +1.000 V
// Plusargs: +of_adc_vos3=<V> gives converter 3 a comparator offset (vp side);
// +of_adc_ch<n>=<V> replaces channel n's difference.
// =====================================================================
`timescale 1ns/1ps

module of_adc_input_mon;
`define AIM_W nanosoc_tb.u_nanosoc_chip_pads.u_openframe.u_nanosoc_chip.u_system.u_ss_expansion.u_region_exp.u_ss_accelerator.sensor_wrapper

  real lsb, vcm, vd [0:3], vos3, v;
  integer ch;

  task apply (input integer c);
    real p, n;
    begin
      p = vcm + 0.5 * vd[c];
      n = vcm - 0.5 * vd[c];
      `AIM_W.u_adc.u_afe.vext_p = p;                    `AIM_W.u_adc.u_afe.vext_n = n;
      `AIM_W.u_adc.\g_adc[1] .u_afe.u_core.vext_p = p;  `AIM_W.u_adc.\g_adc[1] .u_afe.u_core.vext_n = n;
      `AIM_W.u_adc.\g_adc[2] .u_afe.vext_p = p;         `AIM_W.u_adc.\g_adc[2] .u_afe.vext_n = n;
      `AIM_W.u_adc.\g_adc[3] .u_afe.u_core.vext_p = p;  `AIM_W.u_adc.\g_adc[3] .u_afe.u_core.vext_n = n;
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
    #2;                                                 // after the models' own initial blocks
    `AIM_W.u_adc.\g_adc[3] .u_afe.u_core.vos = vos3;
    $display("[ADCIN] converter 3 comparator offset %.4f V", vos3);
    apply(0);
  end

  always @(`AIM_W.amux_reg[1:0]) begin
    ch = `AIM_W.amux_reg[1:0];
    if (ch >= 0 && ch <= 3 && $realtime > 1.0) apply(ch);
  end
endmodule
