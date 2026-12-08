`timescale 1ns/1ps
// sar_adc_powerup_tb.v (make -C ADC powerup): power-up, reset and supply cases of
// sar_adc (four converters) with every flop and the macros' latches starting
// unknown: sarlogic without its initial block (the Makefile strips it into the
// build directory; the RTL keeps it) and the macros' model, whose latch starts
// at X. After the bench of review round 4 (power-up). Run with the model told
// to carry on without a supply (+sar_macro_supply_nofatal) and a DC input.
//   P1 async reset with no clock: macro inputs take known reset values
//   P2 clock running under reset: no sar_clk, no comparator clock, no sampling
//   P3 release, idle: no comparator clock, trims 15/16 after the first sar_clk edge,
//      latch_out still X (no decision yet), result/valid known
//   P4 first conversion from cold: results known (latch_out's power-up X never captured)
//   P5 calibration of all four from cold: trims and results known
//   P6 async reset at 12 points of a conversion and 6 of a calibration: reset values at
//      once, nothing X, next conversion clean
//   P7 inst_rst of instance 2 mid-conversion: the others finish, lane 2 reads 0
//   P8 vdda (vccd2) absent, model told to carry on: conversions and a calibration still
//      end (valid rises), codes 0, calibration at its end stop; then vdda arrives with no
//      reset: next conversion right, a new calibration right
//   P9 corrupted sarlogic states (an upset, a supply dip with no power-on reset):
//      state 6 (no state), sConv with no bit left, sCal with no trim bit left. The
//      logic's default branch (and its two checks) takes each back to sInit by itself:
//      the next capture completes; a pulse on inst_rst also recovers them
// Ends with "=== SAR_ADC_POWERUP: <p> PASSED, <f> FAILED ===".
module sar_adc_powerup_tb;
  localparam N = 4;
  reg clk = 1'b0, rstn = 1'bx, en = 1'b0;
  reg [N-1:0] cal = 0, inst_en = {N{1'b1}}, inst_rst = 0, trim_ovr_en = 0;
  reg [5*N-1:0] trima_ovr = 0, trimb_ovr = 0;
  reg [7:0] clk_div = 8'd4, sample_div = 8'd8;
  reg vdda_r = 1'b1, vref_r = 1'b1, vssa_r = 1'b0;
  wire vdda = vdda_r, vref = vref_r, vssa = vssa_r;
  wire [5*N-1:0] mac_trima, mac_trimb;
  wire valid;
  wire [8*N-1:0] result;
  wire [1:0] vinp = 2'b00, vinn = 2'b00;
  integer errors = 0, i, k, t0;
  reg run_clk = 1'b0;
  reg armed = 1'b0;        // checks on after the first reset assertion

  always #50 if (run_clk) clk = ~clk;   // 10 MHz, the board's clock

  sar_adc #(.CLK_DIV(4), .NUM_ADC_INSTANCES(N)) dut (
    .vdda(vdda), .vssa(vssa), .vref(vref),
    .clk(clk), .rstn(rstn), .en(en), .cal(cal), .clk_div(clk_div), .sample_div(sample_div),
    .inst_en(inst_en), .inst_rst(inst_rst), .trim_ovr_en(trim_ovr_en),
    .trima_ovr(trima_ovr), .trimb_ovr(trimb_ovr), .mac_trima(mac_trima), .mac_trimb(mac_trimb),
    .valid(valid), .result(result), .vinp(vinp), .vinn(vinn));

  // the nets on the macros' pins
  wire [N-1:0]   m_sample = dut.inst_sample;
  wire [N-1:0]   m_clk    = dut.inst_clkc;
  wire [8*N-1:0] m_ctlp   = dut.inst_ctlp;
  wire [8*N-1:0] m_ctln   = dut.inst_ctln;
  wire [N-1:0]   m_latch  = dut.inst_comp;

  integer clk_rises [0:N-1];
  integer sar_rises;
  initial begin for (i = 0; i < N; i = i + 1) clk_rises[i] = 0; sar_rises = 0; end
  genvar g;
  generate for (g = 0; g < N; g = g + 1) begin : mon
    always @(posedge m_clk[g]) clk_rises[g] = clk_rises[g] + 1;
  end endgenerate
  always @(posedge dut.sar_clk) sar_rises = sar_rises + 1;

  // nothing on a macro input, nor valid/result, may be X/Z once the reset has acted
  always @(m_sample or m_clk or m_ctlp or m_ctln or mac_trima or mac_trimb or valid or result)
    if (armed) begin
      #0.001;
      if ((^{m_sample, m_clk, m_ctlp, m_ctln, mac_trima, mac_trimb, valid, result}) === 1'bx) begin
        errors = errors + 1;
        if (errors < 20) $display("FAIL %0t X/Z: sample=%b clk=%b ctlp=%h ctln=%h trima=%h trimb=%h valid=%b result=%h",
                                  $time, m_sample, m_clk, m_ctlp, m_ctln, mac_trima, mac_trimb, valid, result);
      end
    end

  integer n_checks = 0;   // checks passed (errors counts the failed checks and the monitors' findings)
  task check(input c, input [8*80-1:0] what);
    begin
      if (c !== 1'b1) begin errors = errors + 1; $display("FAIL %0t %0s", $time, what); end
      else begin n_checks = n_checks + 1; $display("ok   %0t %0s", $time, what); end
    end
  endtask

  task reset_values(input [8*40-1:0] when);
    begin
      check(m_sample === 0 && m_clk === 0 && m_ctlp === 0 && m_ctln === {8*N{1'b1}}, {when, ": sample 0, clk 0, ctlp 00, ctln FF"});
      check(mac_trima === {N{5'd31}} && mac_trimb === {N{5'd0}}, {when, ": macro trima 31, trimb 0 (sarlogic's 0/31 crossed)"});
      check(valid === 1'b0 && result === 0, {when, ": valid 0, result 0"});
    end
  endtask

  task cycles(input integer n); begin repeat (n) @(posedge clk); end endtask

  // valid rises, counted
  integer valid_rises = 0;
  always @(posedge valid) valid_rises = valid_rises + 1;
  // comp (latch_out) must never be X where sarlogic reads it: on a rising sar_clk edge in
  // sConv (3) or sCal (5). RTL's "if (comp)" would hide an X, so this is the real check.
  reg comp_check = 1'b1;
  integer comp_reads = 0;
  wire [2:0] st0 = dut.u_logic.state, st1 = dut.g_adc[1].u_logic.state,
             st2 = dut.g_adc[2].u_logic.state, st3 = dut.g_adc[3].u_logic.state;
  wire [3*N-1:0] st = {st3, st2, st1, st0};
  always @(posedge dut.sar_clk) if (armed && comp_check) begin
    for (i = 0; i < N; i = i + 1)
      if (st[3*i +: 3] == 3'd3 || st[3*i +: 3] == 3'd5) begin
        comp_reads = comp_reads + 1;
        if (m_latch[i] !== 1'b0 && m_latch[i] !== 1'b1) begin
          errors = errors + 1;
          $display("FAIL %0t instance %0d reads latch_out = %b in state %0d", $time, i, m_latch[i], st[3*i +: 3]);
        end
      end
  end

  // one conversion (or calibration for the instances in calmask): en until valid rises,
  // then en low and wait until every active instance is back in sWait
  task convert(input [N-1:0] calmask, input integer limit, output integer took);
    integer c, v0;
    begin
      cal = calmask; v0 = valid_rises; @(posedge clk); en = 1'b1; c = 0;
      while ((dut.inst_sample & dut.inst_act) == 0 && c < limit) begin @(posedge clk); c = c + 1; end
      cal = 0;
      while (valid_rises == v0 && c < limit) begin @(posedge clk); c = c + 1; end
      en = 1'b0;
      while (((dut.inst_wait | ~dut.inst_act) != {N{1'b1}}) && c < limit) begin @(posedge clk); c = c + 1; end
      took = c;
      cycles(4);
    end
  endtask

  integer took, rises0;
  reg [7:0] ref_code;
  initial begin
    $display("sar_adc_powerup_tb: sar_adc x%0d, flops and latches start X, clk 10 MHz, clk_div 4, sample_div 8", N);
    // ---------------- P1: the POR asserts the reset, no clock yet
    #7 rstn = 1'b0;
    #3 armed = 1'b1;
    #20;
    reset_values("P1 async reset, no clock");
    check(m_latch === {N{1'bx}}, "P1 latch_out still X (the macros' latches have no reset)");
    // ---------------- P2: clock runs under reset
    run_clk = 1'b1; cycles(64);
    check(sar_rises == 0, "P2 64 clocks under reset: no sar_clk edge");
    check(clk_rises[0] + clk_rises[1] + clk_rises[2] + clk_rises[3] == 0, "P2 no comparator clock");
    reset_values("P2 under reset");
    // ---------------- P3: release (just after a rising edge, as a reset synchroniser does), idle
    @(posedge clk); #1 rstn = 1'b1;
    cycles(400);
    check(clk_rises[0] + clk_rises[1] + clk_rises[2] + clk_rises[3] == 0, "P3 400 idle clocks: no comparator clock");
    check(m_sample === 0, "P3 sample 0 while idle");
    check(sar_rises > 40, "P3 the divider runs while idle (sar_clk free-running)");
    check(mac_trima === {N{5'd15}} && mac_trimb === {N{5'd16}}, "P3 macro trima 15 / trimb 16 after the first sar_clk edge");
    check(m_latch === {N{1'bx}}, "P3 latch_out still X before the first decision");
    // ---------------- P4: first conversion from cold, dc input from the model's plusargs
    // (+neg: negative control, instance 0's latch_out forced to X for 3 us mid-conversion:
    //  the read check must then fail)
    if ($test$plusargs("neg")) fork begin #2000 force dut.inst_comp[0] = 1'bx; #3000 release dut.inst_comp[0]; end join_none
    convert(0, 4000, took);
    check(took < 4000, "P4 first conversion ends (valid)");
    check((^result) !== 1'bx, "P4 all four results known: the power-up X of latch_out is never captured");
    ref_code = result[7:0];
    $display("     P4 result %h (%0d PCLK)", result, took);
    check(result === {N{ref_code}}, "P4 four lanes agree");
    // ---------------- P5: calibration of all four from cold
    convert({N{1'b1}}, 20000, took);
    check(took < 20000, "P5 calibration ends");
    check((^{mac_trima, mac_trimb, result}) !== 1'bx, "P5 trims and results known after calibration");
    $display("     P5 trima %h trimb %h result %h (%0d PCLK)", mac_trima, mac_trimb, result, took);
    // ---------------- P6: async reset in the middle of conversions and calibrations
    for (k = 0; k < 18; k = k + 1) begin
      cal = (k >= 12) ? {N{1'b1}} : 0;
      @(posedge clk); en = 1'b1;
      t0 = (k >= 12) ? 3 + (k - 12) * 61 : 3 + k * 9;
      cycles(t0);
      #(13 + k * 3.7) rstn = 1'b0;        // not aligned to the clock
      #0.01;
      reset_values("P6 reset asserted mid-conversion/calibration (0.01 ns later)");
      en = 1'b0; cal = 0;
      cycles(5);
      @(posedge clk); #1 rstn = 1'b1;
      cycles(30);
      convert(0, 4000, took);
      check(took < 4000 && (^result) !== 1'bx && result === {N{ref_code}}, "P6 next conversion clean and equal to P4's");
    end
    // ---------------- P7: inst_rst of instance 2 in the middle of a conversion
    k = valid_rises;
    @(posedge clk); en = 1'b1;
    cycles(30);
    inst_rst = 4'b0100;
    took = 0;
    while (valid_rises == k && took < 4000) begin @(posedge clk); took = took + 1; end
    en = 1'b0;
    while (((dut.inst_wait | ~dut.inst_act) != {N{1'b1}}) && took < 8000) begin @(posedge clk); took = took + 1; end
    check(took < 4000, "P7 the other three finish with instance 2 held in reset");
    check(result[23:16] === 8'h00 && result[7:0] === ref_code && result[15:8] === ref_code && result[31:24] === ref_code,
          "P7 lane 2 reads 0, lanes 0, 1, 3 as P4");
    check(mac_trima[14:10] === 5'd31 && mac_trimb[14:10] === 5'd0,
          "P7 instance 2 held: read-back 0x130/0x134 show 31/0, the 'end stop' pattern (doc says 16 after reset)");
    cycles(20); inst_rst = 0; cycles(40);
    convert(0, 4000, took);
    check(result === {N{ref_code}}, "P7 after release all four convert as P4");
    // ---------------- P8: vccd2 absent (model carries on with X), then arrives with no reset
    vdda_r = 1'b0; comp_check = 1'b0;   // the model gives X without vdda: expected
    rises0 = clk_rises[0];
    convert(0, 4000, took);
    check(took < 4000, "P8 vdda absent: conversion still ends (nothing waits on the comparator)");
    $display("     P8 vdda absent: result %h", result);
    convert({N{1'b1}}, 20000, took);
    check(took < 20000, "P8 vdda absent: calibration still ends");
    $display("     P8 vdda absent: after calibration trima %h trimb %h", mac_trima, mac_trimb);
    vdda_r = 1'b1;                          // the jumper goes in, no reset
    cycles(50);
    convert(0, 4000, took);               // one conversion to re-establish the latch
    comp_check = 1'b1;
    convert(0, 4000, took);
    $display("     P8 vdda back: result %h (trims from the calibration without vdda)", result);
    convert({N{1'b1}}, 20000, took);
    convert(0, 4000, took);
    check((^result) !== 1'bx, "P8 vdda back, recalibrated: results known");
    $display("     P8 vdda back, recalibrated: trima %h trimb %h result %h", mac_trima, mac_trimb, result);
    // ---------------- P9: corrupted sarlogic states (a 1.8 V dip with no POR, an upset): instance 1 in
    // state 6 (no case branch), instance 2 in sConv with mask 0, instance 3 in sCal with trim_mask 0
    cycles(20);
    @(negedge dut.sar_clk);
    force dut.g_adc[1].u_logic.state = 3'd6;
    force dut.g_adc[2].u_logic.state = 3'd3; force dut.g_adc[2].u_logic.mask = 8'd0;
    force dut.g_adc[2].u_logic.en_co_clk = 1'b1;
    force dut.g_adc[3].u_logic.state = 3'd5; force dut.g_adc[3].u_logic.trim_mask = 5'd0;
    force dut.g_adc[3].u_logic.en_co_clk = 1'b1;
    #1;
    release dut.g_adc[1].u_logic.state; release dut.g_adc[2].u_logic.state; release dut.g_adc[2].u_logic.mask;
    release dut.g_adc[2].u_logic.en_co_clk; release dut.g_adc[3].u_logic.state;
    release dut.g_adc[3].u_logic.trim_mask; release dut.g_adc[3].u_logic.en_co_clk;
    comp_check = 1'b0;
    rises0 = clk_rises[3];
    k = valid_rises;
    @(posedge clk); en = 1'b1;
    cycles(3000);
    en = 1'b0;
    check(valid_rises > k, "P9 corrupted states: a capture completes within 3000 PCLK (each goes back to sInit by itself)");
    check(dut.g_adc[1].u_logic.state != 6 && dut.g_adc[1].u_logic.state != 7 &&
          !(dut.g_adc[2].u_logic.state == 3 && dut.g_adc[2].u_logic.mask == 0) &&
          !(dut.g_adc[3].u_logic.state == 5 && dut.g_adc[3].u_logic.trim_mask == 0),
          "P9 none of the three is left in its corrupted state");
    inst_rst = 4'b1110; cycles(30); inst_rst = 0; cycles(30);
    comp_check = 1'b1;
    convert(0, 4000, took);
    check(took < 4000 && (^result) !== 1'bx, "P9 adc_inst_rst pulse recovers all instances");
    $display("     P9 after inst_rst: result %h", result);
    $display("sar_adc_powerup_tb: %0d reads of latch_out checked", comp_reads);
    $display("sar_adc_powerup_tb: %0d failures", errors);
    $display("=== SAR_ADC_POWERUP: %0d PASSED, %0d FAILED ===", n_checks, errors);
    $finish;
  end
  initial begin #50_000_000; $display("=== SAR_ADC_POWERUP: %0d PASSED, %0d FAILED (TIMEOUT) ===", n_checks, errors + 1); $finish; end
endmodule
