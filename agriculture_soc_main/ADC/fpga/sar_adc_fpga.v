`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// sar_adc_fpga.v
//
// FPGA stand-in for the SAR ADC: module sar_adc, with the ports of
// ADC/sar_adc.v. FPGA builds only: it is listed in
// nanosoc/flist/project/accelerator_FPGA.flist in place of sar_adc.v,
// sar_comp_latch.v and sarlogic.
//
// The real sar_adc cannot go into an FPGA. It needs the sar_afe analog macro
// (CDACs and comparator) and two sky130 nand2 cells for its comparator latch,
// and a cross-coupled latch built from FPGA logic would be a combinational loop.
//
// Behaviour, compared with the real converter:
//   - en / valid / result follow the same handshake. A conversion starts when
//     en is high and the converter is idle; valid falls as it starts and rises
//     when it completes, and result holds until the next one completes. With
//     en high on the clock edge that raises valid (sarlogic's sDone edge), the
//     next conversion starts at once, as in sarlogic: valid stays high for one
//     ADC clock period (2 x N cycles of clk), then falls, and that conversion
//     has no start period. wrapper_control_2 only sees valid through the
//     wrapper's synchroniser, so adc_en is always still high there and every
//     sample is followed by one conversion nobody asked for, as on the real
//     converter. adc_apb_wrapper_rev2 synchronises valid and captures result on
//     its rising edge, as it does for the real converter.
//   - The conversion takes as long as the real one: N is clk_div (CLK_DIV when
//     clk_div is 0) and an ADC clock period is 2 x N cycles of clk. From idle
//     a conversion is one period to start, the sampling period, then 9 periods
//     (8 bit decisions and done): 11 periods, as in sarlogic. Back to back
//     (no start period) it is 10, counted from one valid rise to the next.
//     The sampling period uses sample_div in place of N when sample_div is not
//     0. A calibration is one period to start, 41 periods with sample high
//     (sample_div, as in the real converter), and done.
//     There is no divided clock: the stand-in counts cycles of clk, so it has
//     no second clock domain.
//   - The samples come from an 8-bit LFSR (x^8+x^6+x^5+x^4+1, as
//     Dummy/dummy_adc.v), not from an analog input: vinp/vinn are ignored.
//   - A calibration returns 0x00, as the real converter's does
//     (sensing_cal_test checks it). There is no trim search.
//   - Several instances (NUM_ADC_INSTANCES, ADC/extra_adc_instances.md): one
//     engine stands for all of them, as the real ones run in step. A capture
//     lasts a calibration if any active instance calibrates (as the barrier
//     makes it on the chip). Lane i is a code of its own (the LFSR value with
//     a per-lane constant XORed in), 0x00 for a calibration, 0x00 when the
//     instance is not active (inst_en low or inst_rst high). With no instance
//     active valid stays low, so a capture times out as on the chip.
//     With one instance it behaves as before these ports existed.
//   - Trim read-back and override (mac_trima, mac_trimb, trim_ovr_en,
//     trima_ovr, trimb_ovr): there is no trim, so the read-back shows the
//     codes the real converter has after reset (sarlogic's trima 16, so the
//     macro's trima 15 and trimb 16), or the override where it is enabled, as
//     on the chip.
// -----------------------------------------------------------------------------
module sar_adc #(
    parameter CLK_DIV   = 4,     // N when the clk_div port is 0 (>= 1)
    parameter DIV_BITS  = 8,
    parameter NUM_ADC_INSTANCES = 1,
    parameter RAND_SEED = 8'h5A  // non-zero LFSR seed
)(
    input  wire       clk,
    input  wire       rstn,
    input  wire       en,
    input  wire [NUM_ADC_INSTANCES-1:0] cal,
    input  wire [DIV_BITS-1:0] clk_div,     // clk cycles per ADC clock half period; 0 = CLK_DIV
    input  wire [DIV_BITS-1:0] sample_div,  // the same while sampling; 0 = as clk_div
    input  wire [NUM_ADC_INSTANCES-1:0] inst_en,
    input  wire [NUM_ADC_INSTANCES-1:0] inst_rst,
    input  wire [NUM_ADC_INSTANCES-1:0] trim_ovr_en,
    input  wire [5*NUM_ADC_INSTANCES-1:0] trima_ovr,
    input  wire [5*NUM_ADC_INSTANCES-1:0] trimb_ovr,
    output wire [5*NUM_ADC_INSTANCES-1:0] mac_trima,
    output wire [5*NUM_ADC_INSTANCES-1:0] mac_trimb,
    output wire       valid,
    output wire [8*NUM_ADC_INSTANCES-1:0] result,
    input  wire [1:0]  vinp,                 // unused: no analog input
    input  wire [1:0]  vinn                  // unused
);

    localparam NADC = NUM_ADC_INSTANCES;
    wire [NADC-1:0] act     = inst_en & ~inst_rst;
    wire            any_act = |act;
    wire            cal_any = |(cal & act);
    reg             valid_r;
    reg  [7:0]      code;          // last result
    reg  [NADC-1:0] cal_lanes;     // instances that calibrated in the conversion in progress
    reg  [NADC-1:0] cal_done;      // ... in the last completed one
    reg             cal_run;       // the conversion in progress is a calibration
    assign valid = valid_r & any_act;
    genvar g;
    generate
        for (g = 0; g < NADC; g = g + 1) begin : g_trim
            assign mac_trima[5*g +: 5] = trim_ovr_en[g] ? trima_ovr[5*g +: 5] : 5'd15;
            assign mac_trimb[5*g +: 5] = trim_ovr_en[g] ? trimb_ovr[5*g +: 5] : 5'd16;
        end
        for (g = 0; g < NADC; g = g + 1) begin : g_lane
            assign result[8*g +: 8] = (act[g] && !cal_done[g]) ? (code ^ (8'h3B * g)) : 8'h00;
        end
    endgenerate

    localparam [DIV_BITS-1:0] DIV_PARAM = CLK_DIV;

    wire [DIV_BITS-1:0] div_base = (clk_div    == {DIV_BITS{1'b0}}) ? DIV_PARAM : clk_div;
    wire [DIV_BITS-1:0] div_samp = (sample_div == {DIV_BITS{1'b0}}) ? div_base  : sample_div;

    // Conversion length in clk cycles, from the first clock edge that sees en
    // high (valid falls there) until the edge that raises valid:
    //   ordinary: 2 x (div_base + div_samp + 9 x div_base) = 2 x (10 x div_base + div_samp)
    //   cal:      2 x (div_base + 41 x div_samp + div_base) = 2 x (2 x div_base + 41 x div_samp)
    // At most 2 x (2 x 255 + 41 x 255) = 21930 cycles: 15 bits.
    localparam CW = 16;
    wire [CW-1:0] base_c = {{(CW-DIV_BITS){1'b0}}, div_base};
    wire [CW-1:0] samp_c = {{(CW-DIV_BITS){1'b0}}, div_samp};
    wire [CW-1:0] conv_len = (base_c * 16'd10 + samp_c) << 1;
    wire [CW-1:0] cal_len  = (base_c * 16'd2 + samp_c * 16'd41) << 1;
    wire [CW-1:0] gap_len  = base_c << 1;   // one ADC clock period: valid high, back to back
    // Back to back (no start period): valid rise to the next valid rise
    wire [CW-1:0] btb_len  = (cal_run ? cal_len : conv_len) - gap_len;

    localparam [1:0] S_IDLE = 2'd0, S_CONV = 2'd1, S_GAP = 2'd2;

    reg [1:0]    state;
    reg [CW-1:0] cnt;
    reg [7:0]    lfsr;
    // (cal_run is declared above, before btb_len uses it)
    reg          restart;   // en was high when valid rose: convert again

    wire fb = lfsr[7] ^ lfsr[5] ^ lfsr[4] ^ lfsr[3];

    // vinp/vinn: no analog input on an FPGA
    wire unused_vin = ^{vinp, vinn};

    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            state  <= S_IDLE;
            valid_r <= 1'b0;
            code   <= 8'h00;
            cal_lanes <= {NADC{1'b0}};
            cal_done  <= {NADC{1'b0}};
            cnt    <= {CW{1'b0}};
            cal_run <= 1'b0;
            restart <= 1'b0;
            lfsr   <= RAND_SEED[7:0] | 8'h01;
        end else begin
            lfsr <= {lfsr[6:0], fb};   // churns every cycle: the sample source
            case (state)
                S_IDLE: begin
                    if (en && any_act) begin
                        valid_r <= 1'b0;
                        cal_run <= cal_any;
                        cal_lanes <= cal & act;
                        // -2: this cycle and the one that raises valid count too
                        cnt   <= (cal_any ? cal_len : conv_len) - 16'd2;
                        state <= S_CONV;
                    end
                end
                S_CONV: begin
                    if (cnt == {CW{1'b0}}) begin
                        code     <= lfsr;
                        cal_done <= cal_lanes;   // those lanes read 0x00
                        valid_r <= 1'b1;
                        // sDone: en and cal are read on the edge that raises valid
                        restart <= en && any_act;
                        if (en) begin cal_run <= cal_any; cal_lanes <= cal & act; end
                        cnt    <= gap_len - 1'b1;
                        state  <= S_GAP;
                    end else begin
                        cnt <= cnt - 1'b1;
                    end
                end
                S_GAP: begin
                    // valid stays high for one ADC clock period; then either the
                    // back-to-back conversion starts (valid falls) or the
                    // converter goes idle with valid and result held
                    if (cnt == {CW{1'b0}}) begin
                        if (restart) begin
                            valid_r <= 1'b0;
                            // the next valid rise comes btb_len cycles after this one
                            cnt   <= btb_len - gap_len - 1'b1;
                            state <= S_CONV;
                        end else begin
                            state <= S_IDLE;
                        end
                    end else
                        cnt <= cnt - 1'b1;
                end
                default: state <= S_IDLE;
            endcase
        end
    end

endmodule
