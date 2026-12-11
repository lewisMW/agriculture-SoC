// =====================================================================
// of_por_mon.sv -- does the chip come out of reset in its system pin
// configuration, whatever its unresettable flops held? (run_por_mode.sh; the
// wrapper's RTL only: it reaches into the design by name.)
//
// A second top module beside the SoC Labs testbench, which is left as it is.
//
// nanosoc_chip_cfg takes the chip's pin configuration (system, or the ALT,
// BIST and SCAN test configurations) from two shift registers that sample the
// TEST and SE pads and have no reset (sync_tst_sr, sync_alt_sr). They are
// flushed only by clock edges that arrive while its reset input is low. In
// ChipFoundry's frame the pads may pass nothing while the frame's power-on
// reset is active (the frame model's two readings of that are in
// nanosoc_chip_pads_openframe.v; run_por_mode.sh runs this under both), so
// when the reset pad is high and the power-on reset alone starts the chip, the
// first clock edge may arrive with the release of reset. The wrapper therefore
// holds nanosoc_chip_cfg's reset low for a number of clock edges after its own
// reset inputs are released (the length of its nrst_hold, read from the design).
//
// Cases, each ending with the configuration the chip took:
//   power-on    the reset pad high from time zero and the frame's power-on
//               reset released, with each of the eight values on the top three
//               bits of both registers (the bits that decide it), once with
//               the pad clock low at the release and once with it high (the
//               clock's first edge is then the release itself);
//   reset pad   a 50 ns low pulse on the reset pad with the clock running,
//               released at four phases of the clock;
//   FLASH_PROG  the same with a pulse on the programming strap (GPIO 14; GPIO 35
//               with OF_HARDEN_ADC2ND, where 14 is the second reference).
// These pass when the configuration is the system one with both diagnostic
// bits clear, and the reset into nanosoc_chip_cfg stayed low for the hold's
// length in clock edges after the release (one fewer when an edge coincides
// with the release).
//   TEST high   the power-on case with the TEST pad (then the SE pad) still
//   SE high     high at the release and for n clock edges after it, n from 0
//               to past the hold: a pad that floated high while the pads were
//               off and is pulled down by its own 5 kohm pull once they are
//               on. The hold is what gives the pull that time. The chip takes
//               the system configuration when the pad is low from 3 clock
//               edges before the end of the hold (n <= hold - 3); later than
//               that it takes BIST or SCAN (TEST), or sets a diagnostic bit
//               (SE). The cases up to that margin must pass; the ones beyond
//               it are printed to show where the boundary is.
// Prints one line a case (the sweeps: near the boundary only), then
// "[POR] PASSED" or "[POR] FAILED", and ends the run.
// =====================================================================
`timescale 1ns/1ps

module of_por_mon;
`define PM_PADS nanosoc_tb.u_nanosoc_chip_pads
`define PM_OF   nanosoc_tb.u_nanosoc_chip_pads.u_openframe
`define PM_CFG  nanosoc_tb.u_nanosoc_chip_pads.u_openframe.u_nanosoc_chip_cfg
`ifdef OF_HARDEN_ADC2ND
`define PM_FP   pad[35]
`else
`define PM_FP   pad[14]
`endif

  wire clk = nanosoc_tb.CLK;

  // the wrapper's reset inputs together, and the clock edges that reach
  // nanosoc_chip_cfg between their release and the release of its own reset
  wire     raw = `PM_OF.resetb_l & `PM_OF.porb_l & ~`PM_OF.flash_prog;
  integer  held = 0;
  realtime t_rel = 0;
  always @(posedge raw) begin t_rel = $realtime; held = 0; end
  always @(posedge `PM_OF.pad_clk_i)
    if (raw === 1'b1 && `PM_CFG.pad_nrst_i === 1'b0 && $realtime > t_rel) held = held + 1;

  integer hold;                 // the wrapper's hold, in clock edges
  integer n_case = 0, n_cfg = 0, n_cfg_por = 0, n_hold = 0, n_margin = 0;
  integer first_wrong [0:1];    // TEST, SE: the smallest n that gave a wrong configuration

  function [8*4-1:0] mode_name (input [3:0] m);   // {scan, bist, alt, sys}
    case (m)
      4'b0001: mode_name = "SYS ";
      4'b0010: mode_name = "ALT ";
      4'b0100: mode_name = "BIST";
      4'b1000: mode_name = "SCAN";
      default: mode_name = "??? ";
    endcase
  endfunction

  // wait for the chip's internal reset to end, then read what it took
  reg [3:0] m;
  reg [1:0] d;
  reg       ok_cfg;
  task settle_and_read;
    integer t;
    begin
      t = 0;
      while (`PM_CFG.soc_nreset !== 1'b1 && t < hold + 40) begin @(posedge clk); t = t + 1; end
      #1;
      m  = {`PM_CFG.cfg_scan, `PM_CFG.cfg_bist, `PM_CFG.cfg_alt, `PM_CFG.cfg_sys};
      d  = {`PM_CFG.diag_ctrl, `PM_CFG.diag_mode};
      ok_cfg = (`PM_CFG.soc_nreset === 1'b1) && (m === 4'b0001) && (d === 2'b00);
    end
  endtask

  task judge (input [8*10-1:0] what, input [2:0] v, input integer phase, input is_por);
    reg ok_hold;
    begin
      settle_and_read;
      ok_hold = (held == hold || held == hold - 1);
      n_case = n_case + 1;
      if (!ok_cfg)  begin n_cfg = n_cfg + 1; if (is_por) n_cfg_por = n_cfg_por + 1; end
      if (!ok_hold) n_hold = n_hold + 1;
      $display("[POR] %0s  registers %b_00000  phase %0d: configuration %0s, diag %b%0s; reset held for %0d clock edges%0s",
               what, v, phase, mode_name(m), d, ok_cfg ? "" : " WRONG", held, ok_hold ? "" : " SHORT");
    end
  endtask

  // what the two registers hold when the chip's reset inputs are released
  task load (input [7:0] v);
    begin
      $deposit(`PM_CFG.sync_tst_sr, v);
      $deposit(`PM_CFG.sync_alt_sr, v);
    end
  endtask

  // TEST (se = 0) or SE (se = 1) high at the release of the power-on reset
  // and until n clock edges after it; both registers start full of ones
  task pad_high (input se, input integer n);
    begin
      force `PM_PADS.porb = 1'b0;
      if (se) force `PM_PADS.of_se = 1'b1; else force `PM_PADS.of_test = 1'b1;
      #45 load(8'hFF);
      @(negedge clk);
      #3 force `PM_PADS.porb = 1'b1;
      repeat (n) @(posedge clk);
      #2 if (se) force `PM_PADS.of_se = 1'b0; else force `PM_PADS.of_test = 1'b0;
      settle_and_read;
      if (n <= hold - 3 && !ok_cfg) n_margin = n_margin + 1;
      if (!ok_cfg && first_wrong[se] < 0) first_wrong[se] = n;
      if (n >= hold - 5 || !ok_cfg)
        $display("[POR] %0s high for %0d clock edges after the release: configuration %0s, diag %b%0s",
                 se ? "SE  " : "TEST", n, mode_name(m), d,
                 ok_cfg ? "" : (n <= hold - 3) ? " WRONG" : " (beyond the margin)");
      repeat (4) @(posedge clk);
    end
  endtask

  integer v, ph, n, se;
  initial begin
    hold = $bits(`PM_OF.nrst_hold);
    first_wrong[0] = -1; first_wrong[1] = -1;
`ifdef OF_PADS_READ_IN_POR
    $display("[POR] frame model: the pads' inputs pass during the power-on reset (the PDK model's reading); hold %0d clock edges", hold);
`else
    $display("[POR] frame model: the pads pass nothing during the power-on reset (the user guide's reading); hold %0d clock edges", hold);
`endif
    // the reset pad: high from time zero (the board's pull-up, nobody at the button)
    force `PM_PADS.of_resetb = 1'b1;

    // power-on: the frame's power-on reset, and with it the pads, off then on
    for (ph = 0; ph < 2; ph = ph + 1)
      for (v = 0; v < 8; v = v + 1) begin
        force `PM_PADS.porb = 1'b0;
        #45 load({v[2:0], 5'b00000});
        if (ph == 0) @(negedge clk); else @(posedge clk);
        #3 force `PM_PADS.porb = 1'b1;
        judge("power-on  ", v[2:0], ph, 1'b1);
        repeat (4) @(posedge clk);
      end

    // the reset pad pulsed low with the clock running
    for (ph = 0; ph < 4; ph = ph + 1) begin
      @(posedge clk); #(3 + 5 * ph);
      force `PM_PADS.of_resetb = 1'b0;
      #1 load(8'b111_00000);
      #49 force `PM_PADS.of_resetb = 1'b1;
      judge("reset pad ", 3'b111, ph, 1'b0);
      repeat (4) @(posedge clk);
    end

    // the programming strap pulsed high with the clock running
    for (ph = 0; ph < 4; ph = ph + 1) begin
      @(posedge clk); #(3 + 5 * ph);
      force `PM_PADS.`PM_FP = 1'b1;
      #1 load(8'b111_00000);
      #49 release `PM_PADS.`PM_FP;
      judge("FLASH_PROG", 3'b111, ph, 1'b0);
      repeat (4) @(posedge clk);
    end

    // TEST, then SE, still high for n clock edges after the power-on reset
    for (se = 0; se < 2; se = se + 1) begin
      for (n = 0; n <= hold + 4; n = n + 1) pad_high(se[0], n);
      release `PM_PADS.of_test;
      release `PM_PADS.of_se;
    end

    $display("[POR] wrong configuration: %0d of the 16 power-on cases, %0d of all %0d; reset not held for %0d clock edges: %0d of %0d",
             n_cfg_por, n_cfg, n_case, hold, n_hold, n_case);
    $display("[POR] a pad still high after the release: system configuration while TEST is low from %0d clock edges after it, SE from %0d (hold %0d); %0d cases within hold - 3 wrong",
             first_wrong[0] - 1, first_wrong[1] - 1, hold, n_margin);
    if (n_cfg == 0 && n_hold == 0 && n_margin == 0) $display("[POR] PASSED");
    else                                            $display("[POR] FAILED");
    $finish;
  end
endmodule
