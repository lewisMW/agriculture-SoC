`timescale 1ns/1ps
// tb_adc_scan.v -- the ADC converting and calibrating through scan, on the routed gate
// netlist of openframe_project_wrapper (../signoff/run_adc_scan_test.sh runs it).
//
// Scan mode is entered as on silicon (TEST high through a reset), as in tb_scan_gl.v.
// Everything the bench does to the chip after that goes through the scan pins: a load
// shifts a whole new state into the four chains, and capture clocks (SE low) let the
// logic run. The sar_afe macro is mocked at the comparator latch's outputs (comp, and
// comp_n its complement, forced): during a conversion comp = (code >= ctlp), the
// comparator of a SAR facing an input equal to that code; during a calibration
// comp = (trima <= trim target), so that the vote keeps a trim bit while the trial
// value is not above the target.
//
// Conversions: one trigger per code, through the sensing wrapper's own control path:
// each load sets the wrapper's one-shot manual_trig flop (what an APB write to
// adc_trigger does) and clears poll_enable (no RTC-timed sample in between); the
// control FSM enables the ADC, waits for valid and pushes the result into the 16-entry
// FIFO. The codes are 00 FF, "Hello world!" in UTF-8, 00 FF: sixteen, the FIFO's depth.
// After the last, one unload: the FIFO's sixteen entries, read from the scan-out
// stream of chain_ACCEL, must be those codes in order.
// Calibrations: after a new scan entry, one trigger per target with the wrapper's
// cal flop set; trim_val, read from the scan-out stream, must equal the target.
//
// Probes (adc_scan_map.vh) read every scan flop's Q. They are used to keep the other
// flops of a chain as they are when a load changes some of them (what rotating the
// chain would do), to give the CPU's chains back their state after the scan entry's
// reset at every load (so that the CPU restarts from reset in every capture window
// instead of running from a scrambled state), to check each load landed as intended,
// to check each unload's stream against the state it unloads, and to end a capture
// window once the control FSM is idle again. No flop is set through them.
// The sensing wrapper's configuration flops must not change during a capture window:
// only an APB write changes them, so a change means the CPU interfered.
//
// Plusargs: +TEST=<pin> +SE=<pin> (18, 19), +NCODES=<n> (16) +NCAL=<n> (6),
//           +CAPMAX=<capture clocks before giving up> (2000)
module tb_adc_scan;
  localparam PERIOD = 100;

  wire vpwr = 1'b1, vgnd = 1'b0;
  reg  [43:0] gin;
  reg         nrst, porb;
  wire [43:0] gout, goeb, ginp_dis, gib, gvtrip, gslow, ghold, gaen, gasel, gapol, gdm2, gdm1, gdm0;
  wire [43:0] analog_io, analog_noesd_io;
  assign analog_io[15] = 1'b1;         // the ADC's reference, on whichever of pad 15's
  assign analog_noesd_io[15] = 1'b1;   // two pins config.tcl chose (see tb_scan_gl.v)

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

`include "adc_scan_map.vh"

  integer test_pin, se_pin, fails, ncodes, ncal, capmax;
  reg clk;
  always @* begin : clocks
    integer k;
    for (k = 0; k < 44; k = k + 1) if (CLKPINS[k]) gin[k] = clk;
  end
  always #(PERIOD/2) clk = ~clk;
  task cycles(input integer c); begin repeat (c) #PERIOD; end endtask

  // ---- the chains' state as the probes show it, and the state to load -------------
  reg cur  [0:NCH-1][0:LMAX-1];
  reg want [0:NCH-1][0:LMAX-1];
  reg snap [0:NCH-1][0:LMAX-1];   // after the scan entry's reset
  reg so_bit [0:NCH-1][0:3*LMAX];
  // Alignment, measured once (task align). A chain that mixes clock edges (chain_ACCEL:
  // its falling-edge flops first) shifts its head half a cycle ahead of its tail, so each
  // chain has two offsets, one for positions below brk and one from brk on:
  //   load:   the bit fed at shift t lands at position LS-1-t-off (offA below brkA, offB from it)
  //   unload: stream sample u (u = 0 before the first shift edge) shows position k at
  //           u = len-1-k+uoff (uoffA below brkU, uoffB from it)
  integer offA [0:NCH-1], offB [0:NCH-1], brkA [0:NCH-1];
  integer uoffA [0:NCH-1], uoffB [0:NCH-1], brkU [0:NCH-1];
  integer i, k, t, LS;
  // the alignment pattern: defined beyond each chain's end too (a load with offset d
  // leaves the last flops holding bits fed for positions len..len+d-1)
  reg [15:0] pat [0:NCH-1][0:LMAX+15];
  reg aligning;

  task probe; begin
    for (k = 0; k < len[0]; k = k + 1) cur[0][k] = q0[k];
    for (k = 0; k < len[1]; k = k + 1) cur[1][k] = q1[k];
    if (NCH > 2) for (k = 0; k < len[2]; k = k + 1) cur[2][k] = q2[k];
    if (NCH > 3) for (k = 0; k < len[3]; k = k + 1) cur[3][k] = q3[k];
  end endtask

  // the bit to feed chain c at shift t: the position it lands on, by the two offsets
  function feed(input integer c, input integer tt); integer pa, pb; begin
    // align found position k holding the bit fed for k+d: the bit fed at shift t lands
    // on LS-1-t-d
    pa = LS - 1 - tt - offA[c];
    pb = LS - 1 - tt - offB[c];
    if (pa >= 0 && pa < brkA[c] && pa < len[c]) feed = want[c][pa];
    else if (pb >= brkA[c] && pb >= 0 && pb < len[c]) feed = want[c][pb];
    else feed = 1'b0;
  end endfunction

  // shift LS cycles with SE high, recording the scan-outs: sample 0 before the first
  // shift edge (the chain's last flop), sample t+1 after shift t. SE changes only in the
  // quiet part of a cycle, after its falling edge and before the next rising edge, so that
  // no edge with SE low falls inside the shift: chain_ACCEL's falling-edge flops shift on
  // the falling edges, and must not capture on the one after the last rising edge.
  // Inputs change 20 ns after the rising edge, outputs are sampled 10 ns before the next.
  // SE stays high at the end: a load followed by another (or by the unload) has no
  // capture edge in between; task capture lowers it, in the quiet part of the cycle.
  task shift_load; begin
    // (every caller is in the quiet part of a cycle: scan_entry and capture end there)
    if (gin[se_pin] !== 1'b1) begin
      gin[se_pin] = 1'b1;
      #5;
    end
    for (i = 0; i < NCH; i = i + 1) so_bit[i][0] = gout[so_pin[i]];
    for (t = 0; t < LS; t = t + 1) begin
      @(posedge clk); #20;
      for (i = 0; i < NCH; i = i + 1) gin[si_pin[i]] = aligning ? pat[i][LS - 1 - t][0] : feed(i, t);
      #(PERIOD - 30);
      for (i = 0; i < NCH; i = i + 1) so_bit[i][t + 1] = gout[so_pin[i]];
    end
    #5;
    for (i = 0; i < NCH; i = i + 1) gin[si_pin[i]] = 1'b0;
  end endtask

  // the load landed as intended (every flop of every chain)?
  function landed(input dummy); integer c, kk; begin
    landed = 1;
    for (c = 0; c < NCH; c = c + 1)
      for (kk = 0; kk < len[c]; kk = kk + 1)
        if (cur[c][kk] !== want[c][kk]) landed = 0;
  end endfunction

  // ---- scan entry, as on silicon ------------------------------------------------
  task scan_entry; begin
    gin[se_pin] = 1'b0; gin[test_pin] = 1'b1;
    for (i = 0; i < NCH; i = i + 1) gin[si_pin[i]] = 1'b0;
    nrst = 1'b0; cycles(20);
    nrst = 1'b1; cycles(100);   // the 64-clock reset hold, then the mode capture
    @(negedge clk); #20;        // end in the quiet part of a cycle
    probe;
    for (i = 0; i < NCH; i = i + 1) for (k = 0; k < len[i]; k = k + 1) snap[i][k] = cur[i][k];
  end endtask

  // the CPU's chains back to their state after reset, chain_ACCEL as it is now
  task want_from_now; begin
    probe;
    for (i = 0; i < NCH; i = i + 1)
      for (k = 0; k < len[i]; k = k + 1) want[i][k] = (i == ACC) ? cur[i][k] : snap[i][k];
  end endtask

  // ---- alignment, found once: load a pseudo-random pattern and see where it lands;
  // unload it and see how the stream lines up with it -----------------------------
  // m(c, mode, d, k): does position k of chain c line up with offset d?
  //   mode 0 (load):   the probed flop equals the pattern bit fed for position k+d
  //   mode 1 (unload): stream sample len-1-k+d equals what the flop held (snap)
  function m(input integer c, input integer mode, input integer d, input integer kk); integer u; begin
    if (mode == 0) m = (kk + d >= 0 && kk + d < LS) ? (cur[c][kk] === pat[c][kk + d][0]) : 1'b0;
    else begin
      u = len[c] - 1 - kk + d;
      m = (u >= 0 && u <= LS) ? (so_bit[c][u] === snap[c][kk]) : 1'b0;
    end
  end endfunction
  // fit chain c with two offsets: positions [0, brk) on dA, [brk, len) on dB
  integer fit_ok, fit_a, fit_b, fit_brk;
  task fit(input integer c, input integer mode); integer da, db, pre, suf, kk; begin
    fit_ok = 0;
    for (da = -4; da <= 4 && !fit_ok; da = da + 1) begin
      pre = 0; while (pre < len[c] && m(c, mode, da, pre)) pre = pre + 1;   // longest prefix on da
      for (db = -4; db <= 4 && !fit_ok; db = db + 1) begin
        suf = len[c]; while (suf > 0 && m(c, mode, db, suf - 1)) suf = suf - 1;   // longest suffix on db
        if (suf <= pre) begin fit_ok = 1; fit_a = da; fit_b = db; fit_brk = (da == db) ? len[c] : suf; end
      end
    end
  end endtask

  task align; integer c; reg [15:0] lf; begin
    LS = LMAX + 4;
    lf = 16'hACE1;
    for (c = 0; c < NCH; c = c + 1) begin
      offA[c] = 0; offB[c] = 0; brkA[c] = len[c];
      for (k = 0; k < LS; k = k + 1) begin
        lf = {lf[14:0], lf[15] ^ lf[13] ^ lf[12] ^ lf[10]};
        pat[c][k] = lf;
        if (k < len[c]) want[c][k] = lf[0];
      end
    end
    // fed as pat[c][LS-1-t]: position k holds the pattern bit of position k+d
    aligning = 1;
    shift_load;
    aligning = 0;
    probe;
    for (c = 0; c < NCH; c = c + 1) begin
      fit(c, 0);
      if (!fit_ok) begin
        fails = fails + 1;
        $display("ADC_SCAN: FAIL, chain %0d: a loaded pattern lands nowhere recognisable", c);
      end else begin offA[c] = fit_a; offB[c] = fit_b; brkA[c] = fit_brk; end
    end
    // the same pattern again, aligned: it must land exactly, and the stream that comes
    // out must be what the first load left
    for (c = 0; c < NCH; c = c + 1) for (k = 0; k < len[c]; k = k + 1) snap[c][k] = cur[c][k];
    shift_load;
    probe;
    if (!landed(0)) begin
      fails = fails + 1;
      $display("ADC_SCAN: FAIL, an aligned load does not land as intended");
    end
    for (c = 0; c < NCH; c = c + 1) begin
      fit(c, 1);
      if (!fit_ok) begin
        fails = fails + 1;
        $display("ADC_SCAN: FAIL, chain %0d: the scan-out stream does not show the state that was unloaded", c);
        $write("ADC_SCAN:   stream u=0..15:");
        for (k = 0; k < 16; k = k + 1) $write(" %b", so_bit[c][k]);
        $write("\nADC_SCAN:   flops len-1-u:  ");
        for (k = 0; k < 16; k = k + 1) $write(" %b", snap[c][len[c] - 1 - k]);
        $write("\nADC_SCAN:   flops len-1-u (now):");
        for (k = 0; k < 16; k = k + 1) $write(" %b", cur[c][len[c] - 1 - k]);
        $display("");
        uoffA[c] = 0; uoffB[c] = 0; brkU[c] = len[c];
      end else begin uoffA[c] = fit_a; uoffB[c] = fit_b; brkU[c] = fit_brk; end
      $display("ADC_SCAN: alignment, chain %0d (%0d bits): load offsets %0d/%0d from position %0d, unload offsets %0d/%0d from position %0d",
               c, len[c], offA[c], offB[c], brkA[c], uoffA[c], uoffB[c], brkU[c]);
    end
  end endtask

  // chain_ACCEL's bit at position p, as the last unload's stream showed it
  function so_acc(input integer p);
    so_acc = so_bit[ACC][len[ACC] - 1 - p + ((p < brkU[ACC]) ? uoffA[ACC] : uoffB[ACC])];
  endfunction

  // ---- the comparator mock --------------------------------------------------------
  reg [7:0] code;
  reg [4:0] trim_target;
  reg       calmode;
  wire [7:0] afe_ctlp  = `ADC_AFE .ctlp;
  wire [4:0] afe_trima = `ADC_AFE .trima;
  wire mock = calmode ? (afe_trima <= trim_target) : (code >= afe_ctlp);
  initial begin
    force `ADC_COMP  = mock;
    force `ADC_COMPN = ~mock;
  end

  // the wrapper's configuration flops, as one vector (they must not change in a capture)
  function [31:0] config_now(input dummy); integer b; begin
    config_now = 0;
    config_now[0] = q_acc(P_CAL);
    config_now[1] = q_acc(P_POLL_EN);
    for (b = 0; b < P_CLKDIV_W; b = b + 1) config_now[8 + b]  = q_acc(P_CLKDIV[b]);
    for (b = 0; b < P_SDIV_W; b = b + 1)   config_now[16 + b] = q_acc(P_SDIV[b]);
    for (b = 0; b < P_IRQEN_W; b = b + 1)  config_now[24 + b] = q_acc(P_IRQEN[b]);
  end endfunction
  function q_acc(input integer p);
    q_acc = (ACC == 0) ? q0[p] : (ACC == 1) ? q1[p] : (ACC == 2) ? q2[p] : q3[p];
  endfunction
  function [7:0] bus_acc(input integer which); integer b; begin   // 0 FIFO count, 1 ctrl state, 2 SAR state
    bus_acc = 0;
    case (which)
      0: for (b = 0; b < P_FIFOCOUNT_W; b = b + 1) bus_acc[b] = q_acc(P_FIFOCOUNT[b]);
      1: for (b = 0; b < P_CTRLSTATE_W; b = b + 1) bus_acc[b] = q_acc(P_CTRLSTATE[b]);
      2: for (b = 0; b < P_SARSTATE_W; b = b + 1)  bus_acc[b] = q_acc(P_SARSTATE[b]);
    endcase
  end endfunction

  // capture: SE low, clocks until the FIFO count has moved and the control FSM is idle
  // with no conversion in flight (sarlogic back in sWait), at most capmax; returns the
  // number of capture clocks
  integer ncap;
  reg [31:0] cfg0;
  reg [7:0] count0;
  task capture; begin
    // SE low now: shift_load returns 95 ns into a cycle, after its falling edge and before
    // the next rising edge, so every edge from here on is a capture edge
    gin[se_pin] = 1'b0;
    cfg0 = config_now(0);
    count0 = bus_acc(0);
    ncap = 0;
    while (ncap < capmax && !(bus_acc(0) !== count0 && bus_acc(1) === 8'd0 && bus_acc(2) === 8'd1)) begin
      @(posedge clk); ncap = ncap + 1;
    end
    repeat (4) @(posedge clk);
    @(negedge clk); #20;        // end in the quiet part of a cycle, after the falling edge
    if (config_now(0) !== cfg0) begin
      fails = fails + 1;
      $display("ADC_SCAN: FAIL, the sensing wrapper's configuration changed during a capture window (%h -> %h): something wrote it", cfg0, config_now(0));
    end
  end endtask

  // load chain_ACCEL as it is with the trigger set (and cal as given), the CPU's chains
  // as after reset; the load must land
  task trigger(input cal); begin
    want_from_now;
    want[ACC][P_MANUAL_TRIG] = 1'b1;
    want[ACC][P_POLL_EN]     = 1'b0;
    want[ACC][P_CAL]         = cal;
    shift_load;
    probe;
    if (!landed(0)) begin
      fails = fails + 1;
      $display("ADC_SCAN: FAIL, a trigger load did not land as intended");
    end
  end endtask

  // unload: shift the present state out (and back in: the load writes it again)
  task unload; begin
    want_from_now;
    for (i = 0; i < NCH; i = i + 1) for (k = 0; k < len[i]; k = k + 1) want[i][k] = cur[i][k];
    shift_load;
    for (k = 0; k < len[ACC]; k = k + 1)
      if (so_acc(k) !== cur[ACC][k]) begin
        fails = fails + 1;
        $display("ADC_SCAN: FAIL, chain_ACCEL's scan-out at position %0d is %b, the flop held %b", k, so_acc(k), cur[ACC][k]);
        k = len[ACC];
      end
  end endtask

  reg [7:0] codes [0:15];
  reg [7:0] got;
  integer c, e, b, cal_targets [0:15], nbad;
  initial begin
    codes[0] = 8'h00; codes[1] = 8'hFF;
    codes[2] = "H"; codes[3] = "e"; codes[4] = "l"; codes[5] = "l"; codes[6] = "o"; codes[7] = " ";
    codes[8] = "w"; codes[9] = "o"; codes[10] = "r"; codes[11] = "l"; codes[12] = "d"; codes[13] = "!";
    codes[14] = 8'h00; codes[15] = 8'hFF;
    cal_targets[0] = 0; cal_targets[1] = 31; cal_targets[2] = 5'h15; cal_targets[3] = 5'h0A;
    cal_targets[4] = 5'h10; cal_targets[5] = 5'h0F; cal_targets[6] = 1; cal_targets[7] = 30;
    gin = 44'b0; nrst = 1'b0; porb = 1'b0; clk = 1'b0; fails = 0; code = 0; trim_target = 0; calmode = 0;
    aligning = 0;
    if (!$value$plusargs("TEST=%d", test_pin)) test_pin = 18;
    if (!$value$plusargs("SE=%d", se_pin)) se_pin = 19;
    if (!$value$plusargs("NCODES=%d", ncodes)) ncodes = 16;
    if (!$value$plusargs("NCAL=%d", ncal)) ncal = 6;
    if (!$value$plusargs("CAPMAX=%d", capmax)) capmax = 2000;
    #5 porb = 1'b1;

    // ---- conversions --------------------------------------------------------------
    // 1. Enter scan mode 
    scan_entry;
    // 2. Alignment. Shift LFSR. This measures which shift cycle feeds which chain 
    //    and is required due to mixed-edge chain chain_ACCEL. It finds the relationship between
    //    a scan-out sample index and a flop position.
    align;
    // 3. The alignment loads changed everything: start again from reset. The bench keeps
    //    the state after this reset as the CPU chains' snapshot (see 5).
    scan_entry;
    for (c = 0; c < ncodes; c = c + 1) begin
      // 4. The code to convert - mocked comparator outputs.
      code = codes[c];
      // 5. Trigger one conversion, through the scan pins only. A load shifts a whole
      //    state into all four chains (SE shifts them together):
      //    - chain_ACCEL as it is now (FIFO, pointers, ADC state, everything), with only
      //      three bits changed: manual_trig = 1, which is what an APB write to
      //      adc_trigger does; poll_enable = 0, so that the RTC timer starts no
      //      conversion of its own; cal = 0;
      //    - the CPU's chains back to their snapshot from 3, so that the CPU restarts
      //      from reset in each capture window instead of from a scrambled state.
      //    The load is then checked to have landed, bit for bit.
      trigger(1'b0);
      // 6. Capture clocks (SE low): the chip runs. The control FSM sees the trigger,
      //    enables the ADC and waits for valid; sarlogic converts against the mock; the
      //    result goes through the valid synchroniser into the FIFO. This stops once the
      //    FIFO count has moved, the FSM is idle and sarlogic is back in sWait (24
      //    clocks here). It then checks that the sensing wrapper's configuration did not
      //    change, which would mean the CPU wrote it.
      capture;
      $display("ADC_SCAN: conversion %0d, code %02h: %0d capture clocks, FIFO count %0d, result_q %02h",
               c, code, ncap, bus_acc(0), result_q_now(0));
      if (ncap >= capmax) begin
        fails = fails + 1;
        $display("ADC_SCAN: FAIL, conversion %0d did not finish in %0d capture clocks", c, capmax);
      end
    end
    // 7. Unload: shift the whole present state out. chain_ACCEL leaves through its
    //    scan-out pad, gpio_out[0], one bit per shift. The bench records that stream
    //    and checks it bit for bit against what the flops held. The same state is
    //    shifted back in behind it, so the unload changes nothing. Below, the FIFO's
    //    contents are decoded from this stream (what a tester would see), not from
    //    the probes.
    unload;
    nbad = 0;
    $write("ADC_SCAN: FIFO from the scan-out stream:");
    for (e = 0; e < ncodes; e = e + 1) begin
      // 8. At this point the FIFO holds all sixteen results. A new state is loaded for every
      //    conversion (5), but it is chain_ACCEL's own present state with three control
      //    bits changed, so the FIFO's entries and pointers are carried through each
      //    load unchanged. The FIFO fills up one entry per conversion (its count goes
      //    1, 2, ... 16 in the messages above). Sixteen codes is exactly its depth.
      //    Entry e, bit b sits at chain position P_FIFO[8*e + b] (from
      //    adc_scan_map.vh); so_acc() picks that bit out of the unload's stream.
      for (b = 0; b < 8; b = b + 1) got[b] = so_acc(P_FIFO[8 * e + b]);
      $write(" %02h", got);
      if (got !== codes[e]) nbad = nbad + 1;
    end
    $display("");
    if (nbad) begin
      fails = fails + 1;
      $display("ADC_SCAN: conversions: FAIL, %0d of %0d FIFO entries differ from the codes", nbad, ncodes);
    end else
      $display("ADC_SCAN: conversions: PASS, the FIFO holds the %0d codes in order", ncodes);

    // ---- calibrations -------------------------------------------------------------
    scan_entry;
    calmode = 1;
    for (c = 0; c < ncal; c = c + 1) begin
      trim_target = cal_targets[c];
      trigger(1'b1);
      capture;
      unload;
      for (b = 0; b < 5; b = b + 1) got[b] = so_acc(P_TRIM[b]);
      got[7:5] = 0;
      if (got[4:0] !== trim_target) begin
        fails = fails + 1;
        $display("ADC_SCAN: calibration %0d, target %02h: FAIL, trim_val %02h from the scan-out (%0d capture clocks)", c, trim_target, got, ncap);
      end else
        $display("ADC_SCAN: calibration %0d, target %02h: PASS, trim_val %02h from the scan-out (%0d capture clocks)", c, trim_target, got, ncap);
    end

    if (fails == 0) $display("ADC_SCAN: PASS");
    else            $display("ADC_SCAN: FAIL (%0d)", fails);
    $finish;
  end

  initial begin
    #(PERIOD * 400000);
    $display("ADC_SCAN: FAIL (watchdog: 400,000 clocks)");
    $finish;
  end

  function [7:0] result_q_now(input dummy); integer bb; begin
    result_q_now = 0;
    for (bb = 0; bb < P_RESQ_W; bb = bb + 1) result_q_now[bb] = q_acc(P_RESQ[bb]);
  end endfunction
endmodule
