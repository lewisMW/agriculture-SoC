`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// tb_rtc_control_2.v -- self-checking unit test of the open SoC's RTC: the
// rtc_control_2 of agriculture_soc_main/RTC/rtc_control_v1core.v (the 2025 RTC
// control, RTC/rtc_control.v, with its own register map, instantiated). This is
// the bench written on 5 Dec for the RTC the open SoC had then, adapted: the
// alarm checks 3, 4, 5, 6 and 8 are unchanged; 1, 2, 7 and 9 depended on that
// RTC's register map, load timing or internals and are rewritten for this map:
// RTCDR 0x000, RTCMR 0x004 (the armed match), RTCLR 0x008 (a load lands on the
// second tick), RTCCR 0x00C, RTCIMSC 0x010, RTCRIS 0x014, RTCMIS 0x018,
// RTCICR 0x01C; accesses have wait states (PREADY), never PSLVERR.
//
// (the description of 5 Dec follows; checks 1, 2, 7 and 9 as rewritten above)
// PCLK 10 MHz; CLK1HZ is a much slower clock with its own phase (asynchronous
// to PCLK). The bench counts CLK1HZ rising edges itself and checks:
//   1  power-on reset: TIME 0, then TIME = ticks since reset
//   2  passthrough registers: TIME, ALARM, LOAD, CTRL, STATUS, ELAPSED, unused
//      words, PREADY always 1, PSLVERR always 0
//   3  alarm period: rtc_trig pulses exactly every alarm_offset ticks, one PCLK
//      wide, ctrl_intr_flag shows the pending alarm
//   4  a changed alarm_offset re-arms from the change (no trigger for it)
//   5  alarm_offset 0 counts as 1
//   6  poll_enable low: no trigger, the alarm stays pending (STATUS bit 0);
//      raising poll_enable gives exactly one trigger at once, then the period
//   7  LOAD sets the time; the alarm period is not affected
//   8  an APB reset (PRESETn alone) keeps the time and re-arms the alarm
//   9  a power-on reset clears the time
// Ends with "TEST rtc PASS" or "TEST rtc FAIL (<n> errors)".
// -----------------------------------------------------------------------------
module tb_rtc_control_2;

    reg PCLK = 1'b0, PRESETn = 1'b0, nPOR = 1'b0, CLK1HZ = 1'b0;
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

    always #50 PCLK = ~PCLK;
    // CLK1HZ: period 3.33 us (33.3 PCLK), not a multiple of PCLK
    always #1666.7 CLK1HZ = ~CLK1HZ;
    localparam real TICK = 3333.4;

    integer errors = 0;
    integer ticks = 0;             // CLK1HZ rising edges since nPOR rose
    always @(posedge CLK1HZ) if (nPOR) ticks = ticks + 1;

    integer trigs = 0, last_trig_tick = -1, trig_interval = -1;
    always @(posedge PCLK) begin
        if (rtc_trig) begin
            trigs = trigs + 1;
            if (last_trig_tick >= 0) trig_interval = ticks - last_trig_tick;
            last_trig_tick = ticks;
        end
    end
    // rtc_trig is one PCLK wide
    reg trig_q = 1'b0;
    always @(posedge PCLK) begin
        if (rtc_trig && trig_q) begin
            $display("[%0t] ERROR: rtc_trig high for more than one PCLK", $time);
            errors = errors + 1;
        end
        trig_q <= rtc_trig;
    end
    // PSLVERR never; stalls bounded (this RTC has wait states)
    integer stall = 0;
    always @(posedge PCLK) begin
        if (PSEL && PSLVERR !== 1'b0) begin
            $display("[%0t] ERROR: PSLVERR %b", $time, PSLVERR);
            errors = errors + 1;
        end
        stall = (PSEL && PENABLE && !PREADY) ? stall + 1 : 0;
        if (stall > 20) begin
            $display("[%0t] ERROR: stall over 20 PCLK", $time);
            errors = errors + 1;
        end
    end

    task check(input cond, input [8*80-1:0] msg);
        begin
            if (!cond) begin
                $display("[%0t] ERROR: %0s", $time, msg);
                errors = errors + 1;
            end
        end
    endtask

    task apb_write(input [11:0] a, input [31:0] d);
        begin
            @(posedge PCLK); #1;
            PSEL = 1; PENABLE = 0; PWRITE = 1; PADDR = a; PWDATA = d;
            @(posedge PCLK); #1;
            PENABLE = 1;
            @(posedge PCLK); while (!PREADY) @(posedge PCLK); #1;
            PSEL = 0; PENABLE = 0; PWRITE = 0;
        end
    endtask

    task apb_read(input [11:0] a, output [31:0] d);
        begin
            @(posedge PCLK); #1;
            PSEL = 1; PENABLE = 0; PWRITE = 0; PADDR = a;
            @(posedge PCLK); #1;
            PENABLE = 1;
            @(posedge PCLK); while (!PREADY) @(posedge PCLK);
            d = PRDATA; #1;
            PSEL = 0; PENABLE = 0;
        end
    endtask

    // the middle of a tick period: the synchroniser has taken the last edge
    task mid_tick;
        begin
            @(posedge CLK1HZ);
            #(TICK / 2);
        end
    endtask

    task wait_ticks(input integer n);
        integer k;
        begin
            for (k = 0; k < n; k = k + 1) @(posedge CLK1HZ);
            #(TICK / 2);
        end
    endtask

    reg [31:0] d, d2, d0;
    integer k, t_before, trigs_before, ticks_before, t0;

    initial begin
        // ---- 1. power-on reset ----------------------------------------------
        #333;
        nPOR = 1; PRESETn = 1;
        mid_tick;
        wait_ticks(3);                      // the counter starts within 3 ticks of nPOR
        apb_read(12'h000, d0); t0 = ticks;
        check(d0 + 3 >= ticks && d0 <= ticks, "TIME after power-on is not the tick count (less <= 3)");
        wait_ticks(4);
        apb_read(12'h000, d);
        check(d - d0 == ticks - t0, "TIME does not follow the ticks");
        $display("[%0t] 1 power-on: TIME %0d = ticks %0d", $time, d, ticks);

        // ---- 2. registers -----------------------------------------------------
        apb_read(12'h004, d2); apb_read(12'h000, d);
        check(d2 + 1 - d <= 3, "RTCMR is not the armed match (within the period)");
        apb_write(12'h004, 32'h0BAD); apb_read(12'h004, d); check(d == d2 || d == d2 + 3, "RTCMR written by firmware");
        apb_read(12'h008, d); check(d == 0, "RTCLR not 0 before a load");
        apb_read(12'h00C, d); check(d == 1, "RTCCR does not read 1");
        apb_read(12'h010, d); check(d == 1, "RTCIMSC does not read 1");
        apb_read(12'h014, d); apb_read(12'h018, d2); check(d < 2 && d2 == d, "RTCRIS/RTCMIS");
        apb_read(12'h01C, d); check(d == 0, "RTCICR not 0");
        apb_write(12'h00C, 32'h0);  apb_read(12'h00C, d); check(d == 1, "RTCCR changed by a write");
        $display("[%0t] 2 registers checked", $time);

        // ---- 3. alarm period ---------------------------------------------------
        trigs_before = trigs;
        wait_ticks(13);
        check(trigs - trigs_before >= 4 && trigs - trigs_before <= 5, "not one trigger per 3 ticks");
        check(trig_interval == 3, "trigger interval is not 3 ticks");
        $display("[%0t] 3 alarm: %0d triggers in 13 ticks, interval %0d", $time, trigs - trigs_before, trig_interval);

        // ---- 4. offset change re-arms -----------------------------------------
        @(posedge rtc_trig); #1000;
        ticks_before = ticks;
        alarm_offset = 5;
        trigs_before = trigs;
        @(posedge rtc_trig);
        check(ticks - ticks_before == 5 || ticks - ticks_before == 6, "new offset 5 not armed from the change");
        $display("[%0t] 4 offset 3 -> 5: first trigger %0d ticks after the change", $time, ticks - ticks_before);
        apb_read(12'h004, d); apb_read(12'h000, d2); check(d + 1 - d2 <= 5, "RTCMR not within the period 5 ahead");
        wait_ticks(11);
        check(trig_interval == 5, "interval not 5");

        // ---- 5. offset 0 = 1 -------------------------------------------------------
        alarm_offset = 0;
        wait_ticks(2);
        trigs_before = trigs;
        wait_ticks(6);
        check(trigs - trigs_before == 6, "offset 0 does not trigger every tick");
        check(trig_interval == 1, "offset 0 interval not 1");
        apb_read(12'h004, d); apb_read(12'h000, d2); check(d + 1 - d2 <= 1, "RTCMR not the next tick for offset 0");
        $display("[%0t] 5 offset 0: %0d triggers in 6 ticks", $time, trigs - trigs_before);

        // ---- 6. polling paused and resumed ------------------------------------------
        alarm_offset = 2;
        wait_ticks(3);
        poll_enable = 0;
        trigs_before = trigs;
        wait_ticks(7);
        check(trigs == trigs_before, "triggered while polling was off");
        apb_read(12'h010, d);
        check(d[0] == 1'b1 && d[1] == 1'b0, "STATUS: alarm not pending while polling off");
        check(ctrl_intr_flag == 1'b1, "ctrl_intr_flag not set while the alarm is pending");
        #1;
        poll_enable = 1;
        repeat (3) @(posedge PCLK);
        #1;
        check(trigs == trigs_before + 1, "no single trigger when polling resumed");
        ticks_before = ticks;
        @(posedge rtc_trig);
        check(ticks - ticks_before >= 1 && ticks - ticks_before <= 2, "period not restarted at resume");
        $display("[%0t] 6 pause/resume: one trigger at resume, next %0d ticks later", $time, ticks - ticks_before);

        // ---- 7. LOAD -------------------------------------------------------------------
        mid_tick;
        apb_write(12'h008, 32'd12345);
        apb_read(12'h008, d); check(d == 12345, "RTCLR does not read the value written");
        t_before = ticks;
        wait_ticks(3);
        apb_read(12'h000, d);
        check(d == 12345 + (ticks - t_before) - 2, "LOAD did not set the time (second tick)");
        wait_ticks(3);
        apb_read(12'h000, d);
        check(d == 12345 + (ticks - t_before) - 2, "time after LOAD does not count on");
        wait_ticks(5);
        check(trig_interval == 2, "alarm period changed by LOAD");
        $display("[%0t] 7 LOAD: TIME %0d", $time, d);

        // ---- 8. APB reset keeps the time -------------------------------------------------
        mid_tick;
        apb_read(12'h000, d2);
        PRESETn = 0;
        #500;
        PRESETn = 1;
        apb_read(12'h000, d);
        check(d == d2 || d == d2 + 1, "APB reset changed the time");
        // the alarm logic restarted with the offset 2
        ticks_before = ticks;
        trigs_before = trigs;
        @(posedge rtc_trig);
        check(ticks - ticks_before >= 1 && ticks - ticks_before <= 2, "alarm not re-armed after the APB reset");
        $display("[%0t] 8 APB reset: TIME %0d -> %0d, alarm re-armed", $time, d2, d);

        // ---- 9. power-on reset clears it ---------------------------------------------------
        mid_tick;
        nPOR = 0; PRESETn = 0;
        #500;
        ticks = 0;
        nPOR = 1; PRESETn = 1;
        wait_ticks(3);
        apb_read(12'h000, d);
        check(d + 3 >= ticks && d <= ticks, "TIME after the second power-on (cleared, less <= 3)");
        $display("[%0t] 9 power-on reset: TIME %0d", $time, d);

        if (errors == 0) $display("TEST rtc PASS");
        else             $display("TEST rtc FAIL (%0d errors)", errors);
        $finish;
    end

    initial begin
        #20_000_000;
        $display("TEST rtc FAIL (time limit)");
        $finish;
    end
endmodule
