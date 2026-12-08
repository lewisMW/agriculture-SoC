`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// tb_macro_pair_ams.v -- mixed-signal check of the ADC macros on the analog
// team's core: the chip's sar_adc with four converters (sar_ams_shim, xrun
// -ams), the macros bound to their transistor-level netlists
// (amsd_sky130_macro_sch.scs). Instance i converts input pair i/2; even
// instances are sar_macro (1.8 V sampling switch), odd sar_macro_hv
// (thick-oxide switch). The shim drives pair 0 and pair 1 with two different
// sines (VAMP0 at FIN0, VAMP1 at FIN1). Plain Verilog-2001 (xrun -ams takes
// no SystemVerilog).
//
// After an optional calibration (+cal: all four, with both pairs held at the
// common mode, vp = vn, through the shim's in_zero; the trims must end near
// mid-range, inside TRIM_LO..TRIM_HI), NCONV conversions of all four at
// once. For each conversion and instance the code is compared with the ideal
// code of the input at the instant the instance's sample signal fell
// (128 + 128*(vp - vn)/VREF, floored):
//   A1  every converter within TOL_ABS LSB of the ideal code
//   A2  the two converters of a pair (sar_macro and sar_macro_hv, on one
//       signal) within TOL_PAIR LSB of each other
//   A3  pair 1's converters follow pair 1's input, not pair 0's
//   A4  the shim's per-conversion check (AMSMON): every conversion within
//       its AMS_TOL_LSB (1 LSB) of the real-valued ideal code, code + 0.5 - ideal
// Ends with "=== MACRO_PAIR_AMS: <p> PASSED, <f> FAILED ===".
//
// SHIM_SAMPLE: the instances' sample signals inside sar_adc.
// -----------------------------------------------------------------------------
`ifndef SHIM_SAMPLE
`define SHIM_SAMPLE u_shim.u_sar_adc.inst_sample
`endif
module tb_macro_pair_ams;
    parameter real    TCLK     = 30.0;     // ns: PCLK
    parameter integer CLK_DIV  = 4;
    parameter integer NCONV    = 6;
    parameter integer TOL_ABS  = 3;
    parameter integer TOL_PAIR = 2;
    parameter integer TRIM_LO  = 8, TRIM_HI = 24;   // where a calibration of a matched core ends
    parameter real    VAMP0 = 0.4, FIN0 = 5.0e3, VAMP1 = 0.3, FIN1 = 7.0e3;
    localparam real   VREF = 1.8;

    reg        clk = 1'b0, rstn = 1'b0, en = 1'b0;
    reg  [3:0] cal = 4'b0000;
    wire       valid;
    wire [31:0] result;
    wire [19:0] mac_trima, mac_trimb;   // the codes on the macros' trim pins
    always #(TCLK/2.0) clk = ~clk;

    sar_ams_shim #(.RESULT_WIDTH(32), .CLK_DIV(CLK_DIV), .NUM_ADC_INSTANCES(4),
                   .VAMP_V(VAMP0), .FIN_HZ(FIN0), .VAMP1_V(VAMP1), .FIN1_HZ(FIN1)) u_shim (
        .clk(clk), .rstn(rstn), .en(en), .cal(cal),
        .clk_div(8'd0), .sample_div(8'd0),
        .inst_en(4'b1111), .inst_rst(4'b0000),
        .trim_ovr_en(4'b0000), .trima_ovr(20'd0), .trimb_ovr(20'd0),
        .mac_trima(mac_trima), .mac_trimb(mac_trimb),
        .ANALOG_IN(1'b0), .valid(valid), .result(result));

    // the instant each instance's sampling switch opened
    wire [3:0] smp = `SHIM_SAMPLE;
    real t_fall0, t_fall1, t_fall2, t_fall3;
    always @(negedge smp[0]) t_fall0 = $realtime;
    always @(negedge smp[1]) t_fall1 = $realtime;
    always @(negedge smp[2]) t_fall2 = $realtime;
    always @(negedge smp[3]) t_fall3 = $realtime;

    function real vd_at;               // vp - vn of pair p at t (ns)
        input integer p;
        input real    t;
        begin
            if (p == 0) vd_at = 2.0 * VAMP0 * $sin(6.283185307179586 * FIN0 * t * 1.0e-9);
            else        vd_at = 2.0 * VAMP1 * $sin(6.283185307179586 * FIN1 * t * 1.0e-9);
        end
    endfunction
    function integer ideal;
        input real vd;
        real x;
        begin
            x = 128.0 + 128.0 * vd / VREF;
            if (x < 0.0) ideal = 0;
            else if (x > 255.0) ideal = 255;
            else ideal = $rtoi($floor(x));
        end
    endfunction

    integer np = 0, nf = 0;
    integer guard, c, i, k, ex;
    integer code [0:3];
    integer tr [0:3];
    integer e [0:3];
    reg ok;

    task convert;
        begin
            @(posedge clk); #1 en = 1'b1;
            guard = 0;
            while (smp[0] !== 1'b1 && guard < 40 * CLK_DIV) begin @(posedge clk); #1; guard = guard + 1; end
            en = 1'b0;
            guard = 0;
            while (valid !== 1'b1 && guard < 120 * CLK_DIV) begin @(posedge clk); #1; guard = guard + 1; end
            ok = (valid === 1'b1);
            repeat (4 * CLK_DIV) @(posedge clk);
            #1;
        end
    endtask

    initial begin
        repeat (4) @(posedge clk);
        #1 rstn = 1'b1;
        repeat (8 * CLK_DIV) @(posedge clk);
        if ($test$plusargs("cal")) begin
            u_shim.in_zero = 1'b1;              // the inputs equal while calibrating
            cal = 4'b1111; convert; cal = 4'b0000;
            u_shim.in_zero = 1'b0;
            if (ok) np = np + 1; else begin nf = nf + 1; $display("FAIL [%0t] the calibration of all four does not complete", $time); end
            $display("trims after calibration: %0d %0d %0d %0d",
                     u_shim.u_sar_adc.u_logic.trim_val, u_shim.u_sar_adc.g_adc[1].u_logic.trim_val,
                     u_shim.u_sar_adc.g_adc[2].u_logic.trim_val, u_shim.u_sar_adc.g_adc[3].u_logic.trim_val);
            tr[0] = u_shim.u_sar_adc.u_logic.trim_val;        tr[1] = u_shim.u_sar_adc.g_adc[1].u_logic.trim_val;
            tr[2] = u_shim.u_sar_adc.g_adc[2].u_logic.trim_val; tr[3] = u_shim.u_sar_adc.g_adc[3].u_logic.trim_val;
            for (i = 0; i < 4; i = i + 1)
                if (tr[i] >= TRIM_LO && tr[i] <= TRIM_HI) np = np + 1;
                else begin nf = nf + 1;
                    $display("FAIL [%0t] C1 instance %0d: the calibration ends on trim %0d, outside %0d..%0d (a rail: trims not crossed?)",
                             $time, i, tr[i], TRIM_LO, TRIM_HI); end
        end
        for (c = 0; c < NCONV; c = c + 1) begin
            repeat (c * 97) @(posedge clk);   // spread the conversions over the sines
            convert;
            if (ok) np = np + 1; else begin nf = nf + 1; $display("FAIL [%0t] conversion %0d does not complete", $time, c); end
            for (i = 0; i < 4; i = i + 1) code[i] = result[8*i +: 8];
            e[0] = ideal(vd_at(0, t_fall0)); e[1] = ideal(vd_at(0, t_fall1));
            e[2] = ideal(vd_at(1, t_fall2)); e[3] = ideal(vd_at(1, t_fall3));
            $display("conversion %0d: codes %3d %3d | %3d %3d   ideal %3d %3d | %3d %3d", c,
                     code[0], code[1], code[2], code[3], e[0], e[1], e[2], e[3]);
            for (i = 0; i < 4; i = i + 1)
                if (code[i] >= e[i] - TOL_ABS && code[i] <= e[i] + TOL_ABS) np = np + 1;
                else begin nf = nf + 1;
                    $display("FAIL [%0t] A1 conversion %0d instance %0d (%0s): code %0d, ideal %0d", $time, c, i,
                             (i % 2) ? "sar_macro_hv" : "sar_macro", code[i], e[i]); end
            for (k = 0; k < 2; k = k + 1)
                if (code[2*k] - code[2*k+1] <= TOL_PAIR && code[2*k+1] - code[2*k] <= TOL_PAIR) np = np + 1;
                else begin nf = nf + 1;
                    $display("FAIL [%0t] A2 conversion %0d pair %0d: sar_macro %0d, sar_macro_hv %0d", $time, c, k, code[2*k], code[2*k+1]); end
            ex = ideal(vd_at(0, t_fall2));
            if (ex < e[2] - 2 * TOL_ABS || ex > e[2] + 2 * TOL_ABS) begin
                if (code[2] < ex - TOL_ABS || code[2] > ex + TOL_ABS) np = np + 1;
                else begin nf = nf + 1;
                    $display("FAIL [%0t] A3 conversion %0d: instance 2 reads pair 0's input (%0d), not pair 1's (%0d)", $time, c, ex, e[2]); end
            end
        end
        if (u_shim.amsmon_n > 0 && u_shim.amsmon_fail == 0) np = np + 1;
        else begin nf = nf + 1;
            $display("FAIL [%0t] A4 the shim's per-conversion check: %0d of %0d conversions outside AMS_TOL_LSB",
                     $time, u_shim.amsmon_fail, u_shim.amsmon_n); end
        $display("=== MACRO_PAIR_AMS: %0d PASSED, %0d FAILED ===", np, nf);
        $finish;
    end
endmodule
