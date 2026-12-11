`timescale 1ns/1ps
// =============================================================================
// sar_adc_quad_tb.sv -- the converter with four instances on the macros of the
// analog team's core (sar_adc, NUM_ADC_INSTANCES = 4, behavioural model
// ADC/sim/sar_macro_model.v). The chip's arrangement: instance i on input pair
// i/2; even instances sar_macro (1.8 V switch), odd sar_macro_hv (thick-oxide
// switch), so each pair feeds one converter of each kind.
//
//   Q1  wiring: each macro's vp/vn pins carry its pair's inputs (pair i/2)
//   Q2  trim crossing: at every macro, the macro's trima is sarlogic's trimb
//       and the macro's trimb is sarlogic's trima (the core's trim sense is
//       the opposite of the old macro's)
//   Q3  calibration of all four at once against comparator offsets of +40,
//       -40, +25 and -25 mV: every trim ends where a correct calibration ends
//       (not on a rail), and a 0 V input then reads within 1 LSB of mid-scale.
//       With the trims connected straight the calibration runs the wrong way
//       to a rail and the codes stay offset: this fails.
//   Q4  the two converters of each pair on one signal: both kinds give the
//       code the model predicts for their own trim and offset, and agree with
//       each other within the residual offsets (2 LSB), over a sweep across the
//       range on pair 0 and pair 1 at once (different signals per pair)
//   Q5  an instance held in reset (inst_rst) reads 0 and leaves the others alone
//   Q6  trim read-back: mac_trima/mac_trimb (instance i in [5i+4:5i]) are the
//       codes on each macro's trim pins, after reset, after a calibration and
//       with the override on; mac_trimb is the calibration's code
//   (Q3, Q4 and Q7 follow the model's trim law. On its default, the core's law
//   at 2.1 mV a unit, the offsets are +/-26.1 and +/-16.3 mV, inside its range,
//   and the summary line is SAR_ADC_QUAD[core-trim]; with +sar_macro_trim_law=0,
//   the linear law, they are +/-40 and +/-25 mV and the line SAR_ADC_QUAD.)
//   Q7  trim override (trim_ovr_en, trima_ovr, trimb_ovr, in the macro's
//       sense): only the instances enabled take the codes given; their
//       conversions follow those codes (the model's code for vd + vos +
//       (trima - trimb) * lsb), the others keep sarlogic's; a calibration with
//       the override on leaves the overridden macros' pins alone; with the
//       override off every macro is back on sarlogic's codes, crossed
//
// The macro's model ignores the voltages on vp/vn (digital wires); the bench
// writes each model's input (mode 3, vext_p/vext_n), the same for the two
// converters of a pair. Paths to the models and the logic: AFE0..AFE3 and
// LOGIC0..LOGIC3 below (overridable with +define+). sar_adc puts the macros
// of instances 1..3 in generate blocks named \g_adc[i] (escaped), beside the
// g_adc loop that holds their sarlogic, so that synthesis names them
// g_adc[i].u_afe and g_adc[i].u_logic; in simulation the macro is
// dut.\g_adc[i] .u_afe and the logic dut.g_adc[i].u_logic.
//
// Run:  make -C agriculture_soc_main/ADC quad
// Ends with "=== SAR_ADC_QUAD: N PASSED, M FAILED ===".
// =============================================================================
`ifndef AFE0
`define AFE0 dut.u_afe
`endif
`ifndef AFE1
`define AFE1 dut.\g_adc[1] .u_afe.u_core
`endif
`ifndef AFE2
`define AFE2 dut.\g_adc[2] .u_afe
`endif
`ifndef AFE3
`define AFE3 dut.\g_adc[3] .u_afe.u_core
`endif
`ifndef PIN1
`define PIN1 dut.\g_adc[1] .u_afe
`endif
`ifndef PIN3
`define PIN3 dut.\g_adc[3] .u_afe
`endif
`define LOGIC0 dut.u_logic
`define LOGIC1 dut.g_adc[1].u_logic
`define LOGIC2 dut.g_adc[2].u_logic
`define LOGIC3 dut.g_adc[3].u_logic

module sar_adc_quad_tb;
    parameter real TCLK    = 30.0;   // ns: PCLK
    parameter int  CLK_DIV = 4;
    localparam int N = 4;
    localparam real TSAR = 2.0 * CLK_DIV * TCLK;
    localparam real VREF = 1.8;

    logic         clk = 1'b0, rstn = 1'b0, en = 1'b0;
    logic [N-1:0] cal = '0, inst_en = '1, inst_rst = '0;
    logic [1:0]   vinp = 2'b00, vinn = 2'b00;
    logic [N-1:0] trim_ovr_en = '0;
    logic [5*N-1:0] trima_ovr = '0, trimb_ovr = '0;
    wire  [5*N-1:0] mac_trima, mac_trimb;
    wire          valid;
    wire [8*N-1:0] result;

    always #(TCLK/2.0) clk = ~clk;

    sar_adc #(.CLK_DIV(CLK_DIV), .NUM_ADC_INSTANCES(N)) dut (
        .clk(clk), .rstn(rstn), .en(en), .cal(cal),
        .clk_div(8'd0), .sample_div(8'd0),
        .inst_en(inst_en), .inst_rst(inst_rst),
        .trim_ovr_en(trim_ovr_en), .trima_ovr(trima_ovr), .trimb_ovr(trimb_ovr),
        .mac_trima(mac_trima), .mac_trimb(mac_trimb),
        .valid(valid), .result(result),
        .vinp(vinp), .vinn(vinn)
    );

    int np = 0, nf = 0;
    task automatic check(input bit ok, input string what);
        if (ok) np++;
        else begin nf++; $display("FAIL [%0t] %s", $time, what); end
    endtask

    // ---- access to the four models and logics --------------------------------
    task automatic set_offset(input int i, input real v);
        case (i) 0: `AFE0.vos = v; 1: `AFE1.vos = v; 2: `AFE2.vos = v; default: `AFE3.vos = v; endcase
    endtask
    function automatic real get_offset(input int i);
        case (i) 0: return `AFE0.vos; 1: return `AFE1.vos; 2: return `AFE2.vos; default: return `AFE3.vos; endcase
    endfunction
    // the input of pair k, on both of its converters: vp - vn = vd around 0.9 V
    task automatic set_pair(input int k, input real vd);
        if (k == 0) begin
            `AFE0.mode = 3; `AFE0.vext_p = 0.9 + vd / 2.0; `AFE0.vext_n = 0.9 - vd / 2.0;
            `AFE1.mode = 3; `AFE1.vext_p = 0.9 + vd / 2.0; `AFE1.vext_n = 0.9 - vd / 2.0;
        end else begin
            `AFE2.mode = 3; `AFE2.vext_p = 0.9 + vd / 2.0; `AFE2.vext_n = 0.9 - vd / 2.0;
            `AFE3.mode = 3; `AFE3.vext_p = 0.9 + vd / 2.0; `AFE3.vext_n = 0.9 - vd / 2.0;
        end
    endtask
    function automatic logic [4:0] trim_of(input int i);   // sarlogic's trim code
        case (i) 0: return `LOGIC0.trim_val; 1: return `LOGIC1.trim_val; 2: return `LOGIC2.trim_val; default: return `LOGIC3.trim_val; endcase
    endfunction
    function automatic real lsb_trim(input int i);
        case (i) 0: return `AFE0.vtrim_lsb; 1: return `AFE1.vtrim_lsb; 2: return `AFE2.vtrim_lsb; default: return `AFE3.vtrim_lsb; endcase
    endfunction
    function automatic real unit_trim(input int i);
        case (i) 0: return `AFE0.vtrim_unit; 1: return `AFE1.vtrim_unit; 2: return `AFE2.vtrim_unit; default: return `AFE3.vtrim_unit; endcase
    endfunction
    function automatic int law(input int i);
        case (i) 0: return `AFE0.trim_law; 1: return `AFE1.trim_law; 2: return `AFE2.trim_law; default: return `AFE3.trim_law; endcase
    endfunction
    // the threshold shift code c gives its side of macro i (the model's law)
    function automatic real vt(input int i, input int c);
        return (law(i) == 1) ? ((c + 1) / 2) * unit_trim(i) : c * lsb_trim(i);
    endfunction
    function automatic logic [7:0] code_of(input int i);
        return result[8*i +: 8];
    endfunction
    // the macro's own trim pins against sarlogic's outputs (Q2)
    function automatic bit crossed(input int i);
        case (i)
            0: return (`AFE0.trima === `LOGIC0.trimb) && (`AFE0.trimb === `LOGIC0.trima);
            1: return (`PIN1.trima === `LOGIC1.trimb) && (`PIN1.trimb === `LOGIC1.trima);
            2: return (`AFE2.trima === `LOGIC2.trimb) && (`AFE2.trimb === `LOGIC2.trima);
            default: return (`PIN3.trima === `LOGIC3.trimb) && (`PIN3.trimb === `LOGIC3.trima);
        endcase
    endfunction
    // the codes on macro i's own trim pins
    function automatic logic [4:0] pin_trima(input int i);
        case (i) 0: return `AFE0.trima; 1: return `PIN1.trima; 2: return `AFE2.trima; default: return `PIN3.trima; endcase
    endfunction
    function automatic logic [4:0] pin_trimb(input int i);
        case (i) 0: return `AFE0.trimb; 1: return `PIN1.trimb; 2: return `AFE2.trimb; default: return `PIN3.trimb; endcase
    endfunction
    function automatic logic [4:0] logic_trima(input int i);   // sarlogic's trima output
        case (i) 0: return `LOGIC0.trima; 1: return `LOGIC1.trima; 2: return `LOGIC2.trima; default: return `LOGIC3.trima; endcase
    endfunction
    // Q6: the read-back lanes are the macros' pins, for every instance
    task automatic check_readback(input string when);
        for (int i = 0; i < N; i++)
            check(mac_trima[5*i +: 5] === pin_trima(i) && mac_trimb[5*i +: 5] === pin_trimb(i),
                  $sformatf("Q6 %s: instance %0d's read-back (%0d, %0d) = its macro's trima/trimb pins (%0d, %0d)",
                            when, i, mac_trima[5*i +: 5], mac_trimb[5*i +: 5], pin_trima(i), pin_trimb(i)));
    endtask
    function automatic bit wired(input int i);
        case (i)
            0: return (`AFE0.vp === vinp[0]) && (`AFE0.vn === vinn[0]);
            1: return (`PIN1.vp === vinp[0]) && (`PIN1.vn === vinn[0]);
            2: return (`AFE2.vp === vinp[1]) && (`AFE2.vn === vinn[1]);
            default: return (`PIN3.vp === vinp[1]) && (`PIN3.vn === vinn[1]);
        endcase
    endfunction

    // Trim a correct calibration ends on, in sarlogic's terms (crossed: macro i
    // sees trima = 31 - t, trimb = t): the largest t for which the vp side
    // still wins at 0 V, vos + vt(31 - t) - vt(t) > 0 (linear law:
    // vos - (2t - 31)*lsb > 0). The shift falls with t, so sarlogic's binary
    // search ends there.
    function automatic int ideal_trim(input int i, input real vos);
        int t;
        t = 0;
        for (int k = 0; k <= 31; k++) if (vos + vt(i, 31 - k) - vt(i, k) > 0.0) t = k;
        return t;
    endfunction
    // The code macro i gives for vd with offset vos and the codes a and b on
    // its own trima/trimb pins: vp wins while vd + vos + vt(a) - vt(b) is above
    // the DAC level, so the code is floor(x), clamped.
    function automatic int model_code_mac(input int i, input real vd, input real vos, input int a, input int b);
        real x;
        x = 128.0 + 128.0 * (vd + vos + vt(i, a) - vt(i, b)) / VREF;
        if (x < 0.0) return 0;
        if (x > 255.0) return 255;
        return $floor(x);
    endfunction
    // ... and with sarlogic's trim t, crossed
    function automatic int model_code(input int i, input real vd, input real vos, input int t);
        return model_code_mac(i, vd, vos, 31 - t, t);
    endfunction

    // ---- driving ------------------------------------------------------------
    task automatic do_reset();
        rstn = 1'b0; en = 1'b0;
        repeat (3) @(posedge clk);
        #1 rstn = 1'b1;
        repeat (4 * CLK_DIV) @(posedge clk);
    endtask
    // one conversion (or calibration, with cal set) of every enabled instance:
    // en from idle, dropped once sampling starts, then wait for valid
    task automatic convert(output bit ok);
        int guard;
        @(posedge clk); #1 en = 1'b1;
        guard = 0;
        while (`LOGIC0.state != 3'd2 && guard < 40 * CLK_DIV) begin @(posedge clk); #1; guard++; end
        en = 1'b0;
        guard = 0;
        while (valid !== 1'b1 && guard < 120 * CLK_DIV) begin @(posedge clk); #1; guard++; end
        ok = (valid === 1'b1);
        repeat (4 * CLK_DIV) @(posedge clk);
        #1;
    endtask

    initial begin
        bit ok;
        real vos [N];
        do_reset();     // (first: the models read their plusargs at time 0)
        // inside the core's trim range, and off its 2.5 mV grid (no ties)
        if (law(0) == 1) vos = '{0.0261, -0.0261, 0.0163, -0.0163};
        else             vos = '{0.040, -0.040, 0.025, -0.025};

        // Q1: wiring of the input pairs
        for (int p = 0; p < 16; p++) begin
            {vinp, vinn} = p[3:0]; #1;
            for (int i = 0; i < N; i++)
                check(wired(i), $sformatf("Q1 instance %0d's vp/vn carry pair %0d (vinp=%b vinn=%b)", i, i / 2, vinp, vinn));
        end
        vinp = 2'b00; vinn = 2'b00;

        // Q2: trims crossed at every macro, after reset
        for (int i = 0; i < N; i++)
            check(crossed(i), $sformatf("Q2 instance %0d: macro trima = sarlogic trimb, macro trimb = sarlogic trima (after reset)", i));
        check_readback("after reset");
        for (int i = 0; i < N; i++)
            check(mac_trimb[5*i +: 5] == 5'd16 && mac_trima[5*i +: 5] == 5'd15,
                  $sformatf("Q6 instance %0d reads back trimb 16, trima 15 after reset (%0d, %0d)", i, mac_trimb[5*i +: 5], mac_trima[5*i +: 5]));

        // Q3: calibrate all four against their offsets, then convert 0 V
        for (int i = 0; i < N; i++) set_offset(i, vos[i]);
        set_pair(0, 0.0); set_pair(1, 0.0);
        cal = '1;
        convert(ok);
        cal = '0;
        check(ok, "Q3 the calibration of all four completes");
        for (int i = 0; i < N; i++) begin
            int t, ti;          // (no initialisers here: in an initial block they would run once, at time 0)
            t  = trim_of(i);
            ti = ideal_trim(i, vos[i]);
            check(crossed(i), $sformatf("Q2 instance %0d: trims crossed after calibration", i));
            check(t == ti, $sformatf("Q3 instance %0d (offset %.0f mV): calibration ends on trim %0d, a correct one on %0d", i, vos[i] * 1e3, t, ti));
            check(t > 0 && t < 31, $sformatf("Q3 instance %0d: the trim (%0d) is not on a rail", i, t));
            check(mac_trimb[5*i +: 5] == t, $sformatf("Q6 instance %0d: adc_trimb's lane reads the calibration's code (%0d, sarlogic %0d)",
                                                     i, mac_trimb[5*i +: 5], t));
        end
        check_readback("after calibration");
        convert(ok);
        check(ok, "Q3 the conversion after calibration completes");
        for (int i = 0; i < N; i++)
            check(code_of(i) >= 8'd127 && code_of(i) <= 8'd129,
                  $sformatf("Q3 instance %0d (offset %.0f mV): 0 V reads within 1 LSB of mid-scale after calibration (0x%02h)",
                            i, vos[i] * 1e3, code_of(i)));

        // Q4: the two converters of each pair on one signal, pair 1 a different one
        for (int s = 0; s <= 24; s++) begin
            real vd0, vd1;
            vd0 = -1.6 + 3.2 * s / 24.0;          // pair 0 sweeps up
            vd1 = 1.6 - 3.2 * s / 24.0 + 0.013;   // pair 1 sweeps down
            set_pair(0, vd0); set_pair(1, vd1);
            convert(ok);
            check(ok, $sformatf("Q4 step %0d: conversion completes", s));
            for (int i = 0; i < N; i++) begin
                int e;
                e = model_code(i, i < 2 ? vd0 : vd1, vos[i], trim_of(i));
                check(code_of(i) == e, $sformatf("Q4 step %0d instance %0d (%s): code 0x%02h, model 0x%02h",
                                                 s, i, (i % 2) ? "sar_macro_hv" : "sar_macro", code_of(i), e));
            end
            for (int k = 0; k < 2; k++) begin
                int d;
                d = int'(code_of(2 * k)) - int'(code_of(2 * k + 1));
                check(d >= -2 && d <= 2, $sformatf("Q4 step %0d pair %0d: sar_macro 0x%02h and sar_macro_hv 0x%02h agree within 2 LSB",
                                                   s, k, code_of(2 * k), code_of(2 * k + 1)));
            end
        end

        // Q5: instance 2 held in reset reads 0, the others convert
        set_pair(0, 0.5); set_pair(1, 0.5);
        inst_rst = 4'b0100;
        repeat (4 * CLK_DIV) @(posedge clk);
        convert(ok);
        check(ok, "Q5 conversion with instance 2 in reset completes");
        check(code_of(2) == 8'h00, $sformatf("Q5 instance 2 in reset reads 0 (0x%02h)", code_of(2)));
        for (int i = 0; i < N; i++) if (i != 2)
            check(code_of(i) == model_code(i, 0.5, vos[i], trim_of(i)),
                  $sformatf("Q5 instance %0d converts while instance 2 is in reset (0x%02h)", i, code_of(i)));
        inst_rst = '0;
        convert(ok);
        $display("INFO Q5: after its reset, instance 2's calibration code is %0d (the reset code 16; it had %0d): inst_rst discards a calibration",
                 mac_trimb[14:10], ideal_trim(2, vos[2]));

        // Q7: override instances 1 and 3 with codes that cancel their offsets
        // (linear law: -40 and -25 mV, trima - trimb = +8 and +5 codes at 5 mV;
        // the core's: -26.1 and -16.3 mV, +12 and +8 units at 2.1 mV), leave 0 and
        // 2 on sarlogic's codes
        begin
            int a [N], b [N];
            if (law(0) == 1) begin a = '{0, 31, 0, 24}; b = '{0, 8, 0, 8}; end   // +12 and +8 units
            else             begin a = '{0, 24, 0, 21}; b = '{0, 16, 0, 16}; end // +8 and +5 codes
            trima_ovr = {5'(a[3]), 5'(a[2]), 5'(a[1]), 5'(a[0])};
            trimb_ovr = {5'(b[3]), 5'(b[2]), 5'(b[1]), 5'(b[0])};
            #1;
            check_readback("override written, not enabled");
            for (int i = 0; i < N; i++) check(crossed(i), $sformatf("Q7 instance %0d: codes written but not enabled change nothing", i));
            trim_ovr_en = 4'b1010;
            @(posedge clk); #1;   // the pins come from registers: one clock edge after the write
            check_readback("override on 1 and 3");
            for (int i = 0; i < N; i++)
                if (trim_ovr_en[i]) check(pin_trima(i) == a[i] && pin_trimb(i) == b[i],
                                          $sformatf("Q7 instance %0d's macro takes the override (%0d, %0d), wanted (%0d, %0d)",
                                                    i, pin_trima(i), pin_trimb(i), a[i], b[i]));
                else check(crossed(i), $sformatf("Q7 instance %0d (not overridden) keeps sarlogic's codes, crossed", i));
            for (int s = 0; s < 5; s++) begin
                real vd;
                vd = -0.6 + 0.3 * s + 0.004;      // off the code boundaries (the override cancels the offset exactly)
                set_pair(0, vd); set_pair(1, vd);
                convert(ok);
                check(ok, $sformatf("Q7 step %0d: conversion completes", s));
                for (int i = 0; i < N; i++) begin
                    int e;
                    e = trim_ovr_en[i] ? model_code_mac(i, vd, vos[i], a[i], b[i])
                                       : model_code(i, vd, vos[i], trim_of(i));
                    check(code_of(i) == e, $sformatf("Q7 step %0d instance %0d (%s): code 0x%02h, model 0x%02h",
                                                     s, i, trim_ovr_en[i] ? "override" : "sarlogic", code_of(i), e));
                end
            end
            // the override really reaches the decision: the opposite extreme
            trima_ovr[9:5] = 5'd0; trimb_ovr[9:5] = 5'd31; #1;
            set_pair(0, 0.0); set_pair(1, 0.0);
            convert(ok);
            check(code_of(1) == model_code_mac(1, 0.0, vos[1], 0, 31) && code_of(1) < 8'd125,
                  $sformatf("Q7 instance 1 at trima 0, trimb 31: 0 V reads 0x%02h (model 0x%02h)",
                            code_of(1), model_code_mac(1, 0.0, vos[1], 0, 31)));
            check_readback("override at the extremes");
            // a calibration with the override on: the overridden macros' pins stay put
            cal = '1;
            convert(ok);
            cal = '0;
            check(ok, "Q7 a calibration with the override on completes");
            check(pin_trima(1) == 5'd0 && pin_trimb(1) == 5'd31 && pin_trima(3) == a[3] && pin_trimb(3) == b[3],
                  "Q7 the overridden macros' pins did not move during a calibration");
            for (int i = 0; i < N; i += 2)
                check(crossed(i) && trim_of(i) == ideal_trim(i, vos[i]),
                      $sformatf("Q7 instance %0d (not overridden) calibrates as before (%0d, a correct calibration %0d)",
                                i, trim_of(i), ideal_trim(i, vos[i])));
            check_readback("calibration with the override on");
            // override off: every macro back on sarlogic's codes, crossed
            trim_ovr_en = '0;
            @(posedge clk); #1;   // the pins come from registers: one clock edge after the write
            for (int i = 0; i < N; i++) check(crossed(i), $sformatf("Q7 instance %0d: override off, sarlogic's codes crossed again", i));
            check_readback("override off");
            trima_ovr = '0; trimb_ovr = '0;
        end

        if (law(0) == 1) $display("=== SAR_ADC_QUAD[core-trim]: %0d PASSED, %0d FAILED ===", np, nf);
        else             $display("=== SAR_ADC_QUAD: %0d PASSED, %0d FAILED ===", np, nf);
        $finish;
    end

    initial begin
        #(20_000_000);
        $display("FAIL TIMEOUT");
        if (law(0) == 1) $display("=== SAR_ADC_QUAD[core-trim]: %0d PASSED, %0d FAILED (TIMEOUT) ===", np, nf + 1);
        else             $display("=== SAR_ADC_QUAD: %0d PASSED, %0d FAILED (TIMEOUT) ===", np, nf + 1);
        $finish;
    end
endmodule
