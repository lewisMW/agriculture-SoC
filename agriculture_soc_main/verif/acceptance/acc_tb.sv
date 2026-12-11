`timescale 1ns/1ps
// =============================================================================
// acc_tb.sv - black-box acceptance bench for the sensing peripheral
// (adc_apb_wrapper_rev2 and everything under it).
//
// The bench sees the peripheral only from outside:
//   - the APB slave port (registers, wait states, errors),
//   - the IRQ output and the RTC_PRESCALE output,
//   - PCLK, CLK1HZ, PRESETn and nPOR (the 1 Hz tick is divided from PCLK by
//     RTC_PRESCALE here, exactly as the chip does it),
//   - the pins of the ADC's analog macro (instance 0, sar_macro: sample, clk,
//     trima, trimb), and the input voltage of the macro's behavioural model.
//     The macro's trim sense is the core's: raising its trima lowers the
//     threshold on vp - vn (sar_adc crosses the trims at the macro).
// It never looks at a signal of the state machine, the RTC control, the FIFO
// or the wrapper, so it stays valid when any of them is replaced. The one
// hierarchical name it uses is the ADC instance (ACC_ADC, default dut.u_adc),
// which the physical flow and sar_adc.sdc fix: the FIX-2 test forces that
// instance's `valid` output to make a dead ADC, the FSM-STALE-2 test holds its
// `en` input low for a while to make a slow one.
//
// One test per run: +test=<name> (see the case statement at the bottom).
// Every run starts with a power-on reset. Output:
//   FAIL [<time>] <test>: <check>: expected <e>, actual <a>
//   === ACC <test>: <n> PASSED, <m> FAILED ===
// =============================================================================
`ifndef ACC_ADC
  `define ACC_ADC dut.u_adc
`endif
`define ACC_AFE `ACC_ADC.u_afe
// ACC_REF2026 (acceptance.sh --config ref2026): the wrapper under test is the 2026 reference
// file, which has neither the two status flags (bits 8:7) nor the system reset of rtc_prescale;
// the three checks that expect them expect the reference behaviour there (FIX_LOGIC = 0).

module acc_tb #(
    parameter int AW = 16,     // PADDR width: 16 as in the nanosoc chip, 12 in the open SoC
    parameter int NADC = 1     // converters (NUM_ADC_INSTANCES): acceptance.sh --nadc
);
    // ---------------------------------------------------------------- map
    localparam logic [15:0]
        A_STATUS = 16'h004, A_MEAS_HI = 16'h008, A_MEAS_LO = 16'h00C,
        A_PLL    = 16'h100, A_AMUX    = 16'h104, A_TRIG    = 16'h108, A_CAL    = 16'h10C,
        A_CLKDIV = 16'h110, A_SDIV    = 16'h114, A_IRQEN   = 16'h118,
        A_INSTEN = 16'h11C, A_INSTNUM = 16'h120, A_INSTRST = 16'h124,   // ADC instances
        A_RTCDR  = 16'h200, A_RTCMR   = 16'h204, A_RTCLR   = 16'h208, A_RTCCR  = 16'h20C,
        A_RTCIMSC= 16'h210, A_RTCRIS  = 16'h214, A_RTCMIS  = 16'h218, A_RTCICR = 16'h21C,
        A_FCLR   = 16'h220, A_ALARM   = 16'h224, A_RTCCTRL = 16'h228, A_PRESC  = 16'h22C;

    // reset values (adc_apb_wrapper_rev2 parameters as the chip uses them)
    localparam logic [31:0] R_ALARM = 32'd5, R_PRESC = 32'd5_000_000;
    localparam logic [31:0] R_CLKDIV = 32'd4, R_SDIV = 32'd8;
    localparam int unsigned CONV_TIMEOUT = 4 * 42 * 2 * 255;   // 85680 PCLK (#145 TMO-DIV)

    // ------------------------------------------------------------------ DUT
    logic          PCLK = 1'b0, PRESETn = 1'b0, nPOR = 1'b0;
    logic          PSEL = 1'b0, PENABLE = 1'b0, PWRITE = 1'b0;
    logic [AW-1:0] PADDR = '0;
    logic [31:0]   PWDATA = '0;
    logic [3:0]    PSTRB = 4'h0;
    wire  [31:0]   PRDATA;
    wire           PREADY, PSLVERR, IRQ;
    wire  [31:0]   RTC_PRESCALE;
    logic          CLK1HZ;

    adc_apb_wrapper_rev2 #(.ADDR_WIDTH(AW), .DATA_WIDTH(32), .NUM_ADC_INSTANCES(NADC)) dut (
        .PCLK(PCLK), .CLK1HZ(CLK1HZ), .RTC_PRESCALE(RTC_PRESCALE),
        .PRESETn(PRESETn), .nPOR(nPOR),
        .PSEL(PSEL), .PADDR(PADDR), .PENABLE(PENABLE), .PWRITE(PWRITE),
        .PWDATA(PWDATA), .PRDATA(PRDATA), .PREADY(PREADY), .PSLVERR(PSLVERR),
        .APBACTIVE(1'b1), .PPROT(3'b000), .PSTRB(PSTRB),
        .IRQ(IRQ), .ADC_VINP(1'b0), .ADC_VINN(1'b0));

    always #5 PCLK = ~PCLK;                 // 100 MHz; one cycle = 10 ns

    // The 1 Hz tick, divided from PCLK as in the chip (accelerator_subsystem):
    // half period RTC_PRESCALE cycles, reset by nPOR only.
    logic [31:0] c1_ctr;
    logic        c1_reg;
    always @(posedge PCLK or negedge nPOR) begin
        if (!nPOR) begin
            c1_ctr <= 32'd0; c1_reg <= 1'b0;
        end else if ({1'b0, c1_ctr} + 33'd1 >= {1'b0, RTC_PRESCALE}) begin
            c1_ctr <= 32'd0; c1_reg <= ~c1_reg;
        end else
            c1_ctr <= c1_ctr + 32'd1;
    end
    assign CLK1HZ = c1_reg;

    // Fast tick for the tests: P cycles per half period, one "second" = 2P cycles
    localparam int unsigned P = 500;
    localparam int unsigned SEC = 2 * P;

    // ------------------------------------------------------------ bookkeeping
    string       tname = "none";
    bit          verbose = 0;
`ifdef ACC_REF2026
    localparam bit FIX_LOGIC = 1'b0;     // the 2026 reference wrapper (see the top of the file)
`else
    localparam bit FIX_LOGIC = 1'b1;
`endif
    int unsigned n_pass = 0, n_fail = 0;
    longint unsigned cycle = 0;
    always @(posedge PCLK) cycle <= cycle + 1;
    int unsigned n_ticks = 0;            // rising edges of the 1 Hz tick
    longint unsigned t_tick = 0;         // cycle of the last one
    always @(posedge CLK1HZ) begin n_ticks++; t_tick = cycle; end
    always @(posedge CLK1HZ) if (verbose) $display("TRACE tick at cycle %0d", cycle);
    always @(posedge PCLK) if (verbose && `ACC_AFE.sample === 1'b1 && s_q !== 1'b1) $display("TRACE conversion start at cycle %0d", cycle);

    function automatic void chk(input bit ok, input string what, input string exp_s, input string act_s);
        if (ok) n_pass++;
        else begin
            n_fail++;
            $display("FAIL [%0t] %s: %s: expected %s, actual %s", $time, tname, what, exp_s, act_s);
        end
    endfunction
    function automatic void chk_eq(input string what, input logic [31:0] exp_v, input logic [31:0] act_v);
        chk(act_v === exp_v, what, $sformatf("0x%08h", exp_v), $sformatf("0x%08h", act_v));
    endfunction
    function automatic void chk_near(input string what, input int exp_v, input int act_v, input int tol);
        chk((act_v >= exp_v - tol) && (act_v <= exp_v + tol), what,
            $sformatf("%0d (+/-%0d)", exp_v, tol), $sformatf("%0d", act_v));
    endfunction
    function automatic void chk_range(input string what, input longint lo, input longint hi, input longint act_v);
        chk((act_v >= lo) && (act_v <= hi), what, $sformatf("%0d..%0d", lo, hi), $sformatf("%0d", act_v));
    endfunction

    task automatic cyc(input int unsigned n);
        repeat (n) @(posedge PCLK);
        #1;
    endtask

    // ------------------------------------------------------------ APB master
    // Protocol-correct: SETUP, then ACCESS held until PREADY is seen high
    // (sampled in the low half of the clock, before the completing edge).
    int unsigned last_waits = 0, max_rtc_waits = 0, n_slverr = 0, n_wrap_waits = 0;
    bit          last_err = 0;
    task automatic apb(input bit wr, input logic [15:0] a, input logic [31:0] wd,
                       input logic [3:0] strb, output logic [31:0] rdat);
        @(posedge PCLK); #1;
        PSEL = 1'b1; PENABLE = 1'b0; PWRITE = wr; PADDR = a[AW-1:0];
        PWDATA = wr ? wd : 32'h0; PSTRB = wr ? strb : 4'h0;
        @(posedge PCLK); #1;
        PENABLE = 1'b1;
        last_waits = 0;
        forever begin
            @(negedge PCLK);
            if (PREADY === 1'b1) break;
            last_waits++;
            if (last_waits > 2000) begin
                chk(0, $sformatf("APB transfer to 0x%03h completes", a), "PREADY within 2000 cycles", "no PREADY");
                break;
            end
        end
        rdat = PRDATA; last_err = (PSLVERR === 1'b1);
        if (verbose) $display("TRACE %s 0x%03h data 0x%08h strb %h waits %0d at cycle %0d", wr ? "WR" : "RD", a, wr ? wd : PRDATA, strb, last_waits, cycle);
        if (last_err) n_slverr++;
        if (a[11:5] == 7'h10 && a[15:12] == 4'h0) begin
            if (last_waits > max_rtc_waits) max_rtc_waits = last_waits;
        end else if (last_waits != 0) n_wrap_waits++;
        @(posedge PCLK); #1;
        PSEL = 1'b0; PENABLE = 1'b0; PWRITE = 1'b0; PSTRB = 4'h0;
    endtask
    task automatic wr(input logic [15:0] a, input logic [31:0] d, input logic [3:0] strb = 4'hF);
        logic [31:0] dummy;
        apb(1'b1, a, d, strb, dummy);
    endtask
    // Several converters (NADC > 1, acceptance.sh --nadc): the tests drive converter 0 and
    // read lane 0 of a sample word; the other converters convert a fixed input of their own
    // (code 40 + 50 i, set below), and every sample word read is checked for it here: lane i
    // must hold converter i's code. The test then sees lane 0 alone, so each check means what
    // it means with one converter. (An empty FIFO reads 0: nothing to check.)
    localparam logic [31:0] IMASK = (32'h1 << NADC) - 32'h1;   // one bit per converter
    logic [31:0] meas_word = 32'h0;
    int unsigned n_lane_words = 0, n_lane_bad = 0;
    function automatic int oth_code(input int i); return 40 + 50 * i; endfunction
    task automatic rd(input logic [15:0] a, output logic [31:0] d);
        apb(1'b0, a, 32'h0, 4'h0, d);
        if (NADC > 1 && a == A_MEAS_LO) begin
            meas_word = d;
            if (d !== 32'h0) begin
                n_lane_words++;
                for (int i = 1; i < NADC; i++) begin
                    int l = int'(d[8*i +: 8]);
                    if (l < oth_code(i) - 1 || l > oth_code(i) + 1) begin
                        n_lane_bad++;
                        if (n_lane_bad <= 3)
                            $display("NOTE %s: sample word 0x%08h: lane %0d holds %0d, converter %0d's input is code %0d", tname, d, i, l, i, oth_code(i));
                    end
                end
            end
            d = {24'h0, d[7:0]};
        end
    endtask

    // read and check
    task automatic rd_chk(input string what, input logic [15:0] a, input logic [31:0] exp_v);
        logic [31:0] d;
        rd(a, d);
        chk_eq($sformatf("%s (read 0x%03h)", what, a), exp_v, d);
        chk(!last_err, $sformatf("%s: no PSLVERR", what), "PSLVERR 0", "PSLVERR 1");
    endtask

    // -------------------------------------------------- the ADC macro's pins
    // Conversions and comparator decisions, counted at the macro's pins.
    int unsigned n_conv = 0, n_cmp = 0, n_cmp_sampling = 0;
    longint unsigned t_sample_rise = 0, t_sample_fall = 0, t_last_cmp = 0;
    int unsigned last_sample_len = 0, last_cmp_period = 0;
    logic s_q = 1'b0;
    always @(posedge PCLK) begin
        if (`ACC_AFE.sample === 1'b1 && s_q !== 1'b1) t_sample_rise = cycle;
        if (`ACC_AFE.sample === 1'b0 && s_q === 1'b1) begin
            t_sample_fall = cycle; n_conv++;
            last_sample_len = int'(cycle - t_sample_rise);
        end
        s_q = `ACC_AFE.sample;
    end
    longint unsigned t_lsample_rise = 0; logic ls_q = 1'b0;   // the logic's own sample (sarlogic), for FSM-STALE-2's reach check
    always @(posedge PCLK) begin if (`ACC_ADC.inst_sample[0] === 1'b1 && ls_q !== 1'b1) t_lsample_rise = cycle; ls_q = `ACC_ADC.inst_sample[0]; end
    always @(posedge `ACC_AFE.clk) begin
        n_cmp++;
        if (`ACC_AFE.sample === 1'b1) n_cmp_sampling++;
        // period between two decisions of the same conversion (switch open)
        else if (t_last_cmp > t_sample_fall) last_cmp_period = int'(cycle - t_last_cmp);
        t_last_cmp = cycle;
    end

    // Analog input of the macro's behavioural model: a DC difference that
    // converts to code c with the trims now on the macro's pins (mid-code).
    // The macro's decision: vp side wins when vp - vn + vos + vt(trima) - vt(trimb)
    // > 0 at its pins (the core's trim sense), vt the model's trim law (the
    // core's, ceil(code/2) units, by default; or linear).
    real vref_now;
    function automatic real acc_vt(input int c);
        return (`ACC_AFE.trim_law == 1) ? ((c + 1) / 2) * `ACC_AFE.vtrim_unit : c * `ACC_AFE.vtrim_lsb;
    endfunction
    // the other converters' fixed inputs (NADC > 1): dc, the centre of code 40 + 50 i; their
    // trims stay at the reset value (balanced). The odd instances are sar_macro_hv: the model
    // is its u_core.
    function automatic real code_v(input int c); return (real'(c) + 0.5 - 128.0) * 1.8 / 128.0; endfunction
    generate
        if (NADC > 1) begin : g_oth1
            initial begin #1; `ACC_ADC.\g_adc[1] .u_afe.u_core.mode = 2; `ACC_ADC.\g_adc[1] .u_afe.u_core.vdc = code_v(oth_code(1)); end
        end
        if (NADC > 2) begin : g_oth2
            initial begin #1; `ACC_ADC.\g_adc[2] .u_afe.mode = 2; `ACC_ADC.\g_adc[2] .u_afe.vdc = code_v(oth_code(2)); end
        end
        if (NADC > 3) begin : g_oth3
            initial begin #1; `ACC_ADC.\g_adc[3] .u_afe.u_core.mode = 2; `ACC_ADC.\g_adc[3] .u_afe.u_core.vdc = code_v(oth_code(3)); end
        end
    endgenerate
    task automatic set_code(input int c);
        real vd;
        vref_now = `ACC_AFE.vref_v;
        vd = (real'(c) + 0.5 - 128.0) * vref_now / 128.0
             - (acc_vt(`ACC_AFE.trima) - acc_vt(`ACC_AFE.trimb));
        `ACC_AFE.mode = 2;
        `ACC_AFE.vdc  = vd;
    endtask

    // ------------------------------------------------------------ IRQ watch
    int unsigned n_irq_rise = 0, cmp_s_at_irq = 0;
    longint unsigned t_irq_rise = 0, t_irq_fall = 0;
    logic irq_q = 1'b0;
    always @(posedge PCLK) begin
        if (IRQ === 1'b1 && irq_q !== 1'b1) begin n_irq_rise++; t_irq_rise = cycle; cmp_s_at_irq = n_cmp_sampling; end
        if (IRQ !== 1'b1 && irq_q === 1'b1) t_irq_fall = cycle;
        irq_q = IRQ;
    end

    // ------------------------------------------------------------ resets
    task automatic power_on();
        PSEL = 0; PENABLE = 0;
        nPOR = 1'b0; PRESETn = 1'b0;
        cyc(10);
        nPOR = 1'b1;
        cyc(2);
        PRESETn = 1'b1;
        cyc(3);
    endtask
    task automatic sys_reset(input int unsigned len = 10);   // PRESETn only
        @(posedge PCLK); #2;
        PRESETn = 1'b0; cyc(len); PRESETn = 1'b1; cyc(1);
    endtask
    task automatic por_only(input int unsigned len = 10);    // nPOR only
        @(posedge PCLK); #2;
        nPOR = 1'b0; cyc(len); nPOR = 1'b1; cyc(1);
    endtask
    task automatic fast_tick();
        wr(A_PRESC, P);
    endtask

    // ------------------------------------------------------------ helpers
    // offsets with no register (inside and around the map); 0x128 and 0x12C are the first
    // after the ADC instance registers (0x11C-0x124)
    logic [15:0] unm_a [9] = '{16'h000, 16'h010, 16'h0FC, 16'h128, 16'h12C, 16'h1FC, 16'h230, 16'h3FC, 16'hFFC};
    int unsigned npor2_dly [8] = '{0, 3, 50, 400, 900, 1500, 2100, 2600};
    // FIFO state from STATUS[1:0]: 0 empty, 1 holds samples, 2 full
    task automatic fifo_state(output logic [1:0] s);
        logic [31:0] d; rd(A_STATUS, d); s = d[1:0];
    endtask
    // pop every sample (at most 20), return how many
    task automatic drain(output int n, output logic [7:0] first_v, output logic [7:0] last_v);
        logic [31:0] st, d;
        n = 0; first_v = 8'h00; last_v = 8'h00;
        rd(A_STATUS, st);
        while (st[1:0] != 2'b00 && n < 20) begin
            rd(A_MEAS_LO, d);
            if (n == 0) first_v = d[7:0];
            last_v = d[7:0];
            n++;
            cyc(1);
            rd(A_STATUS, st);
        end
    endtask
    task automatic drain_quiet();
        int n; logic [7:0] a, b; drain(n, a, b);
    endtask
    // wait until STATUS shows a sample (or a timeout); returns the cycles waited
    task automatic wait_sample(input int unsigned max_cyc, output int unsigned waited, output bit got);
        logic [31:0] st;
        longint unsigned t0 = cycle;
        got = 0;
        while (cycle - t0 < max_cyc) begin
            rd(A_STATUS, st);
            if (st[1:0] != 2'b00) begin got = 1; break; end
        end
        waited = int'(cycle - t0);
    endtask
    // wait until the ADC macro has been quiet (no comparator clock, sampling
    // switch open) for 1200 cycles (longer than a comparator clock period at
    // the slowest divider)
    task automatic wait_adc_idle(input int unsigned max_cyc = 400000);
        longint unsigned t0 = cycle;
        int unsigned last = n_cmp;
        longint unsigned tq = cycle;
        while (cycle - t0 < max_cyc) begin
            cyc(1);
            if (n_cmp != last || `ACC_AFE.sample === 1'b1) begin last = n_cmp; tq = cycle; end
            if (cycle - tq >= 1200) break;
        end
    endtask
    // one manual conversion with input code c; returns the value read back
    task automatic manual_sample(input int c, output logic [31:0] v, output bit got);
        int unsigned w;
        set_code(c);
        wr(A_TRIG, 32'h1);
        wait_sample(3000, w, got);
        rd(A_MEAS_LO, v);
    endtask
    // wait for the next rising edge of CLK1HZ, then n cycles
    task automatic after_tick(input int unsigned n);
        @(posedge CLK1HZ);
        cyc(n);
    endtask
    // RTCDR now (200 cycles after a tick) and n seconds later
    task automatic time_step(input int unsigned n, output logic [31:0] a, output logic [31:0] b);
        after_tick(200);
        rd(A_RTCDR, a);
        cyc(n * SEC);
        rd(A_RTCDR, b);
    endtask

    // =====================================================================
    // Tests
    // =====================================================================

    // ---- reset values of every register, unmapped offsets, the pins ------
    task automatic t_regmap_reset();
        logic [31:0] d;
        chk_eq("RTC_PRESCALE pin after power-on", R_PRESC, RTC_PRESCALE);
        chk_eq("IRQ after power-on", 32'h0, {31'h0, IRQ});
        rd_chk("STATUS reset value",        A_STATUS,  32'h0);
        rd_chk("MEASUREMENT_HI reset value", A_MEAS_HI, 32'h0);
        rd_chk("MEASUREMENT_LO with an empty FIFO", A_MEAS_LO, 32'h0);
        rd_chk("PLL_CONTROL reset value",   A_PLL,     32'h0);
        rd_chk("AMUX reset value",          A_AMUX,    32'h0);
        rd_chk("ADC_TRIGGER reads 0",       A_TRIG,    32'h0);
        rd_chk("ADC_CAL reset value",       A_CAL,     32'h0);
        rd_chk("ADC_CLKDIV reset value",    A_CLKDIV,  R_CLKDIV);
        rd_chk("ADC_SAMPLEDIV reset value", A_SDIV,    R_SDIV);
        rd_chk("IRQ_ENABLE reset value",    A_IRQEN,   32'h0);
        rd_chk((NADC == 1) ? "ADC_INST_EN reset value (the one ADC instance enabled)" : "ADC_INST_EN reset value (every ADC instance enabled)", A_INSTEN, IMASK);
        rd_chk($sformatf("ADC_INST_NUM reads the number of ADC instances (%0d)", NADC), A_INSTNUM, NADC);
        rd_chk("ADC_INST_RST reset value",  A_INSTRST, 32'h0);
        rd_chk("FIFO_CLEAR reads 0",        A_FCLR,    32'h0);
        rd_chk("RTC_ALARM_OFF reset value", A_ALARM,   R_ALARM);
        rd_chk("RTC_CTRL reset value",      A_RTCCTRL, 32'h1);
        rd_chk("RTC_PRESCALE reset value",  A_PRESC,   R_PRESC);
        // unmapped offsets inside and around the map
        for (int i = 0; i < 9; i++) begin
            logic [15:0] a;
            a = unm_a[i];
            rd_chk($sformatf("unmapped offset 0x%03h reads 0", a), a, 32'h0);
            chk(last_waits == 0, $sformatf("unmapped 0x%03h: no wait state", a), "0", $sformatf("%0d", last_waits));
        end
        // wrapper registers never stall
        rd(A_STATUS, d);
        chk(last_waits == 0, "STATUS read: no wait state", "0", $sformatf("%0d", last_waits));
        // the RTC counter is started by the peripheral itself once the RTC
        // reset has released (two ticks): RTCCR reads 1
        fast_tick();
        cyc(3 * SEC);
        rd_chk("RTCCR reads 1 after power-on (counter started by the peripheral)", A_RTCCR, 32'h1);
        chk(n_slverr == 0, "no PSLVERR on any access", "0", $sformatf("%0d", n_slverr));
    endtask

    // ---- read/write behaviour of every wrapper register -------------------
    task automatic rw_one(input string nm, input logic [15:0] a, input logic [31:0] mask);
        logic [31:0] pats [3];
        pats[0] = 32'hFFFF_FFFF; pats[1] = 32'hA5C3_5A3C; pats[2] = 32'h0000_0000;
        foreach (pats[i]) begin
            wr(a, pats[i]);
            rd_chk($sformatf("%s holds 0x%08h & mask 0x%08h", nm, pats[i], mask), a, pats[i] & mask);
        end
    endtask
    task automatic t_regmap_rw();
        logic [31:0] d, st0;
        fast_tick();
        wr(A_RTCCTRL, 32'h0);          // no autonomous samples during this test
        rw_one("PLL_CONTROL",   A_PLL,    32'hFFFF_FFFF);
        rw_one("AMUX",          A_AMUX,   32'hFFFF_FFFF);
        rw_one("ADC_CAL",       A_CAL,    IMASK);
        rw_one("ADC_CLKDIV",    A_CLKDIV, 32'h0000_00FF);
        rw_one("ADC_SAMPLEDIV", A_SDIV,   32'h0000_00FF);
        rw_one("IRQ_ENABLE",    A_IRQEN,  32'h0000_0003);
        wr(A_IRQEN, 32'h0);
        rw_one("RTC_ALARM_OFF", A_ALARM,  32'hFFFF_FFFF);
        wr(A_ALARM, 32'd5);
        rw_one("RTC_CTRL",      A_RTCCTRL,32'h0000_0001);
        wr(A_RTCCTRL, 32'h0);
        // RTC_PRESCALE: 32 bits, and the pin follows it
        wr(A_PRESC, 32'h1234_5678);
        rd_chk("RTC_PRESCALE holds 0x12345678", A_PRESC, 32'h1234_5678);
        chk_eq("RTC_PRESCALE pin follows the register", 32'h1234_5678, RTC_PRESCALE);
        wr(A_PRESC, P);
        chk_eq("RTC_PRESCALE pin follows the register", P, RTC_PRESCALE);
        wr(A_CLKDIV, R_CLKDIV); wr(A_SDIV, R_SDIV);
        // read-only registers ignore writes
        rd(A_STATUS, st0);
        wr(A_STATUS, 32'hFFFF_FFFF);
        rd_chk("STATUS ignores a write", A_STATUS, st0);
        wr(A_MEAS_HI, 32'hFFFF_FFFF);
        rd_chk("MEASUREMENT_HI ignores a write", A_MEAS_HI, 32'h0);
        wr(A_MEAS_LO, 32'hFFFF_FFFF);
        rd_chk("MEASUREMENT_LO ignores a write (FIFO still empty)", A_MEAS_LO, 32'h0);
        // (bit 7: the read of the empty FIFO just made, the one status flag a read of 0x00C sets;
        //  the 2026 reference wrapper has no such bit)
        rd_chk("STATUS still empty after writes to read-only registers", A_STATUS, FIX_LOGIC ? 32'h0000_0080 : 32'h0);
        // write-only registers read 0
        wr(A_FCLR, 32'hFFFF_FFFF);
        rd_chk("FIFO_CLEAR reads 0 after a write", A_FCLR, 32'h0);
        // writes to unmapped offsets change nothing
        wr(A_PLL, 32'h0000_00A5); wr(A_AMUX, 32'h0000_0002); wr(A_ALARM, 32'd7);
        for (int i = 0; i < 9; i++) begin
            logic [15:0] a;
            a = unm_a[i];
            wr(a, 32'hFFFF_FFFF);
            chk(!last_err && last_waits == 0, $sformatf("write to unmapped 0x%03h completes without error or wait", a),
                "PSLVERR 0, 0 waits", $sformatf("PSLVERR %0d, %0d waits", last_err, last_waits));
            rd_chk($sformatf("unmapped 0x%03h still reads 0 after a write", a), a, 32'h0);
        end
        rd_chk("PLL unchanged by unmapped writes",  A_PLL,  32'h0000_00A5);
        rd_chk("AMUX unchanged by unmapped writes", A_AMUX, 32'h0000_0002);
        rd_chk("ALARM unchanged by unmapped writes", A_ALARM, 32'd7);
        rd_chk("CAL unchanged by unmapped writes",  A_CAL,  32'h0);
        rd_chk("CLKDIV unchanged by unmapped writes", A_CLKDIV, R_CLKDIV);
        rd_chk("IRQ_ENABLE unchanged by unmapped writes", A_IRQEN, 32'h0);
        rd_chk("ADC_INST_EN unchanged by unmapped writes", A_INSTEN, IMASK);
        rd_chk("ADC_INST_RST unchanged by unmapped writes", A_INSTRST, 32'h0);
        rd_chk("RTC_CTRL unchanged by unmapped writes", A_RTCCTRL, 32'h0);
        rd_chk("RTC_PRESCALE unchanged by unmapped writes", A_PRESC, P);
        chk(n_slverr == 0, "no PSLVERR on any access", "0", $sformatf("%0d", n_slverr));
    endtask

    // ---- byte strobes (F6, and #146 CLK-STRB) -----------------------------
    task automatic t_strobes();
        logic [31:0] d;
        fast_tick();
        wr(A_RTCCTRL, 32'h0);
        // multi-byte registers: only the strobed lanes change
        for (int i = 0; i < 4; i++) begin
            logic [15:0] a;
            a = (i == 0) ? A_PLL : (i == 1) ? A_AMUX : (i == 2) ? A_ALARM : A_PRESC;
            wr(a, 32'h1122_3344);
            wr(a, 32'hAABB_CCDD, 4'b0010);
            rd_chk($sformatf("0x%03h: a lane-1 store changes lane 1 only", a), a, 32'h1122_CC44);
            wr(a, 32'hAABB_CCDD, 4'b1100);
            rd_chk($sformatf("0x%03h: a halfword store to the top changes lanes 2-3 only", a), a, 32'hAABB_CC44);
            wr(a, 32'h5566_7788, 4'b0000);
            rd_chk($sformatf("0x%03h: a store with no strobe changes nothing", a), a, 32'hAABB_CC44);
        end
        wr(A_PRESC, P);
        wr(A_ALARM, 32'd5);
        // byte-0 registers: act only when lane 0 is strobed
        wr(A_CAL, 32'h0);
        wr(A_CAL, 32'h0101_0101, 4'b1110);
        rd_chk("ADC_CAL: store without lane 0 ignored", A_CAL, 32'h0);
        wr(A_CAL, 32'h0000_0001, 4'b0001);
        rd_chk("ADC_CAL: byte store to lane 0 sets it", A_CAL, 32'h1);
        wr(A_CAL, 32'h0);
        wr(A_RTCCTRL, 32'h0101_0101, 4'b1110);
        rd_chk("RTC_CTRL: store without lane 0 ignored", A_RTCCTRL, 32'h0);
        // #146 CLK-STRB: ADC_CLKDIV, ADC_SAMPLEDIV, IRQ_ENABLE took another lane's data
        wr(A_CLKDIV, 32'h0000_5500, 4'b0010);
        rd_chk("#146 CLK-STRB: ADC_CLKDIV unchanged by a lane-1 store", A_CLKDIV, R_CLKDIV);
        wr(A_CLKDIV, 32'h0909_0909, 4'b1100);
        rd_chk("#146 CLK-STRB: ADC_CLKDIV unchanged by a lane 2-3 store", A_CLKDIV, R_CLKDIV);
        wr(A_CLKDIV, 32'hFFFF_FF06, 4'b0001);
        rd_chk("ADC_CLKDIV: lane-0 store writes [7:0]", A_CLKDIV, 32'h6);
        wr(A_CLKDIV, R_CLKDIV);
        wr(A_SDIV, 32'h0000_3300, 4'b0010);
        rd_chk("#146 CLK-STRB: ADC_SAMPLEDIV unchanged by a lane-1 store", A_SDIV, R_SDIV);
        wr(A_IRQEN, 32'h0303_0300, 4'b1110);
        rd_chk("#146 CLK-STRB: IRQ_ENABLE unchanged by a store without lane 0", A_IRQEN, 32'h0);
        wr(A_PRESC, 32'h0000_0000, 4'b1000);
        rd_chk("#146 CLK-STRB: RTC_PRESCALE lane-3 store changes lane 3 only", A_PRESC, P);
        // ADC_TRIGGER: only with lane 0
        set_code(100);
        wr(A_TRIG, 32'h0101_0101, 4'b1110);
        cyc(2000);
        rd(A_STATUS, d);
        chk_eq("ADC_TRIGGER without lane 0: no sample (STATUS[1:0])", 32'h0, {30'h0, d[1:0]});
        // FIFO_CLEAR acts on any strobed lane, not with none
        begin
            logic [31:0] v; bit got;
            manual_sample(100, v, got);           // pops it again
            wr(A_TRIG, 32'h1); cyc(2000);
            rd(A_STATUS, d);
            chk_eq("one sample in the FIFO before the clear", 32'h1, {30'h0, d[1:0]});
            wr(A_FCLR, 32'h0, 4'b0000);
            cyc(3);
            rd(A_STATUS, d);
            chk_eq("FIFO_CLEAR with no strobe does nothing", 32'h1, {30'h0, d[1:0]});
            wr(A_FCLR, 32'h0, 4'b0100);
            cyc(3);
            rd(A_STATUS, d);
            chk_eq("FIFO_CLEAR with lane 2 only clears", 32'h0, {30'h0, d[1:0]});
        end
        // sub-word RTC writes are dropped (and complete without error)
        begin
            logic [31:0] t0, t1;
            wr(A_RTCLR, 32'd5000, 4'b0011);
            chk(!last_err && last_waits <= 13, "sub-word RTC write completes without error",
                "PSLVERR 0", $sformatf("PSLVERR %0d, %0d waits", last_err, last_waits));
            cyc(3 * SEC);
            rd(A_RTCDR, t1);
            chk(t1 < 32'd1000, "sub-word RTCLR store dropped: time not loaded", "RTCDR < 1000", $sformatf("%0d", t1));
        end
        chk(n_slverr == 0, "no PSLVERR on any access", "0", $sformatf("%0d", n_slverr));
    endtask

    // ---- decode on the full address width (F5) ---------------------------
    task automatic t_addr_alias();
        logic [31:0] t0, d;
        if (AW <= 12) begin
            $display("NOTE %s: PADDR is %0d bits, no aliases to test", tname, AW);
            chk(1, "", "", "");
            return;
        end
        fast_tick();
        cyc(4 * SEC);
        rd(A_RTCDR, t0);
        rd_chk("RTCDR alias at 0x1200 reads 0", 16'h1200, 32'h0);
        rd_chk("RTCCR alias at 0x320C reads 0", 16'h320C, 32'h0);
        rd_chk("STATUS alias at 0x1004 reads 0", 16'h1004, 32'h0);
        rd_chk("RTC_ALARM_OFF alias at 0x8224 reads 0", 16'h8224, 32'h0);
        wr(16'h1208, 32'd7777);          // would load the RTC through an alias
        wr(16'h1224, 32'd1);             // would change the alarm period
        wr(16'h1228, 32'd0);             // would stop polling
        cyc(SEC);
        rd(A_RTCDR, d);
        chk(d < 32'd7777, "a write to 0x1208 does not load the RTC", "RTCDR < 7777", $sformatf("%0d", d));
        rd_chk("a write to 0x1224 does not change RTC_ALARM_OFF", A_ALARM, R_ALARM);
        rd_chk("a write to 0x1228 does not change RTC_CTRL", A_RTCCTRL, 32'h1);
    endtask

    // ---- the polling sequence: RTC alarm -> sample in the FIFO -> IRQ -------
    task automatic t_poll_sequence();
        longint unsigned t_prev;
        logic [31:0] d, now, prev_now;
        int unsigned w; bit got;
        int nd;
        fast_tick();
        // past the RTC's start-up (today's design: RTCDR reads 0 for the first
        // second and then 2, and one sample is taken as the RTC starts)
        cyc(4 * SEC);
        drain_quiet();
        set_code(90);
        wr(A_IRQEN, 32'h1);
        wr(A_ALARM, 32'd3);
        // first sample after the change: within 3 s (+1 s and the conversion)
        wait_sample(5 * SEC, w, got);
        chk(got, "a sample arrives after the alarm period is set to 3", "sample within 5 s", "none");
        chk(IRQ === 1'b1, "IRQ high while the FIFO holds a sample (IRQ_ENABLE[0])", "1", $sformatf("%b", IRQ));
        rd(A_RTCDR, prev_now);
        t_prev = t_irq_rise;
        if (verbose) $display("NOTE %s: first sample at cycle %0d (IRQ rise %0d), RTCDR %0d", tname, cycle, t_irq_rise, prev_now);
        rd(A_MEAS_LO, d);
        chk_near("sample value = the macro input's code", 90, int'(d), 1);
        cyc(3);
        chk(IRQ === 1'b0, "IRQ falls within 3 cycles of the read that empties the FIFO", "0", $sformatf("%b", IRQ));
        for (int k = 0; k < 4; k++) begin
            set_code(40 + 50 * k);
            wait_sample(4 * SEC, w, got);
            chk(got, $sformatf("periodic sample %0d arrives", k), "within 4 s", "none");
            if (!got) break;
            rd(A_RTCDR, now);
            if (verbose) $display("NOTE %s: sample %0d at cycle %0d (IRQ rise %0d), RTCDR %0d", tname, k, cycle, t_irq_rise, now);
            chk_eq($sformatf("periodic sample %0d: RTC time advanced by the period (3)", k), prev_now + 3, now);
            chk_near($sformatf("periodic sample %0d: cycles since the last sample", k),
                     int'(3 * SEC), int'(t_irq_rise - t_prev), 60);
            rd(A_STATUS, d);
            chk_eq($sformatf("periodic sample %0d: STATUS shows one sample, no flags", k), 32'h1, d & 32'h0000_007F);
            rd(A_MEAS_HI, d);
            chk_eq("MEASUREMENT_HI reads 0 with a sample waiting", 32'h0, d);
            rd(A_MEAS_LO, d);
            chk_near($sformatf("periodic sample %0d value", k), 40 + 50 * k, int'(d), 1);
            rd(A_STATUS, d);
            chk_eq("STATUS empty after the pop", 32'h0, d & 32'h3);
            prev_now = now; t_prev = t_irq_rise;
        end
        // one conversion per alarm: 5 alarms, 5 conversions at the macro
        begin
            int unsigned c0 = n_conv;
            cyc(5 * 3 * SEC + SEC / 2);
            chk_range("one or two conversions at the macro per alarm (5 periods)", 5, 10, longint'(n_conv - c0));
            drain(nd, d[7:0], d[15:8]);
            chk_near("5 samples in the FIFO after 5 periods", 5, nd, 0);
        end
    endtask

    // ---- alarm period changes (FIX-1), offset 0 ---------------------------
    task automatic t_alarm_change();
        logic [31:0] d;
        int unsigned w; bit got;
        longint unsigned t0;
        fast_tick();
        set_code(77);
        wr(A_ALARM, 32'd40);
        cyc(2 * SEC);
        drain_quiet();
        cyc(3 * SEC);
        rd(A_STATUS, d);
        chk_eq("no sample in 3 s with a 40 s period", 32'h0, d & 32'h3);
        // #145 FIX-1: a shorter period applies at once, not after the 40 s
        wr(A_ALARM, 32'd2);
        t0 = cycle;
        wait_sample(6 * SEC, w, got);
        chk(got, "#145 FIX-1: a new period of 2 s applies at once", "sample within 3 s", got ? "" : "none in 6 s");
        chk_range("#145 FIX-1: cycles from the change to the sample", 1 * SEC - 50, 3 * SEC + 300, longint'(w));
        drain_quiet();
        // then every 2 s
        t0 = t_irq_rise;
        wr(A_IRQEN, 32'h1);
        wait_sample(4 * SEC, w, got);
        t0 = cycle;
        drain_quiet();
        wait_sample(4 * SEC, w, got);
        chk_near("period 2 s after the change", int'(2 * SEC), int'(w), 100);
        drain_quiet();
        // a longer period
        wr(A_ALARM, 32'd5);
        wait_sample(8 * SEC, w, got);
        drain_quiet();
        wait_sample(8 * SEC, w, got);
        chk_near("period 5 s after the change", int'(5 * SEC), int'(w), 100);
        drain_quiet();
        // offset 0 counts as 1 (never stalls)
        wr(A_ALARM, 32'd0);
        wait_sample(4 * SEC, w, got);
        chk(got, "alarm period 0: sampling continues", "sample within 4 s", "none");
        drain_quiet();
        wait_sample(4 * SEC, w, got);
        chk_near("alarm period 0 behaves as 1 s", int'(SEC), int'(w), 100);
        drain_quiet();
    endtask

    // ---- poll disable and enable -----------------------------------------
    task automatic t_poll_enable();
        logic [31:0] d, t0, t1;
        int unsigned w; bit got;
        fast_tick();
        set_code(150);
        wr(A_ALARM, 32'd2);
        wait_sample(5 * SEC, w, got);
        drain_quiet();
        wr(A_RTCCTRL, 32'h0);
        rd_chk("RTC_CTRL reads 0 after disabling", A_RTCCTRL, 32'h0);
        rd(A_RTCDR, t0);
        begin
            int unsigned c0 = n_conv;
            cyc(7 * SEC);
            chk_eq("polling off: no conversion in 7 s", 32'h0, n_conv - c0);
        end
        rd(A_STATUS, d);
        chk_eq("polling off: no sample in the FIFO", 32'h0, d & 32'h3);
        chk_eq("polling off: STATUS[5] shows the pending RTC alarm", 32'h1, {31'h0, d[5]});
        rd(A_RTCDR, t1);
        chk_near("polling off: the RTC keeps counting", int'(t0 + 7), int'(t1), 1);
        // a manual trigger still works
        set_code(60);
        wr(A_TRIG, 32'h1);
        wait_sample(3000, w, got);
        chk(got, "polling off: a manual trigger still samples", "sample", "none");
        rd(A_MEAS_LO, d);
        chk_near("polling off: manual sample value", 60, int'(d), 1);
        // re-enable: the pending alarm is serviced at once, then every 2 s
        set_code(200);
        wr(A_RTCCTRL, 32'h1);
        wait_sample(SEC, w, got);
        chk(got, "polling on again: the pending alarm gives a sample at once", "sample within 1 s", "none");
        chk_range("polling on again: cycles to the sample", 0, 600, longint'(w));
        rd(A_STATUS, d);
        chk_eq("polling on again: STATUS[5] clear after the service", 32'h0, {31'h0, d[5]});
        rd(A_MEAS_LO, d);
        chk_near("polling on again: sample value", 200, int'(d), 1);
        wait_sample(4 * SEC, w, got);
        chk_near("polling on again: next sample after the period", int'(2 * SEC), int'(w), 1100);
        drain_quiet();
        // disable before the alarm is due and enable again before it: no extra sample
        wait_sample(4 * SEC, w, got);
        drain_quiet();
        wr(A_RTCCTRL, 32'h0);
        cyc(SEC / 2);
        wr(A_RTCCTRL, 32'h1);
        wait_sample(4 * SEC, w, got);
        chk(got, "a short pause before the alarm: the alarm still samples", "sample", "none");
        chk_range("a short pause before the alarm: sample when due", SEC - 100, 2 * SEC + 300, longint'(w));
        drain_quiet();
    endtask

    // ---- manual trigger ---------------------------------------------------
    task automatic t_manual();
        logic [31:0] d;
        int unsigned w, c0; bit got;
        int nd;
        fast_tick();
        wr(A_RTCCTRL, 32'h0);
        cyc(100);
        set_code(33);
        c0 = n_conv;
        wr(A_TRIG, 32'h1);
        wait_sample(3000, w, got);
        chk(got, "a write of 1 to ADC_TRIGGER gives a sample", "sample", "none");
        cyc(1000);
        chk_range("a manual trigger runs one (or two) conversions at the macro", 1, 2, longint'(n_conv - c0));
        drain(nd, d[7:0], d[15:8]);
        chk_eq("a manual trigger gives exactly one sample", 32'h1, nd);
        chk_near("manual sample value", 33, int'(d[7:0]), 1);
        wr(A_TRIG, 32'h0);
        cyc(2000);
        rd(A_STATUS, d);
        chk_eq("a write of 0 to ADC_TRIGGER does nothing (STATUS[1:0])", 32'h0, {30'h0, d[1:0]});
        wr(A_TRIG, 32'hFFFF_FFFE);
        cyc(2000);
        rd(A_STATUS, d);
        chk_eq("ADC_TRIGGER with bit 0 clear does nothing (STATUS[1:0])", 32'h0, {30'h0, d[1:0]});
        // a second trigger while the conversion runs is not queued
        c0 = n_conv;
        wr(A_TRIG, 32'h1);
        cyc(10);
        wr(A_TRIG, 32'h1);
        cyc(3000);
        drain(nd, d[7:0], d[15:8]);
        chk_eq("a trigger during a conversion is ignored: one sample", 32'h1, nd);
        // STATUS[3:2] shows the ADC running: slow ADC clock so the read catches it
        wr(A_CLKDIV, 32'd100);
        wr(A_TRIG, 32'h1);
        cyc(200);
        rd(A_STATUS, d);
        chk_eq("STATUS[3:2] = 01 while the ADC converts", 32'h1, {30'h0, d[3:2]});
        wait_sample(30000, w, got);
        cyc(5);
        rd(A_STATUS, d);
        chk_eq("STATUS[3:2] = 00 when the ADC is idle", 32'h0, {30'h0, d[3:2]});
        wr(A_CLKDIV, R_CLKDIV);
        drain_quiet();
        chk_eq("STATUS[31:9] read 0", 32'h0, d & 32'hFFFF_FE00);
    endtask

    // ---- FIFO full and empty, order, drop flag, clear --------------------
    task automatic t_fifo();
        logic [31:0] d, v;
        int unsigned w; bit got;
        fast_tick();
        wr(A_RTCCTRL, 32'h0);
        wr(A_IRQEN, 32'h2);                    // IRQ only when full
        cyc(100);
        for (int k = 0; k < 16; k++) begin
            set_code(10 + 15 * k);
            wr(A_TRIG, 32'h1);
            cyc(400);
            rd(A_STATUS, d);
            if (k < 15) begin
                chk_eq($sformatf("after %0d samples STATUS[1:0] = 01", k + 1), 32'h1, {30'h0, d[1:0]});
                chk(IRQ === 1'b0, $sformatf("after %0d samples no IRQ (only the full enable on)", k + 1), "0", $sformatf("%b", IRQ));
            end
        end
        chk_eq("after 16 samples STATUS[1:0] = 10 (full)", 32'h2, {30'h0, d[1:0]});
        chk_eq("no drop flag yet", 32'h0, {31'h0, d[4]});
        chk(IRQ === 1'b1, "IRQ_ENABLE[1]: IRQ high while the FIFO is full", "1", $sformatf("%b", IRQ));
        // the 17th is dropped
        set_code(250);
        wr(A_TRIG, 32'h1);
        cyc(400);
        rd(A_STATUS, d);
        chk_eq("a trigger with the FIFO full: STATUS[4] (sample dropped)", 32'h1, {31'h0, d[4]});
        chk_eq("a trigger with the FIFO full: still full", 32'h2, {30'h0, d[1:0]});
        // read them back in order
        for (int k = 0; k < 16; k++) begin
            rd(A_MEAS_LO, v);
            chk_near($sformatf("FIFO entry %0d in order", k), 10 + 15 * k, int'(v), 1);
            if (k == 0) begin
                cyc(3);
                chk(IRQ === 1'b0, "IRQ (full enable) falls within 3 cycles of the first read", "0", $sformatf("%b", IRQ));
                rd(A_STATUS, d);
                chk_eq("one read from full: STATUS[1:0] = 01", 32'h1, {30'h0, d[1:0]});
                chk_eq("the drop flag stays until the next successful sample", 32'h1, {31'h0, d[4]});
            end
        end
        rd(A_STATUS, d);
        chk_eq("after 16 reads: empty", 32'h0, {30'h0, d[1:0]});
        rd_chk("reading an empty FIFO returns 0", A_MEAS_LO, 32'h0);
        rd(A_STATUS, d);
        chk_eq("reading an empty FIFO leaves it empty", 32'h0, {30'h0, d[1:0]});
        // the next successful sample clears the drop flag
        set_code(5);
        wr(A_TRIG, 32'h1);
        cyc(400);
        rd(A_STATUS, d);
        chk_eq("a successful sample clears STATUS[4]", 32'h0, {31'h0, d[4]});
        rd(A_MEAS_LO, v);
        chk_near("the sample after the drop is the new one", 5, int'(v), 1);
        // fifo_clear
        for (int k = 0; k < 3; k++) begin set_code(100 + k * 20); wr(A_TRIG, 32'h1); cyc(400); end
        wr(A_FCLR, 32'h1);
        cyc(3);
        rd(A_STATUS, d);
        chk_eq("FIFO_CLEAR empties the FIFO", 32'h0, {30'h0, d[1:0]});
        rd_chk("after FIFO_CLEAR MEASUREMENT_LO reads 0", A_MEAS_LO, 32'h0);
        set_code(222);
        wr(A_TRIG, 32'h1);
        cyc(400);
        rd(A_MEAS_LO, v);
        chk_near("the first sample after a clear", 222, int'(v), 1);
        // an autonomous sample with the FIFO full is dropped too
        wr(A_FCLR, 32'h1);
        for (int k = 0; k < 16; k++) begin wr(A_TRIG, 32'h1); cyc(400); end
        wr(A_ALARM, 32'd1);
        wr(A_RTCCTRL, 32'h1);
        cyc(3 * SEC);
        rd(A_STATUS, d);
        chk_eq("autonomous sample with the FIFO full: STATUS[4]", 32'h1, {31'h0, d[4]});
        chk_eq("autonomous sample with the FIFO full: still full", 32'h2, {30'h0, d[1:0]});
    endtask

    // ---- IRQ --------------------------------------------------------------
    task automatic t_irq();
        logic [31:0] d;
        int unsigned w; bit got;
        fast_tick();
        wr(A_RTCCTRL, 32'h0);
        cyc(100);
        set_code(70);
        wr(A_TRIG, 32'h1);
        cyc(400);
        chk(IRQ === 1'b0, "both enables off: no IRQ with a sample waiting", "0", $sformatf("%b", IRQ));
        wr(A_IRQEN, 32'h1);
        cyc(2);
        chk(IRQ === 1'b1, "IRQ_ENABLE[0] set with a sample waiting: IRQ within 2 cycles", "1", $sformatf("%b", IRQ));
        wr(A_IRQEN, 32'h0);
        cyc(3);
        chk(IRQ === 1'b0, "clearing the enable drops IRQ", "0", $sformatf("%b", IRQ));
        wr(A_IRQEN, 32'h1);
        rd(A_MEAS_LO, d);
        cyc(3);
        chk(IRQ === 1'b0, "reading the last sample drops IRQ within 3 cycles", "0", $sformatf("%b", IRQ));
        // rise when a sample arrives
        begin
            longint unsigned ts;
            wr(A_TRIG, 32'h1);
            ts = cycle;
            wait_sample(3000, w, got);
            chk(IRQ === 1'b1, "IRQ rises when a sample arrives (enable 0)", "1", $sformatf("%b", IRQ));
            chk(t_irq_rise >= ts, "IRQ rises after the trigger", $sformatf(">= %0d", ts), $sformatf("%0d", t_irq_rise));
        end
        // fifo_clear drops it
        wr(A_FCLR, 32'h1);
        cyc(4);
        chk(IRQ === 1'b0, "FIFO_CLEAR drops IRQ", "0", $sformatf("%b", IRQ));
        // both enables, the full one alone
        wr(A_IRQEN, 32'h3);
        wr(A_TRIG, 32'h1);
        cyc(400);
        chk(IRQ === 1'b1, "both enables: IRQ with one sample", "1", $sformatf("%b", IRQ));
        wr(A_IRQEN, 32'h2);
        cyc(3);
        chk(IRQ === 1'b0, "full enable only, one sample: no IRQ", "0", $sformatf("%b", IRQ));
        // a system reset clears IRQ and the enables
        wr(A_IRQEN, 32'h1);
        cyc(3);
        chk(IRQ === 1'b1, "IRQ high before the system reset", "1", $sformatf("%b", IRQ));
        sys_reset();
        chk(IRQ === 1'b0, "a system reset clears IRQ", "0", $sformatf("%b", IRQ));
        rd_chk("a system reset clears IRQ_ENABLE", A_IRQEN, 32'h0);
        fast_tick();                       // a system reset puts rtc_prescale back to its reset value
        // an autonomous sample raises IRQ (the CPU sleeps between polls)
        wr(A_IRQEN, 32'h1);
        wr(A_ALARM, 32'd1);
        begin
            int unsigned r0 = n_irq_rise;
            cyc(3 * SEC);
            chk(n_irq_rise > r0, "an autonomous sample raises IRQ", "> 0 rises", $sformatf("%0d", n_irq_rise - r0));
        end
    endtask

    // ---- ADC clock and sample-length registers -----------------------------
    // Seen at the macro's pins: the comparator clock period is 2*clkdiv PCLK,
    // the sampling phase about 2*samplediv PCLK (0 = as clkdiv); the codes stay right.
    task automatic div_case(input int cd, input int sd, input int exp_half, input int exp_shalf);
        logic [31:0] v; bit got;
        int unsigned w;
        wr(A_CLKDIV, cd); wr(A_SDIV, sd);
        set_code(120);
        wr(A_TRIG, 32'h1);
        wait_sample(60000, w, got);
        wait_adc_idle();
        rd(A_MEAS_LO, v);
        chk(got, $sformatf("clkdiv %0d samplediv %0d: a sample", cd, sd), "sample", "none");
        chk_near($sformatf("clkdiv %0d samplediv %0d: sample value", cd, sd), 120, int'(v), 1);
        chk_near($sformatf("clkdiv %0d: comparator clock period at the macro (PCLK)", cd),
                 2 * exp_half, int'(last_cmp_period), 1);
        chk_near($sformatf("clkdiv %0d samplediv %0d: sampling phase at the macro (PCLK)", cd, sd),
                 2 * exp_shalf, int'(last_sample_len), exp_shalf + 2);
        wait_adc_idle();
        drain_quiet();
    endtask
    task automatic t_clock_regs();
        logic [31:0] d;
        fast_tick();
        wr(A_RTCCTRL, 32'h0);
        cyc(100);
        div_case(4, 8, 4, 8);          // reset values
        div_case(1, 0, 1, 1);
        div_case(2, 2, 2, 2);
        div_case(8, 0, 8, 8);
        div_case(3, 20, 3, 20);
        div_case(0, 0, 4, 4);          // 0 selects the default (4)
        div_case(16, 1, 16, 1);
        // #145 TMO-DIV: the slowest clock converts without a timeout
        div_case(255, 255, 255, 255);
        rd(A_STATUS, d);
        chk_eq("#145 TMO-DIV: divider 255, no conversion timeout (STATUS[6])", 32'h0, {31'h0, d[6]});
        wr(A_CAL, 32'h1);
        begin
            int unsigned w; bit got;
            wr(A_TRIG, 32'h1);
            wait_sample(CONV_TIMEOUT + 20000, w, got);
            chk(got, "#145 TMO-DIV: a calibration at divider 255 stores a sample", "sample", "none");
            chk_range("#145 TMO-DIV: a calibration at divider 255 takes 42 ADC clocks (cycles to the sample)",
                      40 * 510, 44 * 510 + 600, longint'(w));
            wait_adc_idle();
            rd(A_STATUS, d);
            chk_eq("#145 TMO-DIV: a calibration at divider 255, no timeout (STATUS[6])", 32'h0, {31'h0, d[6]});
            drain_quiet();
        end
        wr(A_CAL, 32'h0);
        wr(A_CLKDIV, R_CLKDIV); wr(A_SDIV, R_SDIV);
    endtask

    // ---- calibration ------------------------------------------------------
    // ADC_CAL = 1: the next conversion runs the calibration, seen at the
    // macro as comparator decisions taken with the sampling switch closed and
    // the trims moving; with a comparator offset the trims end up cancelling it.
    task automatic t_calibration();
        logic [31:0] v, d;
        bit got;
        int unsigned c0, cs0;
        logic [4:0] ta0, tb0;
        fast_tick();
        wr(A_RTCCTRL, 32'h0);
        cyc(100);
        // without calibration: decisions only with the switch open, trims steady
        ta0 = `ACC_AFE.trima; tb0 = `ACC_AFE.trimb;
        cs0 = n_cmp_sampling; c0 = n_conv;
        manual_sample(128, v, got);
        wait_adc_idle();
        chk_range("ADC_CAL = 0: at most one comparator decision while sampling per conversion", 0, 2 * (n_conv - c0), longint'(n_cmp_sampling - cs0));
        chk(`ACC_AFE.trima == ta0 && `ACC_AFE.trimb == tb0, "ADC_CAL = 0: trims unchanged",
            $sformatf("%0d/%0d", ta0, tb0), $sformatf("%0d/%0d", `ACC_AFE.trima, `ACC_AFE.trimb));
        drain_quiet();
        // a comparator offset of +30 mV: the code reads high without calibration
        `ACC_AFE.vos = 0.030;
        set_code(128);
        wr(A_TRIG, 32'h1); cyc(600); rd(A_MEAS_LO, v);
        chk(int'(v) >= 129, "with a +30 mV offset the uncalibrated code reads high", ">= 129", $sformatf("%0d", v));
        wait_adc_idle(); drain_quiet();
        // calibrate
        wr(A_CAL, 32'h1);
        rd_chk("ADC_CAL reads 1", A_CAL, 32'h1);
        cs0 = n_cmp_sampling;
        wr(A_TRIG, 32'h1);
        cyc(1500);
        rd(A_STATUS, d);
        chk_eq("a calibration conversion stores a sample", 32'h1, {30'h0, d[1:0]});
        chk(n_cmp_sampling - cs0 >= 20, "ADC_CAL = 1: the conversion runs the calibration (decisions while sampling)",
            ">= 20", $sformatf("%0d", n_cmp_sampling - cs0));
        chk(`ACC_AFE.trima != ta0 || `ACC_AFE.trimb != tb0, "ADC_CAL = 1: the trims move", "changed", "unchanged");
        wait_adc_idle(); drain_quiet();
        // with the trims set, the offset is cancelled to within a few mV
        wr(A_CAL, 32'h0);
        `ACC_AFE.mode = 2;
        `ACC_AFE.vdc = 0.5 * 1.8 / 128.0;       // mid-code 128 without offset or trim
        cs0 = n_cmp_sampling;
        wr(A_TRIG, 32'h1); cyc(600); rd(A_MEAS_LO, v);
        chk_near("after calibration the +30 mV offset is cancelled (code)", 128, int'(v), 1);
        chk_range("ADC_CAL = 0 again: no calibration on the next conversion", 0, 4, longint'(n_cmp_sampling - cs0));
        wait_adc_idle(); drain_quiet();
        // the setting is taken from the trigger: cal set just before a trigger applies
        wr(A_CAL, 32'h1); wr(A_TRIG, 32'h1);
        cs0 = n_cmp_sampling;
        cyc(1500);
        chk(n_cmp_sampling - cs0 >= 20, "ADC_CAL set just before the trigger applies to it", ">= 20", $sformatf("%0d", n_cmp_sampling - cs0));
        wr(A_CAL, 32'h0);
        `ACC_AFE.vos = 0.0;
        wait_adc_idle(); drain_quiet();
    endtask

    // ---- RTC: time keeping through a system reset, power-on reset ----------
    task automatic t_reset_sys();
        logic [31:0] d, t1, t2, t3;
        int unsigned w; bit got;
        longint unsigned tr;
        fast_tick();
        cyc(3 * SEC);
        // non-default values everywhere
        wr(A_PLL, 32'hDEAD_BEEF); wr(A_AMUX, 32'h3); wr(A_CAL, 32'h1);
        wr(A_CLKDIV, 32'd7); wr(A_SDIV, 32'd9); wr(A_IRQEN, 32'h3);
        wr(A_ALARM, 32'd50); wr(A_RTCCTRL, 32'h0);
        wr(A_CAL, 32'h0);
        set_code(10); wr(A_TRIG, 32'h1); cyc(600); wr(A_TRIG, 32'h1); cyc(600);
        wr(A_CAL, 32'h1);
        wr(A_RTCLR, 32'd1000);
        cyc(2 * SEC);
        rd(A_RTCDR, t1);
        chk_range("RTCLR sets the time", 1001, 1003, longint'(t1));
        after_tick(100);
        rd(A_RTCDR, t1);
        sys_reset(20);
        tr = cycle;
        chk(IRQ === 1'b0, "system reset: IRQ low", "0", $sformatf("%b", IRQ));
        if (FIX_LOGIC) begin
            chk_eq("system reset: RTC_PRESCALE pin back to its reset value", R_PRESC, RTC_PRESCALE);
            rd_chk("system reset: RTC_PRESCALE back to its reset value (reset by the system reset too)", A_PRESC, R_PRESC);
            fast_tick();                   // as a program does that wants another tick
        end else begin                     // the 2026 reference wrapper: reset by nPOR only
            chk_eq("system reset: RTC_PRESCALE pin kept (the reference wrapper)", P, RTC_PRESCALE);
            rd_chk("system reset: RTC_PRESCALE kept (the reference wrapper: reset by nPOR only)", A_PRESC, P);
        end
        rd_chk("system reset: STATUS",        A_STATUS,  32'h0);
        rd_chk("system reset: MEASUREMENT_LO (FIFO emptied)", A_MEAS_LO, 32'h0);
        rd_chk("system reset: PLL_CONTROL",   A_PLL,     32'h0);
        rd_chk("system reset: AMUX",          A_AMUX,    32'h0);
        rd_chk("system reset: ADC_CAL",       A_CAL,     32'h0);
        rd_chk("system reset: ADC_CLKDIV",    A_CLKDIV,  R_CLKDIV);
        rd_chk("system reset: ADC_SAMPLEDIV", A_SDIV,    R_SDIV);
        rd_chk("system reset: IRQ_ENABLE",    A_IRQEN,   32'h0);
        rd_chk("system reset: RTC_ALARM_OFF", A_ALARM,   R_ALARM);
        rd_chk("system reset: RTC_CTRL (polling back on)", A_RTCCTRL, 32'h1);
        rd_chk("system reset: RTC_PRESCALE as written again after the reset", A_PRESC, P);
        chk_eq("system reset: RTC_PRESCALE pin follows", P, RTC_PRESCALE);
        rd(A_RTCDR, t2);
        chk_eq("system reset: the RTC time is kept", t1, t2);
        cyc(3 * SEC + 75 - int'(cycle - tr));
        rd(A_RTCDR, t3);
        chk_eq("system reset: the RTC keeps counting at the same rate", t1 + 3, t3);
        rd_chk("system reset: RTCCR still reads 1", A_RTCCR, 32'h1);
        // polling resumes by itself with the default period, no duplicate first
        set_code(99);
        wait_sample(7 * SEC, w, got);
        chk(got, "system reset: autonomous polling resumes", "sample", "none");
        chk_range("system reset: first sample after the default period (cycles since the reset)",
                  4 * SEC, 6 * SEC + 300, longint'(cycle - tr));
        rd(A_MEAS_LO, d);
        chk_near("system reset: sample value", 99, int'(d), 1);
    endtask

    task automatic t_reset_por();
        logic [31:0] d, t1;
        fast_tick();
        wr(A_RTCLR, 32'd5000);
        cyc(3 * SEC);
        rd(A_RTCDR, t1);
        chk(t1 >= 32'd5000, "time loaded before the power-on reset", ">= 5000", $sformatf("%0d", t1));
        nPOR = 1'b0; PRESETn = 1'b0; cyc(10); nPOR = 1'b1; cyc(2); PRESETn = 1'b1; cyc(3);
        chk_eq("power-on reset: RTC_PRESCALE pin back to its reset value", R_PRESC, RTC_PRESCALE);
        rd_chk("power-on reset: RTC_PRESCALE back to its reset value", A_PRESC, R_PRESC);
        fast_tick();
        cyc(3 * SEC);
        time_step(3, d, t1);
        chk(d < 32'd10, "power-on reset: the RTC time restarts", "< 10", $sformatf("%0d", d));
        chk_eq("power-on reset: the RTC counts again", d + 3, t1);
    endtask

    // ---- RTC time and the PL031 registers seen by firmware ------------------
    task automatic t_rtc_time();
        logic [31:0] a, b, c, d;
        fast_tick();
        cyc(3 * SEC);
        time_step(5, a, b);
        chk_eq("RTCDR counts one per tick (5 ticks)", a + 5, b);
        wr(A_RTCLR, 32'h0001_0000);
        cyc(SEC);
        time_step(4, c, d);
        chk_range("RTCLR loads the time", 32'h0001_0000, 32'h0001_0003, longint'(c));
        chk_eq("the loaded time counts on", c + 4, d);
        // RTCCR: reads 1, a write of 0 does not stop the counter (#145 FIX-3)
        rd_chk("RTCCR reads 1", A_RTCCR, 32'h1);
        wr(A_RTCCR, 32'h0);
        rd_chk("#145 FIX-3: RTCCR still reads 1 after a write of 0", A_RTCCR, 32'h1);
        time_step(3, a, b);
        chk_eq("#145 FIX-3: the counter runs on after RTCCR = 0", a + 3, b);
        // ... and sampling carries on
        begin
            int unsigned w; bit got;
            wr(A_ALARM, 32'd2);
            drain_quiet();
            wait_sample(4 * SEC, w, got);
            chk(got, "#145 FIX-3: sampling carries on after RTCCR = 0", "sample", "none");
        end
        // the time is independent of polling
        wr(A_RTCCTRL, 32'h0);
        time_step(4, a, b);
        chk_eq("the RTC counts while polling is off", a + 4, b);
        chk(max_rtc_waits <= 13, "RTC accesses stall at most 13 cycles", "<= 13", $sformatf("%0d", max_rtc_waits));
        chk(n_slverr == 0, "no PSLVERR on RTC accesses", "0", $sformatf("%0d", n_slverr));
    endtask

    // PL031 details that firmware can see through the window. Today's design
    // forwards them to the licensed RTC block; a replacement must imitate them.
    task automatic t_rtc_pl031();
        logic [31:0] d, now, mr;
        int unsigned w; bit got;
        fast_tick();
        set_code(50);
        wr(A_ALARM, 32'd3);
        wait_sample(5 * SEC, w, got);
        rd(A_RTCDR, now);
        rd(A_RTCMR, mr);
        chk_eq("RTCMR reads the armed alarm: time + period", now + 3, mr);
        rd_chk("RTCIMSC reads 1 (alarm interrupt enabled by the peripheral)", A_RTCIMSC, 32'h1);
        rd_chk("RTCRIS reads 0 after the alarm was serviced", A_RTCRIS, 32'h0);
        rd_chk("RTCMIS reads 0 after the alarm was serviced", A_RTCMIS, 32'h0);
        drain_quiet();
        // pending alarm with polling off: RIS and MIS read 1
        wr(A_RTCCTRL, 32'h0);
        cyc(4 * SEC);
        rd_chk("polling off, alarm due: RTCRIS reads 1", A_RTCRIS, 32'h1);
        rd_chk("polling off, alarm due: RTCMIS reads 1", A_RTCMIS, 32'h1);
        rd(A_STATUS, d);
        chk_eq("polling off, alarm due: STATUS[5]", 32'h1, {31'h0, d[5]});
        wr(A_RTCICR, 32'h1);
        cyc(3);
        rd_chk("RTCICR = 1 clears RTCRIS", A_RTCRIS, 32'h0);
        rd(A_STATUS, d);
        chk_eq("RTCICR = 1 clears STATUS[5]", 32'h0, {31'h0, d[5]});
        // sampling still resumes (the missed-alarm watchdog) within period + 1 s
        wr(A_RTCCTRL, 32'h1);
        wait_sample(6 * SEC, w, got);
        chk(got, "an alarm cleared by firmware while paused: sampling resumes", "sample within 5 s", "none");
        drain_quiet();
        // RTCMR written in the past or the time moved: sampling continues
        rd(A_RTCDR, now);
        wr(A_RTCMR, now - 32'd3);
        wait_sample(6 * SEC, w, got);
        chk(got, "RTCMR written in the past: sampling continues within period + 1 s", "sample", "none");
        drain_quiet();
        rd(A_RTCDR, now);
        wr(A_RTCLR, now + 32'd100);
        wait_sample(6 * SEC, w, got);
        chk(got, "RTC set forward past the alarm: sampling continues", "sample", "none");
        drain_quiet();
        rd(A_RTCDR, now);
        wr(A_RTCLR, now - 32'd1000);
        wait_sample(6 * SEC, w, got);
        chk(got, "RTC set backwards: sampling continues within period + 1 s", "sample", "none");
        drain_quiet();
    endtask

    // ---- RTC accesses while the peripheral arms its alarm: stall, never fail --
    task automatic t_rtc_stall();
        logic [31:0] d, prev;
        int unsigned n_bad = 0;
        fast_tick();
        cyc(4 * SEC);                           // past the RTC's start-up
        wr(A_ALARM, 32'd1);                     // an arm cycle every second
        rd(A_RTCDR, prev);
        max_rtc_waits = 0;
        for (int i = 0; i < 2000; i++) begin
            rd(A_RTCDR, d);
            if (d < prev || d > prev + 1) begin
                n_bad++;
                if (n_bad <= 3) $display("NOTE %s: RTCDR read %0d after %0d (waits %0d) at cycle %0d", tname, d, prev, last_waits, cycle);
            end
            prev = d;
            if ((i % 97) == 0) begin wr(A_RTCIMSC, 32'h1); end
        end
        chk_eq("RTCDR read back-to-back across alarms: monotonic, step <= 1", 32'h0, n_bad);
        chk(max_rtc_waits <= 13, "an RTC access that meets an arm cycle stalls at most 13 cycles", "<= 13", $sformatf("%0d", max_rtc_waits));
        chk(n_slverr == 0, "no PSLVERR on RTC accesses", "0", $sformatf("%0d", n_slverr));
    endtask

    // ---- #145 RTC-NPOR and RTC-NPOR-2: power-on reset of the RTC alone ------
    task automatic t_bug_rtc_npor();
        logic [31:0] a, b;
        int unsigned w; bit got;
        fast_tick();
        wr(A_ALARM, 32'd2);
        cyc(5 * SEC);
        drain_quiet();
        por_only(10);
        fast_tick();                       // nPOR reset the prescale register too
        cyc(3 * SEC);
        time_step(3, a, b);
        chk_eq("#145 RTC-NPOR: after nPOR alone the RTC counts again", a + 3, b);
        chk(b < 32'd20, "#145 RTC-NPOR: nPOR alone restarts the time", "< 20", $sformatf("%0d", b));
        drain_quiet();
        wait_sample(4 * SEC, w, got);
        chk(got, "#145 RTC-NPOR: sampling continues after nPOR alone", "sample", "none");
    endtask

    task automatic t_bug_rtc_npor2();
        logic [31:0] a, b;
        int unsigned w; bit got;
        fast_tick();
        // an alarm-register write at various times after the RTC's power-on reset
        for (int i = 0; i < 8; i++) begin
            int unsigned dly;
            dly = npor2_dly[i];
            wr(A_ALARM, 32'd2);
            cyc(3 * SEC);
            por_only(5);
            wr(A_PRESC, P);
            cyc(dly);
            wr(A_ALARM, 32'd3);            // FIX-1 re-arm right after the nPOR pulse
            cyc(3 * SEC);
            time_step(3, a, b);
            chk_eq($sformatf("#145 RTC-NPOR-2: offset write %0d cycles after nPOR: the RTC counts", dly), a + 3, b);
            drain_quiet();
            wait_sample(5 * SEC, w, got);
            chk(got, $sformatf("#145 RTC-NPOR-2: offset write %0d cycles after nPOR: sampling continues", dly), "sample", "none");
            drain_quiet();
        end
    endtask

    // ---- #145 RTC-RSTREL: an RTC access across the release of the RTC reset ---
    task automatic t_bug_rtc_rstrel();
        logic [31:0] d, prev;
        int unsigned n_bad = 0;
        fast_tick();
        cyc(3 * SEC);
        for (int k = 0; k < 4; k++) begin
            por_only(5);
            wr(A_PRESC, P);
            max_rtc_waits = 0;
            // read and write the RTC back-to-back for 4 s across the release
            prev = 0;
            for (int i = 0; i < 1300; i++) begin
                if ((i % 5) == 4) wr(A_RTCIMSC, 32'h1);
                else begin
                    rd(A_RTCDR, d);
                    // today's design steps from 0 to 2 at the RTC's first
                    // count after its reset; that one step is allowed
                    if (d < prev || (d > prev + 1 && !(prev == 0 && d == 2))) begin
                        n_bad++;
                        if (n_bad <= 6) $display("NOTE %s: round %0d: RTCDR read %0d after %0d (waits %0d) at cycle %0d", tname, k, d, prev, last_waits, cycle);
                    end
                    prev = d;
                end
            end
            chk(max_rtc_waits <= 13, $sformatf("#145 RTC-RSTREL round %0d: accesses across the RTC reset release stall at most 13 cycles", k),
                "<= 13", $sformatf("%0d", max_rtc_waits));
            cyc(k * 37);
        end
        chk_eq("#145 RTC-RSTREL: RTCDR monotonic across the release", 32'h0, n_bad);
        // one access started at each cycle around the release of the RTC's
        // reset (the second tick after the reset), a read and a write each
        // time, after a full power-on reset (both resets: the peripheral then
        // waits in its idle state for the RTC, the case the fix is about)
        begin
            int unsigned worst = 0, worst_d = 0, n_load_bad = 0;
            logic [31:0] t0, t1;
            for (int dd = 0; dd < 12; dd++) begin
                for (int kind = 0; kind < 2; kind++) begin
                    @(posedge PCLK); #2;
                    nPOR = 1'b0; PRESETn = 1'b0; cyc(5); nPOR = 1'b1; PRESETn = 1'b1; cyc(1);
                    wr(A_PRESC, P);
                    @(posedge CLK1HZ); @(posedge CLK1HZ);
                    repeat (dd) @(posedge PCLK);
                    max_rtc_waits = 0;
                    if (kind == 0) rd(A_RTCDR, t0);
                    else           wr(A_RTCLR, 32'd5000 + dd);
                    if (max_rtc_waits > worst) begin worst = max_rtc_waits; worst_d = dd; end
                    if (verbose) $display("NOTE %s: %s %0d cycles after the release tick: %0d waits",
                                          tname, kind ? "RTCLR write" : "RTCDR read", dd, max_rtc_waits);
                    if (kind == 1) begin
                        cyc(3 * SEC);
                        rd(A_RTCDR, t1);
                        if (t1 < 32'd5000 + dd || t1 > 32'd5000 + dd + 4) begin
                            n_load_bad++;
                            if (n_load_bad <= 3) $display("NOTE %s: RTCLR = %0d written %0d cycles after the release tick, RTCDR 3 s later %0d", tname, 5000 + dd, dd, t1);
                        end
                    end
                end
            end
            chk(worst <= 13, "#145 RTC-RSTREL: an access started at any cycle around the RTC reset release stalls at most 13 cycles",
                "<= 13", $sformatf("%0d (started %0d cycles after the tick)", worst, worst_d));
            chk_eq("#145 RTC-RSTREL: an RTCLR write around the release loads the time", 32'h0, n_load_bad);
        end
        chk(n_slverr == 0, "#145 RTC-RSTREL: no PSLVERR", "0", $sformatf("%0d", n_slverr));
        cyc(2 * SEC);
        time_step(3, prev, d);
        chk_eq("#145 RTC-RSTREL: the RTC counts after the release", prev + 3, d);
    endtask

    // ---- #145 FIX-4: a system reset just after an alarm: no duplicate sample ---
    task automatic t_bug_fix4();
        int unsigned n_dup = 0, w;
        bit got;
        logic [31:0] d;
        fast_tick();
        for (int dly = 0; dly < 48; dly += 3) begin
            wr(A_ALARM, 32'd1);
            wr(A_RTCCTRL, 32'h1);
            cyc(2 * SEC);
            // the alarm fires on a tick; reset a few cycles after it
            @(posedge CLK1HZ);
            cyc(dly);
            sys_reset(4);
            fast_tick();                   // a system reset puts rtc_prescale back to its reset value
            // after the reset the period is the default 5 s: nothing may come
            // in the first 3 s (a duplicate of the alarm just served would)
            wait_sample(3 * SEC, w, got);
            if (got) begin
                n_dup++;
                $display("NOTE %s: sample %0d cycles after a system reset %0d cycles after the tick", tname, w, dly);
            end
            drain_quiet();
        end
        chk_eq("#145 FIX-4: no duplicate sample after a system reset just after an alarm", 32'h0, n_dup);
    endtask

    // ---- #145 FIX-2: a dead ADC times out --------------------------------
    task automatic t_bug_fix2();
        logic [31:0] d, v;
        int unsigned w; bit got;
        longint unsigned t0;
        fast_tick();
        wr(A_RTCCTRL, 32'h0);
        cyc(100);
        for (int k = 0; k < 2; k++) begin
            if (k == 0) force `ACC_ADC.valid = 1'b0; else force `ACC_ADC.valid = 1'b1;
            wr(A_TRIG, 32'h1);
            t0 = cycle;
            cyc(CONV_TIMEOUT - 1000);
            rd(A_STATUS, d);
            chk_eq($sformatf("#145 FIX-2 valid stuck at %0d: no timeout before %0d cycles", k, CONV_TIMEOUT), 32'h0, {31'h0, d[6]});
            chk_eq($sformatf("#145 FIX-2 valid stuck at %0d: ADC still busy before the timeout", k), 32'h1, {30'h0, d[3:2]});
            cyc(1200);
            rd(A_STATUS, d);
            chk_eq($sformatf("#145 FIX-2 valid stuck at %0d: STATUS[6] after the timeout", k), 32'h1, {31'h0, d[6]});
            chk_eq($sformatf("#145 FIX-2 valid stuck at %0d: ADC idle after the timeout", k), 32'h0, {30'h0, d[3:2]});
            chk_eq($sformatf("#145 FIX-2 valid stuck at %0d: nothing written to the FIFO", k), 32'h0, {30'h0, d[1:0]});
            // the next trigger is still accepted (and times out again while the ADC stays dead)
            wr(A_TRIG, 32'h1);
            cyc(200);
            rd(A_STATUS, d);
            chk_eq($sformatf("#145 FIX-2 valid stuck at %0d: a new trigger runs the ADC again", k), 32'h1, {30'h0, d[3:2]});
            cyc(CONV_TIMEOUT + 500);
            release `ACC_ADC.valid;
            cyc(500);
            set_code(140);
            wr(A_TRIG, 32'h1);
            wait_sample(3000, w, got);
            chk(got, $sformatf("#145 FIX-2 valid stuck at %0d: sampling recovers when the ADC is back", k), "sample", "none");
            cyc(5);
            rd(A_STATUS, d);
            chk_eq("#145 FIX-2: the next written sample clears STATUS[6]", 32'h0, {31'h0, d[6]});
            rd(A_MEAS_LO, v);
            chk_near("#145 FIX-2: the recovered sample is right", 140, int'(v), 1);
            wait_adc_idle(); drain_quiet();
        end
        // the RTC keeps triggering while the ADC is dead
        force `ACC_ADC.valid = 1'b0;
        wr(A_ALARM, 32'd1);
        wr(A_RTCCTRL, 32'h1);
        cyc(CONV_TIMEOUT * 3);
        release `ACC_ADC.valid;
        wr(A_RTCCTRL, 32'h0);
        rd(A_STATUS, d);
        chk_eq("#145 FIX-2: polling with a dead ADC sets STATUS[6]", 32'h1, {31'h0, d[6]});
        wr(A_ALARM, 32'd2);
        wr(A_RTCCTRL, 32'h1);
        wait_sample(6 * SEC, w, got);
        chk(got, "#145 FIX-2: autonomous sampling recovers after the ADC comes back", "sample", "none");
    endtask

    // ---- #145 FSM-STALE: a trigger soon after a sample stores a fresh conversion ---
    // The input is switched from code A to code B at the trigger: a sample from
    // a conversion that started before the trigger reads A.
    task automatic t_bug_fsm_stale();
        logic [31:0] v;
        int unsigned w, n_stale = 0, n_tot = 0;
        bit got;
        fast_tick();
        wr(A_RTCCTRL, 32'h0);
        wr(A_IRQEN, 32'h1);
        cyc(100);
        for (int d = 0; d < 140; d += 2) begin
            set_code(40);
            wr(A_TRIG, 32'h1);
            wait (IRQ === 1'b1);          // the first sample is in
            cyc(d);
            set_code(200);
            wr(A_TRIG, 32'h1);            // trigger soon after it
            rd(A_MEAS_LO, v);             // pop the first
            cyc(1500);
            rd(A_MEAS_LO, v);
            n_tot++;
            if (v < 190) begin
                n_stale++;
                if (n_stale <= 3)
                    $display("NOTE %s: trigger %0d cycles after a sample stored 0x%02h (old input 40, new 200)", tname, d, v);
            end
            wait_adc_idle(); drain_quiet();
        end
        chk_eq($sformatf("#145 FSM-STALE: every sample is from a conversion after its trigger (%0d triggers)", n_tot), 32'h0, n_stale);
        // the same with ADC_CAL changed at the trigger: the new setting applies
        begin
            int unsigned n_bad = 0, cs0;
            for (int d = 0; d < 120; d += 4) begin
                set_code(40);
                wr(A_TRIG, 32'h1);
                wait (IRQ === 1'b1);
                cyc(d);
                wr(A_CAL, 32'h1);
                cs0 = n_cmp_sampling;
                wr(A_TRIG, 32'h1);
                rd(A_MEAS_LO, v);           // pop the first sample: IRQ falls
                cyc(1500);                  // the calibration's sample raises it again
                wr(A_CAL, 32'h0);
                if (cmp_s_at_irq - cs0 < 20) begin
                    n_bad++;
                    if (n_bad <= 3)
                        $display("NOTE %s: ADC_CAL trigger %0d cycles after a sample: %0d calibration decisions before the sample", tname, d, cmp_s_at_irq - cs0);
                end
                wait_adc_idle(); drain_quiet();
            end
            chk_eq("#145 FSM-STALE: ADC_CAL set at a trigger soon after a sample applies to that trigger", 32'h0, n_bad);
        end
    endtask

    // ---- #145 FSM-STALE-2: after a timeout of a slow ADC, no stale sample ---
    // A slow ADC: the ADC's enable input is held low after the trigger and let
    // go at a swept time, so that the ADC starts late and its one conversion
    // ends at various times around the timeout, with the real timing of its
    // valid output. When it ends just before the timeout, while the enable is
    // still high, the ADC goes straight on into another conversion that
    // nobody asked for. The next trigger comes at once; the input is switched
    // from code A to code B as soon as every conversion started before that
    // trigger has taken its input (seen on the macro's sample pin), so the
    // triggered sample must read B.
    task automatic t_bug_fsm_stale2();
        logic [31:0] v, st;
        int unsigned n_stale = 0, n_tot = 0, n_tmo = 0, n_restart = 0, w;
        bit got, tmo, restarted;
        longint unsigned t_w, t_off;
        longint t_rel;
        fast_tick();
        wr(A_RTCCTRL, 32'h0);
        cyc(100);
        for (int dly = 140; dly >= 60; dly--) begin
            set_code(40);
            force `ACC_ADC.en = 1'b0;
            wr(A_TRIG, 32'h1);
            t_w = cycle;
            t_rel = longint'(t_w) + longint'(CONV_TIMEOUT) - longint'(dly);
            while (longint'(cycle) < t_rel) @(posedge PCLK);
            #1 release `ACC_ADC.en;
            while (`ACC_ADC.en === 1'b1) @(posedge PCLK);
            t_off = cycle;
            restarted = (t_lsample_rise + 12 >= t_off) && (t_lsample_rise <= t_off);
            wr(A_TRIG, 32'h1);                     // trigger again at once
            rd(A_STATUS, st);
            tmo = st[6];
            if (tmo) n_tmo++;
            if (tmo && restarted) n_restart++;
            while (`ACC_ADC.en !== 1'b1) @(posedge PCLK);
            // conversions started before this trigger take their input first
            while (`ACC_AFE.sample === 1'b1 && t_sample_rise < cycle) @(posedge PCLK);
            set_code(200);
            if (!tmo) begin                        // the slow conversion completed: its sample first
                wait_sample(3000, w, got);
                if (got) rd(A_MEAS_LO, v);
            end
            wait_sample(3000, w, got);
            if (got) rd(A_MEAS_LO, v);
            n_tot++;
            if (!got || int'(v) < 190) begin
                n_stale++;
                if (n_stale <= 3)
                    $display("NOTE %s: ADC enable let go %0d cycles before the timeout (timeout %0d, ADC restarted %0d): sample of the next trigger 0x%02h (old input 40, new 200), got %0d",
                             tname, dly, tmo, restarted, v, got);
            end
            wait_adc_idle(); drain_quiet();
            wr(A_FCLR, 32'h1);
        end
        $display("NOTE %s: %0d cases, %0d timed out, %0d of those with the ADC restarted at the timeout", tname, n_tot, n_tmo, n_restart);
        chk(n_restart >= 1, "#145 FSM-STALE-2: the sweep reaches the case (timeout with the ADC restarted)", ">= 1 case", $sformatf("%0d", n_restart));
        chk_eq($sformatf("#145 FSM-STALE-2: after a slow-ADC timeout the next trigger's sample is fresh (%0d cases)", n_tot), 32'h0, n_stale);
    endtask

    // =====================================================================
    // One test per bug fixed in pull requests #145 and #146 that the tests
    // above do not already have as a test of its own
    // =====================================================================

    // ---- #145 FIX-1: a changed alarm period applies at once ---------------
    task automatic t_bug_fix1();
        logic [31:0] d;
        int unsigned w; bit got;
        fast_tick();
        cyc(4 * SEC);
        set_code(77);
        wr(A_ALARM, 32'd40);
        cyc(2 * SEC);
        drain_quiet();
        cyc(SEC);
        rd(A_STATUS, d);
        chk_eq("#145 FIX-1: no sample 3 s into a 40 s period", 32'h0, d & 32'h3);
        wr(A_ALARM, 32'd2);                       // shorter: applies now
        wait_sample(6 * SEC, w, got);
        chk(got, "#145 FIX-1: a period cut from 40 s to 2 s gives a sample", "sample within 3 s", "none in 6 s");
        chk_range("#145 FIX-1: cycles from the change to that sample", SEC - 50, 3 * SEC + 300, longint'(w));
        drain_quiet();
        wr(A_ALARM, 32'd6);                       // longer: the 2 s alarm is replaced too
        wait_sample(4 * SEC, w, got);
        chk(!got, "#145 FIX-1: a period raised from 2 s to 6 s replaces the armed alarm (no sample within 4 s)",
            "no sample", $sformatf("sample after %0d cycles", w));
        wait_sample(4 * SEC, w, got);
        chk(got, "#145 FIX-1: ... and samples after the new period", "sample", "none");
        drain_quiet();
    endtask

    // ---- #145 FIX-3: firmware cannot stop the RTC counter -----------------
    task automatic t_bug_fix3();
        logic [31:0] a, b;
        int unsigned w; bit got;
        fast_tick();
        cyc(4 * SEC);
        wr(A_RTCCR, 32'h0);
        rd_chk("#145 FIX-3: RTCCR reads 1 after a write of 0", A_RTCCR, 32'h1);
        wr(A_RTCCR, 32'hFFFF_FFFE);
        rd_chk("#145 FIX-3: RTCCR reads 1 after a write with bit 0 clear", A_RTCCR, 32'h1);
        time_step(3, a, b);
        chk_eq("#145 FIX-3: the counter runs on", a + 3, b);
        wr(A_ALARM, 32'd2);
        drain_quiet();
        wait_sample(4 * SEC, w, got);
        chk(got, "#145 FIX-3: autonomous sampling carries on", "sample", "none");
    endtask

    // ---- #145 TMO-DIV: the timeout allows the slowest ADC clock --------------
    task automatic t_bug_tmo_div();
        logic [31:0] d;
        int unsigned w; bit got;
        fast_tick();
        wr(A_RTCCTRL, 32'h0);
        cyc(100);
        wr(A_CLKDIV, 32'd255); wr(A_SDIV, 32'd255);
        set_code(100);
        wr(A_TRIG, 32'h1);
        wait_sample(CONV_TIMEOUT + 20000, w, got);
        chk(got, "#145 TMO-DIV: a conversion at ADC_CLKDIV = ADC_SAMPLEDIV = 255 stores a sample", "sample", "none");
        wait_adc_idle();
        rd(A_STATUS, d);
        chk_eq("#145 TMO-DIV: ... without a timeout (STATUS[6])", 32'h0, {31'h0, d[6]});
        rd(A_MEAS_LO, d);
        chk_near("#145 TMO-DIV: ... with the right code", 100, int'(d), 1);
        wr(A_CAL, 32'h1);
        wr(A_TRIG, 32'h1);
        wait_sample(CONV_TIMEOUT + 20000, w, got);
        chk(got, "#145 TMO-DIV: a calibration at divider 255 stores a sample", "sample", "none");
        wait_adc_idle();
        rd(A_STATUS, d);
        chk_eq("#145 TMO-DIV: ... without a timeout (STATUS[6])", 32'h0, {31'h0, d[6]});
        wr(A_CAL, 32'h0); wr(A_CLKDIV, R_CLKDIV); wr(A_SDIV, R_SDIV);
        drain_quiet();
    endtask

    // ---- #146 CLK-STRB: the clock registers and IRQ_ENABLE follow the lanes ---
    task automatic t_bug_clk_strb();
        fast_tick();
        wr(A_RTCCTRL, 32'h0);
        wr(A_CLKDIV, 32'h0000_5500, 4'b0010);
        rd_chk("#146 CLK-STRB: ADC_CLKDIV unchanged by a lane-1 store", A_CLKDIV, R_CLKDIV);
        wr(A_CLKDIV, 32'h0909_0000, 4'b1100);
        rd_chk("#146 CLK-STRB: ADC_CLKDIV unchanged by a lane 2-3 store", A_CLKDIV, R_CLKDIV);
        wr(A_CLKDIV, 32'hFFFF_FF06, 4'b0001);
        rd_chk("#146 CLK-STRB: ADC_CLKDIV takes a lane-0 store", A_CLKDIV, 32'h6);
        wr(A_SDIV, 32'h0000_3300, 4'b0010);
        rd_chk("#146 CLK-STRB: ADC_SAMPLEDIV unchanged by a lane-1 store", A_SDIV, R_SDIV);
        wr(A_SDIV, 32'h0000_0011, 4'b0001);
        rd_chk("#146 CLK-STRB: ADC_SAMPLEDIV takes a lane-0 store", A_SDIV, 32'h11);
        wr(A_IRQEN, 32'h0303_0300, 4'b1110);
        rd_chk("#146 CLK-STRB: IRQ_ENABLE unchanged by a store without lane 0", A_IRQEN, 32'h0);
        wr(A_IRQEN, 32'h0000_0002, 4'b0001);
        rd_chk("#146 CLK-STRB: IRQ_ENABLE takes a lane-0 store", A_IRQEN, 32'h2);
        wr(A_PRESC, 32'h1122_3344);
        wr(A_PRESC, 32'hAA00_0000, 4'b1000);
        rd_chk("#146 CLK-STRB: RTC_PRESCALE: a lane-3 store changes lane 3 only", A_PRESC, 32'hAA22_3344);
        chk_eq("#146 CLK-STRB: the RTC_PRESCALE pin follows", 32'hAA22_3344, RTC_PRESCALE);
        wr(A_PRESC, P);
    endtask

    // ---- #145 F6: byte strobes on the other registers -----------------------
    task automatic t_bug_f6();
        logic [31:0] d, t1;
        fast_tick();
        wr(A_RTCCTRL, 32'h0);
        for (int i = 0; i < 3; i++) begin
            logic [15:0] a;
            a = (i == 0) ? A_PLL : (i == 1) ? A_AMUX : A_ALARM;
            wr(a, 32'h1122_3344);
            wr(a, 32'hAABB_CCDD, 4'b0010);
            rd_chk($sformatf("#145 F6: 0x%03h: a byte store changes its lane only", a), a, 32'h1122_CC44);
            wr(a, 32'hAABB_CCDD, 4'b1100);
            rd_chk($sformatf("#145 F6: 0x%03h: a halfword store changes its lanes only", a), a, 32'hAABB_CC44);
        end
        wr(A_ALARM, 32'd5);
        wr(A_CAL, 32'h0101_0101, 4'b1110);
        rd_chk("#145 F6: ADC_CAL needs lane 0", A_CAL, 32'h0);
        wr(A_RTCCTRL, 32'h0101_0101, 4'b1110);
        rd_chk("#145 F6: RTC_CTRL needs lane 0", A_RTCCTRL, 32'h0);
        set_code(100);
        wr(A_TRIG, 32'h0101_0101, 4'b1110);
        cyc(1000);
        rd(A_STATUS, d);
        chk_eq("#145 F6: ADC_TRIGGER needs lane 0", 32'h0, {30'h0, d[1:0]});
        wr(A_TRIG, 32'h1);
        cyc(1000);
        wr(A_FCLR, 32'h0, 4'b0100);
        cyc(3);
        rd(A_STATUS, d);
        chk_eq("#145 F6: FIFO_CLEAR acts on any lane", 32'h0, {30'h0, d[1:0]});
        cyc(3 * SEC);
        wr(A_RTCLR, 32'd5000, 4'b0011);
        chk(!last_err, "#145 F6: a sub-word RTC write completes without an error", "PSLVERR 0", "PSLVERR 1");
        cyc(2 * SEC);
        rd(A_RTCDR, t1);
        chk(t1 < 32'd1000, "#145 F6: a sub-word RTC write is dropped (time not loaded)", "RTCDR < 1000", $sformatf("%0d", t1));
    endtask

    // ---- #145 F8-OFFSET0/1: alarm periods 0 and 1 keep sampling -------------
    int unsigned f8_off [2] = '{0, 1};
    task automatic t_bug_f8();
        int nd; logic [7:0] a, b;
        fast_tick();
        cyc(4 * SEC);
        set_code(60);
        foreach (f8_off[i]) begin
            wr(A_ALARM, f8_off[i]);
            cyc(SEC);
            drain_quiet();
            cyc(10 * SEC);
            drain(nd, a, b);
            chk_range($sformatf("#145 F8-OFFSET%0d: samples in 10 s with an alarm period of %0d (one per second)", f8_off[i], f8_off[i]),
                      9, 11, longint'(nd));
        end
    endtask

    // ---- #145 RTCLR-FWD: moving the time or the match never stops sampling ----
    task automatic t_bug_rtclr_fwd();
        logic [31:0] now;
        int unsigned w; bit got;
        fast_tick();
        cyc(4 * SEC);
        set_code(60);
        wr(A_ALARM, 32'd3);
        wait_sample(5 * SEC, w, got);
        drain_quiet();
        rd(A_RTCDR, now);
        wr(A_RTCLR, now + 32'd100);
        wait_sample(6 * SEC, w, got);
        chk(got, "#145 RTCLR-FWD: the RTC set past the armed alarm: sampling within period + 1 s", "sample", "none");
        chk(w <= 4 * SEC + 300, "#145 RTCLR-FWD: ... within period + 1 s", $sformatf("<= %0d cycles", 4 * SEC + 300), $sformatf("%0d", w));
        drain_quiet();
        rd(A_RTCDR, now);
        wr(A_RTCLR, now - 32'd1000);
        wait_sample(6 * SEC, w, got);
        chk(got, "#145 RTCLR-FWD: the RTC set back 1000 s: sampling within period + 1 s", "sample", "none");
        chk(w <= 4 * SEC + 300, "#145 RTCLR-FWD: ... within period + 1 s", $sformatf("<= %0d cycles", 4 * SEC + 300), $sformatf("%0d", w));
        drain_quiet();
        rd(A_RTCDR, now);
        wr(A_RTCMR, now - 32'd2);
        wait_sample(6 * SEC, w, got);
        chk(got, "#145 RTCLR-FWD: RTCMR written in the past: sampling within period + 1 s", "sample", "none");
        drain_quiet();
    endtask

    // ---- #145 F18: an empty FIFO reads 0, not a stale sample -----------------
    task automatic t_bug_f18();
        logic [31:0] v; bit got;
        fast_tick();
        wr(A_RTCCTRL, 32'h0);
        cyc(100);
        manual_sample(99, v, got);
        chk_near("#145 F18: the sample", 99, int'(v), 1);
        rd_chk("#145 F18: the FIFO drained, MEASUREMENT_LO reads 0 (not the old sample)", A_MEAS_LO, 32'h0);
        set_code(150); wr(A_TRIG, 32'h1); cyc(600);
        wr(A_FCLR, 32'h1); cyc(3);
        rd_chk("#145 F18: after FIFO_CLEAR, MEASUREMENT_LO reads 0 (not the cleared sample)", A_MEAS_LO, 32'h0);
        sys_reset();
        rd_chk("#145 F18: after a system reset, MEASUREMENT_LO reads 0", A_MEAS_LO, 32'h0);
    endtask

    // ---- random firmware traffic with a register shadow --------------------
    // xorshift32, so the sequence is the same in every simulator
    logic [31:0] rs = 32'h1234_5679;
    function automatic logic [31:0] rnd();
        rs = rs ^ (rs << 13); rs = rs ^ (rs >> 17); rs = rs ^ (rs << 5);
        return rs;
    endfunction
    task automatic t_soak();
        logic [31:0] d, st, t_prev, t_now, sh_pll, sh_amux, v, m;
        logic [1:0]  sh_irqen;
        logic [3:0]  sb;
        longint unsigned c_prev;
        int unsigned n_bad_reg = 0, n_bad_val = 0, n_bad_st = 0, n_bad_rtc = 0, n_pop = 0, n_ops = 0;
        int unsigned w, sd, n_lag = 0;
        longint      t_base;
        bit got;
        if ($value$plusargs("seed=%d", sd)) rs = sd ^ 32'h1234_5679;
        fast_tick();
        cyc(4 * SEC);
        drain_quiet();
        set_code(77);
        wr(A_ALARM, 32'd1);
        sh_pll = 32'h0; sh_amux = 32'h0; sh_irqen = 2'b00;
        after_tick(500);
        rd(A_RTCDR, t_prev); c_prev = cycle;
        t_base = longint'(t_prev) - longint'(n_ticks);
        max_rtc_waits = 0;
        st = 32'h0;
        repeat (6000) begin
            int unsigned r;
            r = rnd() % 100;
            n_ops++;
            if (r < 22) begin                                   // STATUS
                rd(A_STATUS, st);
                if (st[31:9] != 0 || st[1:0] == 2'b11) begin
                    n_bad_st++;
                    if (n_bad_st <= 3) $display("NOTE %s: STATUS 0x%08h", tname, st);
                end
            end else if (r < 38) begin                          // pop when STATUS said a sample is there
                if (st[1:0] != 2'b00) begin
                    rd(A_MEAS_LO, v);
                    n_pop++;
                    if (v[31:8] != 0 || (int'(v) < 76 || int'(v) > 78)) begin
                        n_bad_val++;
                        if (n_bad_val <= 3) $display("NOTE %s: popped 0x%08h, input code 77", tname, v);
                    end
                    st = 32'h0;                                 // unknown now: read STATUS again first
                end
            end else if (r < 48) begin                          // the time, against the ticks
                longint lo, hi;
                rd(A_RTCDR, t_now);
                if (verbose) $display("TRACE RTCDR %0d at cycle %0d waits %0d", t_now, cycle, last_waits);
                // never ahead of the ticks given, never back, at most one
                // tick behind (two within 20 cycles of a tick)
                hi = t_base + longint'(n_ticks);
                lo = hi - ((cycle - t_tick < 20) ? 2 : 1);
                if (t_now < t_prev || longint'(t_now) > hi || longint'(t_now) < lo) begin
                    n_bad_rtc++;
                    if (n_bad_rtc <= 3) $display("NOTE %s: RTCDR %0d (previous read %0d, %0d cycles before), expected %0d..%0d from the ticks", tname, t_now, t_prev, cycle - c_prev, lo, hi);
                end
                if (longint'(t_now) < lo + 1) n_lag++;
                t_prev = t_now; c_prev = cycle;
            end else if (r < 52) begin
                wr(A_ALARM, 1 + rnd() % 3);
            end else if (r < 56) begin
                wr(A_RTCCTRL, rnd() % 2);
            end else if (r < 61) begin
                wr(A_TRIG, 32'h1);
            end else if (r < 63) begin
                wr(A_FCLR, 32'h1); st = 32'h0;
            end else if (r < 67) begin
                sh_irqen = rnd() % 4;
                wr(A_IRQEN, sh_irqen);
            end else if (r < 75) begin                          // read a register and compare with the shadow
                case (rnd() % 7)
                    0: begin rd(A_PLL, d);  m = sh_pll;  end
                    1: begin rd(A_AMUX, d); m = sh_amux; end
                    2: begin rd(A_IRQEN, d); m = {30'h0, sh_irqen}; end
                    3: begin rd(A_CLKDIV, d); m = R_CLKDIV; end
                    4: begin rd(A_SDIV, d); m = R_SDIV; end
                    5: begin rd(A_CAL, d); m = 32'h0; end
                    default: begin rd(A_PRESC, d); m = P; end
                endcase
                if (d !== m) begin
                    n_bad_reg++;
                    if (n_bad_reg <= 3) $display("NOTE %s: register read 0x%08h, shadow 0x%08h", tname, d, m);
                end
            end else if (r < 82) begin                          // strobed writes to the 32-bit registers
                v = rnd(); sb = rnd() % 16;
                if (rnd() % 2) begin
                    wr(A_PLL, v, sb);
                    for (int b = 0; b < 4; b++) if (sb[b]) sh_pll[8*b +: 8] = v[8*b +: 8];
                end else begin
                    wr(A_AMUX, v, sb);
                    for (int b = 0; b < 4; b++) if (sb[b]) sh_amux[8*b +: 8] = v[8*b +: 8];
                end
            end else if (r < 86) begin                          // the RTC window
                rd(A_RTCCR, d);
                if (d !== 32'h1) begin
                    n_bad_rtc++;
                    if (n_bad_rtc <= 3) $display("NOTE %s: RTCCR read 0x%08h", tname, d);
                end
            end else if (r < 90) begin                          // writes to offsets with no register
                wr(unm_a[rnd() % 9], rnd());
            end else begin
                cyc(rnd() % 300);
            end
        end
        chk_eq($sformatf("soak: STATUS never shows reserved bits or FIFO state 11 (%0d ops)", n_ops), 32'h0, n_bad_st);
        chk_eq($sformatf("soak: every popped sample has the input's code (%0d pops)", n_pop), 32'h0, n_bad_val);
        chk_eq("soak: registers read back as written (byte strobes included)", 32'h0, n_bad_reg);
        chk_eq("soak: the RTC time follows the ticks (never ahead, never back, at most a tick behind), RTCCR reads 1", 32'h0, n_bad_rtc);
        if (n_lag) $display("NOTE %s: %0d RTCDR reads were a tick behind (more than 20 cycles after the tick)", tname, n_lag);
        chk(n_pop >= 50, "soak: samples flow under traffic", ">= 50 pops", $sformatf("%0d", n_pop));
        chk(max_rtc_waits <= 13, "soak: RTC accesses stall at most 13 cycles", "<= 13", $sformatf("%0d", max_rtc_waits));
        // and it still samples on time afterwards
        wr(A_FCLR, 32'h1); wr(A_ALARM, 32'd2); wr(A_RTCCTRL, 32'h1);
        wait_sample(4 * SEC, w, got);
        chk(got, "soak: autonomous sampling afterwards", "sample within 4 s", "none");
    endtask

    // ---- resets at random moments ---------------------------------------
    task automatic t_reset_storm();
        logic [31:0] d, a, b;
        int unsigned n_bad_rst = 0, n_back = 0, w;
        bit got;
        fast_tick();
        cyc(4 * SEC);
        set_code(150);
        for (int k = 0; k < 40; k++) begin
            int unsigned r;
            wr(A_ALARM, 32'd1);
            wr(A_IRQEN, 32'h3);
            wr(A_PLL, 32'hFFFF_FFFF);
            if (rnd() % 2) wr(A_TRIG, 32'h1);
            cyc(rnd() % (2 * SEC));
            rd(A_RTCDR, a);
            r = rnd() % 8;
            if (r == 0) begin                                 // power-on reset of the RTC side alone
                por_only(1 + rnd() % 20);
                wr(A_PRESC, P);
            end else begin                                    // system reset
                sys_reset(1 + rnd() % 20);
                wr(A_PRESC, P);
                rd(A_RTCDR, b);
                if (b < a) begin
                    n_back++;
                    if (n_back <= 3) $display("NOTE %s: RTCDR %0d before a system reset, %0d after", tname, a, b);
                end
            end
            if (r != 0) begin                                 // the system reset's registers
                chk(IRQ === 1'b0, $sformatf("system reset %0d: IRQ low after it", k), "0", $sformatf("%b", IRQ));
                rd(A_PLL, d);   if (d !== 32'h0)   n_bad_rst++;
                rd(A_ALARM, d); if (d !== R_ALARM) n_bad_rst++;
                rd(A_IRQEN, d); if (d !== 32'h0)   n_bad_rst++;
                rd(A_STATUS, d); if (d[4:0] !== 5'h0 || d[6] !== 1'b0) n_bad_rst++;
            end
        end
        chk_eq("reset storm: registers at their reset values after every system reset", 32'h0, n_bad_rst);
        chk_eq("reset storm: the RTC time never goes back over a system reset", 32'h0, n_back);
        cyc(3 * SEC);
        time_step(3, a, b);
        chk_eq("reset storm: the RTC counts afterwards", a + 3, b);
        drain_quiet();
        wait_sample(7 * SEC, w, got);
        chk(got, "reset storm: autonomous sampling afterwards", "sample within the default period + 1 s", "none");
        rd(A_MEAS_LO, d);
        chk_near("reset storm: sample value afterwards", 150, int'(d), 1);
    endtask

    // =====================================================================
    initial begin
        if (!$value$plusargs("test=%s", tname)) tname = "regmap_reset";
        verbose = $test$plusargs("acc_verbose");
        power_on();
        case (tname)
            "regmap_reset":   t_regmap_reset();
            "regmap_rw":      t_regmap_rw();
            "strobes":        t_strobes();
            "addr_alias":     t_addr_alias();
            "poll_sequence":  t_poll_sequence();
            "alarm_change":   t_alarm_change();
            "poll_enable":    t_poll_enable();
            "manual":         t_manual();
            "fifo":           t_fifo();
            "irq":            t_irq();
            "clock_regs":     t_clock_regs();
            "calibration":    t_calibration();
            "reset_sys":      t_reset_sys();
            "reset_por":      t_reset_por();
            "rtc_time":       t_rtc_time();
            "rtc_pl031":      t_rtc_pl031();
            "rtc_stall":      t_rtc_stall();
            "bug_rtc_npor":   t_bug_rtc_npor();
            "bug_rtc_npor2":  t_bug_rtc_npor2();
            "bug_rtc_rstrel": t_bug_rtc_rstrel();
            "bug_fix4":       t_bug_fix4();
            "bug_fix2":       t_bug_fix2();
            "bug_fsm_stale":  t_bug_fsm_stale();
            "bug_fsm_stale2": t_bug_fsm_stale2();
            "bug_fix1":       t_bug_fix1();
            "bug_fix3":       t_bug_fix3();
            "bug_tmo_div":    t_bug_tmo_div();
            "bug_clk_strb":   t_bug_clk_strb();
            "bug_f5":         t_addr_alias();
            "bug_f6":         t_bug_f6();
            "bug_f8":         t_bug_f8();
            "bug_rtclr_fwd":  t_bug_rtclr_fwd();
            "bug_f18":        t_bug_f18();
            "soak":           t_soak();
            "reset_storm":    t_reset_storm();
            default: chk(0, "known test name", "a test of acc_tb", tname);
        endcase
        // in every test: no access ever answered with an error, and the
        // wrapper's own registers never inserted a wait state
        chk(n_slverr == 0, "in the whole test: no PSLVERR", "0", $sformatf("%0d", n_slverr));
        chk(n_wrap_waits == 0, "in the whole test: no wait state outside the RTC window", "0", $sformatf("%0d", n_wrap_waits));
        if (NADC > 1)
            chk(n_lane_bad == 0, $sformatf("in the whole test: in every sample word read (%0d) each other lane holds its own converter's code", n_lane_words),
                "0 wrong lanes", $sformatf("%0d", n_lane_bad));
        $display("=== ACC %s: %0d PASSED, %0d FAILED ===", tname, n_pass, n_fail);
        $finish;
    end

    // overall limit: 40 M cycles
    initial begin
        #(400_000_000);
        $display("FAIL [%0t] %s: test finishes: expected within 40M cycles, actual timeout", $time, tname);
        $display("=== ACC %s: %0d PASSED, %0d FAILED ===", tname, n_pass, n_fail + 1);
        $finish;
    end
endmodule
