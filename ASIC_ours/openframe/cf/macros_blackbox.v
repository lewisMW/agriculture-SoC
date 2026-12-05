// Port-only modules for the hard macros (the ADC front end and the DFFRAM
// blocks), compared as black boxes in LVS.
// Verilog and not SPICE so that the bus ranges are explicit: the netlist connects
// buses by concatenation, most significant bit first.
//
// sar_afe: the port list must be the pin list of ASIC_ours/macros/sar_afe/sar_afe.lef
// (../signoff/check_macro_supplies.py compares the two). Supplies: vdda (on the
// chip vccd2), vssa (vssd2) and vref (the net of pad 15); the macro has no vdd
// or vss. A black box is compared by its pins only: that each supply pin is on
// the right rail in the LAYOUT is what check_macro_supplies.py reads from the
// extracted netlist, since both sides of an LVS can agree on a wrong rail.
module sar_afe (clk, ctln, ctlp, outn, outp, sample, trima, trimb, vdda, vinn, vinp, vref, vssa);
  input clk;
  input [7:0] ctln;
  input [7:0] ctlp;
  output outn;
  output outp;
  input sample;
  input [4:0] trima;
  input [4:0] trimb;
  inout vdda;
  inout vinn;
  inout vinp;
  inout vref;
  inout vssa;
endmodule

module DFFRAM512x32 (CLK, WE0, EN0, A0, Di0, Do0, VPWR, VGND);
  input CLK;
  input [3:0] WE0;
  input EN0;
  input [8:0] A0;
  input [31:0] Di0;
  output [31:0] Do0;
  inout VPWR;
  inout VGND;
endmodule

module DFFRAM256x32 (CLK, WE0, EN0, A0, Di0, Do0, VPWR, VGND);
  input CLK;
  input [3:0] WE0;
  input EN0;
  input [7:0] A0;
  input [31:0] Di0;
  output [31:0] Do0;
  inout VPWR;
  inout VGND;
endmodule

module DFFRAM128x32 (CLK, WE0, EN0, A0, Di0, Do0, VPWR, VGND);
  input CLK;
  input [3:0] WE0;
  input EN0;
  input [6:0] A0;
  input [31:0] Di0;
  output [31:0] Do0;
  inout VPWR;
  inout VGND;
endmodule
