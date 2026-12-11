// =====================================================================
// tb_swd.v -- the debug port from an OUTSIDE probe, on a build's routed netlist (the sign-off's simulation
// netlist, openframe_project_wrapper.sim.v), with no other testbench and no licensed simulator: Icarus Verilog.
// The runner is run_swd_gl.sh; it compiles this bench once and runs the cases below.
//
// The bench is the board: 10 MHz on pad 38, the frame's power-on reset and reset pad released, TEST and SE (pads 18,
// 19) grounded, FLASH_PROG grounded (pad FP_PAD: 35 on the design with the second peripheral's own reference, the
// default; give -Ptb_swd.FP_PAD=14 for build 10 and earlier), the flash absent (its data line reads 1: the ROM finds
// no image), no host on the host link. The references (analog pads 15 and 14) are logic 1s for the macro models. An SWD probe of our own, bit-banged at 1 MHz on pads 20 (SWDCK) and 21 (SWDIO), sampling
// as OpenOCD does (data read before the rising edge), attaches from outside and works through the DP and the AHB-AP.
//
// Plusargs:
//   +SWD_TEST=regs     (default) the DP's identity, power-up, the ROM's word 0, REMAP, the sensing peripheral's
//                      registers (reset values, a write and read-back), one triggered conversion and its sample,
//                      the processor halted (PC, xPSR), then a data-memory word written and read back, and a word
//                      of each instruction-memory block (0x20000100: the lower, 0x20000900: the upper) written and
//                      read back
//   +SWD_TEST=vc       the reset-vector catch: debug on, VC_CORERESET, a system reset; the core must be halted at
//                      the ROM's reset vector with UART2 silent and the host link's clock at its slow idle rate for
//                      400 us; then the catch cleared and the core resumed: the ROM must run (UART2 starts, the
//                      host link's clock fast) -- this second half is the window's own control
//   +SWD_TEST=romless  the catch as in vc, then the ROM-free start of BOARD.md (of_start_romless): a program of
//                      three Thumb instructions loaded at 0x20000000, REMAP 0, PC, xPSR and SP through DCRSR/DCRDR,
//                      resume; it must write 0x55 into adc_clkdiv and loop at 0x20000006
//   +NO_RESUME         with romless: the resume left out (a CONTROL: the program's two checks must fail)
//   +KILL_DMEM         the data memory dead from time 0, where it is a BLOCK: give it WITH +OF_DEAD_DFFRAM=DFFRAM256x32,
//                      the option of the block models in dffram_pg_models.v (the data memory is the one 256-word block
//                      of the four-converter chip: the runner checks the count; regs checks that a word written through
//                      the probe reads 0)
//   +FF_DMEM_DEAD      the data memory dead from time 0, where it is FLIP-FLOPS (the newer design: g_1k.u_ff): every
//                      flop of its array has its output held at 0 (force), so every word reads 0 whatever is
//                      written: a memory that holds nothing. Needs the bench compiled with -DSWD_DMEM_FF and the
//                      force list swd_dmem_ff.vh that run_swd_gl.sh writes from the netlist (one force a flop)
//   +EXPECT_DMEM_DEAD  regs expects the data memory to read 0, and +EXPECT_IMEM_DEAD the two instruction-memory
//                      words, without anything killed: CONTROLS (each must fail on exactly its own checks).
//                      +OF_DEAD_DFFRAM=DFFRAM512x32 with +EXPECT_IMEM_DEAD: both instruction-memory blocks dead
//   +FLASH_PROG_HIGH   FLASH_PROG high: the chip held in reset (a CONTROL: the port must not answer)
//   +SWD_AT_MS=<n>     the probe attaches n ms after reset instead of 20 us
// Prints [SWD] lines; the last is "[SWD] END <test>: <n> errors".
//
// What this bench does NOT model:
//   - delays: unit delay (-DUNIT_DELAY=#1, -DFUNCTIONAL), no SDF; the SWD pins' timing on silicon is not checked
//   - the pads: a simple model of what each pad reads (as the PDK's gpiov2 model has it): the chip's output where
//     it drives strongly (oeb 0, dm not 000/001/111), else the board's driver, else the pad's weak pull (dm 111),
//     else a floating pin read as 1. No frame (ChipFoundry's pad ring, its POR), no 3.3 V side, no probe pull-up,
//     no slew, no analog pad behaviour (the reference pad is a logic 1 for the converter models)
//   - the memories: dffram_pg_models.v's behavioural blocks, not their gate netlists
//   - the converters: the behavioural macro model (agriculture_soc_main/ADC/sim/sar_macro_model.v)
//   - the flash (absent), the host (absent), OpenOCD and a real probe (our own probe's sequences, at one speed)
// =====================================================================
`timescale 1ns/1ps
module tb_swd;
  parameter FP_PAD = 35;                                    // FLASH_PROG's pad (14 on build 10 and earlier)
  reg clk = 0; always #50 clk = ~clk;                       // 10 MHz, the board's oscillator
  reg porb = 0, resetb = 0;
  reg swclk = 0, swdo = 1, swdoe = 1;                       // the probe's SWCLK, its SWDIO drive and enable
  reg fprog = 0;
  reg [8*16-1:0] test;
  initial begin
    if ($test$plusargs("FLASH_PROG_HIGH")) fprog = 1;
    if (!$value$plusargs("SWD_TEST=%s", test)) test = "regs";
  end
  wire [43:0] gpio_out, gpio_oeb, dm0, dm1, dm2;
  wire [43:0] analog_io, analog_noesd_io;
  supply1 vccd, vccd1, vccd2, vdda, vdda1, vdda2, vddio;
  supply0 vssd, vssd1, vssd2, vssa, vssa1, vssa2, vssio;
  assign analog_io[15] = 1'b1;                              // the reference, as a logic level for the macro models
  assign analog_io[14] = 1'b1;                              // the second peripheral's reference (newer design)
  wire [43:0] gpio_in, board, bdrv;
  genvar g;
  generate for (g = 0; g < 44; g = g + 1) begin : pads
    if (g == 38)      begin : c assign board[g] = clk;   assign bdrv[g] = 1'b1; end   // the oscillator
    else if (g == 20) begin : c assign board[g] = swclk; assign bdrv[g] = 1'b1; end   // SWDCK from the probe
    else if (g == 21) begin : c assign board[g] = swdo;  assign bdrv[g] = swdoe; end  // SWDIO while the probe drives
    else if (g == FP_PAD) begin : c assign board[g] = fprog; assign bdrv[g] = 1'b1; end   // FLASH_PROG
    else if (g == 18 || g == 19) begin : c assign board[g] = 1'b0; assign bdrv[g] = 1'b1; end // TEST, SE grounded
    else              begin : c assign board[g] = 1'b1;  assign bdrv[g] = 1'b0; end   // nothing (flash absent)
    wire [2:0] dm = {dm2[g], dm1[g], dm0[g]};
    wire drv_s = (gpio_oeb[g] === 1'b0) && (dm !== 3'b000) && (dm !== 3'b001) && (dm !== 3'b111);
    wire drv_p = (gpio_oeb[g] === 1'b0) && (dm === 3'b111);
    assign gpio_in[g] = drv_s ? gpio_out[g] : bdrv[g] ? board[g] : drv_p ? gpio_out[g] : 1'b1;
  end endgenerate
  openframe_project_wrapper u_wrap (
    .vdda(vdda), .vdda1(vdda1), .vdda2(vdda2), .vssa(vssa), .vssa1(vssa1), .vssa2(vssa2),
    .vccd(vccd), .vccd1(vccd1), .vccd2(vccd2), .vssd(vssd), .vssd1(vssd1), .vssd2(vssd2),
    .vddio(vddio), .vssio(vssio),
    .porb_h(porb), .porb_l(porb), .por_l(~porb), .resetb_h(resetb), .resetb_l(resetb), .mask_rev(32'h0),
    .gpio_in(gpio_in), .gpio_in_h(44'h0), .gpio_out(gpio_out), .gpio_oeb(gpio_oeb),
    .gpio_inp_dis(), .gpio_ib_mode_sel(), .gpio_vtrip_sel(), .gpio_slow_sel(), .gpio_holdover(),
    .gpio_analog_en(), .gpio_analog_sel(), .gpio_analog_pol(), .gpio_dm2(dm2), .gpio_dm1(dm1), .gpio_dm0(dm0),
    .analog_io(analog_io), .analog_noesd_io(analog_noesd_io),
    .gpio_loopback_one({44{1'b1}}), .gpio_loopback_zero(44'h0));

  // ------------------------------------------------------------- the probe
  localparam HALF = 500;                                    // ns: 1 MHz SWCLK
  integer nerr = 0, i;
  reg [2:0] ack; reg [31:0] rd; reg par;
  task clk1; begin #HALF swclk = 1; #HALF swclk = 0; end endtask
  task out_bit (input b); begin swdoe = 1; swdo = b; clk1; end endtask
  task in_bit (output b); begin swdoe = 0; #(HALF - 50) b = gpio_in[21]; #50 swclk = 1; #HALF swclk = 0; end endtask
  task out_bits (input [63:0] v, input integer n); integer k; begin for (k = 0; k < n; k = k + 1) out_bit(v[k]); end endtask
  task line_reset; begin out_bits(64'hFFFF_FFFF_FFFF_FFFF, 56); end endtask
  task idle (input integer n); begin out_bits(64'h0, n); end endtask
  task xfer (input [7:0] req, input wr, input [31:0] wdata, output [31:0] rdata, output [2:0] a);
    integer k; reg b, p;
    begin
      out_bits({56'h0, req}, 8);
      swdoe = 0; clk1;                                      // turnaround
      for (k = 0; k < 3; k = k + 1) begin in_bit(b); a[k] = b; end
      rdata = 32'h0;
      if (a == 3'b001) begin
        if (!wr) begin
          for (k = 0; k < 32; k = k + 1) begin in_bit(b); rdata[k] = b; end
          in_bit(p);
          if (p !== ^rdata) begin $display("[SWD] PARITY ERROR on read (req %02h)", req); nerr = nerr + 1; end
          swdoe = 0; clk1;                                  // turnaround
        end else begin
          swdoe = 0; clk1;                                  // turnaround
          out_bits({32'h0, wdata}, 32); out_bit(^wdata);
        end
      end else begin
        swdoe = 0; clk1;
      end
      idle(8);
    end
  endtask
  // DP/AP requests (start, APnDP, RnW, A[2:3], parity, stop, park)
  localparam R_IDCODE = 8'hA5, W_ABORT = 8'h81, W_CTRL = 8'hA9, R_CTRL = 8'h8D, W_SELECT = 8'hB1, R_RDBUFF = 8'hBD,
             W_CSW = 8'hA3, W_TAR = 8'h8B, R_DRW = 8'h9F, W_DRW = 8'hBB;
  task dp_rd (input [7:0] req, input [8*12-1:0] what, output [31:0] v);
    reg [31:0] x; reg [2:0] a;
    begin xfer(req, 0, 0, x, a); v = x;
          $display("[SWD] %0.1f us read %0s: ack %b data %08h", $realtime / 1000.0, what, a, x);
          if (a !== 3'b001) nerr = nerr + 1; end
  endtask
  task dp_wr (input [7:0] req, input [31:0] v, input [8*12-1:0] what);
    reg [31:0] x; reg [2:0] a;
    begin xfer(req, 1, v, x, a); $display("[SWD] %0.1f us write %0s %08h: ack %b", $realtime / 1000.0, what, v, a);
          if (a !== 3'b001) nerr = nerr + 1; end
  endtask
  task mem_rd (input [31:0] addr, output [31:0] v);
    reg [31:0] x; reg [2:0] a;
    begin xfer(W_TAR, 1, addr, x, a); xfer(R_DRW, 0, 0, x, a); xfer(R_RDBUFF, 0, 0, x, a); v = x;
          $display("[SWD] %0.1f us mem[%08h] = %08h (ack %b)", $realtime / 1000.0, addr, x, a);
          if (a !== 3'b001) nerr = nerr + 1; end
  endtask
  task mem_wr (input [31:0] addr, input [31:0] v);
    reg [31:0] x; reg [2:0] a;
    begin xfer(W_TAR, 1, addr, x, a); xfer(W_DRW, 1, v, x, a);
          $display("[SWD] %0.1f us mem[%08h] <= %08h (ack %b)", $realtime / 1000.0, addr, v, a);
          if (a !== 3'b001) nerr = nerr + 1; end
  endtask
  task chk (input [31:0] got, input [31:0] want, input [8*64-1:0] what);
    begin if (got !== want) begin nerr = nerr + 1; $display("[SWD] MISMATCH %0s: %08h, expected %08h", what, got, want); end
          else $display("[SWD] ok %0s", what); end
  endtask
  task chkb (input ok, input [8*64-1:0] what);
    begin if (ok !== 1'b1) begin nerr = nerr + 1; $display("[SWD] MISMATCH %0s", what); end
          else $display("[SWD] ok %0s", what); end
  endtask

  // UART2 as the board's USB serial port hears it: pad 6, 260 clock cycles a bit (38,400 baud at 10 MHz)
  wire u2 = (gpio_oeb[6] === 1'b0) ? gpio_out[6] : 1'b1;
  reg [7:0] uc; integer ub; reg [8*80-1:0] line; integer nl = 0;
  real t6 = -1.0;                                           // UART2's first start bit since t6 was cleared
  always @(negedge u2) if (t6 < 0) t6 = $realtime;
  initial forever begin
    @(negedge u2); #13000;
    if (u2 === 1'b0) begin
      for (ub = 0; ub < 8; ub = ub + 1) begin #26000 uc[ub] = u2; end
      #26000;
      if (uc == 8'h0A) begin $display("[SWD] UART2 line at %0.3f ms: \"%0s\"", $realtime / 1.0e6, line); line = 0; end
      else line = {line[8*79-1:0], uc};
    end
  end
  // pad 7, the host link's clock: 25.6 us a half period with no ROM instruction run, much faster once the ROM has
  // set the host link up (BOARD.md, bring-up step 4)
  integer n7 = 0; real t7 = -1.0;
  wire p7 = (gpio_oeb[7] === 1'b0) ? gpio_out[7] : 1'bz;
  always @(p7) if (p7 === 1'b0 || p7 === 1'b1) begin n7 = n7 + 1; if (t7 < 0) t7 = $realtime; end

  reg [31:0] v, st, rv;
  integer n0;
  // halt at the ROM's reset vector after a system reset (VC_CORERESET): the ROM executes nothing
  task reset_vector_catch;
    begin
      $display("[SWD] before: pad 7 changes %0d, first at %0.3f us; UART2 first start bit at %0.3f us", n7, t7 / 1000.0, t6 / 1000.0);
      mem_wr(32'hE000_EDF0, 32'hA05F_0001);                  // C_DEBUGEN
      mem_wr(32'hE000_EDFC, 32'h0000_0001);                  // DEMCR.VC_CORERESET
      mem_wr(32'hE000_ED0C, 32'h05FA_0004);                  // AIRCR.SYSRESETREQ
      t6 = -1.0;
      #50000;                                                // let the system reset pass
      $display("[SWD] system reset requested at about %0.3f us", $realtime / 1000.0);
      n0 = n7; #400000;
      $display("[SWD] core held for 400 us: pad 7 changes %0d; UART2 start bit since the reset: %0s", n7 - n0, t6 < 0 ? "none" : "yes");
      chkb(n7 - n0 < 32, "host link clock slow while held (no ROM instruction run)");
      chkb(t6 < 0, "UART2 silent while held at the reset vector");
      dp_wr(W_ABORT, 32'h1E, "ABORT");
      dp_rd(R_CTRL, "CTRL/STAT", st);
      dp_wr(W_CSW, 32'h2300_0002, "CSW");
      mem_rd(32'hE000_EDF0, st); $display("[SWD] DHCSR %08h: S_HALT %0d S_RESET_ST %0d", st, st[17], st[25]);
      chkb(st[17], "halted after the system reset (S_HALT)");
      mem_wr(32'hE000_EDF4, 32'd15); mem_rd(32'hE000_EDF0, st); mem_rd(32'hE000_EDF8, v);
      mem_rd(32'h1000_0004, rv); $display("[SWD] the ROM's reset vector %08h, the processor's PC %08h", rv, v);
      chk(v, rv & 32'hFFFF_FFFE, "PC at the ROM's reset vector");
    end
  endtask

  // the flip-flop data memory dead: every flop of its array held at 0 (the list is written by run_swd_gl.sh)
`ifdef SWD_DMEM_FF
  initial if ($test$plusargs("FF_DMEM_DEAD")) begin
`include "swd_dmem_ff.vh"
    $display("[DEADMEM] the flip-flop data memory reads 0 (%0d flops held at 0)", `SWD_DMEM_FF);
  end
`endif
  reg dmem_dead_exp, imem_dead_exp;
  initial begin
    dmem_dead_exp = $test$plusargs("KILL_DMEM") || $test$plusargs("FF_DMEM_DEAD") || $test$plusargs("EXPECT_DMEM_DEAD");
    imem_dead_exp = $test$plusargs("EXPECT_IMEM_DEAD");
    if ($test$plusargs("KILL_DMEM")) $display("[SWD] the data memory dead from time 0 (block models: +OF_DEAD_DFFRAM)");
    if ($test$plusargs("FF_DMEM_DEAD")) $display("[SWD] the data memory dead from time 0 (its flip-flops held at 0)");
    if ($test$plusargs("EXPECT_DMEM_DEAD") || $test$plusargs("EXPECT_IMEM_DEAD"))
      $display("[SWD] expecting a dead %0s%0s", $test$plusargs("EXPECT_DMEM_DEAD") ? "data memory " : "",
               $test$plusargs("EXPECT_IMEM_DEAD") ? "instruction memory" : "");
    if (fprog) $display("[SWD] FLASH_PROG high: the chip is held in reset (control: the port must not answer)");
    $display("[SWD] test %0s", test);
    #300 porb = 1; #200 resetb = 1;                          // the frame's POR, then the reset pad released
    #20000;                                                  // the 64-edge hold (6.4 us) and the ROM's first steps
    if ($value$plusargs("SWD_AT_MS=%d", i)) begin $display("[SWD] the probe waits until %0d ms", i); #(i * 1000000.0); end
    line_reset; out_bits(64'hE79E, 16); line_reset; idle(4);  // JTAG-to-SWD, line reset
    dp_rd(R_IDCODE, "DPIDR", v);
    chk(v, 32'h0BB1_1477, "DPIDR (the debug port's identity)");
    dp_wr(W_ABORT, 32'h1E, "ABORT");
    dp_wr(W_CTRL, 32'h5000_0000, "CTRL/STAT");
    dp_rd(R_CTRL, "CTRL/STAT", st);
    chk(st & 32'hA000_0000, 32'hA000_0000, "power-up acknowledged (CSYSPWRUPACK, CDBGPWRUPACK)");
    dp_wr(W_SELECT, 32'h0, "SELECT");
    dp_wr(W_CSW, 32'h2300_0002, "CSW");
    if (test == "regs") begin
      mem_rd(32'h1000_0000, v); chk(v, 32'h3000_0400, "the ROM's word 0 (stack top of of_boot.ld)");
      mem_rd(32'h4001_F000, v); $display("[SWD] REMAP reads %08h", v);
      mem_rd(32'h6000_0120, v); chk(v, 32'd4, "sensing adc_inst_num at 0x60000120");
      mem_rd(32'h6000_0110, v); chk(v, 32'd4, "adc_clkdiv reset value");
      mem_rd(32'h6000_022C, v); chk(v, 32'd5000000, "rtc_prescale reset value");
      mem_rd(32'h6000_011C, v); chk(v, 32'hF, "adc_inst_en reset value");
      mem_wr(32'h6000_0228, 32'h0);                          // polling off
      mem_wr(32'h6000_0110, 32'd8); mem_rd(32'h6000_0110, v); chk(v, 32'd8, "adc_clkdiv written and read back");
      mem_wr(32'h6000_0110, 32'd4);
      mem_wr(32'h6000_0220, 32'h1);                          // FIFO clear
      mem_wr(32'h6000_0108, 32'h1);                          // trigger one capture
      for (i = 0; i < 40; i = i + 1) begin
        mem_rd(32'h6000_0004, st); if (st[1:0] != 2'b00) i = 40;
      end
      chkb(st[1:0] != 2'b00, "status [1:0]: the FIFO holds the sample");
      mem_rd(32'h6000_000C, v); $display("[SWD] sample word %08h (converters 3..0 in bytes 3..0)", v);
      chkb(^v !== 1'bx, "the sample word is known");
      mem_rd(32'h3000_0000, v); $display("[SWD] data memory word 0 reads %08h", v);
      // halt the processor and read where it is: PC (DCRSR 15) and xPSR (16; IPSR = its low 6 bits, 3 = HardFault)
      mem_wr(32'hE000_EDF0, 32'hA05F_0003);
      mem_rd(32'hE000_EDF0, st); $display("[SWD] DHCSR %08h: S_HALT %0d S_LOCKUP %0d", st, st[17], st[19]);
      chkb(st[17], "halted (S_HALT)");
      mem_wr(32'hE000_EDF4, 32'd15); mem_rd(32'hE000_EDF0, st); mem_rd(32'hE000_EDF8, v);
      $display("[SWD] the processor's PC %08h (S_REGRDY %0d)", v, st[16]);
      mem_wr(32'hE000_EDF4, 32'd16); mem_rd(32'hE000_EDF0, st); mem_rd(32'hE000_EDF8, v);
      $display("[SWD] the processor's xPSR %08h: IPSR %0d (0 thread, 3 HardFault)", v, v[5:0]);
      // a data-memory word through the probe: the pattern back from a working block, 0 from a dead one.
      // Another word is written in between: the memory's bus interface answers a read of the address it
      // has just written from its write buffer, not from the block (seen here: with the block dead, a
      // read straight after the write returned the pattern)
      mem_wr(32'h3000_0000, 32'hA5C3_5A3C); mem_wr(32'h3000_0004, 32'h3C5A_C3A5); mem_rd(32'h3000_0000, v);
      chk(v, dmem_dead_exp ? 32'h0 : 32'hA5C3_5A3C,
          dmem_dead_exp ? "data memory word 0 reads 0 (the dead memory is the data memory)"
                        : "data memory word 0 written and read back");
      // a word of each instruction-memory block (the ROM has stopped: no image, nothing in the memory; it runs
      // from the ROM, so these words are free), each followed by a write elsewhere before the read (the write
      // buffer, above)
      mem_wr(32'h2000_0100, 32'h1234_5678); mem_wr(32'h2000_0104, 32'h8765_4321); mem_rd(32'h2000_0100, v);
      chk(v, imem_dead_exp ? 32'h0 : 32'h1234_5678, imem_dead_exp ? "instruction memory lower block word reads 0 (dead)"
                                                                  : "instruction memory lower block word written and read back");
      mem_wr(32'h2000_0900, 32'h0F1E_2D3C); mem_wr(32'h2000_0904, 32'hC3D2_E1F0); mem_rd(32'h2000_0900, v);
      chk(v, imem_dead_exp ? 32'h0 : 32'h0F1E_2D3C, imem_dead_exp ? "instruction memory upper block word reads 0 (dead)"
                                                                  : "instruction memory upper block word written and read back");
    end else if (test == "vc") begin
      reset_vector_catch;
      // the window's control: clear the catch and resume; the ROM must run (the host link set up, UART2 starts)
      mem_wr(32'hE000_EDFC, 32'h0); mem_wr(32'hE000_EDF0, 32'hA05F_0000);
      n0 = n7; #400000;
      $display("[SWD] the ROM running again for 400 us: pad 7 changes %0d; UART2 start bit since the reset: %0s", n7 - n0, t6 < 0 ? "none" : "yes");
      chkb(n7 - n0 >= 100, "host link clock fast once the ROM runs (the window's control)");
      chkb(t6 >= 0, "UART2 starts once the ROM runs (the window's control)");
    end else if (test == "romless") begin
      reset_vector_catch;
      // BOARD.md's of_start_romless: a program of three instructions (hand-assembled Thumb: ldr r0,=0x60000110;
      // movs r1,#0x55; str r1,[r0]; b .) loaded into the instruction memory, REMAP 0, SP/PC/xPSR through the core's
      // debug registers, resume: it must write 0x55 into adc_clkdiv with no ROM and no stack
      mem_wr(32'h2000_0000, 32'h2155_4801); mem_wr(32'h2000_0004, 32'hE7FE_6001); mem_wr(32'h2000_0008, 32'h6000_0110);
      mem_wr(32'h4001_F000, 32'h0);
      mem_rd(32'h4001_F000, v); chk(v, 32'h0, "REMAP written 0 through SWD");
      mem_rd(32'h0000_0000, v); chk(v, 32'h2155_4801, "address 0 is the instruction memory once REMAP is 0");
      mem_wr(32'hE000_EDF8, 32'h2000_0000); mem_wr(32'hE000_EDF4, 32'h0001_000F);   // PC
      mem_wr(32'hE000_EDF8, 32'h0100_0000); mem_wr(32'hE000_EDF4, 32'h0001_0010);   // xPSR: Thumb
      mem_wr(32'hE000_EDF8, 32'h9000_0200); mem_wr(32'hE000_EDF4, 32'h0001_000D);   // SP: expansion RAM (unused)
      mem_wr(32'hE000_EDFC, 32'h0);
      if (!$test$plusargs("NO_RESUME")) mem_wr(32'hE000_EDF0, 32'hA05F_0001);       // resume, debug still enabled
      else $display("[SWD] NO_RESUME: the resume left out (control)");
      #50000;
      mem_rd(32'h6000_0110, v); chk(v, 32'h55, "ROM-FREE: the program wrote adc_clkdiv");
      mem_wr(32'hE000_EDF0, 32'hA05F_0003);
      mem_wr(32'hE000_EDF4, 32'd15); mem_rd(32'hE000_EDF0, st); mem_rd(32'hE000_EDF8, v);
      chk(v, 32'h2000_0006, "ROM-FREE: halted at the program's loop (PC 0x20000006)");
      mem_rd(32'h3000_0000, v); $display("[SWD] data memory word 0 reads %08h", v);
    end else begin
      $display("[SWD] MISMATCH unknown +SWD_TEST=%0s (regs, vc, romless)", test); nerr = nerr + 1;
    end
    if (line != 0) $display("[SWD] UART2 unfinished line: \"%0s\"", line);
    $display("[SWD] END %0s: %0d errors", test, nerr);
    $finish;
  end
  initial begin #200_000_000 $display("[SWD] TIMEOUT"); $display("[SWD] END %0s: TIMEOUT", test); $finish; end
endmodule
