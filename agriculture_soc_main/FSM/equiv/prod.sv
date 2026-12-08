`timescale 1ns/1ps
// Product of the two FSMs on shared inputs, for the exhaustive reachable-state comparison.
module prod #(parameter integer TMO = 7) (
    input  wire clk, rstn, sample_trig, fifo_full, adc_valid,
    output wire w1, en1, ff1, to1, w2, en2, ff2, to2,
    output wire [2:0] s1, s2v, output wire [4:0] s2, f1, f2, output wire [31:0] c1, c2
);
    wc_2026  #(.CONV_TIMEOUT(TMO)) u1 (.clk(clk), .rstn(rstn), .sample_trig(sample_trig), .fifo_full(fifo_full),
        .fifo_write_en(w1), .adc_en(en1), .adc_valid(adc_valid), .err_fifo_full(ff1), .err_adc_timeout(to1));
    wc_v1core #(.CONV_TIMEOUT(TMO)) u2 (.clk(clk), .rstn(rstn), .sample_trig(sample_trig), .fifo_full(fifo_full),
        .fifo_write_en(w2), .adc_en(en2), .adc_valid(adc_valid), .err_fifo_full(ff2), .err_adc_timeout(to2));
    // the registers of both, read by the harness (simulation only)
    assign s1 = u1.state;
    assign s2 = u2.current_state;
    assign s2v = u2.state;
    assign c1 = 32'(u1.tmo_cnt);
    assign c2 = 32'(u2.tmo_cnt);
    assign f1 = {u1.adc_quiet, u1.adc_valid_q, u1.tmo_q, u1.err_fifo_full, u1.err_adc_timeout};
    assign f2 = {u2.adc_quiet, u2.adc_valid_q, u2.tmo_q, u2.err_fifo_full, u2.err_adc_timeout};
endmodule
