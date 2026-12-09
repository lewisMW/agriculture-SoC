`timescale 1ns/1ps
// sens_quiet_tb (make quiet / make quiet2nd): "idle by the status bits" against "the converters have stopped".
// The state machine holds adc_en until it has seen valid, so at its sDone edge sarlogic sees en still high and
// starts a SECOND conversion (with adc_cal set: a second calibration) that nobody reads; status[3:2] follows adc_en
// and reads 0 while that second run goes on. This bench measures it on the peripheral (the first: four converters
// on the macro model; with QUIET_2ND the second peripheral as mk_2nd.py writes it, two converters), polling the
// status register as firmware does (sensing_adc_wait_idle):
//   Q1 a trigger at (adc_clkdiv, adc_samplediv) = (4, 8), (16, 0), (2, 2): how long after status[3:2] first reads 0
//      the converters stop (every sarlogic in sWait, no comparator clock), in PCLK cycles, against the bound below;
//   Q2 a calibration trigger: the same; adc_trimb (0x134) read again and again through the second run;
//   Q3 whether ANY register tells: 0x004 and 0x100-0x140 read during the second run and after it;
//   Q4 what lands inside the second run: (a) the trim override written and switched on during the second
//      calibration, then off; (b) adc_clkdiv written during the second conversion; (c) adc_inst_en changed during
//      it; (d) a new trigger during it (with another input); (e) a new trigger and (f) a divider write during the
//      second calibration, (g) the inputs changed (a zero switch opened) as soon as status reads idle after a
//      calibration. Each: the calibration code, the next real
//      conversion's code against the reference, whether the next trigger completes (no stuck state);
//   Q5 the cure firmware can use: after status[3:2] reads 0, wait a bound computed from the two divider
//      registers (PCLK cycles: a conversion 2 x s' + 20 x c, a calibration 82 x s' + 4 x c, with c = adc_clkdiv
//      and s' = adc_samplediv, or c when that is 0): at three settings the converters have stopped by then and
//      adc_trimb holds the result.
// Ends with "=== QUIET: P PASSED, F FAILED ===" (the checks are the facts the documents state).
`ifdef QUIET_2ND
  `define DUT adc_apb_wrapper_2nd
  `define NI 2
`else
  `define DUT adc_apb_wrapper_rev2
  `define NI 4
`endif
module sens_quiet_tb;
    localparam int N = `NI, AW = 16;
    localparam real TP = 100.0;                  // PCLK period, ns
    logic PCLK = 0, CLK1HZ = 0, PRESETn = 0, nPOR = 0;
    logic PSEL = 0, PENABLE = 0, PWRITE = 0;
    logic [AW-1:0] PADDR = 0;
    logic [31:0] PWDATA = 0;
    logic [3:0] PSTRB = 4'hF;
    wire [31:0] PRDATA, RTC_PRESCALE;
    wire PREADY, PSLVERR, IRQ;
    always #(TP/2) PCLK = ~PCLK;
    always #5000 CLK1HZ = ~CLK1HZ;
    `DUT #(.ADDR_WIDTH(AW), .NUM_ADC_INSTANCES(N)) uut (
        .PCLK(PCLK), .CLK1HZ(CLK1HZ), .RTC_PRESCALE(RTC_PRESCALE), .PRESETn(PRESETn), .nPOR(nPOR),
        .PSEL(PSEL), .PADDR(PADDR), .PENABLE(PENABLE), .PWRITE(PWRITE), .PWDATA(PWDATA),
        .PRDATA(PRDATA), .PREADY(PREADY), .PSLVERR(PSLVERR),
        .APBACTIVE(1'b1), .PPROT(3'b0), .PSTRB(PSTRB), .IRQ(IRQ),
        .ADC_VINP(2'b00), .ADC_VINN(2'b00));

    // ---- the converters: sarlogic states, comparator clocks, the models
    wire [2:0] st [4];
    wire [3:0] ck;
`ifdef QUIET_2ND
    assign st[0] = uut.u_adc.u_logic.state;          assign ck[0] = uut.u_adc.u_logic.clkc;
    assign st[1] = uut.u_adc.g_adc[1].u_logic.state; assign ck[1] = uut.u_adc.g_adc[1].u_logic.clkc;
    assign st[2] = 3'd1; assign st[3] = 3'd1; assign ck[3:2] = 2'b00;
    task automatic set_in(input int i, input real vd, input real vos);
        case (i)
            0: begin uut.u_adc.u_afe.u_core.mode = 2; uut.u_adc.u_afe.u_core.vdc = vd; uut.u_adc.u_afe.u_core.vos = vos; end
            default: begin uut.u_adc.\g_adc[1] .u_afe.u_core.mode = 2; uut.u_adc.\g_adc[1] .u_afe.u_core.vdc = vd;
                     uut.u_adc.\g_adc[1] .u_afe.u_core.vos = vos; end
        endcase
    endtask
`else
    assign st[0] = uut.u_adc.u_logic.state;          assign ck[0] = uut.u_adc.u_logic.clkc;
    assign st[1] = uut.u_adc.g_adc[1].u_logic.state; assign ck[1] = uut.u_adc.g_adc[1].u_logic.clkc;
    assign st[2] = uut.u_adc.g_adc[2].u_logic.state; assign ck[2] = uut.u_adc.g_adc[2].u_logic.clkc;
    assign st[3] = uut.u_adc.g_adc[3].u_logic.state; assign ck[3] = uut.u_adc.g_adc[3].u_logic.clkc;
    task automatic set_in(input int i, input real vd, input real vos);
        case (i)
            0: begin uut.u_adc.u_afe.mode = 2; uut.u_adc.u_afe.vdc = vd; uut.u_adc.u_afe.vos = vos; end
            1: begin uut.u_adc.\g_adc[1] .u_afe.u_core.mode = 2; uut.u_adc.\g_adc[1] .u_afe.u_core.vdc = vd;
                     uut.u_adc.\g_adc[1] .u_afe.u_core.vos = vos; end
            2: begin uut.u_adc.\g_adc[2] .u_afe.mode = 2; uut.u_adc.\g_adc[2] .u_afe.vdc = vd; uut.u_adc.\g_adc[2] .u_afe.vos = vos; end
            default: begin uut.u_adc.\g_adc[3] .u_afe.u_core.mode = 2; uut.u_adc.\g_adc[3] .u_afe.u_core.vdc = vd;
                     uut.u_adc.\g_adc[3] .u_afe.u_core.vos = vos; end
        endcase
    endtask
`endif
    // the last instant any converter was busy (not in sWait, or its comparator clock high), and the comparator
    // clock's narrowest high pulse since a mark
    realtime last_busy = 0, ck_rise [4], ck_min = 1.0e18;
    always @(st[0] or st[1] or st[2] or st[3] or ck) begin
        for (int i = 0; i < N; i++) if (st[i] != 3'd1 || ck[i]) last_busy = $realtime;
    end
    initial for (int i = 0; i < 4; i++) ck_rise[i] = -1.0;
    always @(ck) for (int i = 0; i < N; i++) begin
        if (ck[i] && ck_rise[i] < 0) ck_rise[i] = $realtime;
        if (!ck[i] && ck_rise[i] >= 0) begin if ($realtime - ck_rise[i] < ck_min) ck_min = $realtime - ck_rise[i]; ck_rise[i] = -1.0; end
    end

    int np = 0, nf = 0;
    task automatic check(input bit c, input string what);
        if (c) np++; else begin nf++; $display("FAIL: %s", what); end
    endtask
    task automatic xfer(input bit w, input [AW-1:0] a, input [31:0] d, input [3:0] s, output [31:0] r);
        @(posedge PCLK); #1 PSEL = 1; PWRITE = w; PADDR = a; PWDATA = d; PSTRB = s; PENABLE = 0;
        @(posedge PCLK); #1 PENABLE = 1;
        @(posedge PCLK); while (!PREADY) @(posedge PCLK);
        r = PRDATA; #1 PSEL = 0; PENABLE = 0;
    endtask
    task automatic wr(input [AW-1:0] a, input [31:0] d); logic [31:0] r; xfer(1, a, d, 4'hF, r); endtask
    task automatic rd(input [AW-1:0] a, output [31:0] r); xfer(0, a, 0, 4'h0, r); endtask

    localparam [31:0] ALL = (1 << N) - 1;
    int cd = 4, sd = 8;                               // adc_clkdiv, adc_samplediv as written
    function automatic int sdx(); return sd ? sd : cd; endfunction
    // what firmware can compute from the two registers: the longest a second run can go on after status[3:2]
    // reads 0, in PCLK cycles: a conversion = its sampling (one ADC clock period at adc_samplediv) + 8 trials and
    // its done state (at adc_clkdiv) + one period of margin; a calibration = its sampling and 40 votes (all at
    // adc_samplediv: sample is high throughout a calibration) + its done state + one period of margin
    function automatic int bound_conv(); return 2 * sdx() + 2 * cd * 10; endfunction
    function automatic int bound_cal(); return 2 * sdx() * 41 + 2 * cd * 2; endfunction
    task automatic set_div(input int c, input int s2);
        wr(16'h110, c); wr(16'h114, s2); cd = c; sd = s2;
    endtask
    // firmware's idle: poll status until [3:2] reads 0; returns the time of that read
    task automatic wait_status_idle(output realtime t);
        logic [31:0] s;
        rd(16'h004, s);
        while (s[3:2] != 0) rd(16'h004, s);
        t = $realtime;
    endtask
    // the converters really stopped: nobody busy for 200 PCLK; returns the last busy instant
    task automatic wait_stopped(output realtime t);
        do repeat (50) @(posedge PCLK); while ($realtime - last_busy < 200.0 * TP);
        t = last_busy;
    endtask
    // as sensing_adc_convert(): trigger, wait for the FIFO to hold the sample, read it, wait for status idle
    task automatic convert_fw(output realtime t_idle, output logic [31:0] smp);
        logic [31:0] s;
        wr(16'h108, 1);
        rd(16'h004, s);
        while (s[1:0] == 0) rd(16'h004, s);
        rd(16'h00C, smp);
        wait_status_idle(t_idle);
    endtask
    task automatic trigger(input bit cal, output realtime t_idle, output realtime t_stop, output logic [31:0] smp);
        wr(16'h220, 1);                               // FIFO empty
        wr(16'h10C, cal ? ALL : 0);
        convert_fw(t_idle, smp);
        wr(16'h10C, 0);
        wait_stopped(t_stop);
    endtask
    // the inputs: equal (0 V difference) for a calibration, 0.10 V for a conversion; each converter's comparator
    // offset of its own (+12 mV on converter 0, -7 mV on the others)
    task automatic inputs(input real vd);
        for (int i = 0; i < N; i++) set_in(i, vd, (i == 0) ? 0.012 : -0.007);
    endtask

    logic [31:0] d, smp_ref, smp, trimb_fin, trimb_q4, v, seen [$], regs_mid [8], regs_fin [8];
    realtime ti, ts;
    real gap;
    int okq5, n_other;
    localparam [AW-1:0] RLIST [8] = '{16'h004, 16'h100, 16'h110, 16'h114, 16'h11C, 16'h130, 16'h134, 16'h140};
    initial begin
        #300 nPOR = 1; #300 PRESETn = 1;
        repeat (40) @(posedge PCLK);
        wr(16'h228, 0);                               // polling off
`ifdef QUIET_2ND
        wr(16'h11C, ALL);                             // the second peripheral's converters are off at reset
`endif
        inputs(0.10);
        repeat (40) @(posedge PCLK);

        // ---- Q1: a trigger, at three divider settings
        for (int k = 0; k < 3; k++) begin
            if (k == 1) set_div(16, 0); else if (k == 2) set_div(2, 2);
            trigger(0, ti, ts, smp);
            if (k == 0) smp_ref = smp;
            gap = (ts - ti) / TP;
            $display("Q1 trigger at (%0d, %0d): status[3:2] read 0, then the converters ran on %0.0f PCLK cycles (bound %0d)",
                     cd, sd, gap, bound_conv());
            check(gap > 0.0 && gap <= bound_conv(), $sformatf("Q1 (%0d, %0d) a second conversion runs on after status idle, within the bound", cd, sd));
        end
        set_div(4, 8);

        // ---- Q2: a calibration trigger: adc_trimb sampled through the second run; the gap
        inputs(0.0);
        wr(16'h220, 1); wr(16'h10C, ALL);
        convert_fw(ti, d);
        for (int k = 0; k < 8; k++) rd(RLIST[k], regs_mid[k]);   // Q3, during the second calibration
        wr(16'h10C, 0);
        seen.delete();
        while ($realtime - last_busy < 200.0 * TP) begin
            rd(16'h134, v);
            if (seen.size() == 0 || seen[$] != v) seen.push_back(v);
            repeat (5) @(posedge PCLK);
        end
        ts = last_busy;
        rd(16'h134, trimb_fin);
        for (int k = 0; k < 8; k++) rd(RLIST[k], regs_fin[k]);
        inputs(0.10);
        gap = (ts - ti) / TP;
        n_other = 0; foreach (seen[k]) if (seen[k] != trimb_fin) n_other++;
        $display("Q2 calibration at (4, 8): status[3:2] read 0, then the converters ran on %0.0f PCLK cycles (bound %0d); adc_trimb read through that time took %0d values, %0d of them not the result 0x%08h (first %08h, last %08h)",
                 gap, bound_cal(), seen.size(), n_other, trimb_fin, seen[0], seen[$]);
        check(gap > 0.0 && gap <= bound_cal(), "Q2 a second calibration runs on after status idle, within the bound");
        check(n_other > 0, "Q2 adc_trimb read while status reads idle can be a code of the second search, not the result");

        // ---- Q3: any register that tells
        for (int k = 0; k < 8; k++)
            $display("Q3 0x%03h during the second calibration 0x%08h, after it 0x%08h%s", RLIST[k], regs_mid[k], regs_fin[k],
                     regs_mid[k] != regs_fin[k] ? "  (differs)" : "");
        check(regs_mid[0] == regs_fin[0], "Q3 no status bit tells the second run from idle");

        // ---- Q4a: the override switched on during the second calibration, then off
        inputs(0.0);
        wr(16'h220, 1); wr(16'h10C, ALL);
        convert_fw(ti, d);
        wr(16'h10C, 0);
        wr(16'h138, 32'h1F1F1F1F); wr(16'h13C, 32'h00000000); wr(16'h140, ALL);
        wait_stopped(ts);
        wr(16'h140, 0);
        rd(16'h134, trimb_q4);
        inputs(0.10);
        trigger(0, ti, ts, smp);
        $display("Q4a the trim override on during the second calibration: the calibration code afterwards 0x%08h (left alone 0x%08h); the next conversion 0x%08h (reference 0x%08h)",
                 trimb_q4, trimb_fin, smp, smp_ref);
        check(trimb_q4 != trimb_fin, "Q4a an override written in the second calibration replaces the calibration by a search on the override's trims");
        // the calibration again, left to finish
        inputs(0.0); wr(16'h220, 1); wr(16'h10C, ALL); convert_fw(ti, d); wr(16'h10C, 0); wait_stopped(ts); inputs(0.10);
        rd(16'h134, d); check(d == trimb_fin, $sformatf("Q4 a calibration left to finish gives the same code again (0x%08h)", d));
        trigger(0, ti, ts, smp_ref);

        // ---- Q4b: adc_clkdiv written during the second conversion
        wr(16'h220, 1);
        convert_fw(ti, smp);
        ck_min = 1.0e18;
        wr(16'h110, 16); cd = 16;
        wait_stopped(ts);
        $display("Q4b adc_clkdiv 4 -> 16 during the second conversion: narrowest comparator clock pulse from then to the stop %0.1f ns (half periods 400 / 1600 ns)", ck_min);
        check(ck_min >= 400.0, "Q4b no comparator clock pulse shorter than the old half period");
        trigger(0, ti, ts, smp);
        check(smp == smp_ref, $sformatf("Q4b the next conversion at the new divider is right (0x%08h, reference 0x%08h)", smp, smp_ref));
        wr(16'h110, 4); cd = 4; wait_stopped(ts);

        // ---- Q4c: adc_inst_en changed during the second conversion
        wr(16'h220, 1);
        convert_fw(ti, smp);
        wr(16'h11C, ALL & ~32'h2);
        wait_stopped(ts);
        wr(16'h11C, ALL);
        trigger(0, ti, ts, smp);
        check(smp == smp_ref, $sformatf("Q4c adc_inst_en changed in the second conversion: the next trigger completes and is right (0x%08h, reference 0x%08h)", smp, smp_ref));

        // ---- Q4d: a new trigger during the second conversion, with another input
        wr(16'h220, 1);
        convert_fw(ti, smp);
        inputs(-0.20);
        convert_fw(ti, smp);
        wait_stopped(ts);
        trigger(0, ti, ts, d);
        $display("Q4d a trigger during the second conversion, the input changed just before it: its word 0x%08h, a later trigger's 0x%08h", smp, d);
        check(smp == d, "Q4d a trigger during the second conversion converts the input of its own time (the state machine waits out the stale one)");
        inputs(0.10);

        // ---- Q4e: a new trigger during the second CALIBRATION (the cal bits cleared first, as C2 says), the inputs
        //      still equal: and (Q4g) the same with the inputs changed at once (the zero switch opened, a sensor back)
        inputs(0.0); wr(16'h220, 1); wr(16'h10C, ALL);
        convert_fw(ti, d);
        wr(16'h10C, 0);
        convert_fw(ti, smp);
        wait_stopped(ts);
        rd(16'h134, d);
        $display("Q4e a trigger during the second calibration, inputs still equal: its word 0x%08h; the calibration code afterwards 0x%08h (0x%08h)",
                 smp, d, trimb_fin);
        check(d == trimb_fin, "Q4e a trigger in the second calibration: the calibration still ends on its code");
        inputs(0.0); wr(16'h220, 1); wr(16'h10C, ALL);
        convert_fw(ti, d);
        wr(16'h10C, 0);
        inputs(0.10);                                 // the calibration's equal inputs given up when status reads idle
        wait_stopped(ts);
        rd(16'h134, d);
        trigger(0, ti, ts, smp);
        $display("Q4g the inputs changed as soon as status read idle after a calibration: the calibration code afterwards 0x%08h (0x%08h); the next conversion 0x%08h (reference 0x%08h)",
                 d, trimb_fin, smp, smp_ref);
        check(d != trimb_fin, "Q4g inputs changed when status reads idle spoil the calibration (the second search runs on them)");
        // put the calibration back
        inputs(0.0); wr(16'h220, 1); wr(16'h10C, ALL); convert_fw(ti, d); wr(16'h10C, 0); wait_stopped(ts); inputs(0.10);
        // ---- Q4f: adc_clkdiv written during the second calibration
        inputs(0.0); wr(16'h220, 1); wr(16'h10C, ALL);
        convert_fw(ti, d);
        wr(16'h10C, 0);
        wr(16'h110, 16); cd = 16;
        wait_stopped(ts);
        rd(16'h134, d);
        wr(16'h110, 4); cd = 4; inputs(0.10);
        check(d == trimb_fin, $sformatf("Q4f adc_clkdiv written in the second calibration: it still ends on its code (0x%08h)", d));

        // ---- Q5: the bounded wait after status idle, at three settings, conversion and calibration
        okq5 = 1;
        for (int k = 0; k < 6; k++) begin
            realtime t_end;
            int c;
            c = k % 2;
            if (k == 2) set_div(16, 0); else if (k == 4) set_div(2, 2);
            inputs(c ? 0.0 : 0.10);
            wr(16'h220, 1); wr(16'h10C, c ? ALL : 0);
            convert_fw(ti, d);
            wr(16'h10C, 0);
            repeat (c ? bound_cal() : bound_conv()) @(posedge PCLK);
            t_end = $realtime;
            rd(16'h134, v);
            repeat (200) @(posedge PCLK);
            rd(16'h134, d);
            if (last_busy > t_end || v != d) okq5 = 0;
            $display("Q5 %s at (%0d, %0d): status idle, then the bound (%0d PCLK): the converters had stopped %0.0f PCLK before its end; adc_trimb then 0x%08h, later 0x%08h",
                     c ? "calibration" : "conversion", cd, sd, c ? bound_cal() : bound_conv(), (t_end - last_busy) / TP, v, d);
        end
        set_div(4, 8);
        check(okq5 == 1, "Q5 the bound computed from adc_clkdiv / adc_samplediv covers the second run at every setting");

        $display("=== QUIET%s: %0d PASSED, %0d FAILED ===", `NI == 2 ? "[2nd]" : "", np, nf);
        $finish;
    end
endmodule
