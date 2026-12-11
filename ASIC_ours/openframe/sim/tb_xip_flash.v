// =====================================================================
// tb_xip_flash.v -- the flash read block (../rtl/of_xip_flash.v with PicoRV32's spimemio) against the board's
// flash model (spiflash_model.v, with its timing checks), driven as the bus drives it. run_xip_unit.sh runs it
// (Icarus Verilog; no licence).
//
// Checks: the block answers at once and leaves the pads alone while the hand-over is off; the control register
// takes only a write with the key; then every word read equals the flash's contents: in sequence, after jumps, the
// same word twice, with and without idle cycles between transfers, across a switch off and on again and across a
// system reset in the middle of a read; a write to the window changes nothing; the wait states are counted; the
// flash model reports no timing error. +BREAK=<n> is the negative control: n = 1 the flash returns one wrong bit
// in its first reads (spiflash_model's OF_FLASH_BAD_READS, set by the runner), n = 2 the bench expects a wrong
// word. Either way the bench must then say FAIL.
// =====================================================================
`timescale 1ns/1ps
module tb_xip_flash;
  reg         clk = 1'b0, rstn = 1'b0;
  reg         hsel = 1'b0, htrans1 = 1'b0, hwrite = 1'b0;
  reg  [27:0] haddr = 28'd0;
  reg  [31:0] hwdata = 32'd0;
  wire        hreadyout;
  wire [31:0] hrdata;
  wire        xip_en, csb, sck, mosi, miso;
  real        half = 50.0;                      // the board's 10 MHz
  always #(half) clk = ~clk;

  of_xip_flash dut (
    .HCLK(clk), .HRESETn(rstn), .HSEL(hsel), .HADDR(haddr), .HTRANS1(htrans1), .HWRITE(hwrite),
    .HREADY(hreadyout), .HWDATA(hwdata), .HREADYOUT(hreadyout), .HRDATA(hrdata),
    .XIP_EN(xip_en), .FLASH_CSB(csb), .FLASH_SCK(sck), .FLASH_MOSI(mosi), .FLASH_MISO(miso));

  // the wrapper's hand-over: the pads are the block's only while xip_en is 1 (else the select has its pull-up)
  wire pad_csb = xip_en ? csb : 1'b1;
  wire pad_sck = xip_en ? sck : 1'b0;
  wire pad_io0 = xip_en ? mosi : 1'b0;
  spiflash_model #(.FILE("flash.hex"), .TIMING_CHECKS(1)) u_flash (.csb(pad_csb), .clk(pad_sck), .io0(pad_io0), .io1(miso), .io2(1'b1), .io3(1'b1));
  pulldown (miso);                              // a released data line reads 0 here

  integer errors = 0, checks = 0, brk = 0, waits, max_seq = 0, max_jump = 0, n_csb_falls = 0;
  reg [31:0] got;
  always @(negedge pad_csb) n_csb_falls = n_csb_falls + 1;

  function [31:0] expect_word (input [23:0] a);
    reg [15:0] b;
    begin
      b = {a[15:2], 2'b00};
      expect_word = {u_flash.mem[b + 3], u_flash.mem[b + 2], u_flash.mem[b + 1], u_flash.mem[b]};
    end
  endfunction

  // one transfer; idle = 0 leaves no idle cycle before it (the address phase overlaps the last data phase)
  task ahb (input wr, input [27:0] a, input [31:0] wd, output [31:0] rd, output integer nwait);
    begin
      hsel <= 1'b1; htrans1 <= 1'b1; hwrite <= wr; haddr <= a;
      @(posedge clk); while (!hreadyout) @(posedge clk);
      hsel <= 1'b0; htrans1 <= 1'b0; hwrite <= 1'b0; hwdata <= wd;
      nwait = 0;
      @(posedge clk); while (!hreadyout) begin nwait = nwait + 1; @(posedge clk); end
      rd = hrdata;
    end
  endtask
  task rd_chk (input [23:0] a, input [8*24-1:0] what, input jump);
    reg [31:0] want;
    begin
      ahb(1'b0, {4'h0, a}, 32'd0, got, waits);
      want = expect_word(a) ^ ((brk == 2 && a == 24'h002040) ? 32'h00010000 : 32'h0);
      checks = checks + 1;
      if (got !== want) begin
        errors = errors + 1;
        if (errors <= 10) $display("FAIL %0s: flash 0x%06h reads %08h, expected %08h (%0d wait cycles)", what, a, got, want, waits);
      end
      if (jump) begin if (waits > max_jump) max_jump = waits; end
      else if (waits > max_seq) max_seq = waits;
    end
  endtask
  task chk (input ok, input [8*60-1:0] what);
    begin
      checks = checks + 1;
      if (!ok) begin errors = errors + 1; $display("FAIL %0s", what); end
    end
  endtask

  // Transfers with no idle cycle between them, as the processor makes them: the address phase of each is in the
  // last cycle of the data phase before it. kind: 0 the next word, 1 the same word, 2 anywhere, 3 the word before.
  reg [23:0] b_addr [0:63];
  integer    b_n;
  task burst;
    integer k;
    reg [31:0] want;
    begin
      hsel <= 1'b1; htrans1 <= 1'b1; hwrite <= 1'b0; haddr <= {4'h0, b_addr[0]};
      @(posedge clk); while (!hreadyout) @(posedge clk);
      for (k = 0; k < b_n; k = k + 1) begin
        if (k + 1 < b_n) haddr <= {4'h0, b_addr[k + 1]};
        else begin hsel <= 1'b0; htrans1 <= 1'b0; end
        @(posedge clk); while (!hreadyout) @(posedge clk);
        want = expect_word(b_addr[k]);
        checks = checks + 1;
        if (hrdata !== want) begin
          errors = errors + 1;
          if (errors <= 10) $display("FAIL burst: transfer %0d of %0d, flash 0x%06h reads %08h, expected %08h", k, b_n, b_addr[k], hrdata, want);
        end
      end
    end
  endtask

  integer i, j, n0;
  reg [23:0] a;
  initial begin
    if ($value$plusargs("BREAK=%d", brk)) ;
    if ($value$plusargs("HALF=%f", half)) ;
    repeat (5) @(posedge clk); rstn = 1'b1; repeat (3) @(posedge clk);

    // hand-over off: at once, zero, nothing on the pads
    ahb(1'b0, 28'h0002000, 32'd0, got, waits);
    chk(got === 32'd0 && waits == 0, "hand-over off: a read of the window returns 0 at once");
    ahb(1'b0, 28'h8000000, 32'd0, got, waits);
    chk(got === 32'd0 && xip_en === 1'b0, "the control register reads 0 after reset");
    ahb(1'b1, 28'h8000000, 32'h00000001, got, waits);
    ahb(1'b1, 28'h8000000, 32'h58495101, got, waits);
    ahb(1'b0, 28'h8000000, 32'd0, got, waits);
    chk(got === 32'd0 && xip_en === 1'b0, "a write without the key does not switch the hand-over on");
    ahb(1'b1, 28'h0002000, 32'h58495001, got, waits);
    chk(xip_en === 1'b0, "a write of the key to the window (not the register) does nothing");
    chk(n_csb_falls == 0, "nothing moved on the flash's select while the hand-over was off");

    // on: the write, and a read in the very next cycle (no idle cycle: the controller is still starting)
    hsel <= 1'b1; htrans1 <= 1'b1; hwrite <= 1'b1; haddr <= 28'h8000000;
    @(posedge clk);
    hwrite <= 1'b0; haddr <= 28'h0002010; hwdata <= 32'h58495001;
    @(posedge clk);
    hsel <= 1'b0; htrans1 <= 1'b0;
    waits = 0; @(posedge clk); while (!hreadyout) begin waits = waits + 1; @(posedge clk); end
    chk(hrdata === expect_word(24'h002010), "the first read, begun in the cycle of the switch-on, returns the flash's word");
    $display("first read after the switch-on: %0d wait cycles (0xFF, 0xAB, 0x03, address, four bytes)", waits);
    ahb(1'b0, 28'h8000000, 32'd0, got, waits);
    chk(got === 32'd1 && xip_en === 1'b1, "the control register reads 1");

    // in sequence, as a program is fetched
    rd_chk(24'h002000, "jump", 1);
    for (i = 1; i < 64; i = i + 1) rd_chk(24'h002000 + 4 * i, "sequence", 0);
    // jumps: back, far, the same word twice, the word before, unaligned addresses (the word is the aligned one)
    rd_chk(24'h002000, "jump back", 1);
    rd_chk(24'h002000, "same word", 1);
    rd_chk(24'h00F000, "far jump", 1);
    rd_chk(24'h00F004, "sequence", 0);
    rd_chk(24'h00F000, "word before", 1);
    rd_chk(24'h002041, "byte address", 1);
    rd_chk(24'h002046, "halfword address", 0);
    rd_chk(24'h000000, "flash address 0", 1);
    rd_chk(24'h00FFFC, "last word of the model", 1);
    a = 24'h002040; rd_chk(a, "marked word", 1);
    for (i = 0; i < 200; i = i + 1) begin
      a = ($random & 24'h00FFFC);
      rd_chk(a, "random", 1);
      if ($random & 1) rd_chk(a + 4, "random + 4", 0);
      if (($random & 7) == 0) repeat ($random & 31) @(posedge clk);     // idle cycles: the controller reads ahead
    end
    // bursts without idle cycles: straight runs, and mixes of next / same / anywhere / the word before
    for (i = 0; i < 16; i = i + 1) b_addr[i] = 24'h004000 + 4 * i;
    b_n = 16; burst;
    for (j = 0; j < 150; j = j + 1) begin
      b_n = 2 + ($random & 15);
      a = $random & 24'h00FFFC;
      for (i = 0; i < b_n; i = i + 1) begin
        case ($random & 7)
          0, 1, 2, 3: a = a + 4;
          4:          a = a;
          5, 6:       a = $random & 24'h00FFFC;
          7:          a = a - 4;
        endcase
        b_addr[i] = a & 24'h00FFFC;
      end
      burst;
      if (($random & 3) == 0) repeat ($random & 127) @(posedge clk);
    end
    // a write to the window changes nothing and does not wait
    ahb(1'b1, 28'h0002040, 32'hDEADBEEF, got, waits);
    chk(waits == 0, "a write to the window does not wait");
    rd_chk(24'h002040, "after a write", 1);

    // off: the select goes high and stays; reads return 0; on again: reads are right again
    ahb(1'b1, 28'h8000000, 32'h58495000, got, waits);
    repeat (4) @(posedge clk);
    chk(xip_en === 1'b0 && pad_csb === 1'b1, "switched off: the select is high");
    n0 = n_csb_falls;
    ahb(1'b0, 28'h0002040, 32'd0, got, waits);
    chk(got === 32'd0 && waits == 0 && n_csb_falls == n0, "switched off: a read returns 0 at once, the flash is left alone");
    ahb(1'b1, 28'h8000000, 32'h58495001, got, waits);
    rd_chk(24'h002100, "on again", 1);
    rd_chk(24'h002104, "on again, sequence", 0);

    // a system reset in the middle of a read: the block is off afterwards and works when switched on
    hsel <= 1'b1; htrans1 <= 1'b1; hwrite <= 1'b0; haddr <= 28'h0003000;
    @(posedge clk); hsel <= 1'b0; htrans1 <= 1'b0;
    repeat (37) @(posedge clk);
    rstn = 1'b0; repeat (3) @(posedge clk); #7 rstn = 1'b1; repeat (3) @(posedge clk);
    chk(xip_en === 1'b0 && hreadyout === 1'b1 && pad_csb === 1'b1, "reset during a read: off, ready, the select high");
    ahb(1'b1, 28'h8000000, 32'h58495001, got, waits);
    rd_chk(24'h003000, "after the reset", 1);
    for (i = 1; i < 8; i = i + 1) rd_chk(24'h003000 + 4 * i, "after the reset", 0);

    // The flash left in its deep power-down when the hand-over is switched on. The controller's own 0xAB wakes
    // it, but its first read command follows inside the part's wake-up time and is not heard: the first read
    // returns what the released data line holds (0 here), not the flash's word. A read at another address
    // after that time is a new command and is right. (The boot ROM wakes the flash itself long before it
    // switches the hand-over on; a debug probe's procedure makes the first read a dummy: of_start_xip.)
    ahb(1'b1, 28'h8000000, 32'h58495000, got, waits);
    repeat (4) @(posedge clk);
    force u_flash.powered = 1'b0; #1 release u_flash.powered;
    ahb(1'b1, 28'h8000000, 32'h58495001, got, waits);
    ahb(1'b0, 28'h0005000, 32'd0, got, waits);
    if (half >= 15.0)       // (at 30 ns and slower the command byte ends inside the 3 us)
      chk(got !== expect_word(24'h005000), "asleep at the hand-over: the first read is not heard by the flash");
    repeat (60) @(posedge clk);
    rd_chk(24'h002000, "asleep: after a jump", 1);
    rd_chk(24'h002004, "asleep: sequence", 0);
    rd_chk(24'h005000, "asleep: the first word again", 1);

    chk(u_flash.timing_errors == 0, "the flash model's timing checks");
    $display("wait cycles: at most %0d for the next word in sequence, at most %0d after a jump; flash commands: %0d read commands",
             max_seq, max_jump, u_flash.reads);
    if (errors == 0) $display("XIP_UNIT: PASS (%0d checks, clock %0.0f ns)", checks, 2.0 * half);
    else             $display("XIP_UNIT: FAIL (%0d of %0d checks)", errors, checks);
    $finish;
  end
  initial begin #200000000; $display("XIP_UNIT: FAIL (timeout: the bus is stuck)"); $finish; end
endmodule
