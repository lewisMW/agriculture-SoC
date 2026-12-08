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
// =====================================================================
`timescale 1ns/1ps
module of_xip_board;
`define XB_TB   nanosoc_tb
`define XB_PADS nanosoc_tb.u_nanosoc_chip_pads
  wire       oeb = `XB_PADS.gpio_oeb[37];
  wire       out = `XB_PADS.gpio_out[37];
  wire [2:0] dm  = {`XB_PADS.gpio_dm2[37], `XB_PADS.gpio_dm1[37], `XB_PADS.gpio_dm0[37]};
  wire       drv = (oeb === 1'b0) && (dm !== 3'b000) && (dm !== 3'b001);
  wire       lvl = drv ? out : 1'b0;            // P1[14] is GPIO 37
  integer    n_low = 0;
  initial if ($test$plusargs("OF_IO3_LOW") || $test$plusargs("OF_IO3_NODRIVE")) begin
    force `XB_TB.P1[14] = lvl;
    $display("[XIPBOARD] the flash's IO3 (GPIO 37) reads 0 whenever the chip does not drive it");
  end
`ifdef OF_RTL_SIM
  wire xip_en = `XB_PADS.u_openframe.xip_en;
  always @(xip_en) if ($test$plusargs("OF_IO3_NODRIVE")) begin
    if (xip_en === 1'b1) begin
      force `XB_PADS.u_openframe.gpio_oeb[37] = 1'b1;
      $display("[XIPBOARD] control: the wrapper's drive of GPIO 37 taken away while the flash read block has the pads, at %0t", $time);
    end else release `XB_PADS.u_openframe.gpio_oeb[37];
  end
`endif
  // how often the flash was clocked while held (its select low, IO3 low): 0 in a good run
  always @(posedge `XB_TB.P1[9]) if (`XB_TB.P1[8] === 1'b0 && `XB_TB.P1[14] === 1'b0) n_low = n_low + 1;
  final $display("[XIPBOARD] at the end: the flash was clocked %0d times while its IO3 (hold) was low", n_low);
endmodule
