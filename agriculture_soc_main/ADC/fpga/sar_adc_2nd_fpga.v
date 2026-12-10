`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// sar_adc_2nd_fpga.v
//
// FPGA stand-in for the SECOND sensing peripheral's converter block: module
// sar_adc_2nd, with the ports of ADC/sar_adc_2nd.v. FPGA builds only: it is
// listed in nanosoc/flist/project/accelerator_FPGA.flist in place of
// sar_adc_2nd.v, beside sar_adc_fpga.v, which stands in for the first
// peripheral's sar_adc.
//
// The real sar_adc_2nd is sar_adc under another name with other macros
// (Wrapper/mk_2nd.py), so this one is the first stand-in under that name: it
// instantiates the FPGA's sar_adc (sar_adc_fpga.v) and passes every port
// through. What differs from the first stand-in:
//   - another LFSR seed, so the two peripherals do not return the same sample
//     sequence;
//   - aux, the control bits of the improved macros (their on-chip zero and their
//     input lift: analog functions), goes nowhere. A conversion with a macro's
//     zero switched on returns an LFSR sample like any other, not the zero code
//     the real macro returns: firmware that checks that code is a test of the
//     analog macro, not of this logic.
// The handshake, the conversion and calibration times, the trim read-back and
// the per-instance enables and resets are the first stand-in's (its header).
// -----------------------------------------------------------------------------
module sar_adc_2nd #(
    parameter CLK_DIV  = 4,
    parameter DIV_BITS = 8,
    parameter NUM_ADC_INSTANCES = 1  // converters, 1 or 2 (second peripheral)
)(
    input  wire       clk,
    input  wire       rstn,
    input  wire       en,
    input  wire [NUM_ADC_INSTANCES-1:0] cal,
    input  wire [DIV_BITS-1:0] clk_div,
    input  wire [DIV_BITS-1:0] sample_div,
    input  wire [NUM_ADC_INSTANCES-1:0] inst_en,
    input  wire [NUM_ADC_INSTANCES-1:0] inst_rst,
    input  wire [NUM_ADC_INSTANCES-1:0] trim_ovr_en,
    input  wire [5*NUM_ADC_INSTANCES-1:0] trima_ovr,
    input  wire [5*NUM_ADC_INSTANCES-1:0] trimb_ovr,
    output wire [5*NUM_ADC_INSTANCES-1:0] mac_trima,
    output wire [5*NUM_ADC_INSTANCES-1:0] mac_trimb,
    output wire       valid,
    output wire [8*NUM_ADC_INSTANCES-1:0] result,
    input  wire [1:0] vinp,                  // unused: no analog input
    input  wire [1:0] vinn,                  // unused
    input  wire [5:0] aux                    // unused: analog controls of the macros
);

    wire unused_aux = ^aux;

    sar_adc #(
        .CLK_DIV           (CLK_DIV),
        .DIV_BITS          (DIV_BITS),
        .NUM_ADC_INSTANCES (NUM_ADC_INSTANCES),
        .RAND_SEED         (8'hC3)
    ) u_standin (
        .clk         (clk),
        .rstn        (rstn),
        .en          (en),
        .cal         (cal),
        .clk_div     (clk_div),
        .sample_div  (sample_div),
        .inst_en     (inst_en),
        .inst_rst    (inst_rst),
        .trim_ovr_en (trim_ovr_en),
        .trima_ovr   (trima_ovr),
        .trimb_ovr   (trimb_ovr),
        .mac_trima   (mac_trima),
        .mac_trimb   (mac_trimb),
        .valid       (valid),
        .result      (result),
        .vinp        (vinp),
        .vinn        (vinn)
    );

endmodule
