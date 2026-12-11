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
// Phase 3: leaving a test mode. From scan mode, and from the mode that TEST falling
// near the end of the reset hold selects (BIST), each source of the wrapper's reset
// with TEST low (the frame's power-on reset, the reset pin, FLASH_PROG) must bring the
// pads back to the system configuration, and SE must then shift nothing. Reset sources
// are numbered 0, 1, 2 in that order in the messages.
// Which pads tell a test mode from the system configuration is taken from the DESIGN under
// test (its pad 11: see "phase 3 helpers" below): a chip with the second sensing peripheral
// has no HOSTIO4 mode and drives GPIO 9 in the system configuration too.
// The strap FLASH_PROG (reset source 2) is taken from the BUILD, as the other gate-level
// benches take it (the frame model, the power-on monitor): GPIO 35 with the define
// OF_HARDEN_ADC2ND (a chip with the second sensing peripheral, whose pad 14 is that
// peripheral's reference), else GPIO 14. run_scan_check.sh defines it from the build's
// records, cross-checked with the netlist. Only that pad is pulsed (until 9 Dec both were,
// so the check passed whichever pad the strap was on): a netlist whose strap is on the
// other pad is not reset by the pulse and fails every recovery by source 2; and phase 1
// requires the strap's pad to be an input with the pad's pull-down (drive mode 111, output
// enable on, input buffer on), the strap's own configuration.
//
// Plusargs (run_scan_check.sh writes them from the synthesis scan-chain report):
//   +NCH=<n>  and per chain i: +SI<i>=<gpio_in index> +SO<i>=<gpio_out index>
//             +LEN<i>=<scan bits> +FALL<i>=<1 if the chain shifts on the falling edge>
//             +EXP<i>=<shift latency in cycles, for chains that mix edges>
//             (default: LEN-1 with FALL, else LEN)
//   +CLKPINS=<44-bit hex mask of gpio_in pins driven with the test clock>
//   +TEST=<gpio_in index of TEST> +SE=<gpio_in index of SE>
// Controls of phase 3 (each must end in SCAN_CHECK: FAIL; they act from the start of phase 3):
//   +CTL_TEST_STAYS=1  TEST stays high through every recovery reset: the chip stays in its
//                      test mode, and every recovery must be reported as failed;
//   +CTL_STUCK=<pad>   from phase 3 on the bench SEES one pad as if it had stayed in its
//                      test-mode state (0 or 8: its drive mode at 110; 9: its output enable
//                      on), the chip itself untouched: caught when that pad is one the
//                      design's system configuration is told by (design A: 8, 9; B: 0, 8).
module tb_scan_gl;
  // TMAX: shift cycles the bench holds, the longest chain + 400 (6000 while the longest
  // chain was 1668 bits; the flip-flop memories put 16,000 to 20,000 more flops on scan)
  localparam NMAX = 8, TMAX = 48000, PERIOD = 100;
  // the strap FLASH_PROG's pad (see the header)
`ifdef OF_HARDEN_ADC2ND
  localparam STRAP = 35;
`else
  localparam STRAP = 14;
`endif

  wire vpwr = 1'b1, vgnd = 1'b0;
  reg  [43:0] gin;
  reg         nrst, porb;
  wire [43:0] gout, goeb, ginp_dis, gib, gvtrip, gslow, ghold, gaen, gasel, gapol, gdm2, gdm1, gdm0;
  wire [43:0] analog_io, analog_noesd_io;
  // the ADC's reference comes in on pad 15. In scan mode the comparator's clock follows
  // the test clock and its enable is a scan flop, so the macro's model is clocked: without
  // its reference the model stops the simulation (as it should).
  // Both of pad 15's analog pins: the reference is on the one config.tcl's adc_vref_pin
  // chose; the other is not connected inside the wrapper.
  assign analog_io[15] = 1'b1;
  assign analog_noesd_io[15] = 1'b1;
  // and pad 14's: on a chip with the second sensing peripheral it is that peripheral's
  // reference (its two macros' vref); on any other chip analog_io[14] reaches nothing
  assign analog_io[14] = 1'b1;
  assign analog_noesd_io[14] = 1'b1;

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
  // phase 3: which design is under test (1: A, the mode strap on pad 11; 0: B, pad 11 analog:
  // see the phase 3 helpers), and the controls' plusargs
  reg strap_pad;
  integer ctl_test_stays, ctl_stuck, ctl_hold;
  // what phase 3 judges: the pads' output enables and lowest drive-mode bit as the chip gives
  // them, less the bits the +CTL_STUCK control holds at their test-mode value (0)
  reg  [43:0] stuck_oeb, stuck_dm0;
  wire [43:0] voeb = goeb & ~stuck_oeb, vdm0 = gdm0 & ~stuck_dm0;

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

  // ---- phase 3 helpers: leaving a test mode -------------------------------------
  // TEST high through reset, falling n clocks after the reset pin rises: near the end
  // of the reset hold this is how BIST mode is selected (earlier it reads as held low,
  // later as held high, which is scan mode)
  task reset_test_falls(input integer n); begin
    gin[se_pin] = 1'b0; gin[test_pin] = 1'b1;
    for (i = 0; i < nch; i = i + 1) gin[si_pin[i]] = 1'b0;
    nrst = 1'b0; cycles(20);
    nrst = 1'b1; cycles(n);
    gin[test_pin] = 1'b0; cycles(100 - n);
  end endtask
  // one of the three sources of the wrapper's reset, with TEST low: 0 the frame's
  // power-on reset, 1 the reset pin, 2 FLASH_PROG high and low again: the build's strap
  // pad only (STRAP: GPIO 14, or GPIO 35 on a chip with the second sensing peripheral)
  task recover(input integer src); begin
    gin[se_pin] = 1'b0; gin[test_pin] = (ctl_test_stays != 0);   // (the control: TEST stays high)
    case (src)
      0: begin porb = 1'b0; cycles(5); porb = 1'b1; end
      1: begin nrst = 1'b0; cycles(5); nrst = 1'b1; end
      default: begin gin[STRAP] = 1'b1; cycles(5); gin[STRAP] = 1'b0; end
    endcase
    cycles(100);
  end endtask
  // Which pads tell a test mode from the system configuration depends on the design under test:
  //  A  a chip with the host link's mode strap on pad 11 (a digital input with the pad's
  //     pull-up: its drive mode is not 000). This bench holds the strap low, so the host link
  //     is in its HOSTIO4 mode, and in the system configuration, with no program driving
  //     them, GPIO 9 (P1[3], HOSTIO4 data 0) is an INPUT and GPIO 8 (P1[2]) sits on its
  //     pull-up (drive mode 111).
  //  B  a chip with the second sensing peripheral: pad 11 is an analog input (drive mode 000)
  //     and the strap is tied high inside the wrapper: the host link is always FT1248, the
  //     chip is its master, and GPIO 9, the link's select, is DRIVEN in the system
  //     configuration as it is in a test mode. There the system configuration is told by
  //     GPIO 0 (P1[0], the link's MISO, which the chip never drives in this mode) on its
  //     pull-up (111), with GPIO 9 driven; and 100 clocks after a reset, before the processor
  //     can have begun a transfer, by GPIO 8 (the link's data) on its pull-up as well. (Later
  //     the chip drives GPIO 8 whenever it sends on the link: it is then not judged.)
  // In SCAN and BIST mode the four scan-out pads drive: GPIO 7 and 9 by their output enable,
  // GPIO 0 and 8 by their drive mode (110).
  function [2:0] dm(input integer p); dm = {gdm2[p], gdm1[p], vdm0[p]}; endfunction
  function test_mode_pads(input dummy);
    test_mode_pads = strap_pad ? ((voeb[9] === 1'b0) && (dm(8) === 3'b110))
                               : ((voeb[9] === 1'b0) && (dm(8) === 3'b110) && (dm(0) === 3'b110));
  endfunction
  // settled: judged 100 clocks after a reset (1) or at any later time in mission mode (0)
  function system_pads(input settled);
    system_pads = strap_pad ? ((voeb[9] === 1'b1) && (dm(8) === 3'b111))
                            : ((voeb[9] === 1'b0) && (dm(0) === 3'b111) && (!settled || dm(8) === 3'b111));
  endfunction
  // the pads' state at a point where it is judged, for the report: output enables (active low)
  // and the three drive-mode bits of all 44 pads
  task show_pads(input [8*48-1:0] where); begin
    $display("SCAN_CHECK: pads %0s: oeb %h, drive mode %h %h %h", where, voeb, gdm2, gdm1, vdm0);
  end endtask
  task check_recovered(input integer src, input integer from_n); begin
    if (system_pads(1'b1)) begin
      if (from_n < 0)
        $display("SCAN_CHECK: recovery from scan mode by reset source %0d: system configuration back (%0s)", src,
                 strap_pad ? "GPIO 9 an input, GPIO 8 on its pull-up" : "GPIO 0 and GPIO 8 on their pull-ups, GPIO 9 driven");
      else
        $display("SCAN_CHECK: recovery from the test mode of TEST falling at clock %0d, by reset source %0d: system configuration back", from_n, src);
    end else begin
      fails = fails + 1;
      $display("SCAN_CHECK: recovery by reset source %0d (TEST fall at %0d): FAIL, gpio_oeb[9]=%b, GPIO 8 drive mode %b, GPIO 0 drive mode %b",
               src, from_n, voeb[9], dm(8), dm(0));
    end
  end endtask

  integer ncyc, maxlen, expect_d, found, k3, n3, nmode;
  initial begin
    gin = 44'b0; nrst = 1'b0; porb = 1'b0; clk = 1'b0; fails = 0; stuck_oeb = 44'b0; stuck_dm0 = 44'b0;
    if (!$value$plusargs("NCH=%d", nch)) begin $display("SCAN_CHECK: ERROR no +NCH"); $finish; end
    if (!$value$plusargs("CLKPINS=%h", clkpins)) clkpins = 44'h0;
    if (!$value$plusargs("TEST=%d", test_pin)) test_pin = 18;
    if (!$value$plusargs("SE=%d", se_pin)) se_pin = 19;
    if (!$value$plusargs("CTL_TEST_STAYS=%d", ctl_test_stays)) ctl_test_stays = 0;
    if (!$value$plusargs("CTL_STUCK=%d", ctl_stuck)) ctl_stuck = -1;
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
    ctl_hold = ctl_test_stays; ctl_test_stays = 0;      // (a control acts from phase 3 on)
    reset_with_test(1'b1);
    // the design under test, by its pad 11 and, with pad 11 analog, its pad 33 (static pad
    // configurations): the strap on pad 11; or on pad 33 (a chip with the second sensing
    // peripheral, from the change that moved the strap there); or tied high inside
    if (dm(11) === 3'b000 && dm(33) === 3'b111 && goeb[33] === 1'b0 && gout[33] === 1'b1) begin
      strap_pad = 1'b1;
      $display("SCAN_CHECK: design: pad 11 is an analog input and pad 33 the host link's mode strap (a chip with the second sensing peripheral; held low here: HOSTIO4); the system configuration is told by GPIO 9 an input and GPIO 8 on its pull-up");
    end else if (dm(11) === 3'b000) begin
      strap_pad = 1'b0;
      $display("SCAN_CHECK: design: pad 11 is an analog input (a chip with the second sensing peripheral: the host link's mode strap is tied high inside, the link is always FT1248 and GPIO 9, its select, is driven in the system configuration too); the system configuration is told by GPIO 0 and GPIO 8 on their pull-ups");
    end else if (^dm(11) === 1'bx) begin
      strap_pad = 1'b1; fails = fails + 1;
      $display("SCAN_CHECK: FAIL, pad 11's drive mode is %b: cannot tell which design this is", dm(11));
    end else begin
      strap_pad = 1'b1;
      $display("SCAN_CHECK: design: pad 11 is the host link's mode strap (held low here: HOSTIO4); the system configuration is told by GPIO 9 an input and GPIO 8 on its pull-up");
    end
    // the build's strap pad: an input with the pad's pull-down (drive mode 111 with the output
    // enable on and output 0: CF_gpio_config MODE 2), its input buffer on
    if ({gdm2[STRAP], gdm1[STRAP], gdm0[STRAP]} === 3'b111 && goeb[STRAP] === 1'b0 && gout[STRAP] === 1'b0 && ginp_dis[STRAP] === 1'b0)
      $display("SCAN_CHECK: the strap FLASH_PROG: GPIO %0d (%0s), an input with the pad's pull-down; reset source 2 pulses it alone", STRAP,
`ifdef OF_HARDEN_ADC2ND
               "OF_HARDEN_ADC2ND: a chip with the second sensing peripheral");
`else
               "no OF_HARDEN_ADC2ND");
`endif
    else begin
      fails = fails + 1;
      $display("SCAN_CHECK: FAIL, the strap's pad GPIO %0d is not an input with the pad's pull-down: drive mode %b%b%b, oeb %b, out %b, inp_dis %b",
               STRAP, gdm2[STRAP], gdm1[STRAP], gdm0[STRAP], goeb[STRAP], gout[STRAP], ginp_dis[STRAP]);
    end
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

    // ---- phase 3: every reset source, with TEST low, must bring the chip back from a
    // test mode to the system configuration
    show_pads("after phase 2 (functional reset, then the shift)");
    if (!system_pads(1'b0)) begin
      fails = fails + 1;
      $display("SCAN_CHECK: FAIL, after the functional reset of phase 2 the pads are not in the system configuration (gpio_oeb[9]=%b, GPIO 8 drive mode %b, GPIO 0 drive mode %b)",
               voeb[9], dm(8), dm(0));
    end
    // the controls (see the header): from here on
    ctl_test_stays = ctl_hold;
    if (ctl_test_stays != 0) $display("SCAN_CHECK: CONTROL: TEST stays high through every recovery reset: every recovery below must FAIL");
    case (ctl_stuck)
      0: begin stuck_dm0[0] = 1'b1; $display("SCAN_CHECK: CONTROL: GPIO 0 is seen as if it had stayed at its test-mode drive mode (110)"); end
      8: begin stuck_dm0[8] = 1'b1; $display("SCAN_CHECK: CONTROL: GPIO 8 is seen as if it had stayed at its test-mode drive mode (110)"); end
      9: begin stuck_oeb[9] = 1'b1; $display("SCAN_CHECK: CONTROL: GPIO 9 is seen as if its output enable had stayed on"); end
      default: ;
    endcase
    for (k3 = 0; k3 < 3; k3 = k3 + 1) begin
      reset_with_test(1'b1);
      if (k3 == 0) show_pads("in scan mode (TEST high through reset)");
      if (!test_mode_pads(1'b0)) begin
        fails = fails + 1;
        $display("SCAN_CHECK: FAIL, TEST held high did not give a test mode at the pads before recovery %0d", k3);
      end
      recover(k3);
      if (k3 == 0) show_pads("100 clocks after recovery by reset source 0");
      check_recovered(k3, -1);
    end
    // after the last of them, SE must shift nothing (as in phase 2)
    shift(ncyc);
    for (i = 0; i < nch; i = i + 1)
      if (match(i, exp_d[i], ncyc, 1'b0) || match(i, exp_d[i], ncyc, 1'b1)) begin
        fails = fails + 1;
        $display("SCAN_CHECK: chain %0d: FAIL, shifts with SE alone after recovery from scan mode", i);
      end
    // TEST falling at each clock round the end of the 64-clock reset hold: whenever that
    // selects a test mode (BIST, or scan where the fall comes too late), recover from it
    nmode = 0;
    for (n3 = 56; n3 <= 72; n3 = n3 + 1) begin
      reset_test_falls(n3);
      if (n3 == 56 || n3 == 64 || n3 == 72) show_pads("after TEST fell at clock 56, 64 or 72");
      if (test_mode_pads(1'b0)) begin
        nmode = nmode + 1;
        recover(n3 % 3);
        check_recovered(n3 % 3, n3);
      end else if (!system_pads(1'b1)) begin
        fails = fails + 1;
        $display("SCAN_CHECK: FAIL, TEST falling %0d clocks after reset left the pads in neither configuration (gpio_oeb[9]=%b, GPIO 8 drive mode %b, GPIO 0 drive mode %b)",
                 n3, voeb[9], dm(8), dm(0));
      end
    end
    $display("SCAN_CHECK: TEST falling 56 to 72 clocks after reset selected a test mode in %0d of 17 positions; recovered from each", nmode);
    if (nmode == 0) begin
      fails = fails + 1;
      $display("SCAN_CHECK: FAIL, no position of the falling edge selected a test mode: the recovery from BIST mode was not exercised");
    end

    if (fails == 0) $display("SCAN_CHECK: PASS");
    else            $display("SCAN_CHECK: FAIL (%0d)", fails);
    $finish;
  end

  always #(PERIOD/2) clk = ~clk;
endmodule
