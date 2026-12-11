`timescale 1ns/1ps
// =============================================================================
// sens_2nd_tb.sv - the two sensing peripherals as the subsystem holds them
// (accelerator_subsystem with ADC2ND = 1): the first (adc_apb_wrapper_rev2,
// four converters, 16 address bits) and the second (adc_apb_wrapper_2nd, two
// converters each on an input pair of its own, off at reset, at 0x1000) behind
// one APB port (sens_apb_split). Beside them u_ref: the first peripheral alone
// on the same bus, as the chip has it without the second.
//
// Each of the six converters' behavioural macros converts its own DC input
// (converter k of six: vinp - vinn = -0.6 + 0.24 k V; the second peripheral's
// two are k = 4 and 5), so every converter gives a different code.
//
//   2ND-1  reset: the second peripheral's registers read the first's reset
//          values at 0x1000 + offset, except adc_inst_num (2) and adc_inst_en
//          (0: no converter takes part until firmware enables it).
//   2ND-2  off costs nothing: a trigger of the second peripheral, with no
//          converter enabled, ends in the conversion timeout and stores
//          nothing; its converters never sample, their comparator clocks never
//          rise, they never leave sWait.
//   2ND-3  the window: of the sixteen 4 kbyte windows only 0x1000 reaches the
//          second peripheral; the others read as the first peripheral alone
//          does. The two peripherals' registers are separate.
//   2ND-4  six converters, six inputs: each lane of each peripheral's sample is
//          the code of that converter's own input (within 3 codes of the ideal
//          code). A trigger of one peripheral stores nothing in the other; the
//          two ADC clocks have their own dividers.
//   2ND-5  the input pairs: with every pattern on the eight input wires, each
//          macro's vp/vn pins carry its own pair: the first peripheral's
//          converters 0, 1 pair 0 and 2, 3 pair 1 (as today), the second's
//          converter 0 its pair 0 and converter 1 its pair 1 (the subsystem
//          gives the second peripheral pairs 2 and 3 of the chip).
//   2ND-6  the second peripheral's interrupt is its own (IRQ_B with its FIFO,
//          the first's IRQ stays low), and its instance reset, calibration and
//          enable mask act on its converters alone.
//   2ND-7  wait states pass the split: with the second peripheral polling on
//          its own, reads of its RTC are stalled now and then (the RTC control
//          is busy arming the next alarm); the bridge sees every one of those
//          wait states, and the time read never runs backwards. Meanwhile its
//          own alarm goes on storing samples (never more than two RTC seconds
//          apart under that traffic). The same for the first peripheral's wait
//          states.
//   2ND-8  left alone, the second peripheral samples on its own alarm: with a
//          period of two RTC seconds and no bus traffic, a sample every two
//          seconds exactly (after the one that a held alarm gives at once when
//          polling is turned on), and nothing in the first peripheral (polling
//          off).
// RTC_FT = 1 when the second peripheral's RTC control is the first team's
// (mk_2nd.py's RTC "first_team"; the makefile passes it): its time may then be
// a few ticks apart from the first peripheral's, which is all that differs here.
//   ALWAYS the first peripheral behind the split is the first peripheral
//          alone: in every cycle of the whole run its registers, state machine,
//          FIFO, ADC clock, results and interrupt equal u_ref's, and for every
//          address outside the second's window the bus answer (PRDATA, PREADY,
//          PSLVERR) equals u_ref's. Inside the window u_ref reads 0 and is
//          ready: the window was unused.
// The SVA (sensing_assertions.sv, and its binds retargeted to the second
// peripheral's modules by the makefile) check all three wrappers.
//
// Ends with "=== SENS-2ND: P PASSED, F FAILED ===".
// =============================================================================
module sens_2nd_tb #(
    parameter int          ADC_CLK_DIV = 4,
    parameter logic [3:0]  EN_RESET    = 4'b0000,  // the second peripheral's ADC_INST_EN_RESET
    parameter int          RTC_FT      = 0         // 1: its RTC control is the first team's
);
    localparam logic [15:0] BASE2 = 16'h1000;
    localparam logic [15:0]
        A_STATUS = 16'h004, A_MEAS_HI = 16'h008, A_MEAS_LO = 16'h00C, A_PLL = 16'h100, A_AMUX = 16'h104,
        A_TRIG = 16'h108, A_CAL = 16'h10C, A_CLKDIV = 16'h110, A_SAMPLEDIV = 16'h114, A_IRQEN = 16'h118,
        A_INST_EN = 16'h11C, A_INST_NUM = 16'h120, A_INST_RST = 16'h124,
        A_TRIMA = 16'h130, A_TRIMB = 16'h134, A_TRIMA_OVR = 16'h138, A_TRIMB_OVR = 16'h13C, A_TRIM_OVR = 16'h140,
        A_RTCDR = 16'h200, A_FCLR = 16'h220, A_ALARM = 16'h224, A_RTCCTRL = 16'h228, A_PRESC = 16'h22C;
    localparam logic [2:0] F_IDLE = 3'd0, F_TMO = 3'd7;

    // ------------------------------------------------------------- the bus
    logic          PCLK = 1'b0, CLK1HZ = 1'b0, PRESETn = 1'b0, nPOR = 1'b0;
    logic          PSEL = 1'b0, PENABLE = 1'b0, PWRITE = 1'b0;
    logic [15:0]   PADDR = '0;
    logic [31:0]   PWDATA = '0;
    logic [3:0]    PSTRB = 4'h0;
    logic [3:0]    vinp = 4'b0000, vinn = 4'b0000;     // the chip's four input pairs
    wire  [31:0]   PRDATA, PRDATA_A, PRDATA_B, PRDATA_R;
    wire           PREADY, PSLVERR, PREADY_A, PSLVERR_A, PREADY_B, PSLVERR_B, PREADY_R, PSLVERR_R;
    wire           PSEL_B, PENABLE_B, IRQ_A, IRQ_B, IRQ_R;
    wire  [31:0]   PRESC_A, PRESC_R;

    // as accelerator_subsystem connects them
    sens_apb_split #(.ADDR_WIDTH(16), .DATA_WIDTH(32)) u_split (
        .PSEL(PSEL), .PENABLE(PENABLE), .PADDR(PADDR), .PRDATA(PRDATA), .PREADY(PREADY), .PSLVERR(PSLVERR),
        .PRDATA_A(PRDATA_A), .PREADY_A(PREADY_A), .PSLVERR_A(PSLVERR_A),
        .PSEL_B(PSEL_B), .PENABLE_B(PENABLE_B), .PRDATA_B(PRDATA_B), .PREADY_B(PREADY_B), .PSLVERR_B(PSLVERR_B));

    adc_apb_wrapper_rev2 #(.ADDR_WIDTH(16), .DATA_WIDTH(32), .ADC_CLK_DIV(ADC_CLK_DIV), .NUM_ADC_INSTANCES(4)) u_first (
        .PCLK(PCLK), .CLK1HZ(CLK1HZ), .RTC_PRESCALE(PRESC_A), .PRESETn(PRESETn), .nPOR(nPOR),
        .PSEL(PSEL), .PADDR(PADDR), .PENABLE(PENABLE), .PWRITE(PWRITE),
        .PWDATA(PWDATA), .PRDATA(PRDATA_A), .PREADY(PREADY_A), .PSLVERR(PSLVERR_A),
        .APBACTIVE(1'b1), .PPROT(3'b001), .PSTRB(PSTRB), .IRQ(IRQ_A),
        .ADC_VINP(vinp[1:0]), .ADC_VINN(vinn[1:0]));

    adc_apb_wrapper_2nd #(.ADDR_WIDTH(12), .DATA_WIDTH(32), .ADC_CLK_DIV(ADC_CLK_DIV), .NUM_ADC_INSTANCES(2),
                          .ADC_INST_EN_RESET(EN_RESET)) u_second (
        .PCLK(PCLK), .CLK1HZ(CLK1HZ), .RTC_PRESCALE(), .PRESETn(PRESETn), .nPOR(nPOR),
        .PSEL(PSEL_B), .PADDR(PADDR[11:0]), .PENABLE(PENABLE_B), .PWRITE(PWRITE),
        .PWDATA(PWDATA), .PRDATA(PRDATA_B), .PREADY(PREADY_B), .PSLVERR(PSLVERR_B),
        .APBACTIVE(1'b1), .PPROT(3'b001), .PSTRB(PSTRB), .IRQ(IRQ_B),
        .ADC_VINP(vinp[3:2]), .ADC_VINN(vinn[3:2]));

    // the first peripheral alone, as the chip has it without the second
    adc_apb_wrapper_rev2 #(.ADDR_WIDTH(16), .DATA_WIDTH(32), .ADC_CLK_DIV(ADC_CLK_DIV), .NUM_ADC_INSTANCES(4)) u_ref (
        .PCLK(PCLK), .CLK1HZ(CLK1HZ), .RTC_PRESCALE(PRESC_R), .PRESETn(PRESETn), .nPOR(nPOR),
        .PSEL(PSEL), .PADDR(PADDR), .PENABLE(PENABLE), .PWRITE(PWRITE),
        .PWDATA(PWDATA), .PRDATA(PRDATA_R), .PREADY(PREADY_R), .PSLVERR(PSLVERR_R),
        .APBACTIVE(1'b1), .PPROT(3'b001), .PSTRB(PSTRB), .IRQ(IRQ_R),
        .ADC_VINP(vinp[1:0]), .ADC_VINN(vinn[1:0]));

    always #5 PCLK = ~PCLK;
    always #2000 CLK1HZ = ~CLK1HZ;     // 400 PCLK per RTC "second"

    // ------------------------------------------------------ the macro models
    // Converter k of six: k = 0..3 the first peripheral's (and u_ref's), 4 and 5
    // the second's. sar_macro is the model itself, sar_macro_hv holds it as
    // u_core; the macro of instance i > 0 is in the block \g_adc[i] .
    function automatic real vdc0(input int k); return -0.6 + 0.24 * k; endfunction
    initial begin
        #1;
        u_first.u_adc.u_afe.mode = 2;                     u_first.u_adc.u_afe.vdc = vdc0(0);
        u_first.u_adc.\g_adc[1] .u_afe.u_core.mode = 2;   u_first.u_adc.\g_adc[1] .u_afe.u_core.vdc = vdc0(1);
        u_first.u_adc.\g_adc[2] .u_afe.mode = 2;          u_first.u_adc.\g_adc[2] .u_afe.vdc = vdc0(2);
        u_first.u_adc.\g_adc[3] .u_afe.u_core.mode = 2;   u_first.u_adc.\g_adc[3] .u_afe.u_core.vdc = vdc0(3);
        u_ref.u_adc.u_afe.mode = 2;                       u_ref.u_adc.u_afe.vdc = vdc0(0);
        u_ref.u_adc.\g_adc[1] .u_afe.u_core.mode = 2;     u_ref.u_adc.\g_adc[1] .u_afe.u_core.vdc = vdc0(1);
        u_ref.u_adc.\g_adc[2] .u_afe.mode = 2;            u_ref.u_adc.\g_adc[2] .u_afe.vdc = vdc0(2);
        u_ref.u_adc.\g_adc[3] .u_afe.u_core.mode = 2;     u_ref.u_adc.\g_adc[3] .u_afe.u_core.vdc = vdc0(3);
        u_second.u_adc.u_afe.u_core.mode = 2;             u_second.u_adc.u_afe.u_core.vdc = vdc0(4);
        u_second.u_adc.\g_adc[1] .u_afe.u_core.mode = 2;  u_second.u_adc.\g_adc[1] .u_afe.u_core.vdc = vdc0(5);
    end
    // the ideal code of a differential input (reference 1.8 V)
    function automatic int ideal(input real v);
        int c;
        c = int'($floor((v / 3.6 + 0.5) * 256.0));
        return (c < 0) ? 0 : (c > 255) ? 255 : c;
    endfunction
    function automatic int absdiff(input int a, input int b); return (a > b) ? a - b : b - a; endfunction

    // the analog pins of the six macros (the model ignores them; the wiring is checked on them)
    wire [5:0] pin_vp = {u_second.u_adc.\g_adc[1] .u_afe.vp, u_second.u_adc.u_afe.vp,
                         u_first.u_adc.\g_adc[3] .u_afe.vp, u_first.u_adc.\g_adc[2] .u_afe.vp,
                         u_first.u_adc.\g_adc[1] .u_afe.vp, u_first.u_adc.u_afe.vp};
    wire [5:0] pin_vn = {u_second.u_adc.\g_adc[1] .u_afe.vn, u_second.u_adc.u_afe.vn,
                         u_first.u_adc.\g_adc[3] .u_afe.vn, u_first.u_adc.\g_adc[2] .u_afe.vn,
                         u_first.u_adc.\g_adc[1] .u_afe.vn, u_first.u_adc.u_afe.vn};

    // ------------------------------------------------------------ checking
    int pass_count = 0, fail_count = 0;
    function automatic void check(input bit c, input string name);
        if (c) pass_count++;
        else begin fail_count++; $display("FAIL [%0t] %s", $time, name); end
    endfunction

    // ----------------------------------------------------------- APB master
    logic [31:0] rdat;
    task automatic xfer(input bit wr, input logic [15:0] a, input logic [31:0] d, input logic [3:0] strb);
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
    task automatic wr(input logic [15:0] a, input logic [31:0] d); xfer(1'b1, a, d, 4'hF); endtask
    task automatic rd(input logic [15:0] a, output logic [31:0] d); xfer(1'b0, a, 32'h0, 4'h0); d = rdat; endtask
    task automatic cyc(input int n); repeat (n) @(posedge PCLK); #1; endtask

    // ------------------------------------------------------- scoreboards
    // ALWAYS: the first peripheral behind the split against the first alone
    int unsigned n_cmp = 0, n_cmp_bad = 0, n_win = 0, n_win_bad = 0;
    wire in_window = (PADDR[15:12] == 4'h1);
    always @(negedge PCLK) if (PRESETn) begin
        n_cmp++;
        if ({u_first.status_reg, u_first.pll_reg, u_first.amux_reg, u_first.cal_reg, u_first.adc_clkdiv_reg,
             u_first.adc_samplediv_reg, u_first.irq_enable_reg, u_first.alarm_offset_reg, u_first.poll_enable_reg,
             u_first.adc_inst_en_reg, u_first.adc_inst_rst_reg, u_first.trima_ovr_reg, u_first.trimb_ovr_reg,
             u_first.trim_ovr_reg, u_first.rtc_prescale_reg, u_first.adc_mac_trima, u_first.adc_mac_trimb,
             u_first.manual_trig, u_first.fifo_clear, u_first.fifo_rd_en, u_first.adc_sample, u_first.u_fifo.count,
             u_first.fifo_data_out, u_first.u_ctrl.state, u_first.u_rtc.state, u_first.adc_en, u_first.fifo_write_en,
             u_first.rtc_trig, u_first.u_adc.sar_clk, u_first.u_adc.valid, u_first.u_adc.result, IRQ_A, PRESC_A,
             PRDATA_A, PREADY_A, PSLVERR_A} !==
            {u_ref.status_reg, u_ref.pll_reg, u_ref.amux_reg, u_ref.cal_reg, u_ref.adc_clkdiv_reg,
             u_ref.adc_samplediv_reg, u_ref.irq_enable_reg, u_ref.alarm_offset_reg, u_ref.poll_enable_reg,
             u_ref.adc_inst_en_reg, u_ref.adc_inst_rst_reg, u_ref.trima_ovr_reg, u_ref.trimb_ovr_reg,
             u_ref.trim_ovr_reg, u_ref.rtc_prescale_reg, u_ref.adc_mac_trima, u_ref.adc_mac_trimb,
             u_ref.manual_trig, u_ref.fifo_clear, u_ref.fifo_rd_en, u_ref.adc_sample, u_ref.u_fifo.count,
             u_ref.fifo_data_out, u_ref.u_ctrl.state, u_ref.u_rtc.state, u_ref.adc_en, u_ref.fifo_write_en,
             u_ref.rtc_trig, u_ref.u_adc.sar_clk, u_ref.u_adc.valid, u_ref.u_adc.result, IRQ_R, PRESC_R,
             PRDATA_R, PREADY_R, PSLVERR_R}) begin
            n_cmp_bad++;
            if (n_cmp_bad <= 5) $display("FAIL [%0t] the first peripheral differs from the first alone (PADDR 0x%04h PSEL %b)", $time, PADDR, PSEL);
        end
        if (!in_window) begin
            // the bus answer outside the second's window is the first peripheral's
            if (PRDATA !== PRDATA_R || PREADY !== PREADY_R || PSLVERR !== PSLVERR_R) begin
                n_cmp_bad++;
                if (n_cmp_bad <= 5) $display("FAIL [%0t] bus answer at 0x%04h: PRDATA %08h/%08h PREADY %b/%b PSLVERR %b/%b",
                                             $time, PADDR, PRDATA, PRDATA_R, PREADY, PREADY_R, PSLVERR, PSLVERR_R);
            end
        end else if (PSEL) begin
            // inside it the first peripheral alone has nothing: reads 0, ready, no error
            n_win++;
            if (PRDATA_R !== 32'h0 || PREADY_R !== 1'b1 || PSLVERR_R !== 1'b0) begin
                n_win_bad++;
                if (n_win_bad <= 5) $display("FAIL [%0t] the first peripheral alone answers at 0x%04h: %08h ready %b", $time, PADDR, PRDATA_R, PREADY_R);
            end
        end
    end

    // The second peripheral's converters: results, sampling phases, comparator
    // clock edges, and whether one left sWait once there
    logic [7:0]  res2 [2];
    int unsigned n_samp2 [2], n_clkc2 [2], n_left2 [2];
    logic [1:0]  seen_wait2 = '0;
    for (genvar k = 0; k < 2; k++) begin : g_sb2
        initial begin res2[k] = 8'h00; n_samp2[k] = 0; n_clkc2[k] = 0; n_left2[k] = 0; end
        always @(posedge u_second.u_adc.inst_valid[k]) begin #0.1; res2[k] = u_second.u_adc.inst_result[8*k +: 8]; end
        always @(posedge u_second.u_adc.inst_sample[k]) n_samp2[k]++;
        always @(posedge u_second.u_adc.inst_clkc[k])   n_clkc2[k]++;
        always @(posedge u_second.u_adc.sar_clk) if (PRESETn) begin
            if (u_second.u_adc.inst_wait[k]) seen_wait2[k] <= 1'b1;
            else if (seen_wait2[k])          n_left2[k]++;
        end
    end
    int unsigned n_push1 = 0, n_push2 = 0, n_irq_a = 0;
    // the spacing of the second peripheral's pushes while gap_on (its polling: 2ND-7)
    bit  gap_on = 1'b0;
    int unsigned gap_n = 0, gap_skip = 0;       // pushes since gap_on; gaps left out at the start
    time t_push2 = 0, gap_min = 0, gap_max = 0;
    always @(posedge PCLK) if (PRESETn) begin
        if (u_first.fifo_write_en)  n_push1++;
        if (u_second.fifo_write_en) begin
            n_push2++;
            if (gap_on) gap_n++;
            if (gap_on && t_push2 != 0 && gap_n > 1 + gap_skip) begin
                if (gap_min == 0 || $time - t_push2 < gap_min) gap_min = $time - t_push2;
                if ($time - t_push2 > gap_max) gap_max = $time - t_push2;
            end
            t_push2 = gap_on ? $time : 0;
        end
        if (IRQ_A) n_irq_a++;
    end
    // wait states: the second peripheral's own, and what the bridge sees in its window
    int unsigned n_stall_b = 0, n_stall_bus = 0, n_stall_a = 0, n_stall_bus_a = 0;
    always @(posedge PCLK) if (PRESETn) begin
        if (PSEL_B && PENABLE_B && !PREADY_B)            n_stall_b++;
        if (PSEL && PENABLE && in_window && !PREADY)     n_stall_bus++;
        if (PSEL && PENABLE && !in_window && !PREADY_A)  n_stall_a++;
        if (PSEL && PENABLE && !in_window && !PREADY)    n_stall_bus_a++;
    end
    // sar_clk periods, in ns
    time t_a = 0, per_a = 0, t_b = 0, per_b = 0;
    always @(posedge u_first.u_adc.sar_clk)  begin per_a = $time - t_a; t_a = $time; end
    always @(posedge u_second.u_adc.sar_clk) begin per_b = $time - t_b; t_b = $time; end

    // Unexpected timeouts
    int unsigned n_timeout = 0;
    bit tmo_expected = 1'b0;
    always @(posedge PCLK) if (PRESETn && !tmo_expected &&
                               (u_first.u_ctrl.state == F_TMO || u_second.u_ctrl.state == F_TMO)) begin
        n_timeout++;
        if (n_timeout <= 5) $display("FAIL [%0t] unexpected conversion timeout", $time);
    end

    // ------------------------------------------------------------- helpers
    task automatic wait_idle();
        int i = 0;
        while (i < 200000 && (u_first.u_ctrl.state != F_IDLE || u_second.u_ctrl.state != F_IDLE)) begin cyc(1); i++; end
        cyc(2);
    endtask
    // One manual sample of the peripheral at base b, read back through measurement_lo
    task automatic sample_one(input logic [15:0] b, input string tag, output logic [31:0] got);
        logic [31:0] s;
        int i = 0;
        wait_idle();
        wr(b + A_TRIG, 32'h1);
        do begin rd(b + A_STATUS, s); i++; end while (s[1:0] == 2'b00 && i < 2000);
        check(s[1:0] != 2'b00, {tag, ": a sample arrives"});
        rd(b + A_MEAS_LO, got);
        wait_idle();
    endtask

    // ------------------------------------------------------------- tests
    logic [31:0] r, r2;
    int unsigned p1, p2;

    initial begin
        cyc(5); nPOR = 1'b1; cyc(2); PRESETn = 1'b1; cyc(20);

        // ---------------------------------------------------------- 2ND-1
        $display("--- 2ND-1 the second peripheral at reset ---");
        rd(BASE2 + A_INST_NUM, r);  check(r == 2, $sformatf("2ND-1 adc_inst_num reads 2 (0x%08h)", r));
        rd(BASE2 + A_INST_EN, r);   check(r == 0, $sformatf("2ND-1 adc_inst_en resets to 0: no converter enabled (0x%08h)", r));
        rd(A_INST_EN, r);           check(r == 32'hF, $sformatf("2ND-1 the first peripheral's adc_inst_en resets to 0xF (0x%08h)", r));
        rd(A_INST_NUM, r);          check(r == 4, $sformatf("2ND-1 the first peripheral's adc_inst_num reads 4 (0x%08h)", r));
        begin
            // the registers that reset alike in both
            logic [15:0] a [12] = '{A_PLL, A_AMUX, A_CAL, A_CLKDIV, A_SAMPLEDIV, A_IRQEN, A_INST_RST,
                                    A_TRIMA_OVR, A_TRIMB_OVR, A_TRIM_OVR, A_ALARM, A_RTCCTRL};
            for (int i = 0; i < 12; i++) begin
                rd(a[i], r); rd(BASE2 + a[i], r2);
                check(r == r2, $sformatf("2ND-1 0x%03h resets as the first peripheral's (0x%08h, 0x%08h)", a[i], r2, r));
            end
        end
        rd(BASE2 + A_TRIMA, r); rd(BASE2 + A_TRIMB, r2);
        check(r == 32'h0F0F && r2 == 32'h1010, $sformatf("2ND-1 trim read-back of two converters after reset (0x%08h, 0x%08h)", r, r2));
        rd(BASE2 + A_STATUS, r);    check(r[4:0] == 0, $sformatf("2ND-1 status: FIFO empty, ADC idle (0x%08h)", r));

        // ---------------------------------------------------------- 2ND-2
        $display("--- 2ND-2 no converter enabled: the second peripheral does nothing ---");
        wr(A_RTCCTRL, 32'h0); wr(BASE2 + A_RTCCTRL, 32'h0); cyc(5);    // manual triggers only, both
        wr(A_FCLR, 32'h1); wr(BASE2 + A_FCLR, 32'h1); cyc(2);
        p2 = n_push2;
        tmo_expected = 1'b1;
        wr(BASE2 + A_TRIG, 32'h1);
        begin automatic int g = 0; while (u_second.u_ctrl.state != F_TMO && g < u_second.CONV_TIMEOUT + 2000) begin cyc(1); g++; end end
        check(u_second.u_ctrl.state == F_TMO, "2ND-2 a trigger with no converter enabled ends in the timeout");
        wait_idle();
        tmo_expected = 1'b0;
        rd(BASE2 + A_STATUS, r);
        check(r[6] == 1'b1 && r[1:0] == 2'b00, $sformatf("2ND-2 status: timeout flag set, FIFO empty (0x%08h)", r));
        check(n_push2 == p2, "2ND-2 nothing is stored");
        check(n_samp2[0] == 0 && n_samp2[1] == 0, $sformatf("2ND-2 its converters never sampled (%0d, %0d)", n_samp2[0], n_samp2[1]));
        check(n_clkc2[0] == 0 && n_clkc2[1] == 0, $sformatf("2ND-2 their comparator clocks never rose (%0d, %0d)", n_clkc2[0], n_clkc2[1]));
        check(n_left2[0] == 0 && n_left2[1] == 0 && u_second.u_adc.inst_wait == 2'b11, "2ND-2 they never left sWait");
        rd(A_STATUS, r);
        check(r[6] == 1'b0, "2ND-2 the first peripheral saw no timeout");

        // ---------------------------------------------------------- 2ND-3
        $display("--- 2ND-3 the address window, separate registers ---");
        wr(BASE2 + A_ALARM, 32'h0000_0022); wr(A_ALARM, 32'h0000_0011);
        wr(BASE2 + A_PLL, 32'hA5A5_0002);   wr(A_PLL, 32'h5A5A_0001);
        wr(BASE2 + A_CLKDIV, 32'h6);
        rd(BASE2 + A_ALARM, r); rd(A_ALARM, r2);
        check(r == 32'h22 && r2 == 32'h11, $sformatf("2ND-3 rtc_alarm_off: each peripheral its own (0x%08h, 0x%08h)", r, r2));
        rd(BASE2 + A_PLL, r); rd(A_PLL, r2);
        check(r == 32'hA5A5_0002 && r2 == 32'h5A5A_0001, $sformatf("2ND-3 pll_control: each its own (0x%08h, 0x%08h)", r, r2));
        rd(BASE2 + A_CLKDIV, r); rd(A_CLKDIV, r2);
        check(r == 32'h6 && r2 == ADC_CLK_DIV, $sformatf("2ND-3 adc_clkdiv: each its own (0x%08h, 0x%08h)", r, r2));
        for (int w = 0; w < 16; w++) begin
            logic [15:0] b;
            b = 16'(w << 12);
            if (w != 0 && w != 1) begin
                // nothing there: not the second peripheral's registers, and no write lands anywhere
                wr(b + A_ALARM, 32'hDEAD_0000 | w);
                rd(b + A_ALARM, r);
                check(r == 32'h0, $sformatf("2ND-3 window 0x%04h: rtc_alarm_off's offset reads 0 (0x%08h)", b, r));
                rd(b + A_INST_NUM, r);
                check(r == 32'h0, $sformatf("2ND-3 window 0x%04h: adc_inst_num's offset reads 0 (0x%08h)", b, r));
                rd(b + A_RTCDR, r);
                check(r == 32'h0, $sformatf("2ND-3 window 0x%04h: the RTC's offset reads 0 (0x%08h)", b, r));
            end
        end
        rd(BASE2 + A_ALARM, r); rd(A_ALARM, r2);
        check(r == 32'h22 && r2 == 32'h11, $sformatf("2ND-3 after the writes elsewhere both are unchanged (0x%08h, 0x%08h)", r, r2));
        rd(BASE2 + A_RTCDR, r); rd(A_RTCDR, r2);
        check(r != 0 && r2 != 0 && (RTC_FT ? (absdiff(int'(r), int'(r2)) <= 4) : (r == r2)),
              $sformatf("2ND-3 each has a running RTC of its own on the one tick (0x%08h, 0x%08h)", r, r2));
        wr(BASE2 + A_ALARM, 32'h5); wr(A_ALARM, 32'h5); wr(BASE2 + A_PLL, 32'h0); wr(A_PLL, 32'h0);

        // ---------------------------------------------------------- 2ND-4
        $display("--- 2ND-4 six converters, six inputs ---");
        wr(BASE2 + A_INST_EN, 32'h3);
        rd(BASE2 + A_INST_EN, r); check(r == 32'h3, "2ND-4 the second peripheral's converters enabled by firmware");
        wr(BASE2 + A_CAL, 32'h3); sample_one(BASE2, "2ND-4 calibration, second", r); wr(BASE2 + A_CAL, 32'h0);
        wr(A_CAL, 32'hF);         sample_one(16'h0, "2ND-4 calibration, first", r);   wr(A_CAL, 32'h0);
        rd(BASE2 + A_STATUS, r);  check(r[6] == 1'b0, "2ND-4 the timeout flag cleared with the first good sample");
        for (int t = 0; t < 6; t++) begin
            // a trigger of the second alone
            p1 = n_push1; p2 = n_push2;
            sample_one(BASE2, $sformatf("2ND-4 second, sample %0d", t), r);
            check(n_push2 == p2 + 1 && n_push1 == p1, $sformatf("2ND-4 sample %0d: the second peripheral's trigger stores one sample there, none in the first", t));
            check(absdiff(int'(r[7:0]), ideal(vdc0(4))) <= 3 && absdiff(int'(r[15:8]), ideal(vdc0(5))) <= 3 && r[31:16] == 16'h0,
                  $sformatf("2ND-4 sample %0d: the second's lanes are its converters' inputs (0x%08h, ideal 0x%02h 0x%02h)",
                            t, r, ideal(vdc0(4)), ideal(vdc0(5))));
            check(r[7:0] == res2[0] && r[15:8] == res2[1], "2ND-4 and each converter's own result of that capture");
            // a trigger of the first alone
            p1 = n_push1; p2 = n_push2;
            sample_one(16'h0, $sformatf("2ND-4 first, sample %0d", t), r);
            check(n_push1 == p1 + 1 && n_push2 == p2, $sformatf("2ND-4 sample %0d: the first peripheral's trigger stores one sample there, none in the second", t));
            for (int l = 0; l < 4; l++)
                check(absdiff(int'(r[8*l +: 8]), ideal(vdc0(l))) <= 3,
                      $sformatf("2ND-4 sample %0d: the first's lane %0d is converter %0d's input (0x%02h, ideal 0x%02h)",
                                t, l, l, r[8*l +: 8], ideal(vdc0(l))));
        end
        // both at once
        wait_idle();
        p1 = n_push1; p2 = n_push2;
        wr(A_TRIG, 32'h1); wr(BASE2 + A_TRIG, 32'h1);
        begin automatic int i = 0; while ((n_push1 == p1 || n_push2 == p2) && i < 8000) begin cyc(1); i++; end end
        check(n_push1 == p1 + 1 && n_push2 == p2 + 1, "2ND-4 triggered together, each stores its own sample");
        rd(A_MEAS_LO, r); rd(BASE2 + A_MEAS_LO, r2);
        check(absdiff(int'(r[31:24]), ideal(vdc0(3))) <= 3 && absdiff(int'(r2[15:8]), ideal(vdc0(5))) <= 3,
              $sformatf("2ND-4 and both samples are right (0x%08h, 0x%08h)", r, r2));
        wait_idle();
        // six different codes, in the order of the inputs
        check(ideal(vdc0(5)) > ideal(vdc0(4)) + 8 && ideal(vdc0(4)) > ideal(vdc0(3)) + 8, "2ND-4 (the six inputs are more than 8 codes apart)");
        // the ADC clocks: the second's divider was set to 6 above, the first's is ADC_CLK_DIV
        cyc(200);
        check(per_a == 2 * ADC_CLK_DIV * 10 && per_b == 2 * 6 * 10,
              $sformatf("2ND-4 the two ADC clocks follow their own dividers (%0t ns, %0t ns)", per_a, per_b));
        wr(BASE2 + A_CLKDIV, ADC_CLK_DIV);

        // ---------------------------------------------------------- 2ND-5
        $display("--- 2ND-5 the input pairs at the macros' pins ---");
        begin
            int bad = 0;
            for (int p = 0; p < 256; p++) begin
                {vinn, vinp} = 8'(p);
                #1;
                // first peripheral: converters 0, 1 on pair 0 and 2, 3 on pair 1; second: converter 0 on
                // pair 2 and converter 1 on pair 3 of the chip
                if (pin_vp !== {vinp[3], vinp[2], vinp[1], vinp[1], vinp[0], vinp[0]} ||
                    pin_vn !== {vinn[3], vinn[2], vinn[1], vinn[1], vinn[0], vinn[0]}) begin
                    bad++;
                    if (bad <= 3) $display("FAIL [%0t] 2ND-5 inputs P %b N %b: macro pins vp %b vn %b", $time, vinp, vinn, pin_vp, pin_vn);
                end
            end
            {vinn, vinp} = 8'h00;
            check(bad == 0, $sformatf("2ND-5 every macro's vp/vn is its own pair for all 256 input patterns (%0d wrong)", bad));
        end

        // ---------------------------------------------------------- 2ND-6
        $display("--- 2ND-6 the second peripheral's interrupt, reset, calibration and enables are its own ---");
        wait_idle();
        wr(BASE2 + A_FCLR, 32'h1); wr(A_FCLR, 32'h1); cyc(4);
        n_irq_a = 0;
        wr(BASE2 + A_IRQEN, 32'h1);
        check(!IRQ_B, "2ND-6 no interrupt while its FIFO is empty");
        wr(BASE2 + A_TRIG, 32'h1);
        begin automatic int i = 0; while (!IRQ_B && i < 8000) begin cyc(1); i++; end end
        check(IRQ_B, "2ND-6 its interrupt rises with its sample");
        rd(BASE2 + A_MEAS_LO, r); cyc(6);
        check(!IRQ_B, "2ND-6 and falls when the sample is read");
        check(n_irq_a == 0, "2ND-6 the first peripheral's interrupt stayed low");
        wr(BASE2 + A_IRQEN, 32'h0);
        wait_idle();
        // converter 1 of the second held in reset: its lane 0, converter 0 samples on; the first untouched
        wr(BASE2 + A_INST_RST, 32'h2); cyc(4 * 2 * ADC_CLK_DIV);
        sample_one(BASE2, "2ND-6 converter 1 in reset", r);
        check(r[15:8] == 8'h00 && absdiff(int'(r[7:0]), ideal(vdc0(4))) <= 3, $sformatf("2ND-6 converter 1 in reset: its lane 0, converter 0 right (0x%08h)", r));
        rd(BASE2 + A_TRIMA, r); check(r == 32'h1F0F || r[15:8] == 8'h1F, $sformatf("2ND-6 its trim read-back shows the reset (0x%08h)", r));
        wr(BASE2 + A_INST_RST, 32'h0); cyc(4 * 2 * ADC_CLK_DIV);
        wr(BASE2 + A_CAL, 32'h2); sample_one(BASE2, "2ND-6 converter 1 calibrates alone", r); wr(BASE2 + A_CAL, 32'h0);
        check(r[15:8] == 8'h00 && absdiff(int'(r[7:0]), ideal(vdc0(4))) <= 3, $sformatf("2ND-6 it calibrates while converter 0 converts (0x%08h)", r));
        sample_one(BASE2, "2ND-6 after", r);
        check(absdiff(int'(r[15:8]), ideal(vdc0(5))) <= 3 && absdiff(int'(r[7:0]), ideal(vdc0(4))) <= 3, $sformatf("2ND-6 both right afterwards (0x%08h)", r));
        // the enable mask
        wr(BASE2 + A_INST_EN, 32'h2);
        sample_one(BASE2, "2ND-6 converter 0 disabled", r);
        check(r[7:0] == 8'h00 && absdiff(int'(r[15:8]), ideal(vdc0(5))) <= 3, $sformatf("2ND-6 converter 0 disabled: its lane 0, converter 1 right (0x%08h)", r));
        wr(BASE2 + A_INST_EN, 32'h3);
        sample_one(16'h0, "2ND-6 the first peripheral, at the end", r);
        for (int l = 0; l < 4; l++)
            check(absdiff(int'(r[8*l +: 8]), ideal(vdc0(l))) <= 3, $sformatf("2ND-6 the first's lane %0d still right (0x%02h)", l, r[8*l +: 8]));

        // ---------------------------------------------------------- 2ND-7
        $display("--- 2ND-7 the second peripheral's wait states reach the bridge ---");
        begin
            logic [31:0] prev;
            int back = 0;
            wait_idle();
            p2 = n_push2; t_push2 = 0; gap_min = 0; gap_max = 0; gap_n = 0; gap_skip = 0; gap_on = 1'b1;
            wr(BASE2 + A_ALARM, 32'h1); wr(BASE2 + A_RTCCTRL, 32'h1);     // it polls every RTC second
            prev = 0;
            for (int i = 0; i < 4000; i++) begin
                rd(BASE2 + A_RTCDR, r);
                if (r < prev) back++;
                prev = r;
                if ((i % 16) == 0) rd(BASE2 + A_MEAS_LO, r2);             // keep its FIFO from filling
            end
            wr(BASE2 + A_RTCCTRL, 32'h0); wr(BASE2 + A_ALARM, 32'h5);
            gap_on = 1'b0;
            $display("INFO 2ND-7 %0d samples from the second peripheral's own alarm meanwhile, %0d to %0d ns apart (an RTC second is 4000 ns here)",
                     n_push2 - p2, gap_min, gap_max);
            check(n_push2 - p2 >= 20, $sformatf("2ND-7 its own alarm goes on storing samples under that traffic (%0d samples)", n_push2 - p2));
            check(gap_max <= 8000, $sformatf("2ND-7 never more than two RTC seconds apart (%0d ns at most)", gap_max));
            wait_idle();
            wr(BASE2 + A_FCLR, 32'h1); cyc(4);
            $display("INFO 2ND-7 %0d wait states of the second peripheral, %0d seen by the bridge, RTC time at the end %0d", n_stall_b, n_stall_bus, prev);
            check(n_stall_b > 0, $sformatf("2ND-7 the second peripheral stalled some RTC reads (%0d wait states)", n_stall_b));
            check(n_stall_bus == n_stall_b, $sformatf("2ND-7 the bridge saw each of them (%0d of %0d)", n_stall_bus, n_stall_b));
            check(back == 0 && prev > 2, $sformatf("2ND-7 the time read never ran backwards and advanced (%0d steps back, at %0d)", back, prev));
            // the first peripheral's wait states, the same way
            back = 0; prev = 0;
            wr(A_ALARM, 32'h1); wr(A_RTCCTRL, 32'h1);
            for (int i = 0; i < 4000; i++) begin
                rd(A_RTCDR, r);
                if (r < prev) back++;
                prev = r;
                if ((i % 16) == 0) rd(A_MEAS_LO, r2);
            end
            wr(A_RTCCTRL, 32'h0); wr(A_ALARM, 32'h5);
            wait_idle();
            wr(A_FCLR, 32'h1); cyc(4);
            $display("INFO 2ND-7 %0d wait states of the first peripheral, %0d seen by the bridge", n_stall_a, n_stall_bus_a);
            check(n_stall_a > 0 && n_stall_bus_a == n_stall_a,
                  $sformatf("2ND-7 the first peripheral's wait states reach the bridge too (%0d of %0d)", n_stall_bus_a, n_stall_a));
            check(back == 0 && prev > 2, "2ND-7 and its time read never ran backwards");
        end

        // ---------------------------------------------------------- 2ND-8
        $display("--- 2ND-8 left alone, the second peripheral samples every alarm period ---");
        wait_idle();
        wr(BASE2 + A_FCLR, 32'h1); wr(A_FCLR, 32'h1); cyc(4);
        wr(BASE2 + A_ALARM, 32'h2);
        cyc(3 * 400);                                   // (a changed period takes effect at a tick)
        // (the alarm that came due while polling was off is served at once when it is turned
        // on; the period then counts from the last tick: the first gap is left out)
        p1 = n_push1; p2 = n_push2; t_push2 = 0; gap_min = 0; gap_max = 0; gap_n = 0; gap_skip = 1; gap_on = 1'b1;
        wr(BASE2 + A_RTCCTRL, 32'h1);
        cyc(14 * 400 + 200);                            // 14 RTC seconds, no bus traffic
        wr(BASE2 + A_RTCCTRL, 32'h0);
        gap_on = 1'b0;
        $display("INFO 2ND-8 %0d samples in 14 RTC seconds at a period of 2, after the first two %0d to %0d ns apart", n_push2 - p2, gap_min, gap_max);
        check(n_push2 - p2 >= 7 && n_push2 - p2 <= 9, $sformatf("2ND-8 a sample every two RTC seconds (%0d in 14 seconds)", n_push2 - p2));
        check(gap_min == gap_max && gap_min >= 7980 && gap_max <= 8020,
              $sformatf("2ND-8 exactly two RTC seconds apart, every time (%0d to %0d ns)", gap_min, gap_max));
        check(n_push1 == p1, "2ND-8 nothing stored in the first peripheral meanwhile");
        wait_idle();
        wr(BASE2 + A_FCLR, 32'h1); wr(BASE2 + A_ALARM, 32'h5); cyc(4);

        // --------------------------------------------------------- summary
        cyc(20);
        check(n_timeout == 0, "no unexpected conversion timeout");
        check(n_cmp > 20000 && n_cmp_bad == 0,
              $sformatf("ALWAYS the first peripheral behind the split equals the first alone, state and bus (%0d cycles, %0d differ)", n_cmp, n_cmp_bad));
        check(n_win > 100 && n_win_bad == 0,
              $sformatf("ALWAYS the first peripheral alone has nothing in the second's window (%0d access cycles, %0d answered)", n_win, n_win_bad));
        $display("--- %0d pushes in the first peripheral, %0d in the second ---", n_push1, n_push2);
        $display("\n=== SENS-2ND: %0d PASSED, %0d FAILED ===", pass_count, fail_count);
        $finish;
    end

    initial begin
        #500_000_000;
        $display("WATCHDOG TIMEOUT");
        $display("\n=== SENS-2ND: %0d PASSED, %0d FAILED (TIMEOUT) ===", pass_count, fail_count + 1);
        $finish;
    end
endmodule
