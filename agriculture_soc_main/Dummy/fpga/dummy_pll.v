`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// Dummy/fpga/dummy_pll.v
//
// FPGA stand-in for Dummy/dummy_pll.v: same module name and ports. FPGA builds
// only, listed in nanosoc/flist/project/accelerator_FPGA.flist in place of
// the original. Outside SIMULATION the original has an empty body, which
// Vivado keeps as a black box, and opt_design then stops with DRC INBB-3.
// This version has a body, so it synthesises to nothing.
// No outputs; PLL_CONTROL still reads back from the wrapper register.
// -----------------------------------------------------------------------------
module dummy_pll #(
    parameter DATA_WIDTH = 32
)(
    input wire [DATA_WIDTH - 1 : 0] PLL_CONTROL,
    input wire clk,
    input wire reset
);
    wire unused_pll = &{1'b0, PLL_CONTROL, clk, reset};
endmodule
