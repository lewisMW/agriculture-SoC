// =====================================================================
// tb_wrapper_xip_eq.sv -- the wrapper's pad logic with the flash read block's hand-over, against the wrapper as it
// was before (run_wrapper_xip_eq.sh gives the earlier file as module openframe_project_wrapper_ref). Both wrappers
// stand around the same stand-ins for nanosoc_chip and nanosoc_chip_cfg (below: outputs set by this bench, inputs
// gathered into one vector), get the same random pad inputs, port outputs and straps, and every output of the
// wrapper and every input of the two stand-ins is compared at every step.
//   +XIP_EN=0  the flash block's hand-over signal held 0, the others random: the two must never differ (the
//              wrapper with OF_HARDEN_XIP = 1: after a reset it is the earlier wrapper).
//   +XIP_EN=2  the hand-over random too, and still no difference allowed: for the wrapper with OF_HARDEN_XIP = 0
//              (the runner compiles a copy with that one line changed): the switch off is the earlier wrapper,
//              whatever the block's signals do.
//   +XIP_EN=1  the hand-over random, with the switch at 1: the negative control. They must differ, and only on
//              the flash's six pads (GPIO 36, 37, 39-42).
//   +XIP_EN=3  FLASH_PROG (GPIO 14) held high and the hand-over 0, 1 or unknown at random, with the switch at 1: no
//              difference allowed (the programming pass-through cannot be fought by the block, whatever its bit).
// The earlier wrapper's stand-in never sees a hand-over: it stands for the wrapper before the flash read block,
// which run_wrapper_xip_eq.sh makes sure of (a reference that already has the block is refused).
// Verdict line: WRAPPER_EQ: PASS / FAIL.
// =====================================================================
`timescale 1ns/1ps
module nanosoc_chip_cfg #(parameter GPIO_TIO = 4) (
  input  wire pad_clk_i, pad_nrst_i, pad_test_i, pad_altin_i, pad_altio_i,
  output wire pad_altio_o, pad_altio_e, pad_altio_z,
  input  wire [GPIO_TIO-1:0] pad_gpio_port0_i, output wire [GPIO_TIO-1:0] pad_gpio_port0_o, pad_gpio_port0_e, pad_gpio_port0_z,
  input  wire [GPIO_TIO-1:0] pad_gpio_port1_i, output wire [GPIO_TIO-1:0] pad_gpio_port1_o, pad_gpio_port1_e, pad_gpio_port1_z,
  output wire soc_nreset, soc_diag_mode, soc_diag_ctrl, soc_scan_mode, soc_scan_enable,
  output wire [GPIO_TIO-1:0] soc_scan_in, input wire [GPIO_TIO-1:0] soc_scan_out,
  output wire soc_bist_mode, soc_bist_enable, output wire [GPIO_TIO-1:0] soc_bist_in, input wire [GPIO_TIO-1:0] soc_bist_out,
  output wire soc_alt_mode, soc_uart_rxd_i, input wire soc_uart_txd_o, output wire soc_swd_mode, soc_swd_clk_i, soc_swd_dio_i,
  input  wire soc_swd_dio_o, soc_swd_dio_e, soc_swd_dio_z,
  output wire [GPIO_TIO-1:0] soc_gpio_port0_i, input wire [GPIO_TIO-1:0] soc_gpio_port0_o, soc_gpio_port0_e, soc_gpio_port0_z,
  output wire [GPIO_TIO-1:0] soc_gpio_port1_i, input wire [GPIO_TIO-1:0] soc_gpio_port1_o, soc_gpio_port1_e, soc_gpio_port1_z
);
  reg  [63:0] r = 64'd0;          // this stand-in's outputs, set by the bench
  assign {pad_altio_o, pad_altio_e, pad_altio_z, pad_gpio_port0_o, pad_gpio_port0_e, pad_gpio_port0_z,
          pad_gpio_port1_o, pad_gpio_port1_e, pad_gpio_port1_z, soc_nreset, soc_diag_mode, soc_diag_ctrl,
          soc_scan_mode, soc_scan_enable, soc_scan_in, soc_bist_mode, soc_bist_enable, soc_bist_in, soc_alt_mode,
          soc_uart_rxd_i, soc_swd_mode, soc_swd_clk_i, soc_swd_dio_i, soc_gpio_port0_i, soc_gpio_port1_i} = r[6*GPIO_TIO+3+4*GPIO_TIO+12-1+1:0];
  wire [63:0] seen = {pad_clk_i, pad_nrst_i, pad_test_i, pad_altin_i, pad_altio_i, pad_gpio_port0_i, pad_gpio_port1_i,
                      soc_scan_out, soc_bist_out, soc_uart_txd_o, soc_swd_dio_o, soc_swd_dio_e, soc_swd_dio_z,
                      soc_gpio_port0_o, soc_gpio_port0_e, soc_gpio_port0_z, soc_gpio_port1_o, soc_gpio_port1_e, soc_gpio_port1_z};
endmodule

// the levels the wrapper's defparams name
module eq_accelerator #(parameter OF_HARDEN_XIP = 0, parameter ADC2ND = 0) ();   // (ADC2ND: the defparam of OF_HARDEN_ADC2ND)
  eq_sensor sensor_wrapper ();
endmodule
module eq_sensor #(parameter NUM_ADC_INSTANCES = 1) (); endmodule
module eq_region_exp ();   eq_accelerator u_ss_accelerator (); endmodule
module eq_ss_expansion (); eq_region_exp  u_region_exp ();     endmodule
// (FT1248_CLKON: the host link's clock switch, which the wrapper sets by defparam since the clock fix; its default
// is the system's own, 1, so a reference wrapper without that defparam keeps it, as on its chip; the bench
// prints both sides' values and does not judge them: the switch acts inside the system, which this bench stubs)
module eq_system #(parameter IMEM_RAM_ADDR_W = 14, DMEM_RAM_ADDR_W = 14, EXPRAM_L_RAM_ADDR_W = 14, EXPRAM_H_RAM_ADDR_W = 14,
                   parameter integer FT1248_CLKON = 1) ();
  eq_ss_expansion u_ss_expansion ();
endmodule

module nanosoc_chip (
  output wire diag_mode_unused,
  input  wire diag_mode, diag_ctrl, scan_mode, scan_enable, input wire [3:0] scan_in, output wire [3:0] scan_out,
  input  wire bist_mode, bist_enable, input wire [3:0] bist_in, output wire [3:0] bist_out,
  input  wire alt_mode, uart_rxd_i, output wire uart_txd_o, input wire swd_mode,
  input  wire clk_i, test_i, nrst_i,
  input  wire [15:0] p0_i, output wire [15:0] p0_o, p0_e, p0_z,
  input  wire [15:0] p1_i, output wire [15:0] p1_o, p1_e, p1_z,
  input  wire swdio_i, output wire swdio_o, swdio_e, swdio_z, input wire swdclk_i,
  output wire [3:0] XIP_DO, input wire XIP_DI,
  input  wire [1:0] ADC_VINP, ADC_VINN
);
  reg  [3:0] xd = 4'd0;           // the flash block's signals, set by the bench
  assign XIP_DO = xd;
  reg  [127:0] r = 128'd0;
  assign {scan_out, bist_out, swdio_o, swdio_e, swdio_z, p0_o, p0_e, p0_z, p1_o, p1_e, p1_z} = r[106:0];
  assign uart_txd_o = 1'bz;
  assign diag_mode_unused = 1'b0;
  wire [63:0] seen = {diag_mode, diag_ctrl, scan_mode, scan_enable, scan_in, bist_mode, bist_enable, bist_in, alt_mode,
                      uart_rxd_i, swd_mode, clk_i, test_i, nrst_i, p0_i, p1_i, swdio_i, swdclk_i};
  wire        xip_di_seen = XIP_DI;     // (not in "seen": the earlier wrapper has no such connection)
  eq_system u_system ();
endmodule

module tb_wrapper_xip_eq;
  reg         porb_l = 1'b0, resetb_l = 1'b0;
  reg  [43:0] gpio_in = 44'd0;
  wire [43:0] one = {44{1'b1}}, zero = 44'd0;
  wire [43:0] analog_a, analog_b, noesd_a, noesd_b;
  wire [13*44-1:0] out_a, out_b;
`define EQ_PORTS(O, AN, NE) \
    .porb_h(1'b1), .porb_l(porb_l), .por_l(~porb_l), .resetb_h(1'b1), .resetb_l(resetb_l), .mask_rev(32'd0), \
    .gpio_in(gpio_in), .gpio_in_h(gpio_in), \
    .gpio_out(O[43:0]), .gpio_oeb(O[87:44]), .gpio_inp_dis(O[131:88]), .gpio_ib_mode_sel(O[175:132]), \
    .gpio_vtrip_sel(O[219:176]), .gpio_slow_sel(O[263:220]), .gpio_holdover(O[307:264]), .gpio_analog_en(O[351:308]), \
    .gpio_analog_sel(O[395:352]), .gpio_analog_pol(O[439:396]), .gpio_dm2(O[483:440]), .gpio_dm1(O[527:484]), \
    .gpio_dm0(O[571:528]), .analog_io(AN), .analog_noesd_io(NE), .gpio_loopback_one(one), .gpio_loopback_zero(zero)
  openframe_project_wrapper     dut (`EQ_PORTS(out_a, analog_a, noesd_a));
  openframe_project_wrapper_ref old (`EQ_PORTS(out_b, analog_b, noesd_b));

  integer n, steps = 200000, xip_en = 0, diffs = 0, pad_diffs = 0, other = 0, seed = 1, di_bad = 0;
  integer fp = 14;      // the FLASH_PROG strap's pad: +FP_GPIO=35 for a wrapper with the second peripheral's own reference
  reg [43:0] dmask;
  reg [127:0] rc; reg [63:0] rf; reg [3:0] xd;
  integer k;
  initial begin
    if ($value$plusargs("XIP_EN=%d", xip_en)) ;
    if ($value$plusargs("STEPS=%d", steps)) ;
    if ($value$plusargs("FP_GPIO=%d", fp)) ;
    dmask = 44'd0;
    for (n = 0; n < steps; n = n + 1) begin
      rc = {$random(seed), $random(seed), $random(seed), $random(seed)};
      rf = {$random(seed), $random(seed)};
      xd = $random(seed); if (xip_en == 0) xd[3] = 1'b0;
      if (xip_en == 3) case ($random(seed) & 3) 0: xd[3] = 1'b0; 1: xd[3] = 1'b1; default: xd[3] = 1'bx; endcase
      gpio_in = {$random(seed), $random(seed)};
      // the strap FLASH_PROG (GPIO 14, or fp) and the resets move rarely; the clock pad toggles
      if (($random(seed) & 15) != 0) gpio_in[fp] = 1'b0;
      if (xip_en == 3) gpio_in[fp] = 1'b1;
      if (($random(seed) & 63) == 0) resetb_l = ~resetb_l;
      if (($random(seed) & 63) == 0) porb_l = ~porb_l;
      if (n < 4) begin resetb_l = 1'b0; porb_l = 1'b0; end else if (n == 4) begin resetb_l = 1'b1; porb_l = 1'b1; end
      dut.u_nanosoc_chip.r = rc; old.u_nanosoc_chip.r = rc;
      dut.u_nanosoc_chip_cfg.r = rf; old.u_nanosoc_chip_cfg.r = rf;
      dut.u_nanosoc_chip.xd = xd;
      #5;
      // the flash block's input: the flash's IO1 pad with the switch on, 0 with it off, never floating
      if (dut.u_nanosoc_chip.xip_di_seen !== ((dut.OF_HARDEN_XIP != 0) ? gpio_in[42] : 1'b0)) begin
        di_bad = di_bad + 1;
        if (di_bad <= 3) $display("XIP_DI is %b at step %0d (GPIO 42 reads %b)", dut.u_nanosoc_chip.xip_di_seen, n, gpio_in[42]);
      end
      if (out_a !== out_b || dut.u_nanosoc_chip.seen !== old.u_nanosoc_chip.seen ||
          dut.u_nanosoc_chip_cfg.seen !== old.u_nanosoc_chip_cfg.seen) begin
        diffs = diffs + 1;
        if (dut.u_nanosoc_chip.seen !== old.u_nanosoc_chip.seen || dut.u_nanosoc_chip_cfg.seen !== old.u_nanosoc_chip_cfg.seen) other = other + 1;
        for (k = 0; k < 13; k = k + 1) dmask = dmask | (out_a[k*44 +: 44] ^ out_b[k*44 +: 44]);
        if (diffs <= 3) $display("differ at step %0d: pads %011h (hand-over %b, FLASH_PROG %b)", n, dmask, xd[3], gpio_in[fp]);
      end
      #5;
    end
    $display("FT1248_CLKON: checked wrapper %0d, reference %0d", dut.u_nanosoc_chip.u_system.FT1248_CLKON,
             old.u_nanosoc_chip.u_system.FT1248_CLKON);
    $display("steps %0d, steps that differ %0d (of them in what the chip sees: %0d), pads that ever differed %011h", steps, diffs, other, dmask);
    if (di_bad != 0) $display("WRAPPER_EQ: FAIL (the flash block's input was wrong or floating in %0d steps)", di_bad);
    else if (xip_en != 1) begin
      if (diffs == 0) $display("WRAPPER_EQ: PASS (never a difference)");
      else            $display("WRAPPER_EQ: FAIL (the two wrappers differ)");
    end else begin
      // GPIO 36, 37, 39, 40, 41, 42
      if (diffs > 0 && other == 0 && (dmask & ~44'h7B000000000) == 44'd0 && dmask == 44'h7B000000000)
           $display("WRAPPER_EQ: PASS (they differ, on the flash's six pads only)");
      else $display("WRAPPER_EQ: FAIL (expected differences on GPIO 36, 37, 39-42 and nowhere else)");
    end
    $finish;
  end
endmodule
