`timescale 1ns/1ps
// tb_scan_gl.v -- scan-chain check on the routed gate netlist of openframe_project_wrapper.
//
// Phase 1: scan mode is entered as on silicon (TEST held high through reset, so the
// cfg block latches cfg_scan), SE is raised and a pseudo-random stream is shifted into
// every chain at once. Each chain passes if its scan-out is its scan-in delayed by
// exactly the expected number of cycles, bit for bit (no X), and its scan-out pad
// has the output driver on (oeb low).
// Phase 2: reset with TEST low (functional boot) and SE high: no chain may shift,
// since soc_scan_enable is gated by cfg_scan.
//
// Plusargs (run_scan_check.sh writes them from the synthesis scan-chain report):
//   +NCH=<n>  and per chain i: +SI<i>=<gpio_in index> +SO<i>=<gpio_out index>
//             +LEN<i>=<scan bits> +FALL<i>=<1 if the chain shifts on the falling edge>
//             +EXP<i>=<shift latency in cycles, for chains that mix edges>
//             (default: LEN-1 with FALL, else LEN)
//   +CLKPINS=<44-bit hex mask of gpio_in pins driven with the test clock>
//   +TEST=<gpio_in index of TEST> +SE=<gpio_in index of SE>
module tb_scan_gl;
  localparam NMAX = 8, TMAX = 6000, PERIOD = 100;

  wire vpwr = 1'b1, vgnd = 1'b0;
  reg  [43:0] gin;
  reg         nrst, porb;
  wire [43:0] gout, goeb, ginp_dis, gib, gvtrip, gslow, ghold, gaen, gasel, gapol, gdm2, gdm1, gdm0;
  wire [43:0] analog_io, analog_noesd_io;
  // the ADC's reference comes in on pad 15. In scan mode the comparator's clock follows
  // the test clock and its enable is a scan flop, so the macro's model is clocked: without
  // its reference the model stops the simulation (as it should).
  assign analog_io[15] = 1'b1;

  openframe_project_wrapper dut (
    .vdda (vpwr), .vdda1 (vpwr), .vdda2 (vpwr), .vssa (vgnd), .vssa1 (vgnd), .vssa2 (vgnd),
    .vccd (vpwr), .vccd1 (vpwr), .vccd2 (vpwr), .vssd (vgnd), .vssd1 (vgnd), .vssd2 (vgnd),
    .vddio (vpwr), .vssio (vgnd),
    .porb_h (porb), .porb_l (porb), .por_l (~porb),
    .resetb_h (nrst), .resetb_l (nrst), .mask_rev (32'h0),
    .gpio_in (gin), .gpio_in_h (gin), .gpio_out (gout), .gpio_oeb (goeb),
    .gpio_inp_dis (ginp_dis), .gpio_ib_mode_sel (gib), .gpio_vtrip_sel (gvtrip),
    .gpio_slow_sel (gslow), .gpio_holdover (ghold), .gpio_analog_en (gaen),
    .gpio_analog_sel (gasel), .gpio_analog_pol (gapol),
    .gpio_dm2 (gdm2), .gpio_dm1 (gdm1), .gpio_dm0 (gdm0),
    .analog_io (analog_io), .analog_noesd_io (analog_noesd_io),
    .gpio_loopback_one ({44{1'b1}}), .gpio_loopback_zero ({44{1'b0}})
  );

  integer nch, i, t, d, n, ok, okinv, cmp, fails, test_pin, se_pin;
  integer si_pin [0:NMAX-1], so_pin [0:NMAX-1], len [0:NMAX-1], fall [0:NMAX-1], exp_d [0:NMAX-1];
  reg [43:0] clkpins;
  reg [15:0] lfsr [0:NMAX-1];
  reg si_bit [0:NMAX-1][0:TMAX-1];
  reg so_bit [0:NMAX-1][0:TMAX-1];
  reg clk;
  reg [8*16-1:0] name;

  always @* begin : clocks
    integer k;
    for (k = 0; k < 44; k = k + 1) if (clkpins[k]) gin[k] = clk;
  end

  task cycles(input integer c); begin repeat (c) #PERIOD; end endtask

  // reset with TEST at the given level, the clock running throughout
  task reset_with_test(input tlevel); begin
    gin[se_pin] = 1'b0; gin[test_pin] = tlevel;
    for (i = 0; i < nch; i = i + 1) gin[si_pin[i]] = 1'b0;
    nrst = 1'b0; cycles(20);
    // after the reset pin rises: the wrapper holds the chip's reset for 64 clocks
    // (nrst_hold), then the configuration block takes 9 to settle its mode. A tester
    // has to wait as long before the first shift.
    nrst = 1'b1; cycles(100);
  end endtask

  // SE high, shift ncyc cycles: inputs change 20 ns after the rising edge,
  // outputs are sampled 10 ns before the next rising edge
  task shift(input integer ncyc); begin
    @(posedge clk); #20 gin[se_pin] = 1'b1;
    for (t = 0; t < ncyc; t = t + 1) begin
      @(posedge clk); #20;
      for (i = 0; i < nch; i = i + 1) begin
        lfsr[i] = {lfsr[i][14:0], lfsr[i][15] ^ lfsr[i][13] ^ lfsr[i][12] ^ lfsr[i][10]};
        si_bit[i][t] = lfsr[i][0];
        gin[si_pin[i]] = lfsr[i][0];
      end
      #(PERIOD - 30);
      for (i = 0; i < nch; i = i + 1) so_bit[i][t] = gout[so_pin[i]];
    end
    @(posedge clk); #20;
    gin[se_pin] = 1'b0;
  end endtask

  // does chain c's output equal its input delayed by d cycles (inv: inverted) over [d+8, ncyc)?
  function match(input integer c, input integer dd, input integer ncyc, input inv);
    integer k; begin
      match = 1;
      for (k = dd + 8; k < ncyc; k = k + 1)
        if (so_bit[c][k] !== (si_bit[c][k - dd] ^ inv)) match = 0;
    end
  endfunction

  integer ncyc, maxlen, expect_d, found;
  initial begin
    gin = 44'b0; nrst = 1'b0; porb = 1'b0; clk = 1'b0; fails = 0;
    if (!$value$plusargs("NCH=%d", nch)) begin $display("SCAN_CHECK: ERROR no +NCH"); $finish; end
    if (!$value$plusargs("CLKPINS=%h", clkpins)) clkpins = 44'h0;
    if (!$value$plusargs("TEST=%d", test_pin)) test_pin = 18;
    if (!$value$plusargs("SE=%d", se_pin)) se_pin = 19;
    maxlen = 0;
    for (i = 0; i < nch; i = i + 1) begin
      $sformat(name, "SI%0d=%%d", i);   if (!$value$plusargs(name, si_pin[i])) si_pin[i] = -1;
      $sformat(name, "SO%0d=%%d", i);   if (!$value$plusargs(name, so_pin[i])) so_pin[i] = -1;
      $sformat(name, "LEN%0d=%%d", i);  if (!$value$plusargs(name, len[i]))    len[i] = -1;
      $sformat(name, "FALL%0d=%%d", i); if (!$value$plusargs(name, fall[i]))   fall[i] = 0;
      // shift latency in cycles; a falling-edge head or an edge change gains half a cycle
      $sformat(name, "EXP%0d=%%d", i);  if (!$value$plusargs(name, exp_d[i]))  exp_d[i] = fall[i] ? len[i] - 1 : len[i];
      if (si_pin[i] < 0 || so_pin[i] < 0 || len[i] < 1) begin
        $display("SCAN_CHECK: ERROR chain %0d not fully specified", i); $finish;
      end
      if (len[i] > maxlen) maxlen = len[i];
      lfsr[i] = 16'hACE1 + 16'h1F3 * i;
    end
    ncyc = maxlen + 400;
    if (ncyc > TMAX) begin $display("SCAN_CHECK: ERROR chains longer than the testbench holds"); $finish; end
    $display("SCAN_CHECK: %0d chains, longest %0d bits, %0d shift cycles, test clock pins %h", nch, maxlen, ncyc, clkpins);
    #5 porb = 1'b1;

    // ---- phase 1: scan mode, every chain must shift exactly
    reset_with_test(1'b1);
    shift(ncyc);
    for (i = 0; i < nch; i = i + 1) begin
      // a falling-edge chain takes its first bit half a cycle earlier: one cycle less latency here
      expect_d = exp_d[i];
      ok = match(i, expect_d, ncyc, 1'b0);
      okinv = match(i, expect_d, ncyc, 1'b1);
      found = -1;
      if (!ok && !okinv)
        for (d = 0; d < ncyc - 64 && found < 0; d = d + 1)
          if (match(i, d, ncyc, 1'b0) || match(i, d, ncyc, 1'b1)) found = d;
      if (ok)
        $display("SCAN_CHECK: chain %0d gpio_in[%0d] -> gpio_out[%0d]: PASS, %0d bits, latency %0d cycles", i, si_pin[i], so_pin[i], len[i], expect_d);
      else if (okinv)
        $display("SCAN_CHECK: chain %0d gpio_in[%0d] -> gpio_out[%0d]: PASS, %0d bits, latency %0d cycles, inverted", i, si_pin[i], so_pin[i], len[i], expect_d);
      else begin
        fails = fails + 1;
        if (found >= 0)
          $display("SCAN_CHECK: chain %0d gpio_in[%0d] -> gpio_out[%0d]: FAIL, shifts with latency %0d, expected %0d", i, si_pin[i], so_pin[i], found, expect_d);
        else begin
          n = 0; for (t = 0; t < ncyc; t = t + 1) if (so_bit[i][t] !== 1'b0 && so_bit[i][t] !== 1'b1) n = n + 1;
          $display("SCAN_CHECK: chain %0d gpio_in[%0d] -> gpio_out[%0d]: FAIL, output never follows the input (%0d of %0d samples X/Z)", i, si_pin[i], so_pin[i], n, ncyc);
        end
      end
      if (goeb[so_pin[i]] !== 1'b0) begin
        fails = fails + 1;
        $display("SCAN_CHECK: chain %0d: FAIL, scan-out pad gpio_oeb[%0d] = %b in scan mode (driver not on)", i, so_pin[i], goeb[so_pin[i]]);
      end
      // some pads keep gpio_oeb low and are switched between driving and a pull-up by
      // their drive mode (GPIO 0 and 8): driving means strong push-pull, 110
      if ({gdm2[so_pin[i]], gdm1[so_pin[i]], gdm0[so_pin[i]]} !== 3'b110) begin
        fails = fails + 1;
        $display("SCAN_CHECK: chain %0d: FAIL, scan-out pad %0d has drive mode %b%b%b in scan mode, not 110 (strong push-pull)", i, so_pin[i], gdm2[so_pin[i]], gdm1[so_pin[i]], gdm0[so_pin[i]]);
      end
    end

    // ---- phase 2: functional boot (TEST low), SE high: nothing may shift
    reset_with_test(1'b0);
    shift(ncyc);
    for (i = 0; i < nch; i = i + 1) begin
      expect_d = exp_d[i];
      if (match(i, expect_d, ncyc, 1'b0) || match(i, expect_d, ncyc, 1'b1)) begin
        fails = fails + 1;
        $display("SCAN_CHECK: chain %0d: FAIL, shifts with SE alone after a functional reset (cfg_scan gating missing)", i);
      end else
        $display("SCAN_CHECK: chain %0d: gated off after a functional reset, as intended", i);
    end

    if (fails == 0) $display("SCAN_CHECK: PASS");
    else            $display("SCAN_CHECK: FAIL (%0d)", fails);
    $finish;
  end

  always #(PERIOD/2) clk = ~clk;
endmodule
