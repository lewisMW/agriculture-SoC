// =====================================================================
// of_xip_board.sv -- the board's side of the flash's IO3 (its hold input in plain SPI mode on a part whose
// quad-enable bit is 0), for the runs of a program from the flash (run_board_sim.sh XIP_IO3=): one more top
// module beside the testbench.
//
// On the development board the flash's IO2 and IO3 reach GPIO 36 and 37 and nothing else: no pull-up. While the
// chip does not drive them they float, and a hold input that floats low stops the flash from answering. The
// boot ROM drives both high while it reads the flash through port pins; the wrapper drives both high while the
// flash read block has the pads (OF_HARDEN_XIP). This module makes the floating level the bad one, so that a run
// passes only because the chip drives the pin:
//   +OF_IO3_LOW       GPIO 37 (the flash's IO3) reads 0 whenever the chip does not drive it
//   +OF_IO3_NODRIVE   the control (RTL only): as +OF_IO3_LOW, and while the flash read block has the pads the
//                     wrapper's drive of GPIO 37 is taken away (its oeb forced to 1). The flash is then held
//                     for every read through the block, and no program can be started from it.
//   +OF_FLASH_GONE=<0|1>  no flash on the board: its data line (GPIO 42, IO1) reads the level given whatever
//                     the chip asks, which is what a floating line that happens to hold that level does
//   +OF_ROM_TIMES     (RTL) prints when things happen, in clock cycles from the end of the reset pin's pulse:
//                     the flash's first select, every "look" (a select that lasts 100 clocks or more), the
//                     last select's end, and REMAP's fall (the ROM starts a program, or stops). For comparing
//                     two boot ROMs to the cycle.
// =====================================================================
`timescale 1ns/1ps
module of_xip_board;
`define XB_TB   nanosoc_tb
`define XB_PADS nanosoc_tb.u_nanosoc_chip_pads
  // (the flash's pins are named where the flash model is connected, in the frame model: its own P1 bus)
  wire       oeb = `XB_PADS.gpio_oeb[37];
  wire       out = `XB_PADS.gpio_out[37];
  wire [2:0] dm  = {`XB_PADS.gpio_dm2[37], `XB_PADS.gpio_dm1[37], `XB_PADS.gpio_dm0[37]};
  wire       drv = (oeb === 1'b0) && (dm !== 3'b000) && (dm !== 3'b001);
  wire       lvl = drv ? out : 1'b0;            // P1[14] is GPIO 37
  integer    n_low = 0;
  initial if ($test$plusargs("OF_IO3_LOW") || $test$plusargs("OF_IO3_NODRIVE")) begin
    force `XB_PADS.P1[14] = lvl;
    $display("[XIPBOARD] the flash's IO3 (GPIO 37) reads 0 whenever the chip does not drive it");
  end
`ifdef OF_RTL_SIM
  wire xip_en = `XB_PADS.u_openframe.xip_en;
  always @(xip_en) if ($test$plusargs("OF_IO3_NODRIVE")) begin
    if (xip_en === 1'b1) begin
      force `XB_PADS.gpio_oeb[37] = 1'b1;       // (the frame's own net: what its pad and this module read)
      $display("[XIPBOARD] control: the wrapper's drive of GPIO 37 taken away while the flash read block has the pads, at %0t", $time);
    end else release `XB_PADS.gpio_oeb[37];
  end
`endif
  // ------------------------------------------------------------ no flash on the board
  integer gone = -1;
  initial if ($value$plusargs("OF_FLASH_GONE=%d", gone)) begin
    force `XB_PADS.P1[11] = gone[0];
    $display("[XIPBOARD] no flash: whatever is asked, the data line (GPIO 42) reads %0d", gone[0]);
  end
`ifdef OF_RTL_SIM
  // ------------------------------------------------------------ when things happen
  wire     clk   = `XB_TB.CLK;
  wire     nrst  = `XB_TB.NRST;
  wire     csb   = `XB_PADS.P1[8];
  wire     remap = `XB_PADS.u_openframe.u_nanosoc_chip.u_system.SYSIO_REMAP_CTRL;
  integer  cyc = 0, n_sel = 0, n_look = 0, t_sel = 0, t_first = -1, t_last = -1;
  reg      times = 1'b0;
  initial times = $test$plusargs("OF_ROM_TIMES");
  always @(posedge clk) if (nrst === 1'b1) cyc = cyc + 1; else cyc = 0;
  always @(negedge csb) if (times && nrst === 1'b1) begin
    n_sel = n_sel + 1; t_sel = cyc;
    if (t_first < 0) begin t_first = cyc; $display("[XIPBOARD] cycle %0d: the flash's first select", cyc); end
  end
  always @(posedge csb) if (times && nrst === 1'b1 && n_sel > 0) begin
    t_last = cyc;
    if (cyc - t_sel >= 100) begin
      n_look = n_look + 1;
      $display("[XIPBOARD] cycle %0d to %0d: a select of %0d cycles (number %0d of that length)", t_sel, cyc, cyc - t_sel, n_look);
    end
  end
  always @(negedge remap) if (times && nrst === 1'b1)
    $display("[XIPBOARD] cycle %0d: REMAP fell (the ROM starts a program, or stops); %0d selects of the flash so far, the last ended at cycle %0d", cyc, n_sel, t_last);
`endif
  // how often the flash was clocked while held (its select low, IO3 low): 0 in a good run
  always @(posedge `XB_PADS.P1[9]) if (`XB_PADS.P1[8] === 1'b0 && `XB_PADS.P1[14] === 1'b0) n_low = n_low + 1;
  final $display("[XIPBOARD] at the end: the flash was clocked %0d times while its IO3 (hold) was low", n_low);
endmodule
