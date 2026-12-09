`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// tb_ams_next_pair.v -- mixed-signal bench of the SECOND sensing peripheral's
// logic with its real macros: sar_adc_2nd (the generated copy, its two real
// sarlogic instances, the shared divider, the zero and lift flops) inside
// sar_ams_shim_2nd.vams, both converters' macros (sar_macro_zg2) bound to
// their transistor-level netlists (run_ams_next_pair.sh writes the binding).
// Converter i converts its own input pair i; the two always get different
// inputs and always convert together. Plain Verilog-2001 (xrun -ams).
//
// The stimulus goes through the logic's own ports as adc_apb_wrapper_2nd
// drives them: en (one conversion a trigger: high until sampling starts),
// cal (a level), aux (zero / lift bits, three a converter, changed only while
// idle), the trim override; the chip's ADC timing (10 MHz clk, adc_clkdiv 4:
// 400 ns half period; adc_samplediv 8: 1.6 us sampling).
//
// Inputs are at code centres: vd = (n + 0.5 - 128) VREF / 128 / (1 + AMS_GAIN<i>),
// so the shim's check (|code - ofs + 0.5 - x| <= 1 LSB) accepts the ideal code
// n or one code either side, as the macro's own tables count a code right.
//
// Segments (plusargs; each run starts from reset):
//   +plain  five plain conversions across the range (both converters)
//   +zero   each converter's zero alone (the other converting), both together,
//           then the shorted twins (both pads on vn): ZTWIN zero = twin +/- 1
//   +lift   lift 1x and 01 inside rule 8's ranges with the inputs near ground,
//           a zero with each lift (vn at ground for 1x, at 0.3 V for 01), one
//           converter lifted while the other is not
//   +cal    calibration of both by the logic's own search: zero = 1, the vn
//           pads at 1.2 V (rule 13), converter 0 with lift 1x set during the
//           sequence; then (rule 13) plain conversions and a zero at 1.2 V, the
//           lifted zero with vn at ground (ZREF), the lifted equal inputs at 0 V
//           (R13_EQ: the same code; R13_HIGH: converter 0 one code high), a
//           lifted conversion with the zero's code subtracted
//   +short  only the first conversions of +plain (2), +zero (2), +lift (1x
//           once, 01 once), +cal (the plain one at 1.2 V, the lifted zero, the
//           lifted equal inputs): for the negative controls and extracted runs
//   +calonly  +cal's calibration and its checks only
//   +ovr0=<t>  instead of +cal's calibration, converter 0's trim set to t
//           through the override (the macro's pins as after a calibration
//           ending on t); then +cal's conversions. Used to split a long run.
// Checks (FAIL <name> ...): CAL0 / CAL1 (the trims a calibration ends on),
//   R13_EQ, R13_HIGH, ZTWIN, DONE (a conversion that does not complete),
//   EDGE (the shim's edge monitor), AMSMON (the shim's per-conversion check),
//   COUNT (the conversions checked = the conversions asked for, never 0).
// Negative controls (each must fail by name):
//   +neg_zero     the zero's switch control tied off at converter 0's macro:
//                 samplep = sample, samplez = 0 (run with +zero: ZERO fails)
//   +neg_samplep  converter 0's samplep never raised (with +plain: CONV fails)
//   +neg_words    the two converters' control words (ctlp/ctln) exchanged at
//                 the macros (with +plain: CONV fails on both)
//   +neg_aux      the two converters' zero / lift bits exchanged at the logic's
//                 input (with +zero: ZERO and CONV fail)
//   (the comparator offset without a calibration and the lift bit tied off
//    are netlist variants of converter 0's macro: run_ams_next_pair.sh NET0=)
// Ends with "=== AMS_NEXT_PAIR: <p> PASSED, <f> FAILED ... ===".
// -----------------------------------------------------------------------------
module tb_ams_next_pair;
    parameter real    TCLK       = 100.0;   // ns: the chip's 10 MHz PCLK
    parameter integer CLK_DIV    = 4;       // adc_clkdiv: 400 ns half period
    parameter integer SAMPLE_DIV = 8;       // adc_samplediv: 1.6 us sampling
    parameter real    VREF       = 1.8;     // the reference (pad 14), V
    parameter real    VDDA       = 1.8;     // vdda, V
    parameter real    AMS_GAIN0  = 0.0;     // known array gain, converter 0 (extracted: BOARD U2)
    parameter real    AMS_GAIN1  = 0.0;     //   and converter 1
    parameter integer CAL0_EXP   = 22;      // converter 0's calibration (28.1 mV, tt): 22
    parameter integer CAL0_TOL   = 0;
    parameter integer CAL1_LO    = 14, CAL1_HI = 17;  // converter 1: no offset added
    parameter integer R13_OFS0   = 1;       // rule 13: converter 0's lifted zero, codes above 128
    localparam real   LSB = VREF / 128.0;   // V per code at the differential input

    reg        clk = 1'b0, rstn = 1'b0, en = 1'b0;
    reg  [1:0] cal = 2'b00;
    reg  [5:0] aux = 6'b000000;
    reg  [1:0] trim_ovr_en = 2'b00;
    reg  [9:0] trima_ovr = 10'd0, trimb_ovr = 10'd0;
    wire       valid;
    wire [15:0] result;
    wire [9:0] mac_trima, mac_trimb;
    always #(TCLK/2.0) clk = ~clk;

    sar_ams_shim_2nd #(.NUM_ADC_INSTANCES(2), .RESULT_WIDTH(16), .CLK_DIV(CLK_DIV),
                       .VDDA_V(VDDA), .VREF_V(VREF), .AMS_GAIN0(AMS_GAIN0), .AMS_GAIN1(AMS_GAIN1)) u_shim (
        .clk(clk), .rstn(rstn), .en(en), .cal(cal),
        .clk_div(8'd0), .sample_div(SAMPLE_DIV[7:0]),
        .inst_en(2'b11), .inst_rst(2'b00),
        .trim_ovr_en(trim_ovr_en), .trima_ovr(trima_ovr), .trimb_ovr(trimb_ovr),
        .mac_trima(mac_trima), .mac_trimb(mac_trimb),
        .aux(aux), .valid(valid), .result(result));

    integer np = 0, nf = 0, nask = 0, guard;
    integer c0, c1, z0, z1, t0, t1, tw;
    reg     ok;
    reg     shortrun;                          // +short: the first conversions of each segment only
    initial shortrun = $test$plusargs("short");

    task pass; begin np = np + 1; end endtask
    task fail; input [8*200-1:0] msg; begin nf = nf + 1; $display("FAIL [%0t] %0s", $time, msg); end endtask

    // levels at a code centre n (plain or lifted), the pair's vn at vnv
    task cen; input integer lane; input integer n; input real vnv;
        real vpv;
        begin
            vpv = vnv + (n + 0.5 - 128.0) * LSB / (1.0 + ((lane == 0) ? AMS_GAIN0 : AMS_GAIN1));
            if (lane == 0) begin u_shim.vp0_v = vpv; u_shim.vn0_v = vnv; end
            else           begin u_shim.vp1_v = vpv; u_shim.vn1_v = vnv; end
        end
    endtask
    task pads; input integer lane; input real vpv; input real vnv;
        begin
            if (lane == 0) begin u_shim.vp0_v = vpv; u_shim.vn0_v = vnv; end
            else           begin u_shim.vp1_v = vpv; u_shim.vn1_v = vnv; end
        end
    endtask
    // aux of a converter: zero bit, lift[1:0]
    task setaux; input integer lane; input z; input [1:0] lf;
        begin
            if (lane == 0) aux[2:0] = {lf, z}; else aux[5:3] = {lf, z};
        end
    endtask

    // one trigger: settle, en until sampling starts, then wait for valid
    task convert; input integer nchk;
        begin
            repeat (12) @(posedge clk);            // 1.2 us: the stimulus ramps (200 ns) settle
            #1 en = 1'b1;
            guard = 0;
            while (u_shim.u_sar_adc.sample !== 1'b1 && guard < 400) begin @(posedge clk); #1; guard = guard + 1; end
            en = 1'b0;
            guard = 0;
            while (valid !== 1'b1 && guard < 2000) begin @(posedge clk); #1; guard = guard + 1; end
            ok = (valid === 1'b1);
            if (ok) pass; else fail("DONE a conversion does not complete");
            repeat (4) @(posedge clk); #1;
            c0 = result[7:0]; c1 = result[15:8];
            nask = nask + nchk;
            $display("CONVERSION t=%0t codes %0d %0d aux %b cal %b trims %0d %0d", $time, c0, c1, aux, cal,
                     mac_trimb[4:0], mac_trimb[9:5]);
            repeat (8) @(posedge clk); #1;
        end
    endtask

    initial begin
        if ($test$plusargs("neg_zero")) begin
            $display("NEGATIVE CONTROL neg_zero: converter 0's samplez tied low, samplep = sample");
            force u_shim.u_sar_adc.afe0_samplez = 1'b0;
            force u_shim.u_sar_adc.afe0_samplep = u_shim.u_sar_adc.inst_sample[0];
        end
        if ($test$plusargs("neg_samplep")) begin
            $display("NEGATIVE CONTROL neg_samplep: converter 0's samplep never raised");
            force u_shim.u_sar_adc.afe0_samplep = 1'b0;
        end
        if ($test$plusargs("neg_words")) begin
            $display("NEGATIVE CONTROL neg_words: ctlp/ctln of the two converters exchanged at the macros");
            force u_shim.u_sar_adc.inst_ctlp = {u_shim.u_sar_adc.ctlp, u_shim.u_sar_adc.g_adc[1].ctlp};
            force u_shim.u_sar_adc.inst_ctln = {u_shim.u_sar_adc.ctln, u_shim.u_sar_adc.g_adc[1].ctln};
        end
        if ($test$plusargs("neg_aux")) begin
            $display("NEGATIVE CONTROL neg_aux: the zero/lift bits of the two converters exchanged at the logic");
            force u_shim.aux_to_logic = {u_shim.aux[2:0], u_shim.aux[5:3]};
        end

        repeat (4) @(posedge clk);
        #1 rstn = 1'b1;
        repeat (40) @(posedge clk);
        cen(0, 200, 0.40); cen(1, 60, 1.35);       // a first conversion after reset, not checked
        u_shim.mark_ref = 2'b11; convert(0); u_shim.mark_ref = 2'b00;

        if ($test$plusargs("plain")) begin
            $display("SEGMENT plain");
            cen(0, 200, 0.40); cen(1,  60, 1.35); convert(2);
            cen(0, 250, 0.05); cen(1,   5, VDDA - 0.02); convert(2);
            if (!shortrun) begin
            cen(0, 128, 1.20); cen(1, 127, 0.80); convert(2);
            cen(0, 140, 0.90); cen(1, 100, 1.10); convert(2);
            cen(0, 170, 0.75); cen(1,  90, 1.20); convert(2);
            end
        end

        if ($test$plusargs("zero")) begin
            $display("SEGMENT zero");
            setaux(0, 1'b1, 2'b00); pads(0, 0.30, 1.20); cen(1, 150, 0.80); convert(2);
            setaux(0, 1'b0, 2'b00); setaux(1, 1'b1, 2'b00); cen(0, 110, 1.00); pads(1, VDDA - 0.10, 0.90); convert(2);
            if (!shortrun) begin
            setaux(0, 1'b1, 2'b00); setaux(1, 1'b1, 2'b00); pads(0, 1.60, 0.80); pads(1, 0.20, 1.40); convert(2);
            z0 = c0; z1 = c1;
            setaux(0, 1'b0, 2'b00); setaux(1, 1'b0, 2'b00); pads(0, 0.80, 0.80); pads(1, 1.40, 1.40); convert(2);
            if (c0 - z0 <= 1 && z0 - c0 <= 1) pass; else fail("ZTWIN converter 0: the zero and its shorted twin differ by more than 1");
            if (c1 - z1 <= 1 && z1 - c1 <= 1) pass; else fail("ZTWIN converter 1: the zero and its shorted twin differ by more than 1");
            $display("ZTWIN zero %0d %0d, shorted twins %0d %0d", z0, z1, c0, c1);
            end
            setaux(0, 1'b0, 2'b00); setaux(1, 1'b0, 2'b00);
        end

        if ($test$plusargs("lift")) begin
            $display("SEGMENT lift");
            setaux(0, 1'b0, 2'b10); setaux(1, 1'b0, 2'b10);            // lift 1x on both
            cen(0, 131, 0.00); cen(1, 120, 0.15); convert(2);
            if (!shortrun) begin
            cen(0, 155, 0.05); cen(1, 100, 0.45); convert(2);
            setaux(0, 1'b1, 2'b10); setaux(1, 1'b1, 2'b10);            // zero with lift 1x
            pads(0, 0.40, 0.00); pads(1, 0.00, 0.20); convert(2);
            end
            setaux(0, 1'b0, 2'b01); setaux(1, 1'b0, 2'b01);            // lift 01 on both
            cen(0, 160, 0.30); cen(1, 110, 0.50); convert(2);
            if (!shortrun) begin
            cen(0, 128, 0.30); cen(1, 170, 0.35); convert(2);
            setaux(0, 1'b1, 2'b01); setaux(1, 1'b1, 2'b01);            // zero with lift 01
            pads(0, 0.00, 0.30); pads(1, 0.10, 0.60); convert(2);
            setaux(0, 1'b0, 2'b10); setaux(1, 1'b0, 2'b00);            // one lifted, one not
            cen(0, 128, 0.10); cen(1, 180, 0.60); convert(2);
            end
            setaux(0, 1'b0, 2'b00); setaux(1, 1'b0, 2'b00);
        end

        if ($test$plusargs("cal") || $value$plusargs("ovr0=%d", tw)) begin
            $display("SEGMENT cal");
            if ($test$plusargs("cal")) begin
                // the calibration: zero = 1 on both, the vn pads at 1.2 V; converter 0 with lift 1x set
                setaux(0, 1'b1, 2'b10); setaux(1, 1'b1, 2'b00);
                pads(0, 1.80, 1.20); pads(1, 0.30, 1.20);
                cal = 2'b11; convert(0); cal = 2'b00;
                t0 = mac_trimb[4:0]; t1 = mac_trimb[9:5];
                $display("CALIBRATION ends: converter 0 trim %0d (expected %0d), converter 1 trim %0d (expected %0d..%0d); macro pins trima %0d %0d",
                         t0, CAL0_EXP, t1, CAL1_LO, CAL1_HI, mac_trima[4:0], mac_trima[9:5]);
                if (t0 >= CAL0_EXP - CAL0_TOL && t0 <= CAL0_EXP + CAL0_TOL) pass; else fail("CAL0 converter 0's calibration does not end where the macro's own bench ends");
                if (t1 >= CAL1_LO && t1 <= CAL1_HI) pass; else fail("CAL1 converter 1's calibration (no offset added) does not end mid-range");
                if (mac_trima[4:0] == (~t0 & 5'h1f) && mac_trima[9:5] == (~t1 & 5'h1f)) pass; else fail("CAL0 the macro's trima is not the complement of its trimb");
            end else begin
                trimb_ovr[4:0] = tw; trima_ovr[4:0] = ~tw; trim_ovr_en = 2'b01;
                $display("TRIM OVERRIDE converter 0: trimb %0d trima %0d (as after a calibration ending on %0d)", tw, ~tw & 5'h1f, tw);
            end
            if (!$test$plusargs("calonly")) begin
            // plain conversions and a zero at the calibration's common mode
            setaux(0, 1'b0, 2'b00); setaux(1, 1'b0, 2'b00);
            pads(0, 1.20 + 0.5 * LSB, 1.20); cen(1, 156, 1.00); convert(2);
            if (!shortrun) begin
            setaux(0, 1'b1, 2'b00); setaux(1, 1'b1, 2'b00);
            pads(0, 0.00, 1.20); pads(1, 1.60, 1.20); convert(2);
            end
            // rule 13: the lifted zero with vn at ground (reference), the lifted equal inputs at 0 V
            setaux(0, 1'b1, 2'b10); setaux(1, 1'b1, 2'b10);
            pads(0, 0.50, 0.00); pads(1, 0.40, 0.00);
            u_shim.mark_ref = 2'b11; convert(0); u_shim.mark_ref = 2'b00;
            z0 = c0; z1 = c1;
            $display("RULE13 lifted zeros: converter 0 %0d, converter 1 %0d", z0, z1);
            if (z0 - 128 == R13_OFS0) pass;
            else fail("R13_HIGH converter 0's lifted zero after the 1.2 V calibration is not the macro's measured code");
            if (z1 >= 127 && z1 <= 128) pass; else fail("R13_HIGH converter 1's lifted zero (no offset added) is not mid-scale");
            u_shim.ofs_lsb_0 = z0 - 128; u_shim.ofs_lsb_1 = (z1 > 128) ? z1 - 128 : 0;
            setaux(0, 1'b0, 2'b10); setaux(1, 1'b0, 2'b10);
            pads(0, 0.00, 0.00); pads(1, 0.00, 0.00); convert(2);
            $display("RULE13 lifted equal inputs at 0 V: converter 0 %0d, converter 1 %0d", c0, c1);
            if (c0 == z0) pass; else fail("R13_EQ converter 0: the lifted equal inputs do not read the lifted zero's code");
            if (c1 == z1) pass; else fail("R13_EQ converter 1: the lifted equal inputs do not read the lifted zero's code");
            if (!shortrun) begin
            cen(0, 131, 0.00); cen(1, 120, 0.12); convert(2);   // the lifted conversion, zero's code subtracted
            end
            u_shim.ofs_lsb_0 = 0.0; u_shim.ofs_lsb_1 = 0.0;
            setaux(0, 1'b0, 2'b00); setaux(1, 1'b0, 2'b00);
            if (!shortrun) begin
            cen(0, 156, 1.00); cen(1, 100, 1.20); convert(2);   // plain again, both
            end
            end
        end

        // the shim's monitors
        if (u_shim.amsmon_fail == 0) pass;
        else fail("AMSMON conversions outside the ideal code +/- AMS_TOL_LSB (lines AMSMON FAIL)");
        // (a +calonly run asks for no checked conversion: its checks are CAL0 / CAL1)
        if (u_shim.amsmon_n == nask && (nask > 0 || $test$plusargs("calonly"))) pass;
        else begin nf = nf + 1; $display("FAIL [%0t] COUNT %0d conversions checked, %0d asked for", $time, u_shim.amsmon_n, nask); end
        if (u_shim.edge_bad == 0 && u_shim.edge_n > 0 && u_shim.dec_n > 0) pass;
        else fail("EDGE a control pin or a decision off its sar_clk edge (lines EDGE FAIL)");
        $display("=== AMS_NEXT_PAIR: %0d PASSED, %0d FAILED (AMSMON %0d checked, %0d failed, %0d cal, %0d ref; EDGE %0d edges, %0d decisions, %0d bad; VREF dip at a decision max %0.3f mV) ===",
                 np, nf, u_shim.amsmon_n, u_shim.amsmon_fail, u_shim.amsmon_cal, u_shim.amsmon_ref,
                 u_shim.edge_n, u_shim.dec_n, u_shim.edge_bad, u_shim.vref_dip_max);
        $finish;
    end
endmodule
