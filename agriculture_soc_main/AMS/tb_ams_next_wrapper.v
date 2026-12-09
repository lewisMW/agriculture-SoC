`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// tb_ams_next_wrapper.v -- the SECOND sensing peripheral's wrapper
// (adc_apb_wrapper_2nd, two converters) driven over its APB port, with both
// converters' macros (sar_macro_zg2) at transistor level: the wrapper's
// SAR_AMS branch instantiates sar_ams_shim, which this bench compiles from
// sar_ams_shim_2nd_as_shim.vams (sar_adc_2nd inside sar_ams_shim_2nd).
// PCLK 10 MHz, the dividers at their reset values (4, 8): the chip's ADC timing
// (400 ns half period, 1.6 us sampling). No licensed block: the second
// peripheral's RTC control is the first team's RTC (rtc_control_2nd).
//
// Each step: inputs set (code centres, as tb_ams_next_pair.v), register 0x100
// written (bit 0 converter 0's zero, [3:2] its lift; bit 10 converter 1's zero,
// [9:8] its lift: the register map of the wrapper's header), a trigger (0x108),
// the FIFO read (0x00C) once the status says it holds a sample, each lane
// compared with the ideal code (W_LANE: within one code of the code centre; a
// zero: 127 or 128). The shim's AMSMON checks every conversion as well (a
// trigger runs two: the state machine holds en until valid).
//
// Segments (plusargs; each run starts from reset):
//   +basic   plain, converter 0's zero, converter 1's zero with converter 0
//            lifted (1x), both lifts 01, a lifted zero with vn at ground
//   +cal     the calibration started from the register: 0x100 zero bits on,
//            the vn pads at 1.2 V, 0x10C = 3, a trigger, 0x10C = 0; the trims
//            read back from 0x134 (W_CAL0 / W_CAL1); then a plain conversion
//            of both at the calibration's common mode
//   +dither  the firmware header's dither on comparator_bin (sw/sensing_adc.h,
//            sensing_adc_dither_mean, centre the reset code 16): 2h+1 triggers,
//            trima_ovr = 31 - k, trimb_ovr = k, k = 16 + j, j = -h..h, on both
//            converters through 0x138 / 0x13C / 0x140 (read back from 0x130 /
//            0x134); converter 0 at x0 = DX0, converter 1 at x0 + DQ (a quarter
//            code), placed so that the law's codes flip inside the sweep (128.88:
//            converter 0 between k 15 and 16, converter 1 between 16 and 17).
//            W_DSTEP: at most one conversion of each converter differs from the
//            code the trim law of comparator_bin (ADC/sim/sar_macro_model.v
//            TRIM_LAW 2: the weights 9.09/4.49/2.21/1/0.69 x 2.048 mV and +2.03 mV
//            of its own at a common mode of 0.9 V, fitted to the extracted
//            comparator's measured thresholds) predicts for its trim code: the
//            decision moves by the measured steps; W_DMEAN: each converter's mean
//            within DMEAN_TOL of the law's mean; W_DDIFF: the two means'
//            difference within DMEAN_TOL of the law's difference. DJLO..DJHI: the
//            steps one run makes (all 2h+1 cost about 18 min under load: two runs,
//            joined and judged by ams_next_dither.py)
//   +div_slow  the ADC clock dividers written through the registers while the
//            ADC is idle (0x110 adc_clkdiv, 0x114 adc_samplediv): (16, 0 = as
//            adc_clkdiv) and (32, 32); +div_odd: (5, 9) and back to the reset pair
//            (4, 8). At each setting a trigger (two conversions of each
//            converter, the two converters on different inputs), checked by
//            AMSMON and by the divider monitor below: W_DIV_SAMP the sampling
//            state lasts 2 x samplediv (or clkdiv) PCLK cycles, W_DIV_HP every
//            half period of the ADC clock in the bit decisions is clkdiv PCLK
//            cycles, W_DIV_CLKC every pulse of each macro's comparator clock is
//            the half period in force (none shorter), and the EDGE monitor.
//   +div_mid   CHARACTERISATION, not pass / fail (the rule forbids it): at
//            (16, 0) adc_clkdiv written to 4 DURING a conversion (after the
//            bit-4 decision); printed: every half period of the ADC clock, the
//            shortest high and low pulse of the ADC clock and of each
//            comparator clock, and the codes of the trigger's two conversions.
// Ends with "=== AMS_NEXT_WRAPPER: <p> PASSED, <f> FAILED ... ===".
// -----------------------------------------------------------------------------
module tb_ams_next_wrapper;
    parameter real    TCLK     = 100.0;    // ns: 10 MHz PCLK
    parameter real    VREF     = 1.8;
    parameter real    AMS_GAIN0 = 0.0;
    parameter integer CAL0_EXP = 22, CAL1_LO = 14, CAL1_HI = 17;
    parameter integer DH       = 3;        // the dither's h: 2h+1 conversions
    parameter integer DJLO     = -3, DJHI = 3;  // the steps j this run makes (a run of all 2h+1
                                           // costs about 18 min: split it, ams_next_dither.py joins the parts)
    parameter real    DX0      = 128.88;   // converter 0's dither input (ideal code, real) ...
    parameter real    DQ       = 0.25;     // ... converter 1's: a quarter code above
    parameter real    DCM      = 0.9;      // the dither's common mode (V): the law at 0.9 V
    parameter real    DMEAN_TOL = 0.30;    // codes
    parameter real    LAW_U    = 2.048e-3; // comparator_bin at 0.9 V: the unit (V) ...
    parameter real    LAW_VOS  = 2.03e-3;  // ... and its own offset, vp side (V)
    localparam real   LSB = VREF / 128.0;

    reg         PCLK = 1'b0, CLK1HZ = 1'b0, PRESETn = 1'b0, nPOR = 1'b0;
    reg         PSEL = 1'b0, PENABLE = 1'b0, PWRITE = 1'b0;
    reg  [11:0] PADDR = 12'h000;
    reg  [31:0] PWDATA = 32'h0;
    wire [31:0] PRDATA;
    wire        PREADY, PSLVERR, IRQ;
    wire [31:0] RTC_PRESCALE;
    always #(TCLK/2.0) PCLK = ~PCLK;

    adc_apb_wrapper_2nd #(.NUM_ADC_INSTANCES(2)) uut (
        .PCLK(PCLK), .PRESETn(PRESETn), .CLK1HZ(CLK1HZ), .RTC_PRESCALE(RTC_PRESCALE), .nPOR(nPOR),
        .PSEL(PSEL), .PADDR(PADDR), .PENABLE(PENABLE), .PWRITE(PWRITE),
        .APBACTIVE(1'b1), .PPROT(3'b000), .PSTRB(4'hF), .IRQ(IRQ),
        .ADC_VINP(2'b00), .ADC_VINN(2'b00),
        .PWDATA(PWDATA), .PRDATA(PRDATA), .PREADY(PREADY), .PSLVERR(PSLVERR));

`define SA uut.u_adc.u2.u_sar_adc
    integer np = 0, nf = 0, i, j, k, g;
    reg  [31:0] rd, smp;
    integer c0, c1, t0, t1, pc0, pc1;
    real    x0, x1, s0, s1, ps0, ps1, m0, m1, pm0, pm1;

    task pass; begin np = np + 1; end endtask
    task fail; input [8*200-1:0] msg; begin nf = nf + 1; $display("FAIL [%0t] %0s", $time, msg); end endtask

    task apb_write; input [11:0] a; input [31:0] d;
        begin
            @(posedge PCLK); #1; PSEL = 1; PADDR = a; PWDATA = d; PWRITE = 1; PENABLE = 0;
            @(posedge PCLK); #1; PENABLE = 1;
            @(posedge PCLK); while (!PREADY) @(posedge PCLK);
            #1; PSEL = 0; PENABLE = 0; PWRITE = 0;
        end
    endtask
    task apb_read; input [11:0] a;
        begin
            @(posedge PCLK); #1; PSEL = 1; PADDR = a; PWRITE = 0; PENABLE = 0;
            @(posedge PCLK); #1; PENABLE = 1;
            @(posedge PCLK); while (!PREADY) @(posedge PCLK);
            rd = PRDATA; #1; PSEL = 0; PENABLE = 0;
        end
    endtask

    // the inputs (the shim's pads), at a code centre (a quarter code above with q)
    task cen; input integer lane; input integer n; input real q; input real vnv;
        real vpv;
        begin
            vpv = vnv + (n + 0.5 + q - 128.0) * LSB / (1.0 + AMS_GAIN0);
            if (lane == 0) begin uut.u_adc.u2.vp0_v = vpv; uut.u_adc.u2.vn0_v = vnv; end
            else           begin uut.u_adc.u2.vp1_v = vpv; uut.u_adc.u2.vn1_v = vnv; end
        end
    endtask
    task pads; input integer lane; input real vpv; input real vnv;
        begin
            if (lane == 0) begin uut.u_adc.u2.vp0_v = vpv; uut.u_adc.u2.vn0_v = vnv; end
            else           begin uut.u_adc.u2.vp1_v = vpv; uut.u_adc.u2.vn1_v = vnv; end
        end
    endtask

    // a trigger, then the sample out of the FIFO (status [1:0] = 01 or 10)
    task trig_read;
        begin
            repeat (12) @(posedge PCLK);                   // the inputs' ramps settle
            apb_write(12'h108, 32'h1);
            wait_read;
        end
    endtask
    task wait_read;
        begin
            wait_fifo;
            wait_conv_idle;
        end
    endtask
    real t_stat_idle, t_fifo_read, t_sw;
    task wait_fifo;
        begin
            g = 0; rd = 0;
            while (rd[1:0] == 2'b00 && g < 400) begin repeat (10) @(posedge PCLK); apb_read(12'h004); g = g + 1; end
            if (rd[1:0] != 2'b00) pass; else fail("W_DONE no sample in the FIFO after a trigger");
            g = 0;                                          // and the ADC idle again (status [3:2])
            while (rd[3:2] != 2'b00 && g < 400) begin repeat (10) @(posedge PCLK); apb_read(12'h004); g = g + 1; end
            t_stat_idle = $realtime;
            apb_read(12'h00C); smp = rd; t_fifo_read = $realtime;
            c0 = smp[7:0]; c1 = smp[15:8];
        end
    endtask
    task wait_conv_idle;
        begin
            // the state machine holds en until valid, so the ADC has started a second
            // conversion (or calibration) that nobody uses, and status [3:2] reads idle
            // while it runs: the bench waits for both converters back in sWait (it can
            // see them; firmware cannot) before it changes inputs, trims or dividers
            g = 0;
            while (`SA.inst_wait !== 2'b11 && g < 4000) begin @(posedge PCLK); g = g + 1; end
            if (g < 4000) pass; else fail("W_IDLE the converters do not return to sWait after a trigger");
            t_sw = $realtime;
            $display("WRAPPER t=%0t sample 0x%04h: lanes %0d %0d (0x100 = 0x%03h)", $time, smp[15:0], c0, c1, uut.pll_reg[11:0]);
        end
    endtask
    // the calibration's sequence of events, for the record (+cal)
    reg cal_trace = 1'b0;
    always @(posedge `SA.sample) if (cal_trace) $display("CALSEQ t=%0.1f ns: sample rises (a calibration starts: state %0d)", $realtime, `SA.u_logic.state);
    always @(negedge `SA.sample) if (cal_trace) $display("CALSEQ t=%0.1f ns: sample falls (trims %0d %0d)", $realtime, `SA.mac_trimb[4:0], `SA.mac_trimb[9:5]);
    always @(posedge `SA.valid)  if (cal_trace) $display("CALSEQ t=%0.1f ns: valid rises (trims %0d %0d)", $realtime, `SA.mac_trimb[4:0], `SA.mac_trimb[9:5]);
    always @(uut.u_ctrl.adc_en)  if (cal_trace) $display("CALSEQ t=%0.1f ns: the state machine's adc_en = %b", $realtime, uut.u_ctrl.adc_en);
    // a lane against the code centre n (+-1), or a zero (127/128)
    task lane_chk; input integer lane; input integer code; input integer n; input [8*24-1:0] what;
        begin
            if (code >= n - 1 && code <= n + 1) pass;
            else begin nf = nf + 1;
                $display("FAIL [%0t] W_LANE lane %0d %0s: code %0d, ideal %0d (+-1)", $time, lane, what, code, n); end
        end
    endtask

    // comparator_bin's law: the threshold shift (V, favouring vp) of trim code k on trimb, 31-k on trima
    function real bin_units; input [4:0] c;
        bin_units = (c[4] ? 9.09 : 0.0) + (c[3] ? 4.49 : 0.0) + (c[2] ? 2.21 : 0.0) + (c[1] ? 1.0 : 0.0) + (c[0] ? 0.69 : 0.0);
    endfunction
    function real law_shift; input integer kk;
        reg [4:0] ka, kb;
        begin
            kb = kk; ka = 31 - kk;
            law_shift = LAW_VOS + LAW_U * (bin_units(ka) - bin_units(kb));
        end
    endfunction

    // ── The divider monitor (DIVMON): the ADC clock, the sampling state and each
    // macro's comparator clock inside sar_adc_2nd, against the dividers in force
    integer dm_cd = 4, dm_sd = 8;            // the dividers in force (PCLK cycles)
    always @(`SA.clk_div or `SA.sample_div) begin
        dm_cd = (`SA.clk_div == 8'd0) ? 4 : `SA.clk_div;     // 0: CLK_DIV (the wrapper's ADC_CLK_DIV, 4)
        dm_sd = (`SA.sample_div == 8'd0) ? dm_cd : `SA.sample_div;
    end
    real    dm_t_edge = -1.0, dm_hp, dm_hp_min, dm_hp_max, dm_all_min, dm_s_rise, dm_s_len, dm_s_min, dm_s_max;
    real    dm_c_rise0, dm_c_rise1, dm_c_exp0, dm_c_exp1, dm_c_w, dm_c_min, dm_c_max;
    integer dm_nhp, dm_hp_bad, dm_ns, dm_s_bad, dm_nc, dm_c_bad;
    reg     dm_s_at = 1'b0, dm_w_at = 1'b1, dm_verbose = 1'b0;
    task dm_reset;
        begin
            dm_hp_min = 1.0e9; dm_hp_max = 0.0; dm_all_min = 1.0e9; dm_s_min = 1.0e9; dm_s_max = 0.0;
            dm_c_min = 1.0e9; dm_c_max = 0.0;
            dm_nhp = 0; dm_hp_bad = 0; dm_ns = 0; dm_s_bad = 0; dm_nc = 0; dm_c_bad = 0;
        end
    endtask
    initial dm_reset;
    always @(`SA.sar_clk) if (PRESETn) begin
        if (dm_t_edge >= 0.0) begin
            dm_hp = $realtime - dm_t_edge;
            if (dm_hp < dm_all_min) dm_all_min = dm_hp;
            if (dm_verbose) $display("DIVMON t=%0.1f ADC clock %0s for %0.1f ns (sample %b, converter 0 waiting %b, adc_clkdiv in force %0d)",
                                     $realtime, `SA.sar_clk ? "low" : "high", dm_hp, dm_s_at, dm_w_at, dm_cd);
            if (!dm_s_at && !dm_w_at) begin             // a half period of the bit decisions
                dm_nhp = dm_nhp + 1;
                if (dm_hp < dm_hp_min) dm_hp_min = dm_hp;
                if (dm_hp > dm_hp_max) dm_hp_max = dm_hp;
                if (dm_hp != dm_cd * TCLK) dm_hp_bad = dm_hp_bad + 1;
            end
        end
        dm_t_edge = $realtime;
        // the state from sarlogic's own register (sSample 2, sCal 5, sWait 1), not from
        // sample / in_wait, which are macro pins seen through the connect modules
        #0.01 dm_s_at = (`SA.u_logic.state == 3'd2 || `SA.u_logic.state == 3'd5);
              dm_w_at = (`SA.u_logic.state == 3'd1);
    end
    always @(posedge `SA.sample) dm_s_rise = $realtime;
    always @(negedge `SA.sample) if (PRESETn) begin
        dm_s_len = $realtime - dm_s_rise; dm_ns = dm_ns + 1;
        if (dm_s_len < dm_s_min) dm_s_min = dm_s_len;
        if (dm_s_len > dm_s_max) dm_s_max = dm_s_len;
        // sample is also a macro pin: its digital edges come through the connect
        // modules (0.13 to 0.28 ns after the clock edge, not the same rising and
        // falling), so the length is judged to 1 ns (a PCLK cycle is 100 ns)
        if (dm_s_len < 2.0 * dm_sd * TCLK - 1.0 || dm_s_len > 2.0 * dm_sd * TCLK + 1.0) dm_s_bad = dm_s_bad + 1;
    end
    always @(posedge `SA.inst_clkc[0]) begin dm_c_rise0 = $realtime; dm_c_exp0 = TCLK * (`SA.sample ? dm_sd : dm_cd); end
    always @(posedge `SA.inst_clkc[1]) begin dm_c_rise1 = $realtime; dm_c_exp1 = TCLK * (`SA.sample ? dm_sd : dm_cd); end
    task dm_clkc; input real w; input real e;
        begin
            dm_nc = dm_nc + 1;
            if (w < dm_c_min) dm_c_min = w;
            if (w > dm_c_max) dm_c_max = w;
            if (w < e - 1.0 || w > e + 1.0) dm_c_bad = dm_c_bad + 1;   // 1 ns: the connect modules' ramps
        end
    endtask
    always @(negedge `SA.inst_clkc[0]) if (PRESETn) dm_clkc($realtime - dm_c_rise0, dm_c_exp0);
    always @(negedge `SA.inst_clkc[1]) if (PRESETn) dm_clkc($realtime - dm_c_rise1, dm_c_exp1);

    // one divider setting: written while idle, read back, a trigger, the monitor's figures checked
    task div_setting; input integer cd; input integer sd; input integer n0; input real vn0v; input integer n1; input real vn1v;
        real e_s;
        begin
            apb_read(12'h004);
            if (rd[3:2] == 2'b00) pass; else fail("W_DIV_IDLE the ADC is not idle before the dividers are written");
            apb_write(12'h110, cd); apb_write(12'h114, sd);
            apb_read(12'h110); g = rd[7:0]; apb_read(12'h114);
            if (g == cd && rd[7:0] == sd) pass; else fail("W_DIV_REG 0x110 / 0x114 do not read back what was written");
            cen(0, n0, 0.0, vn0v); cen(1, n1, 0.0, vn1v);
            dm_reset;
            $system("date '+DIVMON wall clock %H:%M:%S: the trigger starts'");
            trig_read;
            $system("date '+DIVMON wall clock %H:%M:%S: the sample read'");
            e_s = 2.0 * ((sd == 0) ? cd : sd) * TCLK;
            $display("DIVMON adc_clkdiv %0d adc_samplediv %0d: sampling state %0d x %0.3f..%0.3f ns (expected %0.0f); bit-decision half periods %0d x %0.0f..%0.0f ns (expected %0.0f), %0d off; comparator clock pulses %0d x %0.1f..%0.1f ns, %0d not the half period in force; codes %0d %0d (ideal %0d %0d)",
                     cd, sd, dm_ns, dm_s_min, dm_s_max, e_s, dm_nhp, dm_hp_min, dm_hp_max, cd * TCLK, dm_hp_bad,
                     dm_nc, dm_c_min, dm_c_max, dm_c_bad, c0, c1, n0, n1);
            if (dm_ns >= 2 && dm_s_bad == 0) pass; else fail("W_DIV_SAMP the sampling state is not 2 x adc_samplediv (or adc_clkdiv) PCLK cycles");
            if (dm_nhp >= 16 && dm_hp_bad == 0) pass; else fail("W_DIV_HP a half period of the bit decisions is not adc_clkdiv PCLK cycles");
            if (dm_nc >= 16 && dm_c_bad == 0) pass; else fail("W_DIV_CLKC a comparator clock pulse is not the half period in force");
            lane_chk(0, c0, n0, "at this divider"); lane_chk(1, c1, n1, "at this divider");
        end
    endtask

    initial begin
        repeat (3) @(posedge PCLK);
        nPOR = 1'b1;
        repeat (3) @(posedge PCLK);
        PRESETn = 1'b1;
        repeat (10) @(posedge PCLK);
        apb_write(12'h228, 32'h0);                          // autonomous polling off
        apb_read(12'h120);
        if (rd == 2) pass; else fail("W_NUM adc_inst_num is not 2");

        if ($test$plusargs("basic")) begin
            $display("SEGMENT basic");
            apb_write(12'h100, 32'h000);
            cen(0, 200, 0.0, 0.40); cen(1, 60, 0.0, 1.35); trig_read;
            lane_chk(0, c0, 200, "plain"); lane_chk(1, c1, 60, "plain");
            apb_write(12'h100, 32'h001);                    // converter 0's zero
            pads(0, 0.30, 1.20); cen(1, 150, 0.0, 0.80); trig_read;
            lane_chk(0, c0, 127, "zero (bit 0)"); lane_chk(1, c1, 150, "plain");
            apb_write(12'h100, 32'h408);                    // converter 1's zero (bit 10), converter 0 lift 1x ([3:2] = 10)
            cen(0, 131, 0.0, 0.00); pads(1, 1.70, 0.90); trig_read;
            lane_chk(0, c0, 131, "lift 1x"); lane_chk(1, c1, 127, "zero (bit 10)");
            apb_write(12'h100, 32'h104);                    // both lifts 01 ([3:2] = 01, [9:8] = 01)
            cen(0, 160, 0.0, 0.30); cen(1, 110, 0.0, 0.50); trig_read;
            lane_chk(0, c0, 160, "lift 01"); lane_chk(1, c1, 110, "lift 01");
            apb_write(12'h100, 32'h609);                    // both zeros, 0 lift 1x, 1 lift 1x ([9:8] = 10)
            pads(0, 0.40, 0.00); pads(1, 0.00, 0.20); trig_read;
            lane_chk(0, c0, 127, "zero, lift 1x, vn 0 V"); lane_chk(1, c1, 127, "zero, lift 1x, vn 0.2 V");
            apb_write(12'h100, 32'h000);
        end

        if ($test$plusargs("cal")) begin
            $display("SEGMENT cal");
            apb_write(12'h100, 32'h401);                    // both zero bits
            pads(0, 1.80, 1.20); pads(1, 0.30, 1.20);
            apb_write(12'h10C, 32'h3);
            cal_trace = 1'b1;
            repeat (12) @(posedge PCLK);
            $display("CALSEQ t=%0.1f ns: trigger written (0x10C = 3)", $realtime); apb_write(12'h108, 32'h1);
            wait_fifo;                                      // the first calibration's (empty) sample
            $display("CALSEQ t=%0.1f ns: status [3:2] read idle (00), FIFO popped at %0.1f ns", t_stat_idle, t_fifo_read);
            apb_write(12'h10C, 32'h0);
            // CHARACTERISATION (w2x, not pass/fail): the trims read at once, as the wrapper's
            // and sensing_trim.h's "read with the converter idle" let firmware do
            apb_read(12'h134);
            $display("CHARACTERISATION t=%0.1f ns: 0x134 read right after status idle (%0.1f ns after it): %0d %0d (converter 0 in state %0d, trim_val %0d, trim_mask %0d)",
                     $realtime, $realtime - t_stat_idle, rd[4:0], rd[12:8], `SA.u_logic.state, `SA.u_logic.trim_val, `SA.u_logic.trim_mask);
            wait_conv_idle;                                 // the second calibration ends
            $display("CALSEQ t=%0.1f ns: both converters back in sWait (%0.1f ns after status idle)", t_sw, t_sw - t_stat_idle);
            cal_trace = 1'b0;
            apb_read(12'h134); t0 = rd[4:0]; t1 = rd[12:8];
            $display("CALSEQ t=%0.1f ns: 0x134 read: %0d %0d", $realtime, t0, t1);
            apb_read(12'h130);
            $display("CALIBRATION (from 0x10C): 0x134 trims %0d %0d (expected %0d, %0d..%0d); 0x130 %0d %0d; FIFO lanes %0d %0d",
                     t0, t1, CAL0_EXP, CAL1_LO, CAL1_HI, rd[4:0], rd[12:8], c0, c1);
            if (t0 == CAL0_EXP) pass; else fail("W_CAL0 converter 0's calibration (0x10C) does not end where the macro's own bench ends");
            if (t1 >= CAL1_LO && t1 <= CAL1_HI) pass; else fail("W_CAL1 converter 1's calibration (no offset added) does not end mid-range");
            if (rd[4:0] == (~t0 & 5'h1f) && rd[12:8] == (~t1 & 5'h1f)) pass; else fail("W_CAL0 0x130 is not the complement of 0x134");
            apb_write(12'h100, 32'h000);
            pads(0, 1.20 + 0.5 * LSB, 1.20); cen(1, 156, 0.0, 1.00); trig_read;
            lane_chk(0, c0, 128, "after the calibration"); lane_chk(1, c1, 156, "after the calibration");
        end

        if ($test$plusargs("dither")) begin
            $display("SEGMENT dither h=%0d: converter 0 at ideal code %0.3f, converter 1 %0.2f code above it, common mode %0.2f V", DH, DX0, DQ, DCM);
            apb_write(12'h100, 32'h000);
            x0 = DX0; x1 = DX0 + DQ;
            pads(0, DCM + 0.5 * (x0 - 128.0) * LSB / (1.0 + AMS_GAIN0), DCM - 0.5 * (x0 - 128.0) * LSB / (1.0 + AMS_GAIN0));
            pads(1, DCM + 0.5 * (x1 - 128.0) * LSB / (1.0 + AMS_GAIN0), DCM - 0.5 * (x1 - 128.0) * LSB / (1.0 + AMS_GAIN0));
            s0 = 0.0; s1 = 0.0; ps0 = 0.0; ps1 = 0.0; pc0 = 0; pc1 = 0; t0 = 0; t1 = 0;
            for (j = DJLO; j <= DJHI; j = j + 1) begin
                k = 16 + j;
                apb_write(12'h138, ((31 - k) << 8) | (31 - k));
                apb_write(12'h13C, (k << 8) | k);
                apb_write(12'h140, 32'h3);
                apb_read(12'h134);
                if (rd[4:0] == k && rd[12:8] == k) pass; else fail("W_DOVR 0x134 does not read back the override");
                trig_read;
                pc0 = $rtoi($floor(x0 + law_shift(k) / LSB)); pc1 = $rtoi($floor(x1 + law_shift(k) / LSB));
                $display("DITHER k %0d (trima %0d trimb %0d): codes %0d %0d, the law predicts %0d %0d (shift %0.2f mV = %0.3f code)",
                         k, 31 - k, k, c0, c1, pc0, pc1, law_shift(k) * 1000.0, law_shift(k) / LSB);
                if (c0 != pc0) t0 = t0 + 1;
                if (c1 != pc1) t1 = t1 + 1;
                s0 = s0 + c0; s1 = s1 + c1; ps0 = ps0 + pc0; ps1 = ps1 + pc1;
            end
            apb_write(12'h140, 32'h0);
            $display("DITHER conversions off the law's code: converter 0 %0d, converter 1 %0d of %0d (steps %0d..%0d)", t0, t1, DJHI - DJLO + 1, DJLO, DJHI);
            if (t0 <= 1) pass; else fail("W_DSTEP converter 0: more than one dithered code is not the law's for its trim code");
            if (t1 <= 1) pass; else fail("W_DSTEP converter 1: more than one dithered code is not the law's for its trim code");
            if (DJLO == -DH && DJHI == DH) begin
            m0 = s0 / (2 * DH + 1); m1 = s1 / (2 * DH + 1); pm0 = ps0 / (2 * DH + 1); pm1 = ps1 / (2 * DH + 1);
            $display("DITHER means: converter 0 %0.3f (law %0.3f, input %0.3f), converter 1 %0.3f (law %0.3f, input %0.3f); difference %0.3f (law %0.3f, inputs %0.3f)",
                     m0, pm0, x0, m1, pm1, x1, m1 - m0, pm1 - pm0, x1 - x0);
            if (m0 - pm0 <= DMEAN_TOL && pm0 - m0 <= DMEAN_TOL) pass; else fail("W_DMEAN converter 0's dithered mean is not the law's");
            if (m1 - pm1 <= DMEAN_TOL && pm1 - m1 <= DMEAN_TOL) pass; else fail("W_DMEAN converter 1's dithered mean is not the law's");
            if ((m1 - m0) - (pm1 - pm0) <= DMEAN_TOL && (pm1 - pm0) - (m1 - m0) <= DMEAN_TOL) pass;
            else fail("W_DDIFF the two dithered means do not differ by the law's difference");
            end else $display("DITHER part %0d..%0d of -%0d..%0d: the means are judged by ams_next_dither.py over the parts", DJLO, DJHI, DH, DH);
        end

        if ($test$plusargs("div_slow")) begin
            $display("SEGMENT div_slow");
            apb_write(12'h100, 32'h000);
            div_setting(16, 0, 180, 0.55, 70, 1.30);
            div_setting(32, 32, 100, 1.10, 210, 0.35);
        end
        if ($test$plusargs("div_odd")) begin
            $display("SEGMENT div_odd");
            apb_write(12'h100, 32'h000);
            div_setting(5, 9, 140, 0.90, 115, 1.00);
            div_setting(4, 8, 200, 0.40, 60, 1.35);
        end
        if ($test$plusargs("div_mid")) begin
            $display("SEGMENT div_mid: CHARACTERISATION (not pass/fail): adc_clkdiv 16 -> 4 written during a conversion");
            apb_write(12'h100, 32'h000);
            apb_write(12'h110, 16); apb_write(12'h114, 0);
            cen(0, 160, 0.0, 0.70); cen(1, 90, 0.0, 1.20);
            dm_reset; dm_verbose = 1'b1;
            repeat (12) @(posedge PCLK);
            apb_write(12'h108, 32'h1);
            // after the bit-4 decision of the first conversion: adc_clkdiv = 4
            wait (`SA.u_logic.state == 3 && `SA.u_logic.mask == 8'b00001000);
            $display("CHARACTERISATION t=%0t: writing adc_clkdiv = 4 during the conversion (bit 3 trial, half period now %0.0f ns)", $time, dm_cd * TCLK);
            apb_write(12'h110, 4);
            wait_read;
            dm_verbose = 1'b0;
            $display("CHARACTERISATION adc_clkdiv 16 -> 4 mid-conversion: shortest ADC-clock half period anywhere %0.1f ns; bit-decision half periods %0d x %0.1f..%0.1f ns; sampling %0d x %0.0f..%0.0f ns; comparator clock pulses %0d x %0.1f..%0.1f ns (%0d not the half period in force at their rise); codes %0d %0d (ideal %0d %0d; the second conversion of the trigger runs at 4 throughout)",
                     dm_all_min, dm_nhp, dm_hp_min, dm_hp_max, dm_ns, dm_s_min, dm_s_max, dm_nc, dm_c_min, dm_c_max, dm_c_bad, c0, c1, 160, 90);
            apb_write(12'h110, 4); apb_write(12'h114, 8);
        end

        if (uut.u_adc.u2.amsmon_fail == 0) pass; else fail("AMSMON conversions outside the ideal code +/- AMS_TOL_LSB");
        if (uut.u_adc.u2.amsmon_n > 0) pass; else fail("COUNT no conversion checked");
        if (uut.u_adc.u2.edge_bad == 0 && uut.u_adc.u2.dec_n > 0) pass; else fail("EDGE a control pin or a decision off its sar_clk edge");
        $display("=== AMS_NEXT_WRAPPER: %0d PASSED, %0d FAILED (AMSMON %0d checked, %0d failed, %0d cal; EDGE %0d bad of %0d edges; VREF dip max %0.3f mV) ===",
                 np, nf, uut.u_adc.u2.amsmon_n, uut.u_adc.u2.amsmon_fail, uut.u_adc.u2.amsmon_cal,
                 uut.u_adc.u2.edge_bad, uut.u_adc.u2.edge_n, uut.u_adc.u2.vref_dip_max);
        $finish;
    end
endmodule
