// Port-only modules for the hard macros (the ADC macros and the DFFRAM blocks),
// compared as black boxes in LVS.
// Verilog and not SPICE so that the bus ranges are explicit: the netlist connects
// buses by concatenation, most significant bit first.
//
// The ADC macros: one module per cell a netlist may name. sar_macro, sar_macro_hv
// and their mirrored variants sar_macro_r, sar_macro_hv_r (ASIC_ours/macros/sar_macro*,
// on the analog team's core, latch inside, one output latch_out); sar_afe is the
// earlier macro (ASIC_ours/macros/sar_afe, comparator outputs outp/outn), kept for
// the layouts built on it. Each port list must be the pin list of the cell's LEF
// (../signoff/check_macro_supplies.py compares them). Supplies: vdda (on the chip
// vccd2), vssa (vssd2) and vref (the net of pad 15; with config.tcl's adc_vref2 the
// second sensing peripheral's macros' on pad 14's); no vdd or vss. A black box is
// compared by its pins only: that each supply pin is on the right rail in the
// LAYOUT is what check_macro_supplies.py reads from the extracted netlist, since
// both sides of an LVS can agree on a wrong rail.
module sar_macro (clk, ctln, ctlp, latch_out, sample, trima, trimb, vdda, vn, vp, vref, vssa);
  input clk;
  input [7:0] ctln;
  input [7:0] ctlp;
  output latch_out;
  input sample;
  input [4:0] trima;
  input [4:0] trimb;
  inout vdda;
  inout vn;
  inout vp;
  inout vref;
  inout vssa;
endmodule

module sar_macro_r (clk, ctln, ctlp, latch_out, sample, trima, trimb, vdda, vn, vp, vref, vssa);
  input clk;
  input [7:0] ctln;
  input [7:0] ctlp;
  output latch_out;
  input sample;
  input [4:0] trima;
  input [4:0] trimb;
  inout vdda;
  inout vn;
  inout vp;
  inout vref;
  inout vssa;
endmodule

module sar_macro_hv (clk, ctln, ctlp, latch_out, sample, trima, trimb, vdda, vn, vp, vref, vssa);
  input clk;
  input [7:0] ctln;
  input [7:0] ctlp;
  output latch_out;
  input sample;
  input [4:0] trima;
  input [4:0] trimb;
  inout vdda;
  inout vn;
  inout vp;
  inout vref;
  inout vssa;
endmodule

module sar_macro_hv_r (clk, ctln, ctlp, latch_out, sample, trima, trimb, vdda, vn, vp, vref, vssa);
  input clk;
  input [7:0] ctln;
  input [7:0] ctlp;
  output latch_out;
  input sample;
  input [4:0] trima;
  input [4:0] trimb;
  inout vdda;
  inout vn;
  inout vp;
  inout vref;
  inout vssa;
endmodule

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

// sar_macro_z: written by signoff/cf_blackbox.py from the macro's LEF
module sar_macro_z (clk, ctln, ctlp, latch_out, sample, samplep, samplez, trima, trimb, vdda, vn, vp, vref, vssa);
  input clk;
  input [7:0] ctln;
  input [7:0] ctlp;
  output latch_out;
  input sample;
  input samplep;
  input samplez;
  input [4:0] trima;
  input [4:0] trimb;
  inout vdda;
  inout vn;
  inout vp;
  inout vref;
  inout vssa;
endmodule

// sar_macro_z_r: written by signoff/cf_blackbox.py from the macro's LEF
module sar_macro_z_r (clk, ctln, ctlp, latch_out, sample, samplep, samplez, trima, trimb, vdda, vn, vp, vref, vssa);
  input clk;
  input [7:0] ctln;
  input [7:0] ctlp;
  output latch_out;
  input sample;
  input samplep;
  input samplez;
  input [4:0] trima;
  input [4:0] trimb;
  inout vdda;
  inout vn;
  inout vp;
  inout vref;
  inout vssa;
endmodule

// sar_macro_g: written by signoff/cf_blackbox.py from the macro's LEF
module sar_macro_g (clk, ctln, ctlp, latch_out, lift, sample, trima, trimb, vdda, vn, vp, vref, vssa);
  input clk;
  input [7:0] ctln;
  input [7:0] ctlp;
  output latch_out;
  input [1:0] lift;
  input sample;
  input [4:0] trima;
  input [4:0] trimb;
  inout vdda;
  inout vn;
  inout vp;
  inout vref;
  inout vssa;
endmodule

// sar_macro_g_r: written by signoff/cf_blackbox.py from the macro's LEF
module sar_macro_g_r (clk, ctln, ctlp, latch_out, lift, sample, trima, trimb, vdda, vn, vp, vref, vssa);
  input clk;
  input [7:0] ctln;
  input [7:0] ctlp;
  output latch_out;
  input [1:0] lift;
  input sample;
  input [4:0] trima;
  input [4:0] trimb;
  inout vdda;
  inout vn;
  inout vp;
  inout vref;
  inout vssa;
endmodule

// sar_macro_zg: written by signoff/cf_blackbox.py from the macro's LEF
module sar_macro_zg (clk, ctln, ctlp, latch_out, lift, sample, samplep, samplez, trima, trimb, vdda, vn, vp, vref, vssa);
  input clk;
  input [7:0] ctln;
  input [7:0] ctlp;
  output latch_out;
  input [1:0] lift;
  input sample;
  input samplep;
  input samplez;
  input [4:0] trima;
  input [4:0] trimb;
  inout vdda;
  inout vn;
  inout vp;
  inout vref;
  inout vssa;
endmodule

// sar_macro_zg_r: written by signoff/cf_blackbox.py from the macro's LEF
module sar_macro_zg_r (clk, ctln, ctlp, latch_out, lift, sample, samplep, samplez, trima, trimb, vdda, vn, vp, vref, vssa);
  input clk;
  input [7:0] ctln;
  input [7:0] ctlp;
  output latch_out;
  input [1:0] lift;
  input sample;
  input samplep;
  input samplez;
  input [4:0] trima;
  input [4:0] trimb;
  inout vdda;
  inout vn;
  inout vp;
  inout vref;
  inout vssa;
endmodule

// sar_macro_zg2: written by signoff/cf_blackbox.py from the macro's LEF
module sar_macro_zg2 (clk, ctln, ctlp, latch_out, lift, sample, samplep, samplez, trima, trimb, vdda, vn, vp, vref, vssa);
  input clk;
  input [7:0] ctln;
  input [7:0] ctlp;
  output latch_out;
  input [1:0] lift;
  input sample;
  input samplep;
  input samplez;
  input [4:0] trima;
  input [4:0] trimb;
  inout vdda;
  inout vn;
  inout vp;
  inout vref;
  inout vssa;
endmodule

// sar_macro_zg2_r: written by signoff/cf_blackbox.py from the macro's LEF
module sar_macro_zg2_r (clk, ctln, ctlp, latch_out, lift, sample, samplep, samplez, trima, trimb, vdda, vn, vp, vref, vssa);
  input clk;
  input [7:0] ctln;
  input [7:0] ctlp;
  output latch_out;
  input [1:0] lift;
  input sample;
  input samplep;
  input samplez;
  input [4:0] trima;
  input [4:0] trimb;
  inout vdda;
  inout vn;
  inout vp;
  inout vref;
  inout vssa;
endmodule

// sar_macro_zg4: written by signoff/cf_blackbox.py from the macro's LEF
module sar_macro_zg4 (clk, ctln, ctlp, latch_out, lift, sample, samplep, samplez, trima, trimb, vdda, vn, vp, vref, vssa);
  input clk;
  input [7:0] ctln;
  input [7:0] ctlp;
  output latch_out;
  input [1:0] lift;
  input sample;
  input samplep;
  input samplez;
  input [4:0] trima;
  input [4:0] trimb;
  inout vdda;
  inout vn;
  inout vp;
  inout vref;
  inout vssa;
endmodule

// sar_macro_zg4_r: written by signoff/cf_blackbox.py from the macro's LEF
module sar_macro_zg4_r (clk, ctln, ctlp, latch_out, lift, sample, samplep, samplez, trima, trimb, vdda, vn, vp, vref, vssa);
  input clk;
  input [7:0] ctln;
  input [7:0] ctlp;
  output latch_out;
  input [1:0] lift;
  input sample;
  input samplep;
  input samplez;
  input [4:0] trima;
  input [4:0] trimb;
  inout vdda;
  inout vn;
  inout vp;
  inout vref;
  inout vssa;
endmodule
