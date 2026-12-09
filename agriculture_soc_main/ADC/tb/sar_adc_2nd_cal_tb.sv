`timescale 1ns/1ps
// =============================================================================
// sar_adc_2nd_cal_tb.sv -- the second sensing peripheral's ADC logic (sar_adc_2nd,
// as mk_2nd.py wrote it: two converters on the macros of its KINDS) with the macros'
// behavioural model: the logic's own offset calibration on each converter, against
// the codes measured for ITS macro kind (one table per kind below: "THE EXPECTATIONS
// BY MACRO KIND"; the codes are the macro's or its comparator's, never the model's).
// The kind of each converter is given by +cal2nd_kind0=<cell> +cal2nd_kind1=<cell>
// (the Makefile reads them from sar_adc_2nd.v's u_afe lines, as sim/run_adc2nd.sh
// does; <cell>_r counts as <cell>); a kind without a table FAILS ZC0.
//
//   ZC0  both converters' cells have a TRIM_LAW 2 law (comparator_bin and its
//        revisions: 32 levels on binary weights); after reset the macros' trims are
//        trimb 16 / trima 15 (sarlogic's 16 and its complement), crossed at the macro
//   ZC1  calibration A with the zero bits set (each converter's P array samples its vn
//        pad), the pads at 1.2 V, each converter's comparator offset its kind's A
//        offset: each ends on its kind's A code
//   ZC2  after it, a zero conversion and a conversion of equal inputs at 1.2 V read
//        mid-scale (0x7F or 0x80) on both
//   ZC4  (a kind with that measurement) after calibration A, the lifted conversions
//        (pads at 0 V, lift 1x: the comparator at about 0.9 V) read the kind's
//        measured code, a zero and equal inputs alike
//   ZC5  calibration B at 1.2 V with each converter's kind's B offset: its B code
//   ZC6  (a kind with that measurement) after calibration B, a lifted conversion of
//        the kind's input (vp above vn = 0 V, lift 1x) reads the kind's measured code
//   ZC3  calibration C at 0.9 V with the kind's C offset: its C code
//   The trims stay crossed at the macro throughout (macro trimb = sarlogic trima).
// The controls (Makefile): +sar_macro_bin_law=1 (sar_macro_zg's law in these cells)
// must fail ZC0 and ZC1 (make cal2nd-neg); +sar_macro_law_cmflat (each cell's 1.2 V
// figures at every common mode) must fail ZC4 / ZC6 (make cal2nd-cmneg); the model
// compiled with SAR_MACRO_LAW_SWAP (each kind with the other kind's figures) must fail
// ZC1 on every converter, by name (make cal2nd-lawneg); the two converters' kinds
// exchanged in the bench only must fail by name where the kinds differ (make
// cal2nd-swapneg; with one kind on both it has nothing to exchange and says so).
//
// Run:  make -C agriculture_soc_main/ADC cal2nd     (and the four controls above)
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

    // ---- THE EXPECTATIONS BY MACRO KIND: one row a kind, the ONE place of each kind's measured codes.
    // offsets in V on the comparator's vp side; codes are sarlogic's trim code (the macro's trimb pin) after the
    // logic's calibration, or a conversion's result; -1: not measured for this kind (the check is not made).
    //   A  offset, calibration at 1.2 V -> code;  liftA: code of the lifted zero and lifted equal inputs at 0 V after A
    //   B  offset, calibration at 1.2 V -> code;  vinB / liftB: a lifted input vp = vinB (vn 0 V) after B -> code
    //   C  offset, calibration at 0.9 V -> code
    task automatic kind_table(input string k, output bit known, output real vos_a, output int trim_a, output int lift_a,
                              output real vos_b, output int trim_b, output real vin_b, output int lift_b,
                              output real vos_c, output int trim_c);
        known = 1'b1;
        case (k)
            // sar_macro_zg2 (comparator_bin). A: the macro's own calibration with the extracted comparator_bin (its
            // README; macro-trim's closed loop too) 22; liftA: the macro's builder, 129 for 128 at tt 27 C; B: the
            // code comparator_bin's measured thresholds give, 13 (the macro's closed loop ended one lower, 12, its
            // thresholds about 0.6 mV higher); C: the measured thresholds at 0.9 V, 28
            "sar_macro_zg2": begin vos_a = 0.0281; trim_a = 22; lift_a = 'h81; vos_b = -0.0137; trim_b = 13; vin_b = 0.0;    lift_b = -1;
                                   vos_c = 0.0281; trim_c = 28; end
            // sar_macro_zg4 (comparator_binw; its README and round 3's runs, work/macro-r3). A: comparator_binw's 32
            // measured thresholds at 1.2 V give 23; B: the EXTRACTED macro's own calibration against -40 mV ended on 6
            // (sim/cal/zg4_osm40_tt_27_1.8); liftB: in that run, after it, a lifted 49.2 mV (vn 0 V) read 130 for an
            // ideal 131; C: the measured thresholds at 0.9 V give 27
            "sar_macro_zg4": begin vos_a = 0.0281; trim_a = 23; lift_a = -1;    vos_b = -0.0400; trim_b = 6;  vin_b = 0.0492; lift_b = 'h82;
                                   vos_c = 0.0281; trim_c = 27; end
            default: begin known = 1'b0; vos_a = 0.0; trim_a = -1; lift_a = -1; vos_b = 0.0; trim_b = -1; vin_b = 0.0; lift_b = -1;
                           vos_c = 0.0; trim_c = -1; end
        endcase
    endtask
    string kind [N];
    bit    kknown [N];
    real   e_vos_a [N], e_vos_b [N], e_vin_b [N], e_vos_c [N];
    int    e_trim_a [N], e_lift_a [N], e_trim_b [N], e_lift_b [N], e_trim_c [N];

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
    task automatic set_vos(input real v0, input real v1);
        `AFE0.vos = v0; `AFE1.vos = v1;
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
        int t0, t1, tr [N], code;
        do_reset();     // (first: the models read their plusargs at time 0)
        if (!$value$plusargs("cal2nd_kind0=%s", kind[0])) kind[0] = "(none given)";
        if (!$value$plusargs("cal2nd_kind1=%s", kind[1])) kind[1] = "(none given)";
        for (int i = 0; i < N; i++)
            kind_table(kind[i], kknown[i], e_vos_a[i], e_trim_a[i], e_lift_a[i], e_vos_b[i], e_trim_b[i], e_vin_b[i], e_lift_b[i],
                       e_vos_c[i], e_trim_c[i]);
        $display("INFO converter 0 is %s, converter 1 is %s (+cal2nd_kind0/1)", kind[0], kind[1]);

        // ZC0
        for (int i = 0; i < N; i++) check(kknown[i], $sformatf("ZC0 converter %0d: a table of expectations for its kind %s", i, kind[i]));
        check(`AFE0.trim_law == 2 && `AFE1.trim_law == 2,
              $sformatf("ZC0 both cells have a 32-level binary trim law (TRIM_LAW 2): %0d, %0d", `AFE0.trim_law, `AFE1.trim_law));
        check(mac_trimb[4:0] == 5'd16 && mac_trima[4:0] == 5'd15 && mac_trimb[9:5] == 5'd16 && mac_trima[9:5] == 5'd15,
              "ZC0 after reset the macros' trims are trimb 16, trima 15");
        check(crossed(0) && crossed(1), "ZC0 trims crossed at both macros after reset");

        // ZC1, ZC2: calibration A at 1.2 V
        set_vos(e_vos_a[0], e_vos_a[1]);
        calibrate(1.2, t0, t1, ok); tr[0] = t0; tr[1] = t1;
        check(ok, "ZC1 the calibration at 1.2 V completes");
        $display("INFO ZC1 calibration A at a common mode of 1.2 V: converter 0 (%s, %.1f mV) trim %0d, converter 1 (%s, %.1f mV) trim %0d",
                 kind[0], 1000.0 * e_vos_a[0], t0, kind[1], 1000.0 * e_vos_a[1], t1);
        for (int i = 0; i < N; i++)
            check(tr[i] == e_trim_a[i], $sformatf("ZC1 converter %0d (%s, %.1f mV, 1.2 V) ends on its kind's measured trim %0d: %0d",
                                                 i, kind[i], 1000.0 * e_vos_a[i], e_trim_a[i], tr[i]));
        check(crossed(0) && crossed(1), "ZC1 trims crossed at both macros after the calibration");
        convert(ok);                      // a zero conversion (the bits still set)
        check(ok && (result[7:0] == 8'h7f || result[7:0] == 8'h80) && (result[15:8] == 8'h7f || result[15:8] == 8'h80),
              $sformatf("ZC2 a zero after the calibration reads mid-scale on both: 0x%02h, 0x%02h", result[7:0], result[15:8]));
        aux = '0;
        repeat (8 * CLK_DIV) @(posedge clk);
        convert(ok);                      // equal inputs, a normal conversion
        check(ok && (result[7:0] == 8'h7f || result[7:0] == 8'h80) && (result[15:8] == 8'h7f || result[15:8] == 8'h80),
              $sformatf("ZC2 equal inputs at 1.2 V after the calibration read mid-scale on both: 0x%02h, 0x%02h", result[7:0], result[15:8]));

        // ZC4: lifted conversions after calibration A (pads at 0 V, lift 1x: the comparator at about 0.9 V)
        set_pads(0.0);
        aux = 6'b101_101;                 // both converters: zero and lift 1x (aux[3i] zero, aux[3i+2:3i+1] lift)
        repeat (8 * CLK_DIV) @(posedge clk);
        convert(ok);
        $display("INFO ZC4 lifted zero after calibration A: converter 0 0x%02h, converter 1 0x%02h", result[7:0], result[15:8]);
        for (int i = 0; i < N; i++) begin
            code = result[8*i +: 8];
            if (e_lift_a[i] >= 0)
                check(ok && code == e_lift_a[i], $sformatf("ZC4 converter %0d (%s): its lifted zero after calibration A reads the measured 0x%02h: 0x%02h",
                                                         i, kind[i], e_lift_a[i], code));
        end
        aux = 6'b100_100;                 // lift alone: equal inputs at 0 V
        repeat (8 * CLK_DIV) @(posedge clk);
        convert(ok);
        for (int i = 0; i < N; i++) begin
            code = result[8*i +: 8];
            if (e_lift_a[i] >= 0)
                check(ok && code == e_lift_a[i], $sformatf("ZC4 converter %0d (%s): its lifted equal inputs at 0 V read the measured 0x%02h too: 0x%02h",
                                                         i, kind[i], e_lift_a[i], code));
        end
        aux = '0;

        // ZC5, ZC6: calibration B at 1.2 V, then the lifted input after it
        set_vos(e_vos_b[0], e_vos_b[1]);
        calibrate(1.2, t0, t1, ok); tr[0] = t0; tr[1] = t1;
        check(ok, "ZC5 the second calibration at 1.2 V completes");
        $display("INFO ZC5 calibration B at a common mode of 1.2 V: converter 0 (%s, %.1f mV) trim %0d, converter 1 (%s, %.1f mV) trim %0d",
                 kind[0], 1000.0 * e_vos_b[0], t0, kind[1], 1000.0 * e_vos_b[1], t1);
        for (int i = 0; i < N; i++)
            check(tr[i] == e_trim_b[i], $sformatf("ZC5 converter %0d (%s, %.1f mV, 1.2 V) ends on its kind's measured trim %0d: %0d",
                                                 i, kind[i], 1000.0 * e_vos_b[i], e_trim_b[i], tr[i]));
        `AFE0.mode = 3; `AFE0.vext_p = e_vin_b[0]; `AFE0.vext_n = 0.0;
        `AFE1.mode = 3; `AFE1.vext_p = e_vin_b[1]; `AFE1.vext_n = 0.0;
        aux = 6'b100_100;                 // lift 1x, no zero
        repeat (8 * CLK_DIV) @(posedge clk);
        convert(ok);
        $display("INFO ZC6 lifted input after calibration B: converter 0 (vp %.1f mV) 0x%02h, converter 1 (vp %.1f mV) 0x%02h",
                 1000.0 * e_vin_b[0], result[7:0], 1000.0 * e_vin_b[1], result[15:8]);
        for (int i = 0; i < N; i++) begin
            code = result[8*i +: 8];
            if (e_lift_b[i] >= 0)
                check(ok && code == e_lift_b[i], $sformatf("ZC6 converter %0d (%s): a lifted %.1f mV after calibration B reads the measured 0x%02h: 0x%02h",
                                                         i, kind[i], 1000.0 * e_vin_b[i], e_lift_b[i], code));
        end
        aux = '0;

        // ZC3: calibration C at 0.9 V
        set_vos(e_vos_c[0], e_vos_c[1]);
        calibrate(0.9, t0, t1, ok); tr[0] = t0; tr[1] = t1;
        check(ok, "ZC3 the calibration at 0.9 V completes");
        $display("INFO ZC3 calibration C at a common mode of 0.9 V: converter 0 (%s, %.1f mV) trim %0d, converter 1 (%s, %.1f mV) trim %0d",
                 kind[0], 1000.0 * e_vos_c[0], t0, kind[1], 1000.0 * e_vos_c[1], t1);
        for (int i = 0; i < N; i++)
            check(tr[i] == e_trim_c[i], $sformatf("ZC3 converter %0d (%s, %.1f mV, 0.9 V) ends on its kind's measured trim %0d: %0d",
                                                 i, kind[i], 1000.0 * e_vos_c[i], e_trim_c[i], tr[i]));
        aux = '0;

        $display("=== SAR_ADC_2ND_CAL: %0d PASSED, %0d FAILED ===", np, nf);
        $finish;
    end
endmodule
