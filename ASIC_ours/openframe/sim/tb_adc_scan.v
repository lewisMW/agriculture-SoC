`timescale 1ns/1ps
// tb_adc_scan.v -- the ADC converting and calibrating through scan, on the routed gate
// netlist of openframe_project_wrapper (../signoff/run_adc_scan_test.sh runs it).
//
// Scan mode is entered as on silicon (TEST high through a reset), as in tb_scan_gl.v.
// Everything the bench does to the chip after that goes through the scan pins: a load
// shifts a whole new state into the four chains, and capture clocks (SE low) let the
// logic run. Each ADC macro (sar_macro or sar_macro_hv; the comparator's latch is
// inside it) is mocked at its output: the net on its latch_out pin (comp) is forced.
// During a conversion comp = (code >= ctlp), the comparator of a SAR facing an input
// equal to that code; during a calibration comp = (sarlogic's trim <= trim target), so
// that the vote keeps a trim bit while the trial value is not above the target.
// sarlogic's trim is read on the macro's trimb pin: sar_adc crosses the trims at the
// macro (the core's trim sense), so the macro's trimb is sarlogic's trima.
//
// Conversions: one trigger per code, through the sensing wrapper's own control path:
// each load sets the wrapper's one-shot manual_trig flop (what an APB write to
// adc_trigger does), clears poll_enable (no RTC-timed sample in between) and sets every
// converter's enable (adc_inst_en: a second peripheral resets it to 0); the
// control FSM enables the ADC, waits for valid and pushes the result into the 16-entry
// FIFO. The codes are 00 FF, "Hello world!" in UTF-8, 00 FF: sixteen, the FIFO's depth.
// Each converter gets its OWN code: converter a converts the code XOR LANE_X[a] (00, 5A,
// A5, FF), so that no two lanes of an entry hold the same value and a lane taken from
// the wrong converter, or two converters' comparators crossed, shows (with one code
// for all four, converters in lock step give equal lanes whatever is crossed).
// After the last, one unload: the FIFO's sixteen entries, read from the scan-out
// stream of chain_ACCEL, must be those codes in order, each lane its converter's.
// Calibrations: after a new scan entry, one trigger per target with the wrapper's
// cal flop set; trim_val, read from the scan-out stream, must equal the target, which
// is also different for each converter (the target XOR TRIM_X[a]: 00, 05, 0A, 1F).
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
// References and the macros' other pins: the references are driven on the pads the map names
// (every converter's, from the build's record: pad 15, and pad 14 for a second peripheral built
// on its own reference) and checked by name before the first clock; a macro with a zero or a lift
// (samplep/samplez, lift) has those pins and sample held while the chains shift, because what
// passes through the flops then is no sampling the logic ordered and the model would flag it;
// they are let go before the first capture edge, and everything the model sees in a capture
// window is the logic's own (run_adc_scan_test.sh fails on any "sar_macro_model: ERROR").
// Plusargs: +TEST=<pin> +SE=<pin> (18, 19), +NCODES=<n> (16) +NCAL=<n> (6), +ADC_SCAN_NO_VREF=<pad>,
//           +CAPMAX=<capture clocks before giving up> (2000)
module tb_adc_scan;
  localparam PERIOD = 100;

  wire vpwr = 1'b1, vgnd = 1'b0;
  reg  [43:0] gin;
  reg         nrst, porb;
  wire [43:0] gout, goeb, ginp_dis, gib, gvtrip, gslow, ghold, gaen, gasel, gapol, gdm2, gdm1, gdm0;
  wire [43:0] analog_io, analog_noesd_io;
  // The references: both pins of every pad that carries one, as the frame model drives
  // them (config.tcl chooses which pin the chip uses). Which pads: the map's ADC_VREF_PADS,
  // from the build's own record of each converter's reference (adc_scan_map.py: pad 15
  // for the first sensing peripheral, pad 14 for a second one built on a reference of its
  // own); a map without it (an older map script): pad 15. +ADC_SCAN_NO_VREF=<pad> leaves
  // that pad undriven: the negative control (the run must FAIL, naming the converters on
  // it). Set at time 0, before the first clock.
  reg [43:0] vref_drive;
  genvar gv;
  generate for (gv = 0; gv < 44; gv = gv + 1) begin : g_vref
    assign analog_io[gv]       = vref_drive[gv] ? 1'b1 : 1'bz;
    assign analog_noesd_io[gv] = vref_drive[gv] ? 1'b1 : 1'bz;
  end endgenerate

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
`ifndef ADC_SCAN_MAP_V2
  localparam [43:0] ADC_VREF_PADS = 44'h8000;      // pad 15 alone (an older map: no record of the references)
`endif
  integer novref, nvbad;
  initial begin
    vref_drive = ADC_VREF_PADS;
    if ($value$plusargs("ADC_SCAN_NO_VREF=%d", novref)) vref_drive[novref] = 1'b0;
    else novref = -1;
  end
  // the macros' pins that the chains' shifting would drive through illegal patterns (the
  // map's adc_pin_hold / adc_pin_release): held from the moment SE rises until it falls
  reg pins_held = 1'b0;
  task hold_pins; begin
`ifdef ADC_SCAN_MAP_V2
    if (!pins_held) adc_pin_hold;
`endif
    pins_held = 1'b1;
  end endtask
  task release_pins; begin
`ifdef ADC_SCAN_MAP_V2
    if (pins_held) adc_pin_release;
`endif
    pins_held = 1'b0;
  end endtask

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
      hold_pins;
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
    // (held pins stay held through the reset: the next release is at the first capture, after a
    // trigger load has given the lift flops their legal value)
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
  // One per ADC instance (NADC of them, adc_scan_map.vh), each on its own macro's
  // control pins: an instance whose bit of calmask is set is calibrating (it keeps a trim
  // bit while sarlogic's trim <= trim_target), the others convert `code`. sarlogic's
  // trim is on the macro's trimb pin (the trims are crossed at the macro).
  reg [7:0] code;
  reg [4:0] trim_target;
  reg [3:0] calmask;
  // each converter's own code and trim target (header)
  localparam [31:0] LANE_X = 32'hFFA55A00;          // converter a: bits 8a+7:8a
  localparam [19:0] TRIM_X = 20'b11111_01010_00101_00000; // converter a: bits 5a+4:5a
  wire [7:0] code_0 = code ^ LANE_X[7:0],   code_1 = code ^ LANE_X[15:8];
  wire [7:0] code_2 = code ^ LANE_X[23:16], code_3 = code ^ LANE_X[31:24];
  wire [4:0] tt_0 = trim_target ^ TRIM_X[4:0],   tt_1 = trim_target ^ TRIM_X[9:5];
  wire [4:0] tt_2 = trim_target ^ TRIM_X[14:10], tt_3 = trim_target ^ TRIM_X[19:15];
  function [7:0] code_of(input [7:0] cd, input integer inst); code_of = cd ^ LANE_X[8*inst +: 8]; endfunction
  function [4:0] tt_of(input [4:0] tg, input integer inst);   tt_of = tg ^ TRIM_X[5*inst +: 5]; endfunction
  wire [7:0] afe_ctlp_0 = `ADC_AFE_0 .ctlp;  wire [4:0] afe_trim_0 = `ADC_AFE_0 .trimb;
  wire [7:0] afe_ctlp_1 = `ADC_AFE_1 .ctlp;  wire [4:0] afe_trim_1 = `ADC_AFE_1 .trimb;
  wire [7:0] afe_ctlp_2 = `ADC_AFE_2 .ctlp;  wire [4:0] afe_trim_2 = `ADC_AFE_2 .trimb;
  wire [7:0] afe_ctlp_3 = `ADC_AFE_3 .ctlp;  wire [4:0] afe_trim_3 = `ADC_AFE_3 .trimb;
  wire mock_0 = calmask[0] ? (afe_trim_0 <= tt_0) : (code_0 >= afe_ctlp_0);
  wire mock_1 = calmask[1] ? (afe_trim_1 <= tt_1) : (code_1 >= afe_ctlp_1);
  wire mock_2 = calmask[2] ? (afe_trim_2 <= tt_2) : (code_2 >= afe_ctlp_2);
  wire mock_3 = calmask[3] ? (afe_trim_3 <= tt_3) : (code_3 >= afe_ctlp_3);
  initial begin
    force `ADC_COMP_0 = mock_0;
    if (NADC > 1) force `ADC_COMP_1 = mock_1;
    if (NADC > 2) force `ADC_COMP_2 = mock_2;
    if (NADC > 3) force `ADC_COMP_3 = mock_3;
  end

  // the wrapper's configuration flops, as one vector (they must not change in a capture)
  function [31:0] config_now(input dummy); integer b; begin
    config_now = 0;
    for (b = 0; b < NADC; b = b + 1) config_now[b] = q_acc(P_CAL[b]);
    config_now[4] = q_acc(P_POLL_EN);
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
  // with no conversion in flight (every instance's sarlogic back in sWait: with several
  // instances one may still be calibrating when the others are done, and the FSM's held
  // enable restarts all of them together once they meet in sWait), at most capmax;
  // returns the number of capture clocks
  integer ncap;
  integer ci;
  reg dbg;
  // every instance's sarlogic in sWait (state 1)
  function all_wait(input dummy); integer ii; begin
    all_wait = 1'b1;
    for (ii = 0; ii < NADC; ii = ii + 1)
      if ({q_acc(P_STATE_ALL[3 * ii + 2]), q_acc(P_STATE_ALL[3 * ii + 1]), q_acc(P_STATE_ALL[3 * ii])} !== 3'd1) all_wait = 1'b0;
  end endfunction
  reg [31:0] cfg0;
  reg [7:0] count0;
  task capture; begin
    // SE low now: shift_load returns 95 ns into a cycle, after its falling edge and before
    // the next rising edge, so every edge from here on is a capture edge
    gin[se_pin] = 1'b0;
    release_pins;
    cfg0 = config_now(0);
    count0 = bus_acc(0);
    ncap = 0;
    while (ncap < capmax && !(bus_acc(0) !== count0 && bus_acc(1) === 8'd0 && all_wait(0))) begin
      @(posedge clk); ncap = ncap + 1;
      if (dbg) begin   // +DBG: every instance's sarlogic state, the FSM's state and the FIFO count per capture clock
        $write("ADC_DBG: clk %0d ctrl %0d count %0d states", ncap, bus_acc(1), bus_acc(0));
        for (ci = 0; ci < NADC; ci = ci + 1)
          $write(" %0d", {q_acc(P_STATE_ALL[3 * ci + 2]), q_acc(P_STATE_ALL[3 * ci + 1]), q_acc(P_STATE_ALL[3 * ci])});
        $display("");
      end
    end
    repeat (4) @(posedge clk);
    @(negedge clk); #20;        // end in the quiet part of a cycle, after the falling edge
    if (config_now(0) !== cfg0) begin
      fails = fails + 1;
      $display("ADC_SCAN: FAIL, the sensing wrapper's configuration changed during a capture window (%h -> %h): something wrote it", cfg0, config_now(0));
    end
  end endtask

  // load chain_ACCEL as it is with the trigger set (and each instance's cal bit as the
  // mask gives), the CPU's chains as after reset; the load must land
  task trigger(input [3:0] cmask); begin
    want_from_now;
    want[ACC][P_MANUAL_TRIG] = 1'b1;
    want[ACC][P_POLL_EN]     = 1'b0;
    for (ci = 0; ci < NADC; ci = ci + 1) want[ACC][P_CAL[ci]] = cmask[ci];
    // every converter of this peripheral enabled (adc_inst_en): the reset value in the
    // first peripheral, 0 in a second one, whose converters would otherwise sit out
    for (ci = 0; ci < P_INST_EN_W; ci = ci + 1) want[ACC][P_INST_EN[ci]] = 1'b1;
`ifdef ADC_SCAN_MAP_V2
    // the lift flops of the macros with a lift: 0, the lift the logic holds with the register's
    // lift bits at their reset value (the map's P_LIFT; the scan entry's reset does not reach
    // them, so the alignment's random loads leave them anything)
    for (ci = 0; ci < P_LIFT_N; ci = ci + 1) want[ACC][P_LIFT[ci]] = 1'b0;
`endif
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
  integer c, e, b, a, cal_targets [0:15], nbad;
  reg [4:0] trim_before [0:3];
  // instance a's trim / FIFO lane, from the last unload's stream
  function [4:0] trim_so(input integer inst); integer bb; begin
    for (bb = 0; bb < 5; bb = bb + 1) trim_so[bb] = so_acc(P_TRIM_ALL[5 * inst + bb]);
  end endfunction
  function [7:0] lane_so(input integer entry, input integer inst); integer bb; begin
    for (bb = 0; bb < 8; bb = bb + 1) lane_so[bb] = so_acc(P_FIFO[FIFO_W * entry + 8 * inst + bb]);
  end endfunction
  initial begin
    codes[0] = 8'h00; codes[1] = 8'hFF;
    codes[2] = "H"; codes[3] = "e"; codes[4] = "l"; codes[5] = "l"; codes[6] = "o"; codes[7] = " ";
    codes[8] = "w"; codes[9] = "o"; codes[10] = "r"; codes[11] = "l"; codes[12] = "d"; codes[13] = "!";
    codes[14] = 8'h00; codes[15] = 8'hFF;
    cal_targets[0] = 0; cal_targets[1] = 31; cal_targets[2] = 5'h15; cal_targets[3] = 5'h0A;
    cal_targets[4] = 5'h10; cal_targets[5] = 5'h0F; cal_targets[6] = 1; cal_targets[7] = 30;
    gin = 44'b0; nrst = 1'b0; porb = 1'b0; clk = 1'b0; fails = 0; code = 0; trim_target = 0; calmask = 4'b0;
    aligning = 0;
    if (!$value$plusargs("TEST=%d", test_pin)) test_pin = 18;
    if (!$value$plusargs("SE=%d", se_pin)) se_pin = 19;
    if (!$value$plusargs("NCODES=%d", ncodes)) ncodes = 16;
    if (!$value$plusargs("NCAL=%d", ncal)) ncal = 6;
    if (!$value$plusargs("CAPMAX=%d", capmax)) capmax = 2000;
    dbg = $test$plusargs("DBG");
    #5 porb = 1'b1;
    // the references, said and checked by name before the first clock edge
    $write("ADC_SCAN: references driven on pads");
    for (i = 0; i < 44; i = i + 1) if (vref_drive[i]) $write(" %0d", i);
    if (novref >= 0) $write(" (pad %0d left undriven: +ADC_SCAN_NO_VREF)", novref);
    $display("");
`ifdef ADC_SCAN_MAP_V2
    #1 adc_vref_check(nvbad);
    if (nvbad) begin
      fails = fails + 1;
      $display("ADC_SCAN: FAIL, %0d converter(s) without a reference (above)", nvbad);
    end
`endif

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
      trigger(4'b0000);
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
      //    Entry e, bit b sits at chain position P_FIFO[FIFO_W*e + b] (from
      //    adc_scan_map.vh); so_acc() picks that bit out of the unload's stream.
      //    With several ADC instances an entry has a lane of 8 bits per instance; each
      //    instance converted its own code (its own mock on its own macro, header), so
      //    lane a must hold code_of(code, a).
      for (a = 0; a < NADC; a = a + 1) begin
        got = lane_so(e, a);
        if (a == 0) $write(" %02h", got); else $write("/%02h", got);
        if (got !== code_of(codes[e], a)) nbad = nbad + 1;
      end
    end
    $display("");
    if (nbad) begin
      fails = fails + 1;
      $display("ADC_SCAN: conversions: FAIL, %0d of %0d FIFO lanes differ from the codes", nbad, ncodes * NADC);
    end else
      $display("ADC_SCAN: conversions: PASS, the FIFO holds the %0d codes in order, in all %0d lanes, each its own converter's", ncodes, NADC);

    // ---- calibrations -------------------------------------------------------------
    scan_entry;
    calmask = 4'b1111;
    for (c = 0; c < ncal; c = c + 1) begin
      trim_target = cal_targets[c];
      trigger(4'b1111);
      capture;
      unload;
      nbad = 0;
      $write("ADC_SCAN: calibration %0d, target %02h: trim_val", c, trim_target);
      for (a = 0; a < NADC; a = a + 1) begin
        $write(" %02h", trim_so(a));
        if (trim_so(a) !== tt_of(trim_target, a)) nbad = nbad + 1;
      end
      if (nbad) begin
        fails = fails + 1;
        $display(" from the scan-out: FAIL, %0d instance(s) off (%0d capture clocks)", nbad, ncap);
      end else
        $display(" from the scan-out: PASS (%0d capture clocks)", ncap);
    end

    // ---- mixed: some instances convert while the others calibrate ----------------
    // (the user's 3rd pass, 6 Dec) One capture in which instances 0 and 1 convert and 2
    // and 3 calibrate, then one the other way round. The barrier must hold the
    // converting pair, valid and result, until the calibrating pair finish (a
    // calibration takes 42 sar_clk, a conversion 10), and every instance must then be
    // back in step. Checked from the unload's stream: the FIFO entry of each capture
    // has the code in the converting lanes and 0 in the calibrating ones (a
    // calibration's result reads 0); each calibrating instance's trim is its target;
    // a converting instance's trim is what it was.
    if (NADC >= 2) begin
      scan_entry;
      for (c = 0; c < 2; c = c + 1) begin
        calmask = (c == 0) ? 4'b1100 : 4'b0011;
        if (NADC == 2) calmask = (c == 0) ? 4'b0010 : 4'b0001;
        code = (c == 0) ? 8'h5A : 8'hC3;
        trim_target = (c == 0) ? 5'h0B : 5'h16;
        unload;
        for (a = 0; a < NADC; a = a + 1) trim_before[a] = trim_so(a);
        trigger(calmask);
        capture;
        unload;
        nbad = 0;
        $write("ADC_SCAN: mixed %0d (calibrating mask %b, code %02h, target %02h): FIFO entry %0d lanes", c, calmask, code, trim_target, c);
        for (a = 0; a < NADC; a = a + 1) begin
          got = lane_so(c, a);
          $write(" %02h", got);
          if (got !== (calmask[a] ? 8'h00 : code_of(code, a))) nbad = nbad + 1;
        end
        $write(", trims");
        for (a = 0; a < NADC; a = a + 1) begin
          $write(" %02h", trim_so(a));
          if (trim_so(a) !== (calmask[a] ? tt_of(trim_target, a) : trim_before[a])) nbad = nbad + 1;
        end
        if (nbad) begin
          fails = fails + 1;
          $display(": FAIL, %0d mismatch(es) (%0d capture clocks)", nbad, ncap);
        end else
          $display(": PASS (%0d capture clocks)", ncap);
      end
    end

`ifdef ADC_SCAN_MAP_V2
    if (ADC_NHOLD) $display("ADC_SCAN: %0d macro(s) with a zero or a lift held while the chains shifted; %0d sampling(s) in progress at a hold given samplep", ADC_NHOLD, nheld);
`endif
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
