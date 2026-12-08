`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// tb_rtc_control_v1core.v -- self-checking unit bench of RTC/rtc_control_v1core.v
// (module rtc_control_2 built on RTC/rtc_control.v).
//
// PCLK 100 MHz. CLK1HZ is a slow clock with its own period (40-160 PCLK, not a
// multiple of PCLK), random phase and a little jitter, chosen by +seed=<n>.
// The bench counts CLK1HZ rising edges ("ticks") itself. Checks:
//   P1  power-on: RTCCR and RTCIMSC read 1, the time counts one per tick
//   P2  passthrough registers: RTCDR, RTCMR (= time at the arm + period - 1,
//       firmware writes ignored), RTCLR, RTCCR (a 0 write reads back 1),
//       RTCIMSC, RTCRIS/RTCMIS, RTCICR reads 0; PSLVERR never; stalls <= 20
//   P3  alarm period 3, 1, 2, 5, 4: rtc_trig one PCLK wide, every n ticks,
//       served from the core's match (no watchdog, no count) in steady state
//   P4  a changed alarm_offset: no trigger for the change, the first trigger
//       n or n+1 ticks after the last tick before the change
//   P5  alarm_offset 0 counts as 1
//   P6  poll_enable low: no trigger, ctrl_intr_flag and RTCRIS set when due;
//       raised: one trigger within 3 PCLK, the next 1-3 ticks later
//   P7  firmware RTCICR while an alarm is pending: dropped, no trigger
//   P8  firmware RTCIMSC = 0: at most one alarm late (watchdog), then period
//   P9  RTCLR: the time takes the value (second tick) and counts on; a
//       second write within the load is held back and applied after it
//   P10 APB reset (PRESETn alone) at a random time: the time kept, the alarm
//       re-armed, the period restored
//   P11 power-on reset alone (nPOR) and with PRESETn: the time restarts at 0
//   P12 random APB traffic against the running alarm
// Clock-domain crossings, checked all the time (white-box monitors):
//   - RTCMR, the clear request and RTCCR enable never change within 3 PCLK of
//     a CLK1HZ rising edge (RTCCR enable: only its one 0 -> 1 after power-on)
//   - RTCLR never changes while a load is in flight, and no RTCLR write reaches
//     the core while its load request or acknowledge is high
//   - +inject: at random CLK1HZ edges the first stage of the core's counter
//     copy is forced to a torn mix of the old and new count for one PCLK; no
//     read (passthrough or arm) may return a value the counter never had
// Ends with "TEST rtc_v1core PASS" or "TEST rtc_v1core FAIL (<n> errors)".
// -----------------------------------------------------------------------------
module tb_rtc_control_v1core;

    reg PCLK = 1'b0, PRESETn = 1'b1, nPOR = 1'b1, CLK1HZ = 1'b0;   // asserted at #1 (a real edge)
    reg [31:0] alarm_offset = 32'd3;
    reg poll_enable = 1'b1;
    reg PSEL = 1'b0, PENABLE = 1'b0, PWRITE = 1'b0;
    reg [11:0] PADDR = 12'h0;
    reg [31:0] PWDATA = 32'h0;
    wire [31:0] PRDATA, ctrl_time_value;
    wire PREADY, PSLVERR, ctrl_intr_flag, rtc_trig;

    rtc_control_2 dut (
        .PCLK(PCLK), .PRESETn(PRESETn), .CLK1HZ(CLK1HZ), .nPOR(nPOR),
        .alarm_offset(alarm_offset), .poll_enable(poll_enable),
        .ctrl_time_value(ctrl_time_value), .ctrl_intr_flag(ctrl_intr_flag), .rtc_trig(rtc_trig),
        .PSEL(PSEL), .PENABLE(PENABLE), .PWRITE(PWRITE), .PADDR(PADDR), .PWDATA(PWDATA),
        .PRDATA(PRDATA), .PREADY(PREADY), .PSLVERR(PSLVERR)
    );

    localparam [11:0] R_DR = 12'h000, R_MR = 12'h004, R_LR = 12'h008, R_CR = 12'h00C,
                      R_IMSC = 12'h010, R_RIS = 12'h014, R_MIS = 12'h018, R_ICR = 12'h01C;

    integer seed = 1;
    integer errors = 0;
    integer inject = 0;
    real    per, half;            // CLK1HZ period / half period, ns

    always #5 PCLK = ~PCLK;

    integer rs;                   // the random state, from +seed
    reg     cfg = 1'b0;
    initial begin
        if (!$value$plusargs("seed=%d", seed)) seed = 1;
        if ($test$plusargs("inject")) inject = 1;
        rs   = seed;
        per  = 10.0 * (40 + ($unsigned($random(rs)) % 121)) + 0.001 * ($unsigned($random(rs)) % 9973);
        half = per / 2.0;
        $display("seed %0d: CLK1HZ period %0.3f ns (%0.1f PCLK), inject %0d", seed, per, per / 10.0, inject);
        cfg = 1'b1;
        #(0.37 + 0.001 * ($unsigned($random(rs)) % 50000));          // random phase
        forever begin
            #(half + 0.001 * ($unsigned($random(rs)) % 401) - 0.2);   // +-0.2 ns jitter
            CLK1HZ = ~CLK1HZ;
        end
    end

    integer ticks = 0;            // CLK1HZ rising edges
    always @(posedge CLK1HZ) ticks = ticks + 1;

    task check(input cond, input [8*96-1:0] msg);
        if (!cond) begin
            $display("[%0t] ERROR: %0s", $time, msg);
            errors = errors + 1;
        end
    endtask

    // ---- triggers -----------------------------------------------------------
    integer trigs = 0, last_trig_tick = -1, trig_interval = -1;
    reg trig_q = 1'b0;
    always @(posedge PCLK) begin
        if (rtc_trig) begin
            trigs = trigs + 1;
            if (last_trig_tick >= 0) trig_interval = ticks - last_trig_tick;
            last_trig_tick = ticks;
        end
        if (rtc_trig && trig_q) begin
            $display("[%0t] ERROR: rtc_trig high for more than one PCLK", $time);
            errors = errors + 1;
        end
        trig_q <= rtc_trig;
    end

    // how each alarm was taken (white-box): the core's match, the count (match
    // hidden by a clear of the adapter), the watchdog
    integer n_match = 0, n_count = 0, n_wd = 0;
    always @(posedge PCLK) if (dut.rst_n && dut.decide && dut.d_alarm) begin
        if (dut.overdue)                                   n_wd    = n_wd + 1;
        else if (dut.flag && (dut.fresh || dut.rem == 1))  n_match = n_match + 1;
        else                                               n_count = n_count + 1;
    end

    // ---- APB ----------------------------------------------------------------
    integer max_stall = 0, stall;
    task apb_write(input [11:0] a, input [31:0] d);
        begin
            @(posedge PCLK); #1;
            PSEL = 1; PENABLE = 0; PWRITE = 1; PADDR = a; PWDATA = d;
            @(posedge PCLK); #1;
            PENABLE = 1; stall = 0;
            @(posedge PCLK);
            while (!PREADY) begin stall = stall + 1; @(posedge PCLK); end
            check(PSLVERR === 1'b0, "PSLVERR on a write");
            if (stall > max_stall) max_stall = stall;
            #1; PSEL = 0; PENABLE = 0; PWRITE = 0;
        end
    endtask

    reg [31:0] cnt_at_start;
    task apb_read(input [11:0] a, output [31:0] d);
        begin
            @(posedge PCLK); #1;
            PSEL = 1; PENABLE = 0; PWRITE = 0; PADDR = a;
            cnt_at_start = dut.u_core.rtc_counter_1hz;
            @(posedge PCLK); #1;
            PENABLE = 1; stall = 0;
            @(posedge PCLK);
            while (!PREADY) begin stall = stall + 1; @(posedge PCLK); end
            d = PRDATA;
            check(PSLVERR === 1'b0, "PSLVERR on a read");
            if (stall > max_stall) max_stall = stall;
            if (a == R_DR && d !== cnt_at_start && d !== dut.u_core.rtc_counter_1hz) begin
                $display("[%0t] ERROR: RTCDR read 0x%08h, counter was 0x%08h / is 0x%08h (torn read)",
                         $time, d, cnt_at_start, dut.u_core.rtc_counter_1hz);
                errors = errors + 1;
            end
            #1; PSEL = 0; PENABLE = 0;
        end
    endtask

    // the middle of a tick period
    task mid_tick;
        begin @(posedge CLK1HZ); #(half); end
    endtask
    task wait_ticks(input integer n);
        integer k;
        begin for (k = 0; k < n; k = k + 1) @(posedge CLK1HZ); #(half); end
    endtask
    // a random moment (any phase of CLK1HZ)
    task random_delay;
        begin #(1.0 + 0.001 * ($unsigned($random(rs)) % (1000 * 200))); end
    endtask

    // ---- clock-domain crossing monitors (white-box) -------------------------
    localparam real W = 30.0;   // 3 PCLK
    realtime t_edge = -1.0e9, t_mr = -1.0e9, t_clr = -1.0e9, t_ccr = -1.0e9;
    reg [31:0] mr_q; reg clr_q, ccr_q, cdc_on = 1'b0;
    always @(posedge CLK1HZ) begin
        t_edge = $realtime;
        if (cdc_on) begin
            if ($realtime - t_mr  < W) begin $display("[%0t] ERROR: RTCMR changed %0.1f ns before a CLK1HZ edge", $time, $realtime - t_mr);  errors = errors + 1; end
            if ($realtime - t_clr < W) begin $display("[%0t] ERROR: clear request changed %0.1f ns before a CLK1HZ edge", $time, $realtime - t_clr); errors = errors + 1; end
            if ($realtime - t_ccr < W && dut.u_core.rtc_counter_1hz != 0) begin $display("[%0t] ERROR: RTCCR enable changed near an edge with the counter running", $time); errors = errors + 1; end
        end
    end
    always @(dut.u_core.RTCMR_reg) begin
        t_mr = $realtime;
        if (cdc_on && $realtime - t_edge < W) begin $display("[%0t] ERROR: RTCMR changed %0.1f ns after a CLK1HZ edge", $time, $realtime - t_edge); errors = errors + 1; end
    end
    always @(dut.clr_req) begin
        t_clr = $realtime;
        if (cdc_on && $realtime - t_edge < W) begin $display("[%0t] ERROR: clear request changed %0.1f ns after a CLK1HZ edge", $time, $realtime - t_edge); errors = errors + 1; end
    end
    always @(dut.u_core.RTCCR_enable) begin
        t_ccr = $realtime;
        if (cdc_on && dut.u_core.rtc_counter_1hz != 0 && dut.npor_pclk) begin $display("[%0t] ERROR: RTCCR enable changed with the counter running", $time); errors = errors + 1; end
    end
    // RTCLR: no change while a load is in flight; no RTCLR write while one is
    always @(dut.u_core.RTCLR_reg) if (cdc_on && dut.npor_pclk &&
            (dut.u_core.load_req_1hz || dut.u_core.load_req_ack)) begin
        $display("[%0t] ERROR: RTCLR changed while a load is in flight", $time); errors = errors + 1;
    end
    integer n_core_lr = 0, tick_core_lr = 0;
    always @(posedge PCLK) if (dut.u_core.state == 3'b010 && dut.u_core.PADDR == 12'h208) begin
        n_core_lr = n_core_lr + 1; tick_core_lr = ticks;
        if (cdc_on && (dut.u_core.load_req_latched || dut.u_core.load_req_1hz || dut.u_core.load_req_ack)) begin
            $display("[%0t] ERROR: RTCLR write reaches the core during a load", $time); errors = errors + 1;
        end
    end
    // passthrough reads re-run because the two samples differed
    integer n_reread = 0;
    always @(posedge PCLK) if (dut.rst_n && dut.cb_done && dut.cb_fw && !dut.core_pwrite &&
                               !dut.cb_defer && dut.rd_a != dut.rd_b)
        n_reread = n_reread + 1;
    // the time at each arm (ctrl_time_value) must be the true counter
    always @(posedge PCLK) if (dut.rst_n && dut.match_en)
        check(dut.ctrl_time_value == dut.u_core.rtc_counter_1hz, "arm used a time the counter does not have");

    // ---- fault injection: a torn first stage of the counter copy -------------
    integer n_inj = 0;
    reg [31:0] old_cnt, new_cnt, mask;
    always @(posedge CLK1HZ) if (inject && nPOR && ($unsigned($random(rs)) % 3 == 0)) begin
        old_cnt = dut.u_core.rtc_counter_1hz;
        @(posedge PCLK); #1;
        new_cnt = dut.u_core.rtc_counter_1hz;
        mask = $unsigned($random(rs));
        if (old_cnt != new_cnt) begin
            // a mix of the two counts that is neither (if the change has >1 bit)
            if (((old_cnt ^ new_cnt) & mask) == 0 || ((old_cnt ^ new_cnt) & ~mask) == 0)
                mask = (old_cnt ^ new_cnt) & ((old_cnt ^ new_cnt) - 1);  // lowest changed bit from new
            force dut.u_core.counter_sync_ff = (old_cnt & mask) | (new_cnt & ~mask);
            n_inj = n_inj + 1;
            #8;                       // just before the next PCLK edge
            release dut.u_core.counter_sync_ff;   // keeps the torn value until that edge
        end
    end

    // ---- helpers ------------------------------------------------------------
    reg [31:0] d, d2, t0, t1, v;
    integer k, n, tb, tr, p;

    // steady-state period check: n intervals all equal to p, from the match
    task check_period(input integer pp, input integer nint);
        integer i, m0, c0, w0;
        begin
            @(posedge rtc_trig);
            m0 = n_match; c0 = n_count; w0 = n_wd;
            for (i = 0; i < nint; i = i + 1) begin
                @(posedge rtc_trig);
                if (trig_interval != pp) begin
                    $display("[%0t] ERROR: period %0d: interval %0d", $time, pp, trig_interval);
                    errors = errors + 1;
                end
            end
            #20;
            check(n_count == c0 && n_wd == w0, "steady-state alarm not from the core's match");
            check(n_match - m0 == nint, "steady-state alarm count");
        end
    endtask

    // ---- the test -----------------------------------------------------------
    initial begin
        // ---- P1 power-on ------------------------------------------------------
        #1 nPOR = 1'b0; PRESETn = 1'b0;
        wait (cfg);
        #(333 + ($unsigned($random(rs)) % 1000));
        nPOR = 1;
        repeat ($unsigned($random(rs)) % 4) @(posedge PCLK);
        #1 PRESETn = 1;
        wait_ticks(4);
        cdc_on = 1'b1;
        apb_read(R_CR, d);   check(d == 1, "P1 RTCCR does not read 1 after reset");
        apb_read(R_IMSC, d); check(d == 1, "P1 RTCIMSC does not read 1 after reset");
        apb_read(R_DR, t0); tb = ticks;
        wait_ticks(5);
        apb_read(R_DR, t1);
        check(t1 - t0 == ticks - tb, "P1 the time does not count one per tick");
        $display("[%0t] P1 power-on: time %0d -> %0d over %0d ticks", $time, t0, t1, ticks - tb);

        // ---- P2 registers ----------------------------------------------------------
        mid_tick;
        apb_read(R_MR, d);
        check(d == ctrl_time_value + 3 - 1 || d == ctrl_time_value + 3 - 2, "P2 RTCMR is not the armed match");
        apb_write(R_MR, 32'hDEAD_BEEF); apb_read(R_MR, d2);
        check(d2 == d, "P2 a firmware write changed RTCMR");
        apb_write(R_CR, 32'h0); apb_read(R_CR, d); check(d == 1, "P2 RTCCR reads 0 after a write of 0");
        apb_read(R_ICR, d); check(d == 0, "P2 RTCICR does not read 0");
        apb_read(R_LR, d); check(d == 0, "P2 RTCLR not 0 before any load");
        mid_tick;   // the flag only changes on a tick
        apb_read(R_RIS, d); apb_read(R_MIS, d2); check(d2 == (d & 1), "P2 RTCMIS is not RTCRIS AND the mask");
        // outside the 32-byte map: read 0, writes change nothing (no aliasing)
        apb_read(12'hFE0, d); check(d == 0, "P2 an address outside the map does not read 0");
        apb_read(R_LR, d2); n = n_core_lr;
        apb_write(12'hFE8, 32'h1234); apb_write(12'hFF0, 32'h0); apb_write(12'h11C, 32'h1);
        apb_read(R_IMSC, d); check(d == 1, "P2 a write outside the map reached RTCIMSC");
        apb_read(R_LR, d); check(d == d2 && n_core_lr == n, "P2 a write outside the map reached RTCLR");
        $display("[%0t] P2 registers checked", $time);

        // ---- P3 alarm periods ---------------------------------------------------
        for (k = 0; k < 5; k = k + 1) begin
            p = (k == 0) ? 3 : (k == 1) ? 1 : (k == 2) ? 2 : (k == 3) ? 5 : 4;
            // ---- P4 the change itself
            random_delay;
            tb = ticks; tr = trigs;
            alarm_offset = p;
            @(posedge rtc_trig);
            // a trigger due under the old period may come first (same tick)
            if (ticks == tb) @(posedge rtc_trig);
            if (k > 0)
                check(ticks - tb == p || ticks - tb == p + 1, "P4 first trigger after an offset change");
            $display("[%0t] P3/P4 period %0d: first trigger %0d ticks after the change", $time, p, ticks - tb);
            check_period(p, 4);
            if (p == 3) begin
                apb_read(R_MR, d);
                check(d == ctrl_time_value + 2, "P3 RTCMR is not time-at-arm + period - 1");
            end
        end

        // ---- P5 offset 0 ---------------------------------------------------------
        random_delay;
        alarm_offset = 0;
        wait_ticks(4);
        check_period(1, 5);
        $display("[%0t] P5 offset 0: period 1", $time);

        // ---- P6 pause / resume ------------------------------------------------------
        alarm_offset = 2;
        wait_ticks(5);
        random_delay;
        poll_enable = 0;
        tr = trigs;
        wait_ticks(6);
        check(trigs == tr, "P6 triggered while polling was off");
        check(ctrl_intr_flag == 1'b1, "P6 ctrl_intr_flag not set while an alarm is pending");
        random_delay;
        tb = ticks;
        #1 poll_enable = 1;
        repeat (3) @(posedge PCLK); #1;
        check(trigs == tr + 1, "P6 no single trigger when polling resumed");
        check(ctrl_intr_flag == 1'b0, "P6 ctrl_intr_flag still set after the resume");
        @(posedge rtc_trig);
        check(ticks - tb >= 1 && ticks - tb <= 3, "P6 period not restarted at resume");
        $display("[%0t] P6 pause/resume: next trigger %0d ticks after the resume", $time, ticks - tb);
        check_period(2, 3);

        // polling off well before the alarm: the core's flag (RTCRIS) stays set
        alarm_offset = 5;
        @(posedge rtc_trig); @(posedge rtc_trig); #100;
        poll_enable = 0;
        tr = trigs;
        wait_ticks(7);
        check(ctrl_intr_flag == 1'b1 && trigs == tr, "P6 period 5: no pending alarm while polling was off");
        apb_read(R_RIS, d); check(d == 1, "P6 RTCRIS not kept set while an alarm is pending");
        poll_enable = 1;
        repeat (3) @(posedge PCLK); #1;
        check(trigs == tr + 1, "P6 period 5: no single trigger when polling resumed");
        alarm_offset = 2;
        wait_ticks(3);

        // ---- P7 RTCICR drops a pending alarm ---------------------------------------
        poll_enable = 0;
        wait_ticks(5);
        check(ctrl_intr_flag == 1'b1, "P7 no pending alarm");
        tr = trigs;
        apb_write(R_ICR, 32'h1);
        repeat (4) @(posedge PCLK);
        check(ctrl_intr_flag == 1'b0, "P7 RTCICR did not drop the pending alarm");
        poll_enable = 1;
        repeat (4) @(posedge PCLK);
        check(trigs == tr, "P7 a dropped alarm was sampled");
        wait_ticks(5);
        check(trigs > tr, "P7 the alarm did not re-arm after RTCICR");
        check_period(2, 3);
        $display("[%0t] P7 RTCICR while pending: dropped, re-armed", $time);

        // ---- P8 RTCIMSC = 0 from firmware ----------------------------------------------
        alarm_offset = 4;
        check_period(4, 2);
        @(posedge rtc_trig); #100;
        apb_write(R_IMSC, 32'h0);
        apb_read(R_IMSC, d); check(d == 0, "P8 RTCIMSC not 0 after a write of 0");
        @(posedge rtc_trig);
        check(trig_interval == 4 || trig_interval == 5, "P8 masked alarm not served within period + 1");
        apb_read(R_IMSC, d); check(d == 1, "P8 RTCIMSC not set again at the arm");
        check_period(4, 3);
        $display("[%0t] P8 RTCIMSC 0: one alarm %0d ticks, then period", $time, trig_interval);

        // ---- P9 load ------------------------------------------------------------------------
        alarm_offset = 3;
        mid_tick;
        v = 32'd100000 + ($unsigned($random(rs)) % 1000);
        tb = ticks;
        apb_write(R_LR, v);
        apb_read(R_LR, d); check(d == v, "P9 RTCLR does not read the value written");
        wait_ticks(6);
        apb_read(R_DR, d);
        check(d == v + 4 || d == v + 3, "P9 the time did not take the loaded value");
        $display("[%0t] P9 load %0d: time %0d six ticks later", $time, v, d);
        t0 = d; tb = ticks;
        wait_ticks(3);
        apb_read(R_DR, d); check(d - t0 == ticks - tb, "P9 the time does not count on after a load");
        // the alarm runs on (period 3 after a settling alarm)
        check_period(3, 3);
        // two loads close together: the second is held back, then applied
        random_delay;
        apb_write(R_LR, 32'd5000);
        wait_ticks(1);
        random_delay;
        n = n_core_lr;
        apb_write(R_LR, 32'd7000);
        check(n_core_lr == n, "P9 a second RTCLR write reached the core during a load");
        wait_ticks(9);
        check(n_core_lr == n + 1, "P9 the held-back RTCLR write was not applied");
        apb_read(R_LR, d); check(d == 7000, "P9 RTCLR does not read the last value written");
        apb_read(R_DR, d);
        check(d >= 7000 && d - 7000 + 4 >= ticks - tick_core_lr && d - 7000 + 2 <= ticks - tick_core_lr,
              "P9 the time after the held-back load");
        $display("[%0t] P9 second load applied %0d ticks ago: time %0d", $time, ticks - tick_core_lr, d);
        // the alarm armed before the jump is served by the watchdog: settle
        @(posedge rtc_trig); @(posedge rtc_trig);
        check_period(3, 3);

        // ---- P10 APB reset -------------------------------------------------------------------
        for (k = 0; k < 4; k = k + 1) begin
            p = 2 + (k % 3);
            alarm_offset = p;
            wait_ticks(p + 3);
            mid_tick;
            apb_read(R_DR, t0); tb = ticks;
            random_delay;
            PRESETn = 0;
            #(10 + ($unsigned($random(rs)) % 2000));
            PRESETn = 1;
            n = ticks;
            @(posedge rtc_trig);
            check(ticks - n >= 1 && ticks - n <= p + 1, "P10 alarm not re-armed after the APB reset");
            $display("[%0t] P10 APB reset (period %0d): first trigger %0d ticks after the release", $time, p, ticks - n);
            mid_tick;
            apb_read(R_DR, t1);
            check(t1 - t0 == ticks - tb, "P10 the APB reset changed the time");
            check_period(p, 3);
        end

        // ---- P11 power-on resets -----------------------------------------------------------------
        cdc_on = 1'b0;
        random_delay;
        nPOR = 0;
        #(10 + ($unsigned($random(rs)) % 500));
        nPOR = 1;
        wait_ticks(4);
        cdc_on = 1'b1;
        apb_read(R_DR, d);
        check(d <= 3, "P11 nPOR alone did not restart the time");
        apb_read(R_CR, d2); check(d2 == 1, "P11 RTCCR not 1 after nPOR alone");
        alarm_offset = 3;
        wait_ticks(6);
        check_period(3, 3);
        $display("[%0t] P11 nPOR alone: time restarted (%0d)", $time, d);
        cdc_on = 1'b0;
        random_delay;
        nPOR = 0; PRESETn = 0;
        #(10 + ($unsigned($random(rs)) % 500));
        nPOR = 1;
        #(10 + ($unsigned($random(rs)) % 100));
        PRESETn = 1;
        wait_ticks(4);
        cdc_on = 1'b1;
        apb_read(R_DR, d);
        check(d <= 3, "P11 the power-on reset did not restart the time");
        wait_ticks(6);
        check_period(3, 3);
        $display("[%0t] P11 power-on: time restarted (%0d)", $time, d);

        // ---- P12 random traffic --------------------------------------------------------------------
        alarm_offset = 3;
        tr = trigs; tb = ticks;
        for (k = 0; k < 400; k = k + 1) begin
            n = $unsigned($random(rs)) % 10;
            case (n)
                0, 1, 2, 3: apb_read(R_DR, d);
                4: apb_read(R_MR, d);
                5: apb_read(R_RIS, d);
                6: apb_read(R_MIS, d);
                7: apb_write(R_IMSC, 32'h1);
                8: apb_write(R_MR, $unsigned($random(rs)));
                default: apb_write(R_CR, 32'h1);
            endcase
            repeat ($unsigned($random(rs)) % 20) @(posedge PCLK);
        end
        check(trigs - tr >= (ticks - tb) / 3 - 1 && trigs - tr <= (ticks - tb) / 3 + 1,
              "P12 the alarm did not keep its period under traffic");
        $display("[%0t] P12 random traffic: %0d triggers in %0d ticks", $time, trigs - tr, ticks - tb);

        // ---- P13 reads aimed at the CLK1HZ edges ------------------------------------------------
        for (k = 0; k < 120; k = k + 1) begin
            @(posedge CLK1HZ);
            #(2.0 * half - 10.0 * ($unsigned($random(rs)) % 6) - 3.0);
            apb_read(R_DR, d);
        end
        $display("[%0t] P13 120 RTCDR reads across CLK1HZ edges: %0d re-read", $time, n_reread);
        if (inject) check(n_reread > 0, "P13 no read met a torn copy: the re-read is not exercised");

        $display("alarms: %0d from the match, %0d on the count, %0d watchdog; torn copies injected %0d; reads re-run %0d; max stall %0d PCLK",
                 n_match, n_count, n_wd, n_inj, n_reread, max_stall);
        check(max_stall <= 20, "a passthrough stall longer than 20 PCLK");
        if (errors == 0) $display("TEST rtc_v1core PASS");
        else             $display("TEST rtc_v1core FAIL (%0d errors)", errors);
        $finish;
    end

    initial begin
        #200_000_000;
        $display("TEST rtc_v1core FAIL (time limit)");
        $finish;
    end
endmodule
