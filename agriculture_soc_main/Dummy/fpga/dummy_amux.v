`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// Dummy/fpga/dummy_amux.v
//
// FPGA stand-in for Dummy/dummy_amux.v: same module name and ports. FPGA builds
// only, listed in nanosoc/flist/project/accelerator_FPGA.flist in place of
// the original. Outside SIMULATION the original has an empty body, which
// Vivado keeps as a black box, and opt_design then stops with DRC INBB-3.
// This version has a body, so it synthesises to nothing.
// ANALOG_PASSTHROUGH is driven low. On an FPGA nothing reads it: the sar_adc
// stand-in (ADC/fpga/sar_adc_fpga.v) ignores its analog input.
// -----------------------------------------------------------------------------
module dummy_amux
#(
    parameter AMUX_INPUTS = 4
)
(
    input  wire [$clog2(AMUX_INPUTS)-1:0] INPUT_SEL,
    output wire ANALOG_PASSTHROUGH,
    input  wire clk,
    input  wire reset
);
    wire unused_amux = &{1'b0, INPUT_SEL, clk, reset};
    assign ANALOG_PASSTHROUGH = 1'b0;
endmodule
