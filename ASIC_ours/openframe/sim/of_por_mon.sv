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
// ChipFoundry's frame the pads pass nothing while the frame's power-on reset
// is active (the frame model does the same), so when the reset pad is high
// and the power-on reset alone starts the chip, the first clock edge arrives
// with the release of reset. The wrapper therefore holds nanosoc_chip_cfg's
// reset low for 16 clock edges after its own reset inputs are released.
//
// Cases, each ending with the configuration the chip took:
//   power-on    the reset pad high from time zero and the frame's power-on
//               reset released, with each of the eight values on the top three
//               bits of both registers (the bits that decide it), once with
//               the pad clock low at the release and once with it high (the
//               clock's first edge is then the release itself);
//   reset pad   a 50 ns low pulse on the reset pad with the clock running,
//               released at four phases of the clock;
//   FLASH_PROG  the same with a pulse on the programming strap (GPIO 14).
// A case passes when the configuration is the system one with both diagnostic
// bits clear, and the reset into nanosoc_chip_cfg stayed low for 16 clock
// edges after the release (15 when an edge coincides with the release).
// Prints one line a case, then "[POR] PASSED" or "[POR] FAILED", and ends the run.
// =====================================================================
`timescale 1ns/1ps

module of_por_mon;
`define PM_PADS nanosoc_tb.u_nanosoc_chip_pads
`define PM_OF   nanosoc_tb.u_nanosoc_chip_pads.u_openframe
`define PM_CFG  nanosoc_tb.u_nanosoc_chip_pads.u_openframe.u_nanosoc_chip_cfg

  wire clk = nanosoc_tb.CLK;

  // the wrapper's reset inputs together, and the clock edges that reach
  // nanosoc_chip_cfg between their release and the release of its own reset
  wire     raw = `PM_OF.resetb_l & `PM_OF.porb_l & ~`PM_OF.flash_prog;
  integer  held = 0;
  realtime t_rel = 0;
  always @(posedge raw) begin t_rel = $realtime; held = 0; end
  always @(posedge `PM_OF.pad_clk_i)
    if (raw === 1'b1 && `PM_CFG.pad_nrst_i === 1'b0 && $realtime > t_rel) held = held + 1;

  integer n_case = 0, n_cfg = 0, n_cfg_por = 0, n_hold = 0;

  function [8*4-1:0] mode_name (input [3:0] m);   // {scan, bist, alt, sys}
    case (m)
      4'b0001: mode_name = "SYS ";
      4'b0010: mode_name = "ALT ";
      4'b0100: mode_name = "BIST";
      4'b1000: mode_name = "SCAN";
      default: mode_name = "??? ";
    endcase
  endfunction

  // wait for the chip's internal reset to end, then judge the case
  task judge (input [8*10-1:0] what, input [2:0] v, input integer phase, input is_por);
    reg [3:0] m;
    reg [1:0] d;
    reg       ok_cfg, ok_hold;
    integer   t;
    begin
      t = 0;
      while (`PM_CFG.soc_nreset !== 1'b1 && t < 100) begin @(posedge clk); t = t + 1; end
      #1;
      m  = {`PM_CFG.cfg_scan, `PM_CFG.cfg_bist, `PM_CFG.cfg_alt, `PM_CFG.cfg_sys};
      d  = {`PM_CFG.diag_ctrl, `PM_CFG.diag_mode};
      ok_cfg  = (`PM_CFG.soc_nreset === 1'b1) && (m === 4'b0001) && (d === 2'b00);
      ok_hold = (held == 16 || held == 15);
      n_case = n_case + 1;
      if (!ok_cfg)  begin n_cfg = n_cfg + 1; if (is_por) n_cfg_por = n_cfg_por + 1; end
      if (!ok_hold) n_hold = n_hold + 1;
      $display("[POR] %0s  registers %b_00000  phase %0d: configuration %0s, diag %b%0s; reset held for %0d clock edges%0s",
               what, v, phase, mode_name(m), d, ok_cfg ? "" : " WRONG", held, ok_hold ? "" : " SHORT");
    end
  endtask

  // what the two registers hold when the chip's reset inputs are released
  task load (input [2:0] v);
    begin
      $deposit(`PM_CFG.sync_tst_sr, {v, 5'b00000});
      $deposit(`PM_CFG.sync_alt_sr, {v, 5'b00000});
    end
  endtask

  integer v, ph;
  initial begin
    // the reset pad: high from time zero (the board's pull-up, nobody at the button)
    force `PM_PADS.of_resetb = 1'b1;

    // power-on: the frame's power-on reset, and with it the pads, off then on
    for (ph = 0; ph < 2; ph = ph + 1)
      for (v = 0; v < 8; v = v + 1) begin
        force `PM_PADS.porb = 1'b0;
        #45 load(v[2:0]);
        if (ph == 0) @(negedge clk); else @(posedge clk);
        #3 force `PM_PADS.porb = 1'b1;
        judge("power-on  ", v[2:0], ph, 1'b1);
        repeat (4) @(posedge clk);
      end

    // the reset pad pulsed low with the clock running
    for (ph = 0; ph < 4; ph = ph + 1) begin
      @(posedge clk); #(3 + 5 * ph);
      force `PM_PADS.of_resetb = 1'b0;
      #1 load(3'b111);
      #49 force `PM_PADS.of_resetb = 1'b1;
      judge("reset pad ", 3'b111, ph, 1'b0);
      repeat (4) @(posedge clk);
    end

    // the programming strap pulsed high with the clock running
    for (ph = 0; ph < 4; ph = ph + 1) begin
      @(posedge clk); #(3 + 5 * ph);
      force `PM_PADS.pad[14] = 1'b1;
      #1 load(3'b111);
      #49 release `PM_PADS.pad[14];
      judge("FLASH_PROG", 3'b111, ph, 1'b0);
      repeat (4) @(posedge clk);
    end

    $display("[POR] wrong configuration: %0d of the 16 power-on cases, %0d of all %0d; reset not held for 16 clock edges: %0d of %0d",
             n_cfg_por, n_cfg, n_case, n_hold, n_case);
    if (n_cfg == 0 && n_hold == 0) $display("[POR] PASSED");
    else                           $display("[POR] FAILED");
    $finish;
  end
endmodule
