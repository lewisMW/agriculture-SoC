// =====================================================================
// tb_frame.v -- the chip's gate netlist (openframe_project_wrapper) inside
// ChipFoundry's OWN frame RTL (caravel_openframe, chip_io_openframe,
// simple_por, xres_buf, from their precheck image) with the open PDK's pad
// models (sky130_ef_io__gpiov2_pad, the xres4v2 reset pad, the power pads),
// and the development board around it, as far as a logic simulation can.
// Run by run_frame_sim.sh, which takes the frame and the PDK from the
// environment (neither is in this repository) and checks the results.
//
// The board:
//   - supplies up at t = 100 ns (3.3 V and 1.8 V rails; vccd2 separately); the
//     frame's power-on reset comes from them (VCCD_LATE_NS: the 1.8 V rails that
//     long after the 3.3 V; VCCD2_LATE_NS: vccd2 alone);
//   - the reset pin (resetb) left to the xres pad's own weak pull-up;
//     RESET_PRESS_NS presses it once, 20 us;
//   - 10 MHz on pad 38; TEST (18) and SE (19) to ground;
//   - the board's flash (spiflash_model.v) on pads 39 CSB, 40 CLK, 41 IO0, 42 IO1,
//     36 IO2, 37 IO3, with the program FLASH_FILE; R7 pulls CS# up;
//   - the USB chip in UART mode, idle: TXD high on GPIO 4 and, through U3, on 5
//     (UART2 RX); RTS# deasserted on GPIO 1; U2's copy of the chip's UART2 TX
//     (GPIO 6) on GPIO 2; UART2 TX decoded at the board's 38,400 baud and at
//     -3 % and +3 %;
//   - the reference (pad 15) and the four analog inputs (12, 13, 16, 17) driven;
//     every other pad floating, a level weaker than any pad pull (FLOAT 1 or 0).
// Checks printed as "[TB]" lines: the UART lines with their times and any
// framing error, each pad that went X after the power-on reset, the flash pins'
// timing minima as the flash sees them, the reset signals' edges, and the pads
// that ARE unknown, sampled ("[TB] SAMPLE" lines: the time, vccd, the count and
// the pad numbers) at fixed times after the power-on reset's release (1, 2, 5,
// 10, 100 us, 1 and 10 ms), just before and 0.1 and 1 ms after a RESET press:
// a pad that is X from the start never CHANGES to X, so only a sample sees it.
//
// What it covers: the frame's power-on reset, reset pad, level shifters, pad
// modes and the board's static levels around the chip, at gate level (the
// shuttle's checklist item "full chip simulation" for GL). What it does not:
// the pads' and the cells' delays (functional pad models with zero delay,
// unit-delay cells, no SDF), the power-on reset's real 15 ms and slow ramps,
// anything analog or electrical (thresholds, drive, ringing), the wrapper's RTL
// inside the frame.
// =====================================================================
`timescale 1ns/1ps
module uart_dec #(parameter real BIT_NS = 26041.667, parameter [8*8-1:0] NAME = "uart") (input wire rx);
  reg [7:0] ch; integer i, nch, nfr, nlines; reg [8*200-1:0] line; integer len;
  initial begin nch = 0; nfr = 0; nlines = 0; len = 0; line = 0; end
  always begin
    @(negedge rx);
    #(BIT_NS / 2.0);
    if (rx === 1'b0) begin
      for (i = 0; i < 8; i = i + 1) begin #(BIT_NS); ch[i] = rx; end
      #(BIT_NS);
      if (rx !== 1'b1) begin nfr = nfr + 1; $display("[TB] %0s framing error at %0t (data %02h)", NAME, $time, ch); end
      nch = nch + 1;
      if (ch == 8'h0a || ch == 8'h0d) begin
        if (len > 0) begin nlines = nlines + 1; $display("[TB] %0s at %0t: %0s", NAME, $time, line); end
        line = 0; len = 0;
      end else if (len < 200) begin line = {line[8*199-1:0], ch}; len = len + 1; end
    end
  end
endmodule

module tb_frame;
`ifndef FLOAT
`define FLOAT 1
`endif
`ifndef TIMEOUT_NS
`define TIMEOUT_NS 60000000
`endif
  reg p33 = 1'b0, p18 = 1'b0, p18_2 = 1'b0;
  wire vddio = p33, vddio_2 = p33, vdda = p33, vdda1 = p33, vdda1_2 = p33, vdda2 = p33;
  wire vccd = p18, vccd1 = p18, vccd2 = p18_2;
  wire vssio = 1'b0, vssio_2 = 1'b0, vssa = 1'b0, vssd = 1'b0, vssa1 = 1'b0, vssa1_2 = 1'b0, vssa2 = 1'b0;
  wire vssd1 = 1'b0, vssd2 = 1'b0;
  wire [43:0] gpio;
  wire resetb;

  // ---- the board
  reg clk = 1'b0, clk_on = 1'b0;
  always #50 if (clk_on) clk = ~clk;
  assign gpio[38] = clk_on ? clk : 1'b0;              // oscillator output (0 before power)
  assign gpio[18] = 1'b0;                             // TEST to ground (S4)
  assign gpio[19] = 1'b0;                             // SE to ground (S4)
  // the development board's USB chip (FT232H in UART mode, no terminal) and its buffers U2/U3:
  assign gpio[4]  = 1'b1;                             // ADBUS0 = TXD, idles high
  assign gpio[5]  = 1'b1;                             // U3: a copy of TXD (UART2 RX)
  assign gpio[1]  = 1'b1;                             // ADBUS2 = RTS#, an output, deasserted
  assign gpio[2]  = gpio[6];                          // U2: a copy of the chip's UART2 TXD (GPIO 6)
  pullup (pull1) (gpio[39]);                          // R7, 10 kohm to +3V3 on the flash's CS#
  assign gpio[15] = 1'b1;                             // VREF from the 1.8 V
  assign gpio[16] = 1'b1; assign gpio[17] = 1'b1;    // pair 0 at a common level
  assign gpio[12] = 1'b1; assign gpio[13] = 1'b1;    // pair 1
  reg rst_drv = 1'b0;
  assign resetb = rst_drv ? 1'b0 : 1'bz;              // button to ground; else the pad's own pull-up
  // floating header pins: a level weaker than any pad pull
  genvar g;
  generate for (g = 0; g < 44; g = g + 1) begin : fl
    if (g != 38 && g != 18 && g != 19 && g != 5 && g != 4 && g != 1 && g != 2 && g != 15 && g != 16 && g != 17 && g != 12 && g != 13) begin : w
      if (`FLOAT) pullup (weak1) (gpio[g]); else pulldown (weak0) (gpio[g]);
    end
  end endgenerate

  spiflash_model #(.FILE(`FLASH_FILE)) u_flash (
    .csb(gpio[39]), .clk(gpio[40]), .io0(gpio[41]), .io1(gpio[42]), .io2(gpio[36]), .io3(gpio[37]));

  flash_tmon u_ftm (.csb(gpio[39]), .sck(gpio[40]), .io0(gpio[41]));
  uart_dec #(.BIT_NS(1.0e9/38400.0),        .NAME("UART2"))  u_rx   (gpio[6]);
  uart_dec #(.BIT_NS(1.0e9/38400.0 * 0.97), .NAME("U2-3%"))  u_rxlo (gpio[6]);
  uart_dec #(.BIT_NS(1.0e9/38400.0 * 1.03), .NAME("U2+3%"))  u_rxhi (gpio[6]);

  // ---- ChipFoundry's frame with our wrapper inside
  caravel_openframe u_frame (
    .vddio(vddio), .vddio_2(vddio_2), .vssio(vssio), .vssio_2(vssio_2), .vdda(vdda), .vssa(vssa),
    .vccd(vccd), .vssd(vssd), .vdda1(vdda1), .vdda1_2(vdda1_2), .vdda2(vdda2), .vssa1(vssa1), .vssa1_2(vssa1_2),
    .vssa2(vssa2), .vccd1(vccd1), .vccd2(vccd2), .vssd1(vssd1), .vssd2(vssd2),
    .gpio(gpio), .resetb(resetb));

  // ---- checks
  integer k, nx, nxp [0:43], first_x [0:43];
  initial for (k = 0; k < 44; k = k + 1) begin nxp[k] = 0; first_x[k] = -1; end
  // an X on a pad after the POR: contention or an undriven, unpulled input reaching the logic
  generate for (g = 0; g < 44; g = g + 1) begin : xm
    always @(gpio[g]) if (u_frame.porb_h === 1'b1 && $time > 2000 && gpio[g] === 1'bx) begin
      nxp[g] = nxp[g] + 1; if (first_x[g] < 0) first_x[g] = $time;
    end
  end endgenerate
  // the pads that are unknown now, sampled: "[TB] SAMPLE <tag> at <t>: vccd <v> porb_h <v> resetb_l <v>: X <n>: <pads>"
  task automatic sample (input [8*16-1:0] tag);
    integer j, n; reg [8*140-1:0] lst; reg [7:0] d1, d0;
    begin
      n = 0; lst = 0;
      for (j = 0; j < 44; j = j + 1) if (gpio[j] === 1'bx) begin
        n = n + 1; d1 = 8'h30 + j / 10; d0 = 8'h30 + j % 10;
        lst = (lst << 24) | {" ", d1, d0};
      end
      $display("[TB] SAMPLE %0s at %0t: vccd %b porb_h %b resetb_l %b: X %0d:%0s", tag, $time, p18,
               u_frame.porb_h, u_frame.rstb_l, n, lst);
    end
  endtask
  realtime t_por = -1.0;
  initial begin
    wait (u_frame.porb_h === 1'b1); t_por = $realtime;
    #1000     sample("por+1us");
    #1000     sample("por+2us");
    #3000     sample("por+5us");
    #5000     sample("por+10us");
    #90000    sample("por+100us");
    #900000   sample("por+1ms");
    #9000000  sample("por+10ms");
  end
  integer ntog7;
  initial ntog7 = 0;
  always @(gpio[7]) if (u_frame.porb_h === 1'b1) ntog7 = ntog7 + 1;

  initial begin
    $display("[TB] frame bench: FLOAT=%0d flash=%0s", `FLOAT, `FLASH_FILE);
    #100 p33 = 1'b1;
`ifdef VCCD_LATE_NS
    #(`VCCD_LATE_NS) p18 = 1'b1; $display("[TB] 1.8 V (vccd, vccd1) up at %0t, after the 3.3 V", $time);
`else
    #10  p18 = 1'b1;
`endif
`ifndef VCCD2_LATE_NS
    p18_2 = 1'b1;
`endif
    clk_on = 1'b1;
  end
`ifdef VCCD2_LATE_NS
  initial #(`VCCD2_LATE_NS) p18_2 = 1'b1;
`endif
  // the data memory's first word: some value, as on silicon (the stand-in does the
  // same); FRAME_DMEM is the instance's name in the netlist (run_frame_sim.sh)
`ifdef FRAME_DMEM
  initial begin
    #1;
    `FRAME_DMEM.m.RAM[0] = 32'h0;
  end
`endif
`ifdef FRAME_DMEM_FF
  // a data memory of flip-flops: word 0 through the flops' back door (run_frame_sim.sh writes the file with
  // ffram_gl_preload.py). A deposit into a flop stays only while its clock is quiet, and the flops' clock gate
  // starts unknown: wait for 16 edges of the memory's clock, as the main bench does; then read it back.
  `include "frame_ff_preload.vh"
  reg [31:0] frame_w0;
  initial begin
    repeat (16) @(posedge of_ffclk_FRAME_DMEM_FF);
    #1;
`ifndef FRAME_W0
`define FRAME_W0 32'h0
`endif
    // (FRAME_W0: another word, for a control: 32'h50494B53 is the boot ROM's skip word, which must change its path)
    of_dep_FRAME_DMEM_FF(0, `FRAME_W0);
    of_peek_FRAME_DMEM_FF(0, frame_w0);
    $display("[TB] data memory word 0 set to %h through the flops' back door at %0t, reads back %h", `FRAME_W0, $time, frame_w0);
  end
`endif
  always @(u_frame.porb_h)  $display("[TB] porb_h = %b at %0t", u_frame.porb_h, $time);
  always @(u_frame.rstb_l)  $display("[TB] resetb_l = %b at %0t", u_frame.rstb_l, $time);
`ifdef RESET_PRESS_NS
  initial begin
    #(`RESET_PRESS_NS) sample("before_press");
    rst_drv = 1'b1;
    $display("[TB] RESET pressed at %0t; UART2 characters before it: %0d", $time, u_rx.nch);
    nx = 0; for (k = 0; k < 44; k = k + 1) if (gpio[k] === 1'bx) nx = nx + 1;
    $display("[TB] pads X just before the press: %0d", nx);
    #20000 rst_drv = 1'b0; $display("[TB] RESET released at %0t", $time);
    #100000  sample("press+0.1ms");
    #900000  sample("press+1ms");
  end
`endif
`ifndef LINES
`define LINES 9
`endif
  task summary;
    begin
    $display("[TB] end at %0t: UART2 %0d chars %0d lines %0d framing errors; -3%%: %0d chars %0d lines %0d framing; +3%%: %0d chars %0d lines %0d framing",
             $time, u_rx.nch, u_rx.nlines, u_rx.nfr, u_rxlo.nch, u_rxlo.nlines, u_rxlo.nfr, u_rxhi.nch, u_rxhi.nlines, u_rxhi.nfr);
    $display("[TB] host-link clock (pad 7) changes after POR: %0d", ntog7);
    nx = 0;
    for (k = 0; k < 44; k = k + 1) if (nxp[k] > 0) begin
      nx = nx + 1; $display("[TB] pad %0d was X %0d times after the POR, first at %0t", k, nxp[k], first_x[k]);
    end
    $display("[TB] pads that went X after the POR: %0d; flash reads %0d", nx, u_flash.reads);
    // and the pads unknown now (one that was X from before the POR and stayed X
    // has no change to count above)
    nx = 0;
    for (k = 0; k < 44; k = k + 1) if (gpio[k] === 1'bx) begin
      nx = nx + 1; $display("[TB] pad %0d is X at the end", k);
    end
    $display("[TB] pads X at the end: %0d", nx);
    u_ftm.report;
    $finish;
    end
  endtask
  initial begin #(`TIMEOUT_NS); $display("[TB] TIMEOUT"); summary; end
  // the end: LINES lines in all three decoders (the +3 % one finishes each line last)
  initial begin wait (u_rx.nlines >= `LINES && u_rxlo.nlines >= `LINES && u_rxhi.nlines >= `LINES); #1000; summary; end
endmodule
module flash_tmon (input wire csb, input wire sck, input wire io0);
  realtime t_sck_r = -1, t_sck_f = -1, t_cs_f = -1, t_cs_r = -1, t_io0 = -1;
  realtime min_hi = 1e18, min_lo = 1e18, min_css = 1e18, min_csh = 1e18, min_su = 1e18, min_hd = 1e18, min_csd = 1e18;
  integer n_r = 0;
  always @(io0) t_io0 = $realtime;
  always @(negedge csb) begin
    t_cs_f = $realtime;
    if (t_cs_r >= 0 && $realtime - t_cs_r < min_csd) min_csd = $realtime - t_cs_r;
  end
  always @(posedge csb) begin
    t_cs_r = $realtime;
    if (t_sck_r >= 0 && $realtime - t_sck_r < min_csh) min_csh = $realtime - t_sck_r;
  end
  always @(posedge sck) if (csb === 1'b0) begin
    n_r = n_r + 1;
    if (t_sck_f >= 0 && $realtime - t_sck_f < min_lo && t_sck_f > t_cs_f) min_lo = $realtime - t_sck_f;
    if (t_cs_f >= 0 && (t_sck_r < t_cs_f) && $realtime - t_cs_f < min_css) min_css = $realtime - t_cs_f;
    if (t_io0 >= 0 && $realtime - t_io0 < min_su) min_su = $realtime - t_io0;
    t_sck_r = $realtime;
  end
  always @(negedge sck) if (csb === 1'b0) begin
    if (t_sck_r >= 0 && $realtime - t_sck_r < min_hi) min_hi = $realtime - t_sck_r;
    t_sck_f = $realtime;
  end
  always @(io0) if (csb === 1'b0 && t_sck_r >= 0 && $realtime - t_sck_r < min_hd) min_hd = $realtime - t_sck_r;
  task report;
    $display("[TB] flash pins: %0d SCK rising edges with CS# low; min SCK high %.1f ns, low %.1f ns; CS# setup %.1f ns, hold %.1f ns, high between commands %.1f ns; IO0 setup %.1f ns, hold %.1f ns",
             n_r, min_hi, min_lo, min_css, min_csh, min_csd, min_su, min_hd);
  endtask
endmodule
