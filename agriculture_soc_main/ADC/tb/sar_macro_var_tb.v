`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// sar_macro_var_tb.v -- the improved macros' models (ADC/sim/sar_macro_model.v):
// sar_macro_z (on-chip zero, pin samplez) and sar_macro_l (common-mode lift,
// pins lift[1:0]) beside a plain sar_macro_hv, and the model's common-mode law
// (CM_LAW), with the negative controls that show each check can fail:
//   Z  the zero: a decision while samplez is high, and the plates it leaves
//      when it falls, do not depend on the input; the cell with ZERO_DEAD = 1
//      (samplez ignored: the pin stuck at 0) keeps the input's sample and
//      differs; sample and samplez together are reported and decide X;
//   L  the lift: inputs at a common mode of 0.25 V with a 400 ns half period
//      give no decision without the lift (the plain cell, and the lift cell at
//      00), a right one with the lift at 01 and 1x, and a right one without the
//      lift at a long half period; with CM_LAW 0 the lift changes nothing.
// make -C ADC macro-var (Icarus). Ends with
//   "=== SAR_MACRO_VAR: <p> PASSED, <f> FAILED ===".
// -----------------------------------------------------------------------------
module sar_macro_var_tb;
    reg        sample = 1'b0, samplez = 1'b0, clk = 1'b0;
    reg  [7:0] ctlp = 8'h80, ctln = 8'h7f;
    reg  [4:0] ta = 5'd16, tb = 5'd16;
    reg  [1:0] lift = 2'b00;
    wire       qz, qzd, qh, ql;
    integer    np = 0, nf = 0;
`ifdef USE_POWER_PINS
    wire vdda = 1'b1, vref = 1'b1, vssa = 1'b0;
  `define SUP .vdda(vdda), .vref(vref), .vssa(vssa),
`else
  `define SUP
`endif
    sar_macro_z  uz  (`SUP .vp(1'b0), .vn(1'b0), .sample(sample), .samplez(samplez), .clk(clk),
                      .ctlp(ctlp), .ctln(ctln), .trima(ta), .trimb(tb), .latch_out(qz));
    sar_macro_z #(.ZERO_DEAD(1)) uzd (`SUP .vp(1'b0), .vn(1'b0), .sample(sample), .samplez(samplez), .clk(clk),
                      .ctlp(ctlp), .ctln(ctln), .trima(ta), .trimb(tb), .latch_out(qzd));
    sar_macro_hv uh  (`SUP .vp(1'b0), .vn(1'b0), .sample(sample), .clk(clk),
                      .ctlp(ctlp), .ctln(ctln), .trima(ta), .trimb(tb), .latch_out(qh));
    sar_macro_l  ul  (`SUP .vp(1'b0), .vn(1'b0), .sample(sample), .lift(lift), .clk(clk),
                      .ctlp(ctlp), .ctln(ctln), .trima(ta), .trimb(tb), .latch_out(ql));

    task set_in(input real p, input real n);
        begin
            uz.u_core.vext_p = p;  uz.u_core.vext_n = n;  uzd.u_core.vext_p = p; uzd.u_core.vext_n = n;
            uh.u_core.vext_p = p;  uh.u_core.vext_n = n;  ul.u_core.vext_p = p;  ul.u_core.vext_n = n;
        end
    endtask
    task set_vos(input real v);
        begin uz.u_core.vos = v; uzd.u_core.vos = v; uh.u_core.vos = v; ul.u_core.vos = v; end
    endtask
    task take_sample;                      // the normal sampling: sample high, then low
        begin sample = 1'b1; #50; sample = 1'b0; #50; end
    endtask
    task check(input ok, input [8*96-1:0] what);
        begin
            if (ok) np = np + 1;
            else begin nf = nf + 1; $display("FAIL %0s (at %0t: qz=%b qzd=%b qh=%b ql=%b)", what, $time, qz, qzd, qh, ql); end
        end
    endtask

    initial begin
        #1;
        uz.u_core.mode = 3; uzd.u_core.mode = 3; uh.u_core.mode = 3; ul.u_core.mode = 3;
        set_vos(-0.005);
        // ---------------------------------------------------------------- Z
        set_in(1.05, 0.75); take_sample;                       // +0.3 V held on every cell
        clk = 1'b1; #10;
        check(qz === 1'b1 && qzd === 1'b1 && qh === 1'b1, "Z0 a held +0.3 V: the vp side wins on every cell");
        clk = 1'b0; #40;
        samplez = 1'b1; #50; clk = 1'b1; #10;
        check(qz === 1'b0, "Z1 samplez high: the offset alone decides (-5 mV: vn side), not the +0.3 V input");
        check(qzd === 1'b1, "Z1n ZERO_DEAD: samplez ignored, the held +0.3 V still wins");
        check(qh === 1'b1, "Z1 the plain cell is not touched by samplez");
        clk = 1'b0; #40;
        samplez = 1'b0; #50; clk = 1'b1; #10;
        check(qz === 1'b0, "Z2 samplez fallen: the plates hold 0 V, the offset decides (vn side)");
        clk = 1'b0; #40;
        ctlp = 8'h7f; #10; clk = 1'b1; #10;
        check(qz === 1'b1, "Z2 one code step on the vp side (+7.0 mV) beats the -5 mV offset: a held 0 V");
        check(qzd === 1'b1, "Z2n ZERO_DEAD: still the +0.3 V sample");
        clk = 1'b0; #40; ctlp = 8'h80; #10;
        check(uz.u_core.n_zero == 1 && uzd.u_core.n_zero == 0 && uh.u_core.n_zero == 0, "Z3 one zero taken by sar_macro_z, none by the others");
        uz.u_core.vz_res = 0.020;                               // what the zero switches leave: +20 mV
        samplez = 1'b1; #50; samplez = 1'b0; #50; clk = 1'b1; #10;
        check(qz === 1'b1, "Z5 VZ_RES +20 mV on the zero beats the -5 mV offset: the residue is in the held zero");
        clk = 1'b0; #40; uz.u_core.vz_res = 0.0;
        set_in(0.75, 1.05); take_sample;                        // a normal sample after a zero: -0.3 V
        clk = 1'b1; #10;
        check(qz === 1'b0 && qzd === 1'b0 && qh === 1'b0, "Z6 a normal sample after the zero: -0.3 V, the vn side wins on every cell");
        clk = 1'b0; #40;
        sample = 1'b1; samplez = 1'b1; #10; clk = 1'b1; #10;
        check(qz === 1'bx && uz.u_core.zs_bad === 1'b1, "Z4 sample and samplez high together: reported, the decision is X");
        check(qzd === 1'b0 && uzd.u_core.zs_bad === 1'b0, "Z4n the cell that ignores samplez sees an ordinary sample");
        clk = 1'b0; #40; sample = 1'b0; samplez = 1'b0; #50;
        // ---------------------------------------------------------------- L
        set_vos(0.0);
        uh.u_core.cm_law = 1; ul.u_core.cm_law = 1;
        set_in(0.90, 1.00); take_sample; clk = 1'b1; #400;
        check(qh === 1'b0 && ql === 1'b0 && uh.u_core.n_cm_miss == 0, "L0 common mode 0.95 V, 400 ns: decided (vn side), no miss");
        clk = 1'b0; #400;
        set_in(0.30, 0.20); take_sample; clk = 1'b1; #400;      // +0.1 V at a common mode of 0.25 V
        check(qh === 1'b0 && uh.u_core.n_cm_miss == 0, "L1 (before clk falls nothing is counted)");
        clk = 1'b0; #400;
        check(qh === 1'b0 && uh.u_core.n_cm_miss == 1, "L1 plain cell, common mode 0.25 V, 400 ns: no decision, latch_out kept (WRONG: +0.1 V in)");
        check(ql === 1'b0 && ul.u_core.n_cm_miss == 1, "L1 lift cell at lift 00: the same");
        lift = 2'b10; take_sample; clk = 1'b1; #400;
        check(ql === 1'b1, "L2 lift 1x (VREF/2): the lifted cell decides, and right (vp side)");
        check(qh === 1'b0, "L2n the plain cell on the same input still holds the wrong value");
        clk = 1'b0; #400;
        check(ul.u_core.n_cm_miss == 1 && uh.u_core.n_cm_miss == 2, "L2 misses: none more on the lifted cell, one more on the plain cell");
        set_in(0.20, 0.30); lift = 2'b01; take_sample; clk = 1'b1; #400;
        check(ql === 1'b0, "L3 lift 01 (VREF/4, common mode 0.70 V): decides, and right (vn side)");
        clk = 1'b0; #400;
        set_in(0.30, 0.20); lift = 2'b00; take_sample; clk = 1'b1; #250000;
        check(qh === 1'b1 && ql === 1'b1, "L4 a 250 us half period decides without the lift (the firmware-only cure)");
        clk = 1'b0; #400;
        uh.u_core.cm_law = 0; ul.u_core.cm_law = 0;
        set_in(0.20, 0.30); take_sample; clk = 1'b1; #10;
        check(qh === 1'b0 && ql === 1'b0, "L5 CM_LAW 0 (the model as it was): decided at once at any common mode");
        clk = 1'b0; #40; lift = 2'b11; take_sample; clk = 1'b1; #10;
        check(qh === 1'b0 && ql === 1'b0, "L5 CM_LAW 0: the lift changes no decision");
        clk = 1'b0; #40;
        $display("=== SAR_MACRO_VAR: %0d PASSED, %0d FAILED ===", np, nf);
        $finish;
    end
endmodule
