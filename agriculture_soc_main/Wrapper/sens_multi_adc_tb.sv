`timescale 1ns/1ps
// =============================================================================
// sens_multi_adc_tb.sv - several ADC instances in the sensing peripheral
// (agriculture_soc_main/ADC/extra_adc_instances.md), at wrapper level.
//
// Build with N = NUM_ADC_INSTANCES = 1, 2, 3 or 4 (-defparam / -G). Each
// instance's behavioural macro converts its own DC input (instance k:
// vinp - vinn = -0.6 + 0.4 k V), so every lane carries a different code.
// An instance is "active" when it is enabled (adc_inst_en) and not held in
// reset (adc_inst_rst).
//
//   MA-1  registers: adc_inst_num (0x120) reads N; adc_inst_en (0x11C, reset
//         all set), adc_cal (0x10C) and adc_inst_rst (0x124, both reset 0)
//         keep only N bits and ignore a write without byte lane 0.
//   MA-2  lock step: all instances calibrate, then sample. Every FIFO push
//         holds, in lane k, instance k's result of that capture; the read of
//         measurement_lo returns the push; lanes are ordered as their inputs;
//         the instances finish on the same sar_clk edge.
//   MA-3  enable mask (N > 1): each instance disabled in turn, and all but
//         instance 0. A disabled instance stays in sWait and its lane reads 0;
//         the others go on sampling and nothing times out.
//   MA-4  no instance enabled: a trigger times out (status[6]) and stores
//         nothing; sampling recovers once instances are enabled again.
//   MA-5  the barrier (N > 1): instance k alone calibrates (42 sar_clk) while
//         the others convert (10). The others finish first and wait with
//         valid and their results held; the capture holds every instance's
//         result of that same capture; the instances are in step afterwards.
//   MA-6  instance reset: instance k held in reset while idle (its lane reads
//         0, the others sample on; with N = 1 nothing is sampled), released
//         (it returns to sWait with its calibration trim at the reset value
//         and samples in step with the others); and (N > 1) put in reset in
//         the middle of a capture, which completes with its lane 0.
//   MA-7  a converter enabled while a capture waits (the stale lane): the
//         last instance, disabled, its input moved, and enabled again while
//         the state machine waits for the converters (MEASUREMENT_START; with
//         N = 1, ADC_WARMUP, as no converter is active). Its lane
//         in that capture must be a conversion of the new input (the code a
//         fresh sample gives), not the result it held from before it was
//         disabled. Fails on the logic before the fix (inst_fresh in sar_adc).
// The SVA (sensing_assertions.sv) check on every sar_clk edge that the
// active instances start together, and on every instance its own sarlogic.
//
// Ends with "=== SENS-MULTI[nN]: P PASSED, F FAILED ===".
// =============================================================================
module sens_multi_adc_tb #(
    parameter int N           = 2,
    parameter int AW          = 16,
    parameter int ADC_CLK_DIV = 4
);
    localparam logic [15:0]
        A_STATUS = 16'h004, A_MEAS_LO = 16'h00C, A_TRIG = 16'h108, A_CAL = 16'h10C,
        A_INST_EN = 16'h11C, A_INST_NUM = 16'h120, A_INST_RST = 16'h124,
        A_FCLR = 16'h220, A_RTCCTRL = 16'h228;
    localparam logic [2:0] F_IDLE = 3'd0, F_TMO = 3'd7;
    localparam logic [N-1:0] ALL = {N{1'b1}};

    // ------------------------------------------------------------------ DUT
    logic          PCLK = 1'b0, CLK1HZ = 1'b0, PRESETn = 1'b0, nPOR = 1'b0;
    logic          PSEL = 1'b0, PENABLE = 1'b0, PWRITE = 1'b0;
    logic [AW-1:0] PADDR = '0;
    logic [31:0]   PWDATA = '0;
    logic [3:0]    PSTRB = 4'h0;
    wire  [31:0]   PRDATA;
    wire           PREADY, PSLVERR;

    adc_apb_wrapper_rev2 #(.ADDR_WIDTH(AW), .DEFAULT_ALARM_OFFSET(32'd5),
                           .ADC_CLK_DIV(ADC_CLK_DIV), .NUM_ADC_INSTANCES(N)) uut (
        .PCLK(PCLK), .CLK1HZ(CLK1HZ), .PRESETn(PRESETn), .nPOR(nPOR),
        .PSEL(PSEL), .PADDR(PADDR), .PENABLE(PENABLE), .PWRITE(PWRITE),
        .PWDATA(PWDATA), .PRDATA(PRDATA), .PREADY(PREADY), .PSLVERR(PSLVERR),
        .APBACTIVE(1'b1), .PPROT(3'b001), .PSTRB(PSTRB),
        .ADC_VINP(2'b00), .ADC_VINN(2'b00));

    always #5 PCLK = ~PCLK;
    always #2000 CLK1HZ = ~CLK1HZ;     // 400 PCLK per RTC "second"

    // Each instance's macro model: DC input, -0.6 + 0.4 k V. And each
    // instance's trima (its calibration trim, sarlogic's), for MA-6.
    // sar_adc puts the macro of instance k > 0 in a generate block with the
    // escaped name \g_adc[k] (beside the g_adc loop that holds its sarlogic),
    // so each is named here; odd instances are sar_macro_hv, whose model is
    // sar_macro under u_core.
    wire [4:0] trima [N];
    // set_vdc(k, v) moves instance k's input later on (MA-7)
    real vdc_req [N];
    int  vdc_gen [N];
    for (genvar k = 0; k < N; k++) begin : g_inst
        initial vdc_gen[k] = 0;
        if (k == 0) begin : g0
            initial begin #1; uut.u_adc.u_afe.mode = 2; uut.u_adc.u_afe.vdc = -0.6; end
            always @(vdc_gen[k]) uut.u_adc.u_afe.vdc = vdc_req[k];
            assign trima[k] = uut.u_adc.trima;
        end else begin : gk
            if (k == 1) begin : m1
                initial begin #1; uut.u_adc.\g_adc[1] .u_afe.u_core.mode = 2; uut.u_adc.\g_adc[1] .u_afe.u_core.vdc = -0.6 + 0.4 * k; end
                always @(vdc_gen[k]) uut.u_adc.\g_adc[1] .u_afe.u_core.vdc = vdc_req[k];
            end else if (k == 2) begin : m2
                initial begin #1; uut.u_adc.\g_adc[2] .u_afe.mode = 2; uut.u_adc.\g_adc[2] .u_afe.vdc = -0.6 + 0.4 * k; end
                always @(vdc_gen[k]) uut.u_adc.\g_adc[2] .u_afe.vdc = vdc_req[k];
            end else begin : m3
                initial begin #1; uut.u_adc.\g_adc[3] .u_afe.u_core.mode = 2; uut.u_adc.\g_adc[3] .u_afe.u_core.vdc = -0.6 + 0.4 * k; end
                always @(vdc_gen[k]) uut.u_adc.\g_adc[3] .u_afe.u_core.vdc = vdc_req[k];
            end
            assign trima[k] = uut.u_adc.g_adc[k].trima;
        end
    end

    // ------------------------------------------------------------ checking
    int pass_count = 0, fail_count = 0;
    function automatic void check(input bit c, input string name);
        if (c) pass_count++;
        else begin fail_count++; $display("FAIL [%0t] %s", $time, name); end
    endfunction

    // ----------------------------------------------------------- APB master
    logic [31:0] rdat;
    task automatic xfer(input bit wr, input logic [AW-1:0] a, input logic [31:0] d, input logic [3:0] strb);
        int unsigned st = 0;
        PSEL = 1'b1; PENABLE = 1'b0; PWRITE = wr; PADDR = a; PWDATA = wr ? d : 32'h0; PSTRB = wr ? strb : 4'h0;
        @(posedge PCLK); #1;
        PENABLE = 1'b1;
        forever begin
            @(negedge PCLK);
            if (PREADY) begin rdat = PRDATA; break; end
            st++;
            if (st > 500) begin check(1'b0, "APB transfer completes"); break; end
        end
        @(posedge PCLK); #1;
        PSEL = 1'b0; PENABLE = 1'b0; PWRITE = 1'b0; PSTRB = 4'h0;
    endtask
    task automatic wr(input logic [AW-1:0] a, input logic [31:0] d); xfer(1'b1, a, d, 4'hF); endtask
    task automatic wrs(input logic [AW-1:0] a, input logic [31:0] d, input logic [3:0] s); xfer(1'b1, a, d, s); endtask
    task automatic rd(input logic [AW-1:0] a, output logic [31:0] d); xfer(1'b0, a, 32'h0, 4'h0); d = rdat; endtask
    task automatic cyc(input int n); repeat (n) @(posedge PCLK); #1; endtask

    // ------------------------------------------------------- scoreboards
    // Each instance's result and time when its own valid rises
    logic [7:0] last_res [N];
    time        last_rise [N];
    for (genvar k = 0; k < N; k++) begin : g_sb
        initial begin last_res[k] = 8'h00; last_rise[k] = 0; end
        always @(posedge uut.u_adc.inst_valid[k]) begin
            #0.1;
            last_res[k]  = uut.u_adc.inst_result[8*k +: 8];
            last_rise[k] = $time;
        end
    end

    // Every push: lane k = instance k's latest result, or 0 if it is not active
    logic [8*N-1:0] pushed [$];
    int unsigned n_push = 0, n_push_bad = 0, n_disabled_moved = 0;
    always @(posedge PCLK) if (PRESETn && uut.fifo_write_en) begin
        n_push++;
        pushed.push_back(uut.adc_sample);
        for (int k = 0; k < N; k++) begin
            logic [7:0] e;
            e = uut.adc_inst_act[k] ? last_res[k] : 8'h00;
            if (uut.adc_sample[8*k +: 8] !== e) begin
                n_push_bad++;
                $display("FAIL [%0t] push lane %0d = 0x%02h, expected 0x%02h (enables %b, resets %b)",
                         $time, k, uut.adc_sample[8*k +: 8], e, uut.adc_inst_en_reg, uut.adc_inst_rst_reg);
            end
        end
    end

    // A disabled instance (not in reset) never leaves sWait once it has
    // finished whatever conversion it was in when it was disabled
    logic [N-1:0] settled_off = '0;
    always @(posedge uut.u_adc.sar_clk) if (PRESETn) begin
        for (int k = 0; k < N; k++) begin
            if (uut.adc_inst_en_reg[k] || uut.adc_inst_rst_reg[k]) settled_off[k] <= 1'b0;
            else if (uut.u_adc.inst_wait[k]) settled_off[k] <= 1'b1;
            if (settled_off[k] && !uut.adc_inst_en_reg[k] && !uut.adc_inst_rst_reg[k] && !uut.u_adc.inst_wait[k]) begin
                n_disabled_moved++;
                $display("FAIL [%0t] disabled instance %0d left sWait", $time, k);
            end
        end
    end

    // Unexpected timeouts
    int unsigned n_timeout = 0;
    bit tmo_expected = 1'b0;
    always @(posedge PCLK) if (PRESETn && uut.u_ctrl.state == F_TMO && !tmo_expected) begin
        n_timeout++;
        $display("FAIL [%0t] unexpected conversion timeout", $time);
    end

    // ------------------------------------------------------------- helpers
    task automatic wait_idle();
        int i = 0;
        while (i < 20000 && uut.u_ctrl.state != F_IDLE) begin cyc(1); i++; end
        cyc(2);
    endtask

    // One manual sample, read back through measurement_lo
    task automatic sample_one(input string tag, output logic [31:0] got);
        logic [31:0] s;
        int i = 0;
        wait_idle();
        wr(A_TRIG, 32'h1);
        do begin rd(A_STATUS, s); i++; end while (s[1:0] == 2'b00 && i < 2000);
        check(s[1:0] != 2'b00, {tag, ": a sample arrives"});
        rd(A_MEAS_LO, got);
        if (pushed.size() > 0) begin
            logic [8*N-1:0] p;
            p = pushed.pop_front();
            check(got == 32'(p), $sformatf("%s: measurement_lo 0x%08h is the pushed sample", tag, got));
        end
        wait_idle();
    endtask

    // The active instances' last results came on the same sar_clk edge
    task automatic check_in_step(input string tag);
        int k0 = -1;
        for (int k = 0; k < N; k++) if (uut.adc_inst_act[k]) begin
            if (k0 < 0) k0 = k;
            else check(last_rise[k] == last_rise[k0],
                       $sformatf("%s: instance %0d finished with instance %0d (%0t, %0t)",
                                 tag, k, k0, last_rise[k], last_rise[k0]));
        end
    endtask

    // ------------------------------------------------------------- tests
    logic [31:0] r;
    int unsigned p0, b0;

    initial begin
        cyc(5); nPOR = 1'b1; cyc(2); PRESETn = 1'b1; cyc(5);
        wr(A_RTCCTRL, 32'h0); cyc(5);            // manual triggers only
        wr(A_FCLR, 32'h1); cyc(2);
        pushed.delete();

        // ---------------------------------------------------------- MA-1
        $display("--- MA-1 registers (N = %0d) ---", N);
        rd(A_INST_NUM, r);  check(r == N, $sformatf("MA-1 adc_inst_num reads %0d (0x%08h)", N, r));
        wr(A_INST_NUM, 32'h7); rd(A_INST_NUM, r);
        check(r == N, "MA-1 adc_inst_num is read-only");
        rd(A_INST_EN, r);   check(r == ALL, $sformatf("MA-1 adc_inst_en resets to all set (0x%08h)", r));
        rd(A_CAL, r);       check(r == 0,   $sformatf("MA-1 adc_cal resets to 0 (0x%08h)", r));
        rd(A_INST_RST, r);  check(r == 0,   $sformatf("MA-1 adc_inst_rst resets to 0 (0x%08h)", r));
        for (int i = 0; i < 3; i++) begin
            logic [15:0] a;
            logic [31:0] keep;
            a    = (i == 0) ? A_INST_EN : (i == 1) ? A_CAL : A_INST_RST;
            keep = (i == 0) ? 32'(ALL) : 32'h0;     // value to leave behind
            wr(a, 32'hFFFF_FFFF); rd(a, r);
            check(r == ALL, $sformatf("MA-1 0x%03h keeps N bits (wrote all ones, read 0x%08h)", a, r));
            wr(a, 32'hFFFF_FFF0); rd(a, r);
            check(r == 0, $sformatf("MA-1 0x%03h keeps only N bits (wrote ...F0, read 0x%08h)", a, r));
            wrs(a, 32'hF, 4'b1110); rd(a, r);
            check(r == 0, $sformatf("MA-1 0x%03h ignores a write without lane 0 (0x%08h)", a, r));
            wr(a, keep);
        end
        cyc(50);

        // ---------------------------------------------------------- MA-2
        $display("--- MA-2 all instances in lock step ---");
        p0 = n_push; b0 = n_push_bad;
        wr(A_CAL, ALL); sample_one("MA-2 calibration", r); wr(A_CAL, 32'h0);
        for (int t = 0; t < 12; t++) begin
            sample_one($sformatf("MA-2 sample %0d", t), r);
            check_in_step($sformatf("MA-2 sample %0d", t));
            for (int k = 1; k < N; k++)
                check(r[8*k +: 8] > r[8*(k-1) +: 8],
                      $sformatf("MA-2 sample %0d: lane %0d (0x%02h) above lane %0d (0x%02h), as its input",
                                t, k, r[8*k +: 8], k-1, r[8*(k-1) +: 8]));
        end
        check(n_push - p0 == 13 && n_push_bad == b0,
              $sformatf("MA-2 13 pushes, each lane that instance's result (%0d pushes, %0d bad lanes)",
                        n_push - p0, n_push_bad - b0));

        // ---------------------------------------------------------- MA-3
        if (N > 1) begin
            $display("--- MA-3 enable mask ---");
            for (int off = 0; off <= N; off++) begin
                logic [N-1:0] m;
                // off < N: instance off disabled; off == N: only instance 0 enabled
                m = (off < N) ? (ALL & ~(1 << off)) : 1;
                wait_idle(); wr(A_INST_EN, m);
                p0 = n_push; b0 = n_push_bad;
                for (int t = 0; t < 4; t++) begin
                    sample_one($sformatf("MA-3 enables %b sample %0d", m, t), r);
                    check_in_step($sformatf("MA-3 enables %b sample %0d", m, t));
                    for (int k = 0; k < N; k++)
                        if (!m[k]) check(r[8*k +: 8] == 8'h00,
                                         $sformatf("MA-3 enables %b: disabled lane %0d reads 0 (0x%02h)", m, k, r[8*k +: 8]));
                end
                check(n_push - p0 == 4 && n_push_bad == b0,
                      $sformatf("MA-3 enables %b: 4 pushes, enabled lanes correct", m));
                for (int k = 0; k < N; k++)
                    if (!m[k]) check(uut.u_adc.inst_wait[k], $sformatf("MA-3 enables %b: instance %0d idle in sWait", m, k));
            end
            wait_idle(); wr(A_INST_EN, ALL);
            sample_one("MA-3 all enabled again", r);
            sample_one("MA-3 all enabled again", r);
            check_in_step("MA-3 all enabled again");
        end

        // ---------------------------------------------------------- MA-4
        $display("--- MA-4 no instance enabled ---");
        wait_idle(); wr(A_INST_EN, 32'h0);
        p0 = n_push;
        tmo_expected = 1'b1;
        wr(A_TRIG, 32'h1);
        begin automatic int g = 0; while (uut.u_ctrl.state != F_TMO && g < uut.CONV_TIMEOUT + 2000) begin cyc(1); g++; end end
        check(uut.u_ctrl.state == F_TMO, "MA-4 the conversion times out");
        wait_idle();
        tmo_expected = 1'b0;
        rd(A_STATUS, r);
        check(r[6] == 1'b1, $sformatf("MA-4 status[6] (timeout) is set (0x%08h)", r));
        check(n_push == p0, "MA-4 nothing is stored");
        wr(A_INST_EN, ALL);
        sample_one("MA-4 recovery", r);
        rd(A_STATUS, r);
        check(r[6] == 1'b0, $sformatf("MA-4 status[6] clears with the next sample (0x%08h)", r));

        // ---------------------------------------------------------- MA-5
        if (N > 1) begin
            $display("--- MA-5 barrier: one instance calibrates while the others convert ---");
            for (int k = 0; k < N; k++) begin
                time t_cal, t_conv;
                int  j;
                j = (k == 0) ? 1 : 0;                    // an instance that converts
                wait_idle();
                p0 = n_push; b0 = n_push_bad;
                wr(A_CAL, 1 << k);
                wr(A_TRIG, 32'h1);
                // the converting ones finish first, then wait with valid held
                wait (uut.u_ctrl.state == 3'd4);         // S_WAIT_DONE: our capture
                wait (uut.u_adc.inst_valid[j]);
                @(posedge PCLK); #1;
                check(!uut.u_adc.valid, $sformatf("MA-5 cal %0d: combined valid low while instance %0d calibrates", k, k));
                check(uut.u_adc.inst_wait[j], $sformatf("MA-5 cal %0d: instance %0d waits in sWait", k, j));
                for (int i = 0; i < 42 * 2 * 255 && !uut.u_adc.valid; i++) begin
                    if (!uut.u_adc.inst_valid[j] || uut.u_adc.inst_result[8*j +: 8] !== last_res[j]) begin
                        check(1'b0, $sformatf("MA-5 cal %0d: instance %0d holds valid and result", k, j));
                        break;
                    end
                    cyc(1);
                end
                begin automatic int i = 0; while (n_push == p0 && i < 4000) begin cyc(1); i++; end end
                t_cal = last_rise[k]; t_conv = last_rise[j];
                // (sar_clk runs at the sample_div rate while it calibrates)
                check(t_cal > t_conv,
                      $sformatf("MA-5 cal %0d: it finished after the others (by %0t)", k, t_cal - t_conv));
                check(n_push - p0 == 1 && n_push_bad == b0,
                      $sformatf("MA-5 cal %0d: one push, every lane that instance's result of this capture", k));
                check(uut.adc_sample[8*k +: 8] == 8'h00, $sformatf("MA-5 cal %0d: its lane is the calibration's 0", k));
                wr(A_CAL, 32'h0);
                rd(A_MEAS_LO, r); void'(pushed.pop_front());
                wait_idle();
                p0 = n_push; b0 = n_push_bad;
                for (int t = 0; t < 3; t++) begin
                    sample_one($sformatf("MA-5 cal %0d, after: sample %0d", k, t), r);
                    check_in_step($sformatf("MA-5 cal %0d, after: sample %0d", k, t));
                end
                check(n_push - p0 == 3 && n_push_bad == b0, $sformatf("MA-5 cal %0d: 3 correct samples after", k));
            end
        end

        // ---------------------------------------------------------- MA-6
        $display("--- MA-6 instance reset ---");
        for (int k = 0; k < N; k++) begin
            wait_idle();
            wr(A_INST_RST, 1 << k);
            cyc(2 * 2 * ADC_CLK_DIV + 4);   // srst is synchronous: it acts at the next sar_clk edge
            check(!uut.u_adc.inst_wait[k] && !uut.u_adc.inst_done[k] && !uut.u_adc.inst_valid[k] &&
                  uut.u_adc.inst_result[8*k +: 8] == 8'h00,
                  $sformatf("MA-6 reset %0d: held in reset (not idle, valid and result 0)", k));
            if (N > 1) begin
                p0 = n_push; b0 = n_push_bad;
                for (int t = 0; t < 2; t++) begin
                    sample_one($sformatf("MA-6 reset %0d held: sample %0d", k, t), r);
                    check(r[8*k +: 8] == 8'h00, $sformatf("MA-6 reset %0d held: its lane reads 0 (0x%02h)", k, r[8*k +: 8]));
                    check_in_step($sformatf("MA-6 reset %0d held: sample %0d", k, t));
                end
                check(n_push - p0 == 2 && n_push_bad == b0, $sformatf("MA-6 reset %0d held: the others sample on", k));
            end
            rd(A_INST_RST, r);
            check(r == (1 << k), $sformatf("MA-6 reset %0d: adc_inst_rst reads it (0x%08h)", k, r));
            wr(A_INST_RST, 32'h0);
            cyc(4 * 2 * ADC_CLK_DIV);
            check(uut.u_adc.inst_wait[k], $sformatf("MA-6 reset %0d released: back in sWait", k));
            check(trima[k] == 5'b10000, $sformatf("MA-6 reset %0d released: trim at its reset value (%b)", k, trima[k]));
            p0 = n_push; b0 = n_push_bad;
            for (int t = 0; t < 3; t++) begin
                sample_one($sformatf("MA-6 reset %0d released: sample %0d", k, t), r);
                check_in_step($sformatf("MA-6 reset %0d released: sample %0d", k, t));
            end
            check(n_push - p0 == 3 && n_push_bad == b0, $sformatf("MA-6 reset %0d released: 3 correct samples", k));
        end
        if (N > 1) begin
            // reset in the middle of a capture (a calibration: long enough)
            wait_idle();
            p0 = n_push; b0 = n_push_bad;
            wr(A_CAL, ALL);
            wr(A_TRIG, 32'h1);
            wait (uut.u_ctrl.state == 3'd4);             // S_WAIT_DONE
            repeat (10) @(posedge uut.u_adc.sar_clk);
            check(!uut.u_adc.inst_wait[N-1], "MA-6 mid-capture: the capture is running");
            wr(A_INST_RST, 1 << (N-1));
            begin automatic int i = 0; while (n_push == p0 && i < 4000) begin cyc(1); i++; end end
            check(n_push - p0 == 1 && n_push_bad == b0, "MA-6 mid-capture: the capture completes, the others' lanes correct");
            check(uut.adc_sample[8*(N-1) +: 8] == 8'h00, "MA-6 mid-capture: the reset instance's lane reads 0");
            wr(A_CAL, 32'h0);
            rd(A_MEAS_LO, r); void'(pushed.pop_front());
            wait_idle();
            wr(A_INST_RST, 32'h0);
            sample_one("MA-6 mid-capture, released", r);
            sample_one("MA-6 mid-capture, released", r);
            check_in_step("MA-6 mid-capture, released");
        end

        // ---------------------------------------------------------- MA-7
        $display("--- MA-7 a converter enabled while a capture waits ---");
        begin
            int k;
            logic [7:0] c_old, c_got, c_new;
            k = N - 1;
            wait_idle();
            // its input before: -0.6 + 0.4 k V (k > 0) or -0.6 V; the code it holds
            sample_one("MA-7 before", r);
            c_old = r[8*k +: 8];
            wr(A_INST_EN, ALL & ~(N'(1) << k));
            if (N > 1) sample_one("MA-7 instance disabled", r);
            wait_idle();
            // the input moves by +0.9 V (about 64 codes) while it is disabled
            vdc_req[k] = ((k == 0) ? -0.6 : -0.6 + 0.4 * k) + 0.9;
            vdc_gen[k] = vdc_gen[k] + 1;
            cyc(2);
            p0 = n_push;
            if (N == 1) tmo_expected = 1'b1;    // (re-armed below: no timeout may happen)
            wr(A_TRIG, 32'h1);
            // the capture waits for the converters: MEASUREMENT_START (4), or ADC_WARMUP (3)
            // when no converter is active (N = 1)
            begin automatic int g = 0; while (uut.u_ctrl.state != 3'd4 && !(N == 1 && uut.u_ctrl.state == 3'd3) && g < 4000) begin cyc(1); g++; end end
            check(uut.u_ctrl.state == 3'd4 || uut.u_ctrl.state == 3'd3, "MA-7 the capture waits for the converters");
            cyc(2);
            wr(A_INST_EN, ALL);                 // the converter comes back during the capture
            tmo_expected = 1'b0;
            begin automatic int i = 0; while (n_push == p0 && i < 8000) begin cyc(1); i++; end end
            check(n_push - p0 == 1, "MA-7 the capture completes");
            rd(A_MEAS_LO, r); void'(pushed.pop_front());
            c_got = r[8*k +: 8];
            wait_idle();
            sample_one("MA-7 after, a fresh sample", r);
            c_new = r[8*k +: 8];
            $display("INFO MA-7 instance %0d: held 0x%02h from before, fresh code of the new input 0x%02h, lane in the capture 0x%02h",
                     k, c_old, c_new, c_got);
            check((c_old > c_new ? c_old - c_new : c_new - c_old) > 8,
                  $sformatf("MA-7 the input moved enough to tell a stale lane (0x%02h -> 0x%02h)", c_old, c_new));
            check((c_got > c_new ? c_got - c_new : c_new - c_got) <= 1,
                  $sformatf("MA-7 lane %0d of the capture is a conversion of the new input (0x%02h, fresh 0x%02h, held 0x%02h)%s",
                            k, c_got, c_new, c_old, (c_got == c_old) ? ": STALE LANE" : ""));
            // the input back where it was
            vdc_req[k] = (k == 0) ? -0.6 : -0.6 + 0.4 * k;
            vdc_gen[k] = vdc_gen[k] + 1;
            cyc(2);
            sample_one("MA-7 input back", r);
        end

        // --------------------------------------------------------- summary
        check(n_timeout == 0, "no unexpected conversion timeout");
        check(n_disabled_moved == 0, "no disabled instance ever left sWait");
        check(n_push_bad == 0, "every lane of every push was that instance's result (or 0)");
        $display("--- %0d pushes ---", n_push);
        $display("\n=== SENS-MULTI[n%0d]: %0d PASSED, %0d FAILED ===", N, pass_count, fail_count);
        $finish;
    end

    initial begin
        #200_000_000;
        $display("WATCHDOG TIMEOUT");
        $display("\n=== SENS-MULTI[n%0d]: %0d PASSED, %0d FAILED (TIMEOUT) ===", N, pass_count, fail_count + 1);
        $finish;
    end
endmodule
