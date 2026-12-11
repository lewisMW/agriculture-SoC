`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// sar_macro_var_tb.v -- the improved macros' models (ADC/sim/sar_macro_model.v):
// sar_macro_z (on-chip zero, pins samplep and samplez beside an ungated sample)
// and sar_macro_g (common-mode lift, pins lift[1:0]) beside a plain
// sar_macro_hv, and the model's common-mode law (CM_LAW), with the negative
// controls that show each check can fail:
//   Z  the zero: with samplez the P array samples the vn pad: a decision during
//      that sampling (the calibration's way) and the plates it leaves do not
//      depend on the input; with samplep it is a normal conversion; the cell
//      with ZERO_DEAD = 1 (samplez ignored: the pin stuck at 0) keeps its old P
//      plate and differs; neither pin high during a sampling: the P plate is
//      not refreshed and an ERROR is printed; both high: an ERROR, and X until
//      a good sampling;
//   L  the lift: inputs at a common mode of 0.25 V with a 400 ns half period
//      give no decision without the lift (the plain cell, and the lift cell at
//      00), a right one with the lift at 01 and 1x, and a right one without the
//      lift at a long half period; with CM_LAW 0 the lift changes nothing.
//   O  sar_macro_z, the cases of the cell's author: the enable 5 ns before or
//      after sample at the rising and at the falling edge (a build's skew), in
//      all four orders, for a normal and for a zero sampling; the sampling
//      counts after them; the trim stepped during a held zero sampling (what
//      the calibration with the zero does); an enable pulsing while sample is
//      low.
//   ZB sar_macro_zb and sar_macro_zb_r (the zero macro with a booster: the same
//      model under their own names) on sar_macro_z's pins: the same decision at
//      every clock of the bench, the same samplings counted.
//   G  when the lift pins act: a change during a conversion is ignored until
//      the next sampling; a change while sample is high or within 30 ns of
//      its falling edge is counted, reported, and spoils that conversion (X).
//   ZG sar_macro_zg and sar_macro_zg_r (the zero and the lift on one cell):
//      with lift 00 on sar_macro_z's pins the same decision as sar_macro_z at
//      every clock of the bench (section O included) and the same samplings
//      counted; with samplep = sample, samplez = 0 and the lift on
//      sar_macro_g's pins the same decision as sar_macro_g at every clock
//      (sections L and G included, X for X) and the same lift faults counted;
//      the cell with LIFT_DEAD = 1 must differ there (control). Then, with the
//      common-mode law: a zero with lift 1x and vn at ground decides in time
//      (the plates at vn + VREF/2), the same zero with lift 00 does not (the
//      control the macro's contract names), and a lifted normal sampling near
//      ground decides right.
//   ZG2 sar_macro_zg2 (the revision on comparator_bin): with lift 00 on
//      sar_macro_z's pins the same decision as sar_macro_z at every clock of
//      this bench (whose inputs stay further from the thresholds than the two
//      trim laws differ); its comparator's thresholds at the 32 complementary
//      codes, at common modes 0.9 and 1.2 V, within 1 mV of comparator_bin's
//      measured ones, 32 distinct and strictly monotonic, where sar_macro_zg's
//      trim has 17 levels. Control: +sar_macro_bin_law=1 (sar_macro_zg's law in
//      the new cell) fails ZG2-2.
//   ZG4 sar_macro_zg4 and sar_macro_zg4_r (comparator_binw): as ZG2, against
//      comparator_binw's measured thresholds (its own figures); ZG4-3 the
//      mirrored cell's law is the cell's. Controls: compiled with
//      SAR_MACRO_LAW_SWAP (each kind takes the other kind's figures) ZG2-2 and
//      ZG4-2 must both fail (make macro-var-lawneg); +sar_macro_bin_law=1 fails both.
// make -C ADC macro-var (Icarus). Ends with
//   "=== SAR_MACRO_VAR: <p> PASSED, <f> FAILED ===".
// -----------------------------------------------------------------------------
module sar_macro_var_tb;
    reg        sample = 1'b0, samplep = 1'b0, samplez = 1'b0, clk = 1'b0;
    reg  [7:0] ctlp = 8'h80, ctln = 8'h7f;
    reg  [4:0] ta = 5'd16, tb = 5'd16;
    reg  [1:0] lift = 2'b00;
    integer    g_miss, od, on0, oz0, oe0, om0, ob0;
    wire       qz, qzd, qh, ql;
    integer    np = 0, nf = 0;
`ifdef USE_POWER_PINS
    wire vdda = 1'b1, vref = 1'b1, vssa = 1'b0;
  `define SUP .vdda(vdda), .vref(vref), .vssa(vssa),
`else
  `define SUP
`endif
    sar_macro_z  uz  (`SUP .vp(1'b0), .vn(1'b0), .sample(sample), .samplep(samplep), .samplez(samplez), .clk(clk),
                      .ctlp(ctlp), .ctln(ctln), .trima(ta), .trimb(tb), .latch_out(qz));
    sar_macro_z #(.ZERO_DEAD(1)) uzd (`SUP .vp(1'b0), .vn(1'b0), .sample(sample), .samplep(samplep), .samplez(samplez), .clk(clk),
                      .ctlp(ctlp), .ctln(ctln), .trima(ta), .trimb(tb), .latch_out(qzd));
    // sar_macro_zb and its mirrored cell: the same model as sar_macro_z under their own names, on
    // the same pins and given the same settings: every decision must be sar_macro_z's
    wire qzb, qzbr;
    sar_macro_zb   uzb  (`SUP .vp(1'b0), .vn(1'b0), .sample(sample), .samplep(samplep), .samplez(samplez), .clk(clk),
                      .ctlp(ctlp), .ctln(ctln), .trima(ta), .trimb(tb), .latch_out(qzb));
    sar_macro_zb_r uzbr (`SUP .vp(1'b0), .vn(1'b0), .sample(sample), .samplep(samplep), .samplez(samplez), .clk(clk),
                      .ctlp(ctlp), .ctln(ctln), .trima(ta), .trimb(tb), .latch_out(qzbr));
    integer nzb_cmp = 0, nzb_diff = 0;
    always @(negedge clk) begin          // (a decision is out 2.8 ns after clk rises; clk is high 10 ns or more)
        nzb_cmp = nzb_cmp + 1;
        if (qzb !== qz || qzbr !== qz) nzb_diff = nzb_diff + 1;
    end
    // sar_macro_zg: on sar_macro_z's pins with lift 00 (uzg, uzgr), on sar_macro_g's pins with
    // samplep = sample and samplez = 0 (uzgl, and uzgld with its lift pins dead), and one of its own
    // for section ZG (uzgc: sar_macro_z's pins, its own lift lzg, 00 until then)
    reg  [1:0] lzg = 2'b00;
    wire qzg, qzgr, qzgl, qzgld, qzgc;
    sar_macro_zg   uzg  (`SUP .vp(1'b0), .vn(1'b0), .sample(sample), .samplep(samplep), .samplez(samplez), .lift(2'b00),
                         .clk(clk), .ctlp(ctlp), .ctln(ctln), .trima(ta), .trimb(tb), .latch_out(qzg));
    sar_macro_zg_r uzgr (`SUP .vp(1'b0), .vn(1'b0), .sample(sample), .samplep(samplep), .samplez(samplez), .lift(2'b00),
                         .clk(clk), .ctlp(ctlp), .ctln(ctln), .trima(ta), .trimb(tb), .latch_out(qzgr));
    sar_macro_zg   uzgl (`SUP .vp(1'b0), .vn(1'b0), .sample(sample), .samplep(sample), .samplez(1'b0), .lift(lift),
                         .clk(clk), .ctlp(ctlp), .ctln(ctln), .trima(ta), .trimb(tb), .latch_out(qzgl));
    sar_macro_zg #(.LIFT_DEAD(1)) uzgld (`SUP .vp(1'b0), .vn(1'b0), .sample(sample), .samplep(sample), .samplez(1'b0), .lift(lift),
                         .clk(clk), .ctlp(ctlp), .ctln(ctln), .trima(ta), .trimb(tb), .latch_out(qzgld));
    sar_macro_zg   uzgc (`SUP .vp(1'b0), .vn(1'b0), .sample(sample), .samplep(samplep), .samplez(samplez), .lift(lzg),
                         .clk(clk), .ctlp(ctlp), .ctln(ctln), .trima(ta), .trimb(tb), .latch_out(qzgc));
    wire qzg2;
    sar_macro_zg2  uzg2 (`SUP .vp(1'b0), .vn(1'b0), .sample(sample), .samplep(samplep), .samplez(samplez), .lift(2'b00),
                         .clk(clk), .ctlp(ctlp), .ctln(ctln), .trima(ta), .trimb(tb), .latch_out(qzg2));
    integer nzg_cmp = 0, nzg_diff = 0, nzgl_diff = 0, nzgld_diff = 0, nzg2_diff = 0, k1, k2, nl1, nl2, nmono;
    real    lv1 [0:31], lv2 [0:31];
    // comparator_bin's thresholds as measured (the extracted comparator alone, tt 27 C 1.8 V, its pins at
    // trima = a, trimb = 31 - a, a = 0..31; threshold on vp - vn in mV; analog/cadence/pv/README.md, section
    // "comparator_bin": the rows tt 27 C at CM 0.9 V and 1.2 V of its table end on these first and last values)
    real    th09 [0:31], th12 [0:31], th_m, err09, err12;
    initial begin
        th09[ 0] =  34.0698; th09[ 1] =  31.0425; th09[ 2] =  29.6753; th09[ 3] =  26.8921; th09[ 4] =  24.5972;
        th09[ 5] =  21.8140; th09[ 6] =  20.4468; th09[ 7] =  17.7368; th09[ 8] =  15.1245; th09[ 9] =  12.3169;
        th09[10] =  10.9985; th09[11] =   8.2886; th09[12] =   6.3110; th09[13] =   3.6011; th09[14] =   2.2827;
        th09[15] =  -0.4517; th09[16] =  -3.5034; th09[17] =  -6.2134; th09[18] =  -7.5561; th09[19] = -10.2905;
        th09[20] = -12.2925; th09[21] = -14.9780; th09[22] = -16.3208; th09[23] = -19.1284; th09[24] = -21.8140;
        th09[25] = -24.5483; th09[26] = -25.9155; th09[27] = -28.7476; th09[28] = -31.0425; th09[29] = -33.8745;
        th09[30] = -35.2417; th09[31] = -38.2690;
        th12[ 0] =  66.0034; th12[ 1] =  60.1440; th12[ 2] =  57.6050; th12[ 3] =  52.2095; th12[ 4] =  47.8394;
        th12[ 5] =  42.3706; th12[ 6] =  39.7827; th12[ 7] =  34.5093; th12[ 8] =  29.4311; th12[ 9] =  24.0601;
        th12[10] =  21.4722; th12[11] =  16.2720; th12[12] =  12.4146; th12[13] =   7.1655; th12[14] =   4.6021;
        th12[15] =  -0.6226; th12[16] =  -6.5064; th12[17] = -11.7554; th12[18] = -14.3188; th12[19] = -19.5923;
        th12[20] = -23.4985; th12[21] = -28.6987; th12[22] = -31.2378; th12[23] = -36.7065; th12[24] = -41.8823;
        th12[25] = -47.1558; th12[26] = -49.7925; th12[27] = -55.2612; th12[28] = -59.7534; th12[29] = -65.2222;
        th12[30] = -67.8589; th12[31] = -73.7183;
    end
    always @(negedge clk) if (qzg2 !== qz) nzg2_diff = nzg2_diff + 1;
    // sar_macro_zg4 and its mirrored cell (comparator_binw, the low-threshold pair at W 2 um): section ZG4
    wire qzg4, qzg4r;
    sar_macro_zg4   uzg4  (`SUP .vp(1'b0), .vn(1'b0), .sample(sample), .samplep(samplep), .samplez(samplez), .lift(2'b00),
                           .clk(clk), .ctlp(ctlp), .ctln(ctln), .trima(ta), .trimb(tb), .latch_out(qzg4));
    sar_macro_zg4_r uzg4r (`SUP .vp(1'b0), .vn(1'b0), .sample(sample), .samplep(samplep), .samplez(samplez), .lift(2'b00),
                           .clk(clk), .ctlp(ctlp), .ctln(ctln), .trima(ta), .trimb(tb), .latch_out(qzg4r));
    integer nzg4_diff = 0, nl4, nmono4, k3;
    real    lv4 [0:31], th4_09 [0:31], th4_12 [0:31], err4_09, err4_12, err4r;
    always @(negedge clk) if (qzg4 !== qz || qzg4r !== qz) nzg4_diff = nzg4_diff + 1;
    // comparator_binw's thresholds as measured (the extracted comparator alone, tt 27 C 1.8 V, trima = a and
    // trimb = 31 - a at its pins, a = 0..31; threshold on vp - vn in mV): its builder's table
    // (round 3, mc/runs/law32_binw_tt27/law32_table.txt, macro-trim's row form), copied value for value
    initial begin
        th4_09[ 0] =   37.0938; th4_09[ 1] =   33.8438; th4_09[ 2] =   32.3438; th4_09[ 3] =   29.3438;
        th4_09[ 4] =   26.8438; th4_09[ 5] =   23.7812; th4_09[ 6] =   22.2812; th4_09[ 7] =   19.3438;
        th4_09[ 8] =   16.4688; th4_09[ 9] =   13.4688; th4_09[10] =   11.9688; th4_09[11] =    9.0938;
        th4_09[12] =    6.9062; th4_09[13] =    3.9062; th4_09[14] =    2.4688; th4_09[15] =   -0.4688;
        th4_09[16] =   -3.8438; th4_09[17] =   -6.7812; th4_09[18] =   -8.2812; th4_09[19] =  -11.2188;
        th4_09[20] =  -13.4062; th4_09[21] =  -16.3438; th4_09[22] =  -17.7812; th4_09[23] =  -20.7812;
        th4_09[24] =  -23.7812; th4_09[25] =  -26.7188; th4_09[26] =  -28.1562; th4_09[27] =  -31.2188;
        th4_09[28] =  -33.7188; th4_09[29] =  -36.7188; th4_09[30] =  -38.2188; th4_09[31] =  -41.3438;
        th4_12[ 0] =   59.7812; th4_12[ 1] =   54.5312; th4_12[ 2] =   52.0938; th4_12[ 3] =   47.1562;
        th4_12[ 4] =   43.1562; th4_12[ 5] =   38.1562; th4_12[ 6] =   35.7812; th4_12[ 7] =   30.9688;
        th4_12[ 8] =   26.3438; th4_12[ 9] =   21.4688; th4_12[10] =   19.0938; th4_12[11] =   14.4062;
        th4_12[12] =   10.8438; th4_12[13] =    6.0938; th4_12[14] =    3.7188; th4_12[15] =   -1.0312;
        th4_12[16] =   -6.4062; th4_12[17] =  -11.1562; th4_12[18] =  -13.5312; th4_12[19] =  -18.2812;
        th4_12[20] =  -21.9062; th4_12[21] =  -26.5938; th4_12[22] =  -28.9688; th4_12[23] =  -33.8438;
        th4_12[24] =  -38.5938; th4_12[25] =  -43.4062; th4_12[26] =  -45.7812; th4_12[27] =  -50.7188;
        th4_12[28] =  -54.7812; th4_12[29] =  -59.6562; th4_12[30] =  -61.9688; th4_12[31] =  -66.9688;
    end
    always @(negedge clk) begin
        nzg_cmp = nzg_cmp + 1;
        if (qzg !== qz || qzgr !== qz) nzg_diff = nzg_diff + 1;
        if (qzgl !== ql) nzgl_diff = nzgl_diff + 1;
        if (qzgld !== ql) nzgld_diff = nzgld_diff + 1;
    end
    // the common-mode law as the bench sets it on sar_macro_z and on sar_macro_g
    always @(uz.u_core.cm_law) begin uzg.u_core.cm_law = uz.u_core.cm_law; uzgr.u_core.cm_law = uz.u_core.cm_law; uzg2.u_core.cm_law = uz.u_core.cm_law; uzg4.u_core.cm_law = uz.u_core.cm_law; uzg4r.u_core.cm_law = uz.u_core.cm_law; end
    always @(ul.u_core.cm_law) begin uzgl.u_core.cm_law = ul.u_core.cm_law; uzgld.u_core.cm_law = ul.u_core.cm_law; end
    sar_macro_hv uh  (`SUP .vp(1'b0), .vn(1'b0), .sample(sample), .clk(clk),
                      .ctlp(ctlp), .ctln(ctln), .trima(ta), .trimb(tb), .latch_out(qh));
    sar_macro_g  ul  (`SUP .vp(1'b0), .vn(1'b0), .sample(sample), .lift(lift), .clk(clk),
                      .ctlp(ctlp), .ctln(ctln), .trima(ta), .trimb(tb), .latch_out(ql));

    task set_in(input real p, input real n);
        begin
            uz.u_core.vext_p = p;  uz.u_core.vext_n = n;  uzd.u_core.vext_p = p; uzd.u_core.vext_n = n;
            uzb.u_core.vext_p = p; uzb.u_core.vext_n = n; uzbr.u_core.vext_p = p; uzbr.u_core.vext_n = n;
            uh.u_core.vext_p = p;  uh.u_core.vext_n = n;  ul.u_core.vext_p = p;  ul.u_core.vext_n = n;
            uzg.u_core.vext_p = p; uzg.u_core.vext_n = n; uzgr.u_core.vext_p = p; uzgr.u_core.vext_n = n;
            uzgl.u_core.vext_p = p; uzgl.u_core.vext_n = n; uzgld.u_core.vext_p = p; uzgld.u_core.vext_n = n;
            uzgc.u_core.vext_p = p; uzgc.u_core.vext_n = n; uzg2.u_core.vext_p = p; uzg4.u_core.vext_p = p; uzg4r.u_core.vext_p = p; uzg2.u_core.vext_n = n; uzg4.u_core.vext_n = n; uzg4r.u_core.vext_n = n;
        end
    endtask
    task set_vos(input real v);
        begin uz.u_core.vos = v; uzd.u_core.vos = v; uh.u_core.vos = v; ul.u_core.vos = v; uzb.u_core.vos = v; uzbr.u_core.vos = v;
              uzg.u_core.vos = v; uzgr.u_core.vos = v; uzgl.u_core.vos = v; uzgld.u_core.vos = v; uzgc.u_core.vos = v; uzg2.u_core.vos = v; uzg4.u_core.vos = v; uzg4r.u_core.vos = v; end
    endtask
    task take_sample;                      // a normal sampling: sample and samplep together
        begin sample = 1'b1; samplep = 1'b1; #50; sample = 1'b0; samplep = 1'b0; #50; end
    endtask
    task take_zero;                        // a zero: sample and samplez together
        begin sample = 1'b1; samplez = 1'b1; #50; sample = 1'b0; samplez = 1'b0; #50; end
    endtask
    task check(input ok, input [8*128-1:0] what);
        begin
            if (ok) np = np + 1;
            else begin nf = nf + 1; $display("FAIL %0s (at %0t: qz=%b qzd=%b qh=%b ql=%b)", what, $time, qz, qzd, qh, ql); end
        end
    endtask
    function real absr(input real x);
        absr = (x < 0.0) ? -x : x;
    endfunction

    initial begin
        #1;
        uz.u_core.mode = 3; uzd.u_core.mode = 3; uh.u_core.mode = 3; ul.u_core.mode = 3; uzb.u_core.mode = 3; uzbr.u_core.mode = 3;
        uzg.u_core.mode = 3; uzgr.u_core.mode = 3; uzgl.u_core.mode = 3; uzgld.u_core.mode = 3; uzgc.u_core.mode = 3; uzg2.u_core.mode = 3; uzg4.u_core.mode = 3; uzg4r.u_core.mode = 3;
        set_vos(-0.005);
        // ---------------------------------------------------------------- Z
        set_in(1.05, 0.75); take_sample;                       // +0.3 V held on every cell
        clk = 1'b1; #10;
        check(qz === 1'b1 && qzd === 1'b1 && qh === 1'b1, "Z0 samplep: a held +0.3 V, the vp side wins on every cell");
        clk = 1'b0; #40;
        sample = 1'b1; samplez = 1'b1; #50; clk = 1'b1; #10;   // a decision while a zero is sampled
        check(qz === 1'b0, "Z1 samplez with sample: the P side is the vn pad, the offset alone decides (-5 mV), not the +0.3 V input");
        check(qzd === 1'b1, "Z1n ZERO_DEAD: samplez ignored, the P plate is still the old +0.3 V sample");
        check(qh === 1'b1, "Z1 the plain cell sees the input");
        clk = 1'b0; #40;
        sample = 1'b0; samplez = 1'b0; #50; clk = 1'b1; #10;
        check(qz === 1'b0, "Z2 the zero held: both plates at vn, the offset decides (vn side)");
        clk = 1'b0; #40;
        ctlp = 8'h7f; #10; clk = 1'b1; #10;
        check(qz === 1'b1, "Z2 one code step on the vp side (+7.0 mV) beats the -5 mV offset: a held 0 V");
        check(qzd === 1'b1, "Z2n ZERO_DEAD: the P plate was not refreshed, the old sample still wins");
        clk = 1'b0; #40; ctlp = 8'h80; #10;
        check(uz.u_core.n_zero == 1 && uzd.u_core.n_zero == 0 && uh.u_core.n_zero == 0, "Z3 one zero taken by sar_macro_z, none by the others");
        check(uz.u_core.z_err_none === 1'b0 && uz.u_core.z_err_both === 1'b0 && uzd.u_core.z_err_none === 1'b0,
              "Z3 no ERROR so far (the cell with the dead pin prints none: its bench must find it)");
        uz.u_core.vz_res = 0.020; uzb.u_core.vz_res = 0.020; uzbr.u_core.vz_res = 0.020;                               // what the zero's switches leave: +20 mV
        uzg.u_core.vz_res = 0.020; uzgr.u_core.vz_res = 0.020; uzg2.u_core.vz_res = 0.020; uzg4.u_core.vz_res = 0.020; uzg4r.u_core.vz_res = 0.020;
        take_zero; clk = 1'b1; #10;
        check(qz === 1'b1, "Z5 VZ_RES +20 mV on the zero beats the -5 mV offset: the residue is in the held zero");
        clk = 1'b0; #40; uz.u_core.vz_res = 0.0; uzb.u_core.vz_res = 0.0; uzbr.u_core.vz_res = 0.0; uzg.u_core.vz_res = 0.0; uzgr.u_core.vz_res = 0.0; uzg2.u_core.vz_res = 0.0; uzg4.u_core.vz_res = 0.0; uzg4r.u_core.vz_res = 0.0;
        set_in(0.75, 1.05); take_sample;                        // a normal sample after a zero: -0.3 V
        clk = 1'b1; #10;
        check(qz === 1'b0 && qzd === 1'b0 && qh === 1'b0, "Z6 a normal sample after the zero: -0.3 V, the vn side wins on every cell");
        clk = 1'b0; #40;
        // neither pin with sample: the P plate keeps 0.75 V (the last vp), the N plate takes the new vn
        set_in(0.30, 0.50); sample = 1'b1; #50; sample = 1'b0; #50; clk = 1'b1; #10;
        check(qz === 1'b1 && uz.u_core.z_err_none === 1'b1, "Z7 neither samplep nor samplez: reported, the P plate NOT refreshed (old 0.75 V against the new vn 0.50 V)");
        check(qh === 1'b0, "Z7 the plain cell took the new -0.2 V");
        clk = 1'b0; #40;
        // both pins with sample
        set_in(1.05, 0.75); sample = 1'b1; samplep = 1'b1; samplez = 1'b1; #50; clk = 1'b1; #10;
        check(qz === 1'bx, "Z4 samplep and samplez together: the decision during the sampling is X");
        clk = 1'b0; #40; sample = 1'b0; samplep = 1'b0; samplez = 1'b0; #50; clk = 1'b1; #10;
        check(qz === 1'bx && uz.u_core.z_err_both === 1'b1, "Z4 reported, and X after it");
        check(qzd === 1'b1 && uzd.u_core.z_err_both === 1'b0, "Z4n the cell that ignores samplez took an ordinary sample");
        clk = 1'b0; #40;
        take_sample; clk = 1'b1; #10;
        check(qz === 1'b1, "Z8 a good sampling after it: decisions again (+0.3 V)");
        clk = 1'b0; #40;
        check(uz.n_norm == 3 && uz.n_zero == 2 && uz.n_neither == 1 && uz.n_mixed == 1 && uz.n_both >= 1,
              "Z9 the cell's own count of its samplings: 3 normal, 2 zero, 1 with neither pin, 1 with both");
        check(uzd.n_norm == 4 && uzd.n_zero == 0 && uzd.n_neither == 3 && uzd.n_mixed == 0 && uzd.n_both == 0,
              "Z9n the cell with the dead pin: no zero; the two zeros count as samplings with neither pin, the one with both as normal");
        // the zero and the common-mode law: while a zero is sampled the comparator sees the vn pad on both sides
        uz.u_core.cm_law = 1; uh.u_core.cm_law = 1; uzb.u_core.cm_law = 1; uzbr.u_core.cm_law = 1;
        set_in(0.10, 0.90); g_miss = uh.u_core.n_cm_miss;       // vn at 0.90 V, vp near ground: their mean is 0.50 V
        sample = 1'b1; samplez = 1'b1; #50; clk = 1'b1; #400; clk = 1'b0; #40;
        check(uz.u_core.n_cm_miss == 0, "Z10 a decision while a zero is sampled goes by vn's common mode (0.90 V): made in time");
        check(uh.u_core.n_cm_miss == g_miss + 1, "Z10n the plain cell on the same pads sees their mean (0.50 V): no decision in 400 ns");
        sample = 1'b0; samplez = 1'b0; #50;
        uz.u_core.cm_law = 0; uh.u_core.cm_law = 0; uh.u_core.n_cm_miss = 0; uzb.u_core.cm_law = 0; uzbr.u_core.cm_law = 0;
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
        // ---------------------------------------------------------------- G
        // when the lift pins act: at the sampling (sample high and 30 ns after its fall), not later
        check(ul.n_lift_bad == 0, "G0 so far lift moved only while the converter waited: nothing counted");
        ul.u_core.cm_law = 1;
        lift = 2'b00; set_in(0.30, 0.20); take_sample;          // +0.1 V at 0.25 V, taken with lift 00
        lift = 2'b10; #10;                                      // 50 ns after sample fell: too late for this conversion
        g_miss = ul.u_core.n_cm_miss; clk = 1'b1; #400; clk = 1'b0; #400;
        check(ul.u_core.n_cm_miss == g_miss + 1 && ul.n_lift_bad == 0,
              "G1 lift raised during the conversion: ignored (no decision at 0.25 V, as with lift 00), and no error");
        take_sample; clk = 1'b1; #400;
        check(ql === 1'b1 && ul.u_core.n_cm_miss == g_miss + 1, "G2 the next sampling takes it: decides, and right");
        clk = 1'b0; #400;
        lift = 2'b00; #10; g_miss = ul.u_core.n_cm_miss; clk = 1'b1; #400; clk = 1'b0; #400;
        check(ul.u_core.n_cm_miss == g_miss && ul.n_lift_bad == 0,
              "G3 lift dropped during the conversion: ignored too (it still decides with the lift it took)");
        // the rule broken: a change while sample is high
        sample = 1'b1; samplep = 1'b1; #25; lift = 2'b10; #25; sample = 1'b0; samplep = 1'b0; #50;
        clk = 1'b1; #400;
        check(ul.n_lift_bad == 1 && ql === 1'bx, "G4n lift changed while sample was high: counted, that conversion decides X");
        check(qh !== 1'bx, "G4 the plain cell beside it is not touched");
        clk = 1'b0; #400;
        take_sample; clk = 1'b1; #400;
        check(ql === 1'b1 && ul.n_lift_bad == 1, "G5 the next sampling is clean: decides again, with the lift");
        clk = 1'b0; #400;
        // ... and a change 10 ns after sample fell; one 40 ns after it is in time
        sample = 1'b1; samplep = 1'b1; #50; sample = 1'b0; samplep = 1'b0; #10; lift = 2'b01; #40;
        clk = 1'b1; #400;
        check(ul.n_lift_bad == 2 && ql === 1'bx, "G6n lift changed 10 ns after sample fell: counted, X");
        clk = 1'b0; #400;
        sample = 1'b1; samplep = 1'b1; #50; sample = 1'b0; samplep = 1'b0; #40; lift = 2'b00; #10;
        clk = 1'b1; #400;
        check(ul.n_lift_bad == 2 && ql === 1'b1, "G7 lift changed 40 ns after sample fell: in time, not counted, this conversion keeps lift 01");
        clk = 1'b0; #400;
        ul.u_core.cm_law = 0;
        // ---------------------------------------------------------------- O
        // every order of the edges: the enable 5 ns before (-) or after (+) sample at the rising
        // and at the falling edge. od[0]: it rises after sample (else before); od[1]: it falls after
        set_vos(-0.005); #100;
        on0 = uz.n_norm; oz0 = uz.n_zero; oe0 = uz.n_neither; om0 = uz.n_mixed; ob0 = uz.n_both;
        for (od = 0; od < 4; od = od + 1) begin : orders
            set_in(1.05, 0.75);
            if (od[0]) begin sample = 1'b1; #5; samplep = 1'b1; end else begin samplep = 1'b1; #5; sample = 1'b1; end
            #50;
            if (od[1]) begin sample = 1'b0; #5; samplep = 1'b0; end else begin samplep = 1'b0; #5; sample = 1'b0; end
            #50; clk = 1'b1; #10;
            check(qz === 1'b1, "O1 samplep 5 ns before/after sample at either end: a normal sampling of +0.3 V");
            clk = 1'b0; #40;
            set_in(1.05, 0.75);
            if (od[0]) begin sample = 1'b1; #5; samplez = 1'b1; end else begin samplez = 1'b1; #5; sample = 1'b1; end
            #50;
            if (od[1]) begin sample = 1'b0; #5; samplez = 1'b0; end else begin samplez = 1'b0; #5; sample = 1'b0; end
            #50; clk = 1'b1; #10;
            check(qz === 1'b0, "O2 samplez 5 ns before/after sample at either end: a zero (the -5 mV offset decides), not the +0.3 V input");
            check(qzd === 1'b1, "O2n the cell with the dead pin still has the +0.3 V of the sampling before");
            clk = 1'b0; #40;
        end
        check(uz.n_norm == on0 + 4 && uz.n_zero == oz0 + 4 && uz.n_neither == oe0 && uz.n_mixed == om0 && uz.n_both == ob0,
              "O3 eight good samplings counted: 4 normal, 4 zero, nothing else");
        // the calibration with the zero: sample and samplez held high, the comparator clocked, the trim stepped
        set_in(1.05, 0.75); sample = 1'b1; samplez = 1'b1; #50; clk = 1'b1; #10;
        check(qz === 1'b0, "C1 held in the zero sampling: the -5 mV offset decides (vn side)");
        clk = 1'b0; #40; ta = 5'd31; tb = 5'd0; #10; clk = 1'b1; #10;
        check(qz === 1'b1, "C2 the trim stepped to the vp side: the decision follows it, the +0.3 V input does not show");
        clk = 1'b0; #40; ta = 5'd0; tb = 5'd31; #10; clk = 1'b1; #10;
        check(qz === 1'b0, "C3 the trim stepped to the vn side: the decision follows");
        check(qh === 1'b1, "C3n the plain cell beside it sees the +0.3 V input through the same trim");
        clk = 1'b0; #40; ta = 5'd16; tb = 5'd16; #10; sample = 1'b0; samplez = 1'b0; #50; clk = 1'b1; #10;
        check(qz === 1'b0 && uz.n_zero == oz0 + 5, "C4 after it the plates hold the zero");
        clk = 1'b0; #40;
        // an enable outside a sampling changes nothing
        set_in(0.75, 1.05); samplep = 1'b1; #50; samplep = 1'b0; #50; samplez = 1'b1; #50; samplez = 1'b0; #50; clk = 1'b1; #10;
        check(qz === 1'b0 && uz.n_norm == on0 + 4 && uz.n_zero == oz0 + 5 && uz.n_neither == oe0,
              "E1 samplep or samplez pulsing while sample is low: no sampling, nothing counted, the held zero stays");
        clk = 1'b0; #40;
        set_vos(0.0);
        // ---------------------------------------------------------------- ZB
        check(nzb_cmp >= 30 && nzb_diff == 0, "ZB1 sar_macro_zb and sar_macro_zb_r decided as sar_macro_z at every clock of this bench (30 or more)");
        check(uzb.n_norm == uz.n_norm && uzb.n_zero == uz.n_zero && uzb.n_neither == uz.n_neither && uzb.n_mixed == uz.n_mixed
              && uzbr.n_zero == uz.n_zero && uzbr.n_norm == uz.n_norm, "ZB2 and counted the same samplings by kind");
        // ---------------------------------------------------------------- ZG
        check(nzg_cmp >= 30 && nzg_diff == 0,
              "ZG1 sar_macro_zg and sar_macro_zg_r with lift 00 decided as sar_macro_z at every clock of this bench (30 or more)");
        check(uzg.n_norm == uz.n_norm && uzg.n_zero == uz.n_zero && uzg.n_neither == uz.n_neither && uzg.n_mixed == uz.n_mixed
              && uzg.n_both == uz.n_both && uzgr.n_zero == uz.n_zero && uzgr.n_norm == uz.n_norm, "ZG2 and counted the same samplings by kind");
        check(nzgl_diff == 0 && uzgl.n_lift_bad == ul.n_lift_bad && uzgl.n_lift_bad == 2,
              "ZG3 with samplep = sample, samplez = 0 and the lift on sar_macro_g's pins: decided as sar_macro_g at every clock (X for X), the same 2 lift faults counted");
        check(nzgld_diff > 0, "ZG3n the cell with its lift pins dead does not decide as sar_macro_g (it differs in section L or G)");
        // a zero with a lift, the common-mode law on: vp 0.5 V, vn AT GROUND, the -5 mV offset
        set_vos(-0.005); set_in(0.50, 0.00); uzgc.u_core.cm_law = 1; #100;
        lzg = 2'b10; #10; g_miss = uzgc.u_core.n_cm_miss;
        take_zero; clk = 1'b1; #10;
        check(qzgc === 1'b0 && uzgc.u_core.n_cm_miss == g_miss,
              "ZG4 a zero with lift 1x and vn at ground: the plates at vn + VREF/2, the -5 mV offset decides in time (vn side), not the +0.5 V input");
        clk = 1'b0; #40;
        lzg = 2'b00; #10; take_zero; clk = 1'b1; #400; clk = 1'b0; #40;
        check(uzgc.u_core.n_cm_miss == g_miss + 1, "ZG5n the same zero with lift 00: the plates at 0 V, no decision in 400 ns");
        lzg = 2'b10; #10; take_sample; clk = 1'b1; #10;
        check(qzgc === 1'b1 && uzgc.u_core.n_cm_miss == g_miss + 1,
              "ZG6 a normal sampling of +0.5 V with vn at ground and lift 1x: decides in time, and right (vp side)");
        clk = 1'b0; #40; uzgc.u_core.cm_law = 0; lzg = 2'b00; set_vos(0.0); #100;
        // ---------------------------------------------------------------- ZG2
        check(nzg2_diff == 0, "ZG2-1 sar_macro_zg2 with lift 00 decided as sar_macro_z at every clock of this bench");
        // ZG2-2: the trim law. The threshold on vp - vn of sar_macro_zg2's comparator at the pins' complementary
        // codes (trima = a, trimb = 31 - a), as the model decides it, against comparator_bin's measured thresholds
        // at common modes 0.9 and 1.2 V: within 1 mV at every code, 32 distinct, strictly monotonic
        // (+sar_macro_bin_law=1, the law of sar_macro_zg in this cell, must fail it: the control)
        nl1 = 0; nl2 = 0; nmono = 0; err09 = 0.0; err12 = 0.0;
        uzg.u_core.cm_trim = 0.9;
        for (k1 = 0; k1 < 32; k1 = k1 + 1) lv1[k1] = uzg.u_core.vt(k1);
        for (k2 = 0; k2 < 2; k2 = k2 + 1) begin
            uzg2.u_core.cm_trim = (k2 == 0) ? 0.9 : 1.2;
            for (k1 = 0; k1 < 32; k1 = k1 + 1) begin
                th_m = 1000.0 * (uzg2.u_core.vt(31 - k1) - uzg2.u_core.vt(k1) - uzg2.u_core.vos_own(uzg2.u_core.trim_law));
                if (k2 == 0) begin lv2[k1] = th_m; if (absr(th_m - th09[k1]) > err09) err09 = absr(th_m - th09[k1]); end
                else if (absr(th_m - th12[k1]) > err12) err12 = absr(th_m - th12[k1]);
                if (k2 == 0 && k1 > 0 && !(lv2[k1] < lv2[k1 - 1])) nmono = nmono + 1;
            end
        end
        for (k1 = 0; k1 < 32; k1 = k1 + 1) begin
            k2 = 0; while (k2 < k1 && lv1[k2] != lv1[k1]) k2 = k2 + 1; if (k2 == k1) nl1 = nl1 + 1;
            k2 = 0; while (k2 < k1 && absr(lv2[k2] - lv2[k1]) > 0.05) k2 = k2 + 1; if (k2 == k1) nl2 = nl2 + 1;
        end
        check(nl1 == 17, "ZG2-2a sar_macro_zg keeps the core's trim: 17 levels (8-4-2-1-1)");
        check(nl2 == 32 && nmono == 0 && err09 <= 1.0 && err12 <= 1.0,
              "ZG2-2 sar_macro_zg2 trim = comparator_bin: 32 levels, monotonic, within 1 mV of the measured thresholds at CM 0.9/1.2 V");
        $display("INFO ZG2 trim: sar_macro_zg %0d levels; sar_macro_zg2 (law %0d) %0d levels, %0d steps not falling, largest error against the measured thresholds %0.2f mV at CM 0.9 V, %0.2f mV at 1.2 V",
                 nl1, uzg2.u_core.trim_law, nl2, nmono, err09, err12);
        // ---------------------------------------------------------------- ZG4
        check(nzg4_diff == 0, "ZG4-1 sar_macro_zg4 and sar_macro_zg4_r with lift 00 decided as sar_macro_z at every clock of this bench");
        // ZG4-2: its trim law against comparator_binw's measured thresholds, as ZG2-2 (the same form, its own
        // figures). Controls: compiled with SAR_MACRO_LAW_SWAP (sar_macro_zg2's figures in this cell) it must fail
        // (make macro-var-lawneg); +sar_macro_bin_law=1 too.
        nl4 = 0; nmono4 = 0; err4_09 = 0.0; err4_12 = 0.0; err4r = 0.0;
        for (k2 = 0; k2 < 2; k2 = k2 + 1) begin
            uzg4.u_core.cm_trim = (k2 == 0) ? 0.9 : 1.2; uzg4r.u_core.cm_trim = uzg4.u_core.cm_trim;
            for (k1 = 0; k1 < 32; k1 = k1 + 1) begin
                th_m = 1000.0 * (uzg4.u_core.vt(31 - k1) - uzg4.u_core.vt(k1) - uzg4.u_core.vos_own(uzg4.u_core.trim_law));
                if (absr(th_m - 1000.0 * (uzg4r.u_core.vt(31 - k1) - uzg4r.u_core.vt(k1) - uzg4r.u_core.vos_own(uzg4r.u_core.trim_law))) > err4r)
                    err4r = absr(th_m - 1000.0 * (uzg4r.u_core.vt(31 - k1) - uzg4r.u_core.vt(k1) - uzg4r.u_core.vos_own(uzg4r.u_core.trim_law)));
                if (k2 == 0) begin lv4[k1] = th_m; if (absr(th_m - th4_09[k1]) > err4_09) err4_09 = absr(th_m - th4_09[k1]); end
                else if (absr(th_m - th4_12[k1]) > err4_12) err4_12 = absr(th_m - th4_12[k1]);
                if (k2 == 0 && k1 > 0 && !(lv4[k1] < lv4[k1 - 1])) nmono4 = nmono4 + 1;
            end
        end
        for (k1 = 0; k1 < 32; k1 = k1 + 1) begin
            k3 = 0; while (k3 < k1 && absr(lv4[k3] - lv4[k1]) > 0.05) k3 = k3 + 1; if (k3 == k1) nl4 = nl4 + 1;
        end
        check(nl4 == 32 && nmono4 == 0 && err4_09 <= 1.0 && err4_12 <= 1.0,
              "ZG4-2 sar_macro_zg4 trim = comparator_binw: 32 levels, monotonic, within 1 mV of the measured thresholds at CM 0.9/1.2 V");
        check(err4r == 0.0 && uzg4r.u_core.trim_law == uzg4.u_core.trim_law, "ZG4-3 sar_macro_zg4_r has sar_macro_zg4's law exactly");
        $display("INFO ZG4 trim: sar_macro_zg4 (law %0d) %0d levels, %0d steps not falling, largest error against comparator_binw's measured thresholds %0.2f mV at CM 0.9 V, %0.2f mV at 1.2 V; _r differs by %0.3f mV at most",
                 uzg4.u_core.trim_law, nl4, nmono4, err4_09, err4_12, err4r);
        $display("=== SAR_MACRO_VAR: %0d PASSED, %0d FAILED ===", np, nf);
        $finish;
    end
endmodule
