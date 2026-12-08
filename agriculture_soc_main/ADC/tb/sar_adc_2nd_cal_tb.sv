`timescale 1ns/1ps
// =============================================================================
// sar_adc_2nd_cal_tb.sv -- the second sensing peripheral's ADC logic (sar_adc_2nd,
// as mk_2nd.py wrote it: two converters on the macros of its KINDS) with the macros'
// behavioural model: the logic's own offset calibration on a converter whose macro
// has comparator_bin (sar_macro_zg2: the model's TRIM_LAW 2), against the codes the
// macro's builders measured.
//
//   ZC0  both converters' cells have the comparator_bin law (TRIM_LAW 2); after reset
//        the macros' trims are trimb 16 / trima 15 (sarlogic's 16 and its complement)
//   ZC1  calibration with the zero bit set (each converter's P array samples its vn
//        pad), the pads at 1.2 V, a comparator offset of +28.1 mV on converter 0 and
//        -13.7 mV on converter 1: converter 0 ends on trim 22 (sar_macro_zg2's README:
//        its calibration in the macro with the extracted comparator_bin and the same
//        offset ends at 22, tt 27 C; macro-trim's closed loop on the same comparator
//        too), converter 1 on 13 (the code comparator_bin's measured thresholds give;
//        the closed loop in the macro ended one lower, 12, its thresholds sitting
//        about 0.6 mV higher than the comparator's alone)
//   ZC2  after it, a zero conversion and a conversion of equal inputs at 1.2 V read
//        mid-scale (0x7F or 0x80) on both
//   ZC3  the same calibration at a common mode of 0.9 V: converter 0 ends on 28, the
//        code the measured thresholds at 0.9 V give (the trim acts about half as hard
//        there as at 1.2 V)
//   ZC4  after the calibration at 1.2 V, converter 0's lifted conversions (pads at
//        0 V, lift 1x: the comparator at about 0.9 V) read ONE CODE HIGH, 0x81, a zero
//        and equal inputs alike: what the macro's builder measured in the macro (129
//        for 128 at tt 27 C; the trim corrects less at the lower common mode)
//   The trims stay crossed at the macro throughout (macro trimb = sarlogic trima).
// The controls: +sar_macro_bin_law=1 (sar_macro_zg's trim law in these cells) must
// fail ZC0 and ZC1 (make cal2nd-neg); the law with its 1.2 V figures at 0.9 V too (no
// common-mode dependence) must fail ZC4 (make cal2nd-cmneg).
//
// Run:  make -C agriculture_soc_main/ADC cal2nd     (and cal2nd-neg, cal2nd-cmneg)
// Ends with "=== SAR_ADC_2ND_CAL: N PASSED, M FAILED ===".
// =============================================================================
`define AFE0 dut.u_afe.u_core
`define AFE1 dut.\g_adc[1] .u_afe.u_core
`define LOGIC0 dut.u_logic
`define LOGIC1 dut.g_adc[1].u_logic

module sar_adc_2nd_cal_tb;
    parameter real TCLK    = 30.0;   // ns: PCLK
    parameter int  CLK_DIV = 4;
    localparam int N = 2;

    logic         clk = 1'b0, rstn = 1'b0, en = 1'b0;
    logic [N-1:0] cal = '0, inst_en = '1, inst_rst = '0;
    logic [N-1:0] trim_ovr_en = '0;
    logic [5*N-1:0] trima_ovr = '0, trimb_ovr = '0;
    logic [5:0]   aux = '0;
    wire  [5*N-1:0] mac_trima, mac_trimb;
    wire          valid;
    wire [8*N-1:0] result;

    always #(TCLK/2.0) clk = ~clk;

    sar_adc_2nd #(.CLK_DIV(CLK_DIV), .NUM_ADC_INSTANCES(N)) dut (
        .clk(clk), .rstn(rstn), .en(en), .cal(cal),
        .clk_div(8'd0), .sample_div(8'd0),
        .inst_en(inst_en), .inst_rst(inst_rst),
        .trim_ovr_en(trim_ovr_en), .trima_ovr(trima_ovr), .trimb_ovr(trimb_ovr),
        .mac_trima(mac_trima), .mac_trimb(mac_trimb),
        .valid(valid), .result(result),
        .vinp(2'b00), .vinn(2'b00), .aux(aux)
    );

    int np = 0, nf = 0;
    task automatic check(input bit ok, input string what);
        if (ok) np++;
        else begin nf++; $display("FAIL [%0t] %s", $time, what); end
    endtask

    // both pads of each converter at level v; the comparator offsets
    task automatic set_pads(input real v);
        `AFE0.mode = 3; `AFE0.vext_p = v; `AFE0.vext_n = v;
        `AFE1.mode = 3; `AFE1.vext_p = v; `AFE1.vext_n = v;
    endtask
    function automatic bit crossed(input int i);
        if (i == 0) return mac_trimb[4:0] == `LOGIC0.trima && mac_trima[4:0] == `LOGIC0.trimb;
        return mac_trimb[9:5] == `LOGIC1.trima && mac_trima[9:5] == `LOGIC1.trimb;
    endfunction

    task automatic do_reset();
        rstn = 1'b0; en = 1'b0;
        repeat (3) @(posedge clk);
        #1 rstn = 1'b1;
        repeat (4 * CLK_DIV) @(posedge clk);
    endtask
    // one conversion (or calibration, with cal set) of both converters: en from idle, dropped
    // once sampling starts, then wait for valid (the aux bits are taken while they wait)
    task automatic convert(output bit ok);
        int guard;
        @(posedge clk); #1 en = 1'b1;
        guard = 0;
        while (`LOGIC0.state != 3'd2 && guard < 80 * CLK_DIV) begin @(posedge clk); #1; guard++; end
        en = 1'b0;
        guard = 0;
        while (valid !== 1'b1 && guard < 120 * CLK_DIV) begin @(posedge clk); #1; guard++; end
        ok = (valid === 1'b1);
        repeat (4 * CLK_DIV) @(posedge clk);
        #1;
    endtask
    // a calibration of both with the zero bits set, pads at v; returns sarlogic's trim codes
    task automatic calibrate(input real v, output int t0, output int t1, output bit ok);
        set_pads(v);
        aux = 6'b001_001;                 // aux[0] converter 0's zero, aux[3] converter 1's
        repeat (8 * CLK_DIV) @(posedge clk);
        cal = '1;
        convert(ok);
        cal = '0;
        t0 = mac_trimb[4:0]; t1 = mac_trimb[9:5];
    endtask

    initial begin
        bit ok;
        int t0, t1;
        do_reset();     // (first: the models read their plusargs at time 0)

        // ZC0
        check(`AFE0.trim_law == 2 && `AFE1.trim_law == 2,
              $sformatf("ZC0 both cells have comparator_bin's trim law (TRIM_LAW 2): %0d, %0d", `AFE0.trim_law, `AFE1.trim_law));
        check(mac_trimb[4:0] == 5'd16 && mac_trima[4:0] == 5'd15 && mac_trimb[9:5] == 5'd16 && mac_trima[9:5] == 5'd15,
              "ZC0 after reset the macros' trims are trimb 16, trima 15");
        check(crossed(0) && crossed(1), "ZC0 trims crossed at both macros after reset");

        // ZC1, ZC2: at 1.2 V
        `AFE0.vos = 0.0281; `AFE1.vos = -0.0137;
        calibrate(1.2, t0, t1, ok);
        check(ok, "ZC1 the calibration at 1.2 V completes");
        $display("INFO ZC1 calibration at a common mode of 1.2 V: converter 0 (+28.1 mV) trim %0d, converter 1 (-13.7 mV) trim %0d", t0, t1);
        check(t0 == 22, $sformatf("ZC1 converter 0 (+28.1 mV, 1.2 V) ends on trim 22 (the macro's own calibration): %0d", t0));
        check(t1 == 13, $sformatf("ZC1 converter 1 (-13.7 mV, 1.2 V) ends on trim 13 (comparator_bin's measured thresholds): %0d", t1));
        check(crossed(0) && crossed(1), "ZC1 trims crossed at both macros after the calibration");
        convert(ok);                      // a zero conversion (the bits still set)
        check(ok && (result[7:0] == 8'h7f || result[7:0] == 8'h80) && (result[15:8] == 8'h7f || result[15:8] == 8'h80),
              $sformatf("ZC2 a zero after the calibration reads mid-scale on both: 0x%02h, 0x%02h", result[7:0], result[15:8]));
        aux = '0;
        repeat (8 * CLK_DIV) @(posedge clk);
        convert(ok);                      // equal inputs, a normal conversion
        check(ok && (result[7:0] == 8'h7f || result[7:0] == 8'h80) && (result[15:8] == 8'h7f || result[15:8] == 8'h80),
              $sformatf("ZC2 equal inputs at 1.2 V after the calibration read mid-scale on both: 0x%02h, 0x%02h", result[7:0], result[15:8]));

        // ZC4: lifted conversions after that calibration (pads at 0 V, lift 1x: the comparator at about 0.9 V)
        set_pads(0.0);
        aux = 6'b101_101;                 // both converters: zero and lift 1x (aux[3i] zero, aux[3i+2:3i+1] lift)
        repeat (8 * CLK_DIV) @(posedge clk);
        convert(ok);
        $display("INFO ZC4 lifted zero after the 1.2 V calibration: converter 0 0x%02h, converter 1 0x%02h", result[7:0], result[15:8]);
        check(ok && result[7:0] == 8'h81,
              $sformatf("ZC4 converter 0's lifted zero after the 1.2 V calibration reads one code high, as measured in the macro (0x81): 0x%02h", result[7:0]));
        aux = 6'b100_100;                 // lift alone: equal inputs at 0 V
        repeat (8 * CLK_DIV) @(posedge clk);
        convert(ok);
        check(ok && result[7:0] == 8'h81,
              $sformatf("ZC4 converter 0's lifted conversion of equal inputs at 0 V reads one code high too (0x81): 0x%02h", result[7:0]));
        aux = '0;

        // ZC3: at 0.9 V
        calibrate(0.9, t0, t1, ok);
        check(ok, "ZC3 the calibration at 0.9 V completes");
        $display("INFO ZC3 calibration at a common mode of 0.9 V: converter 0 (+28.1 mV) trim %0d, converter 1 (-13.7 mV) trim %0d", t0, t1);
        check(t0 == 28, $sformatf("ZC3 converter 0 (+28.1 mV, 0.9 V) ends on trim 28 (comparator_bin's measured thresholds): %0d", t0));
        aux = '0;

        $display("=== SAR_ADC_2ND_CAL: %0d PASSED, %0d FAILED ===", np, nf);
        $finish;
    end
endmodule
