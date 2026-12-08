`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// sens_2nd_aux_tb.sv - the control bits of the second sensing peripheral's
// improved macros (make aux2nd).
//
// The DUT is the second peripheral as mk_2nd.py writes it with sar_macro_z for
// converter 0 (the zero on the input side: pins samplep, samplez) and
// sar_macro_g for converter 1 (the common-mode lift: pins lift[1:0]), whatever
// mk_2nd.py's KINDS says today. The bits come from pll_control (0x100): [0] is
// converter 0's zero bit, [9:8] converter 1's lift. A macro must not see its
// control move during a conversion, so each converter TAKES its bits into flops
// on the ADC clock only while it waits, and no conversion starts while a changed
// bit has not been taken (ADC/sar_adc_2nd.v, "aux_hold").
//
// The two cells are this bench's own (the Makefile gives the DUT's text their
// names): the macro's pins, and behind them the core's behavioural model, so
// that a conversion returns a code. aux_cell_z follows the macro's rule: the P
// input samples vp if samplep was high during the sampling, vn if samplez was
// (the code is then mid-scale), and it counts a sampling with both or neither.
//
// Checked in every time step of the whole run:
//   never    samplep and samplez high together;
//   follow   while sample is high exactly one of the two is; while it is low,
//            neither;
//   edges    samplep and samplez rise and fall only at the instant sample does;
//   still    converter 0's selection changes only between two ADC clock edges
//            at which sample is low; converter 1's lift only between two edges
//            at which converter 1 waits (so never during a conversion).
// Tests:
//   AUX-1  out of reset the bits read 0 and the macros are as sar_macro_hv:
//          samplep with every sampling, samplez never, lift 00.
//   AUX-2  the zero bit written and a trigger at once (the trigger within one
//          ADC clock period, at a slow ADC clock): that conversion IS a zero
//          (mid-scale, samplez with its sampling), its start was held until
//          the bit was taken; and back the same way. What the hold costs: from
//          an idle ADC one ADC clock period; after a conversion (the ADC runs a
//          second one after each trigger, and the bit is taken when that has
//          ended) two.
//   AUX-3  the zero bit written WHILE a sampling runs: that conversion ends as
//          it began; the next one has the bit.
//   AUX-4  the lift bits: each value reaches the pins; written while converter
//          1 converts, the pins stand still until it has finished; bits of
//          pll_control that belong to nobody move no pin.
//   AUX-5  polling at its fastest with the bits written at random moments, the
//          ADC busy most of the time: every stored word is a whole normal or a
//          whole zero conversion; both kinds occur.
//   AUX-6  a converter that is disabled and held in reset does not hold the
//          other up when its bit changes; released, it has the bit.
//   AUX-7  a system reset in the middle of a zero sampling: both enables only
//          fall; afterwards the macros are as out of reset.
//   AUX-8  (only with +aux_cal, which make aux2nd-model gives: the bench's own
//          cell has no zero while a calibration keeps sample high) a
//          calibration IN PLACE, the sensor connected: with the zero bit set it
//          cancels an offset put into the comparator's model (a zero reads
//          mid-scale again, a normal conversion its own code, the trim not at
//          an end stop); the same calibration with the bit clear, on the live
//          input, runs the trim to an end stop.
// Ends with "=== SENS-2ND-AUX: P PASSED, F FAILED ===". Changed designs that
// must fail it: aux_neg.sh (make aux2nd-neg).
// make aux2nd-model builds the same bench with the macros' OWN cells, on their
// models in ADC/sim/sar_macro_model.v (the model of sar_macro_z keeps the same
// counts as the bench's cell, and prints "sar_macro_model: ERROR" for a
// sampling with both enables or with neither, which aux_model.sh looks for).
// Its control: the model's zero pin dead (+sar_macro_zero_dead): a zero
// conversion then does not read mid-scale, and the bench must fail.
// -----------------------------------------------------------------------------

// sar_macro_z as this bench sees it
module aux_cell_z (
    input  wire       vp, vn, sample, samplep, samplez, clk,
    input  wire [7:0] ctlp, ctln,
    input  wire [4:0] trima, trimb,
    output wire       latch_out
);
    sar_macro u_core (.vp(vp), .vn(vn), .sample(sample), .clk(clk), .ctlp(ctlp), .ctln(ctln),
                      .trima(trima), .trimb(trimb), .latch_out(latch_out));
    bit          seen_p = 1'b0, seen_z = 1'b0;
    int unsigned n_norm = 0, n_zero = 0, n_neither = 0, n_mixed = 0, n_both = 0;
    always @(samplep or samplez) begin
        if (samplep === 1'b1 && samplez === 1'b1) n_both++;
        if (samplep === 1'b1) seen_p = 1'b1;
        if (samplez === 1'b1) seen_z = 1'b1;
    end
    always @(negedge sample) if ($realtime > 0.0) begin
        #0.2;                                   // after the core has taken its inputs at this edge
        if (seen_p && seen_z)       n_mixed++;
        else if (seen_z) begin n_zero++; u_core.vsp = u_core.vsn; end   // the P input sampled vn
        else if (seen_p)            n_norm++;
        else                        n_neither++;
        seen_p = 1'b0; seen_z = 1'b0;
    end
endmodule

// sar_macro_g as this bench sees it (the lift does not change a code here)
module aux_cell_g (
    input  wire       vp, vn, sample, clk,
    input  wire [1:0] lift,
    input  wire [7:0] ctlp, ctln,
    input  wire [4:0] trima, trimb,
    output wire       latch_out
);
    sar_macro u_core (.vp(vp), .vn(vn), .sample(sample), .clk(clk), .ctlp(ctlp), .ctln(ctln),
                      .trima(trima), .trimb(trimb), .latch_out(latch_out));
endmodule

module sens_2nd_aux_tb;
    localparam logic [11:0]
        A_STATUS = 12'h004, A_MEAS_LO = 12'h00C, A_PLL = 12'h100, A_TRIG = 12'h108, A_CAL = 12'h10C, A_CLKDIV = 12'h110,
        A_TRIMB = 12'h134,
        A_INST_EN = 12'h11C, A_INST_RST = 12'h124, A_FCLR = 12'h220, A_ALARM = 12'h224, A_RTCCTRL = 12'h228;
    localparam logic [2:0] F_IDLE = 3'd0, F_TMO = 3'd7;
    localparam int SLOW = 40;                   // adc_clkdiv of the slow phases: an ADC clock period of 80 PCLK

    logic        PCLK = 1'b0, CLK1HZ = 1'b0, PRESETn = 1'b0, nPOR = 1'b0;
    logic        PSEL = 1'b0, PENABLE = 1'b0, PWRITE = 1'b0;
    logic [11:0] PADDR = '0;
    logic [31:0] PWDATA = '0;
    logic [3:0]  PSTRB = 4'h0;
    wire  [31:0] PRDATA;
    wire         PREADY, PSLVERR, IRQ;
    // as the subsystem builds it: two converters, none enabled at reset
    adc_apb_wrapper_2nd #(.ADDR_WIDTH(12), .NUM_ADC_INSTANCES(2), .ADC_INST_EN_RESET(4'b0000)) uut (
        .PCLK(PCLK), .CLK1HZ(CLK1HZ), .RTC_PRESCALE(), .PRESETn(PRESETn), .nPOR(nPOR),
        .PSEL(PSEL), .PADDR(PADDR), .PENABLE(PENABLE), .PWRITE(PWRITE),
        .PWDATA(PWDATA), .PRDATA(PRDATA), .PREADY(PREADY), .PSLVERR(PSLVERR),
        .APBACTIVE(1'b1), .PPROT(3'b001), .PSTRB(PSTRB), .IRQ(IRQ), .ADC_VINP(2'b00), .ADC_VINN(2'b00));
    always #5 PCLK = ~PCLK;
    always #2000 CLK1HZ = ~CLK1HZ;              // an "RTC second" of 400 PCLK

    // a known input for each converter, far from mid-scale and not on a code edge
    initial begin
        #1;
        uut.u_adc.u_afe.u_core.mode = 2;            uut.u_adc.u_afe.u_core.vdc = 0.907;
        uut.u_adc.\g_adc[1] .u_afe.u_core.mode = 2; uut.u_adc.\g_adc[1] .u_afe.u_core.vdc = -0.443;
    end

    // ------------------------------------------------------- what is watched
    wire       sar_clk = uut.u_adc.sar_clk;
    wire       s0   = uut.u_adc.u_afe.sample, sp0 = uut.u_adc.u_afe.samplep, sz0 = uut.u_adc.u_afe.samplez;
    wire       selp = uut.u_adc.afe0_selp,    selz = uut.u_adc.afe0_selz;
    wire       s1   = uut.u_adc.\g_adc[1] .u_afe.sample;
    wire [1:0] lf1  = uut.u_adc.\g_adc[1] .u_afe.lift;
    wire       wait1 = uut.u_adc.inst_wait[1];

    // what converter 0's cell counted (the bench's cell, or the macro's model: the same names)
    wire [31:0] c_norm = uut.u_adc.u_afe.n_norm, c_zero = uut.u_adc.u_afe.n_zero, c_neither = uut.u_adc.u_afe.n_neither,
                c_mixed = uut.u_adc.u_afe.n_mixed, c_both = uut.u_adc.u_afe.n_both;

    int pass_count = 0, fail_count = 0;
    function automatic void check(input bit c, input string name);
        if (c) pass_count++; else begin fail_count++; $display("FAIL [%0t] %s", $time, name); end
    endfunction

    // never: both enables high
    int unsigned n_both = 0;
    always @(sp0 or sz0) if (sp0 === 1'b1 && sz0 === 1'b1) n_both++;
    // follow: with sample high exactly one, with sample low none
    int unsigned n_follow_bad = 0;
    always @(s0 or sp0 or sz0) begin
        #0.2;
        if (PRESETn && ((s0 === 1'b1 && (sp0 ^ sz0) !== 1'b1) || (s0 === 1'b0 && (sp0 | sz0) !== 1'b0))) n_follow_bad++;
    end
    // edges: the enables move only when sample moves
    real t_s0r = -1.0, t_s0f = -1.0;
    int unsigned n_edge_bad = 0, n_s0 = 0, n_sp0 = 0, n_sz0 = 0, n_s1 = 0;
    time t_done0 = 0, gap_done = 0;             // from converter 0's last "done" edge to its next sampling
    always @(posedge uut.u_adc.inst_done[0]) t_done0 = $time;
    always @(posedge s0) begin t_s0r = $realtime; n_s0++; gap_done = $time - t_done0; end
    always @(negedge s0) t_s0f = $realtime;
    always @(posedge s1) n_s1++;
    always @(posedge sp0) begin automatic real t = $realtime; n_sp0++; #0.2; if (t != t_s0r) n_edge_bad++; end
    always @(posedge sz0) begin automatic real t = $realtime; n_sz0++; #0.2; if (t != t_s0r) n_edge_bad++; end
    always @(negedge sp0) if ($realtime > 0.0) begin automatic real t = $realtime; #0.2; if (t != t_s0f) n_edge_bad++; end
    always @(negedge sz0) if ($realtime > 0.0) begin automatic real t = $realtime; #0.2; if (t != t_s0f) n_edge_bad++; end
    // still: a selection changes only between two ADC clock edges at which its converter is quiet
    logic s0_pre = 1'b0, wait1_pre = 1'b1;      // as the last ADC clock edge saw them
    bit   chg0 = 1'b0, chg1 = 1'b0;             // changed since that edge
    int unsigned n_sel_bad = 0, n_lift_bad = 0, n_sel_chg = 0, n_lift_chg = 0, n_held = 0;
    always @(posedge sar_clk) begin
        if (PRESETn && chg0 && s0 !== 1'b0)    n_sel_bad++;      // changed at the last edge, and sample rose with it
        if (PRESETn && chg1 && wait1 !== 1'b1) n_lift_bad++;     // changed at the last edge, and converter 1 started
        chg0 = 1'b0; chg1 = 1'b0;
        s0_pre = s0; wait1_pre = wait1;
        if (PRESETn && uut.u_adc.en && uut.u_adc.aux_hold) n_held++;   // a start held back at this edge
    end
    always @(selp or selz) if (PRESETn && $realtime > 0.0) begin
        if (s0_pre !== 1'b0) n_sel_bad++;
        chg0 = 1'b1; n_sel_chg++;
    end
    always @(lf1) if (PRESETn && $realtime > 0.0) begin
        if (wait1_pre !== 1'b1) n_lift_bad++;
        chg1 = 1'b1; n_lift_chg++;
    end
    // +aux_trace: the start path, change by change
    bit trace = 1'b0;
    initial trace = $test$plusargs("aux_trace");
    always @(uut.u_adc.en or uut.u_adc.aux_hold or uut.u_adc.inst_wait or uut.u_adc.inst_done or s0 or selz or uut.pll_reg[0])
        if (trace) $display("TRACE %0t en %b hold %b wait %b done %b sample %b selz %b bit %b fsm %0d", $time, uut.u_adc.en,
                            uut.u_adc.aux_hold, uut.u_adc.inst_wait, uut.u_adc.inst_done, s0, selz, uut.pll_reg[0], uut.u_ctrl.state);
    // the ADC clock's period, and unexpected timeouts
    time t_ck = 0, per_ck = 0;
    always @(posedge sar_clk) begin per_ck = $time - t_ck; t_ck = $time; end
    int unsigned n_timeout = 0;
    bit tmo_expected = 1'b0;
    always @(posedge PCLK) if (PRESETn && !tmo_expected && uut.u_ctrl.state == F_TMO) n_timeout++;

    // --------------------------------------------------------------- helpers
    logic [31:0] rdat;
    task automatic cyc(input int n); repeat (n) @(posedge PCLK); endtask
    task automatic xfer(input bit w, input logic [11:0] a, input logic [31:0] d);
        PSEL = 1'b1; PENABLE = 1'b0; PWRITE = w; PADDR = a; PWDATA = w ? d : 32'h0; PSTRB = w ? 4'hF : 4'h0;
        @(posedge PCLK); #1; PENABLE = 1'b1;
        forever begin @(negedge PCLK); if (PREADY) begin rdat = PRDATA; break; end end
        @(posedge PCLK); #1; PSEL = 1'b0; PENABLE = 1'b0; PWRITE = 1'b0; PSTRB = 4'h0;
    endtask
    task automatic wr(input logic [11:0] a, input logic [31:0] d); xfer(1'b1, a, d); endtask
    task automatic rd(input logic [11:0] a, output logic [31:0] d); xfer(1'b0, a, 32'h0); d = rdat; endtask
    task automatic wait_idle();
        int i = 0;
        while (i < 400000 && uut.u_ctrl.state != F_IDLE) begin cyc(1); i++; end
        cyc(2);
    endtask
    // wait for a sample in the FIFO and read it (ok = 0: none came)
    task automatic take(output logic [31:0] got, output bit ok);
        logic [31:0] s;
        int i = 0;
        do begin rd(A_STATUS, s); i++; end while (s[1:0] == 2'b00 && i < 6000);
        ok = (s[1:0] != 2'b00);
        got = 32'h0;
        if (ok) rd(A_MEAS_LO, got);
    endtask
    // one triggered conversion; the trigger is the next transfer after whatever came before
    task automatic conv(output logic [31:0] got, output bit ok);
        wr(A_TRIG, 32'h1);
        take(got, ok);
        wait_idle();
    endtask
    task automatic setup();                     // out of reset: polling off, both converters enabled
        wr(A_RTCCTRL, 32'h0);
        wait_idle();
        wr(A_FCLR, 32'h1);
        wr(A_INST_EN, 32'h3);
        cyc(4);
    endtask
    task automatic wait_adc_idle();             // the state machine idle AND both converters waiting
        int i = 0;
        wait_idle();
        while (i < 400000 && uut.u_adc.inst_wait !== 2'b11) begin cyc(1); i++; end
        cyc(2);
    endtask
    function automatic bit mid(input logic [7:0] c); return c == 8'h7F || c == 8'h80; endfunction
    // one calibration of converter 0 as the board note has it (C2): the level, one trigger, the sample, the level
    // off, the ADC idle (it runs a second one after the trigger), one more conversion
    task automatic calibrate0(output bit ok);
        logic [31:0] w;
        wr(A_CAL, 32'h1); wr(A_TRIG, 32'h1);
        take(w, ok);
        wr(A_CAL, 32'h0);
        wait_adc_idle();
        conv(w, ok);
    endtask

    // ----------------------------------------------------------------- tests
    logic [31:0] r;
    logic [7:0]  ref0, ref1;
    bit          ok;
    int unsigned a, b, c, d, h, nz, nn, nbad;
    time         t0, dly_plain, dly_held, gap_plain, gap_held;

    initial begin
        cyc(5); nPOR = 1'b1; cyc(2); PRESETn = 1'b1; cyc(20);
        setup();

        // --------------------------------------------------------------- AUX-1
        $display("--- AUX-1 out of reset: as sar_macro_hv ---");
        rd(A_PLL, r); check(r == 32'h0, $sformatf("AUX-1 pll_control resets to 0 (0x%08h)", r));
        a = n_s0; b = n_sp0; c = n_sz0; d = n_s1;
        conv(r, ok); ref0 = r[7:0]; ref1 = r[15:8];
        check(ok, "AUX-1 a sample arrives");
        conv(r, ok);
        check(ok && r[7:0] == ref0 && r[15:8] == ref1, $sformatf("AUX-1 the same word again (0x%08h)", r));
        check(!mid(ref0) && !mid(ref1) && ref0 > 8'h90 && ref1 < 8'h70,
              $sformatf("AUX-1 each converter's code is its own input's, far from mid-scale (0x%02h, 0x%02h)", ref0, ref1));
        check(n_s0 > a && n_s1 > d, "AUX-1 both converters sampled");
        check(n_sp0 - b == n_s0 - a && n_sz0 == c,
              $sformatf("AUX-1 samplep with every sampling (%0d of %0d), samplez never (%0d)", n_sp0 - b, n_s0 - a, n_sz0 - c));
        check(lf1 == 2'b00, "AUX-1 lift 00");
        check(selp === 1'b1 && selz === 1'b0, "AUX-1 the selection: vp");

        // --------------------------------------------------------------- AUX-2
        $display("--- AUX-2 the zero bit, then a trigger at once ---");
        wr(A_CLKDIV, SLOW); cyc(4 * 2 * SLOW);
        // (a) from an idle ADC: trigger to the rise of sample, with nothing to take and with the bit to take
        wait_adc_idle(); t0 = $time; a = n_s0; wr(A_TRIG, 32'h1);
        while (n_s0 == a) cyc(1);
        dly_plain = $time - t0;
        take(r, ok);
        check(ok && r[7:0] == ref0, $sformatf("AUX-2 at the slow ADC clock a normal conversion still reads 0x%02h (0x%02h)", ref0, r[7:0]));
        wait_adc_idle();
        a = n_s0; b = n_sp0; c = n_sz0; h = n_held;
        wr(A_PLL, 32'h0000_0001); t0 = $time; wr(A_TRIG, 32'h1);
        while (n_s0 == a) cyc(1);
        dly_held = $time - t0;
        take(r, ok); wait_idle();
        check(ok && mid(r[7:0]), $sformatf("AUX-2 the conversion triggered right after the bit is a zero: mid-scale (0x%02h)", r[7:0]));
        check(r[15:8] == ref1, $sformatf("AUX-2 converter 1 converts its input as before (0x%02h)", r[15:8]));
        check(n_sz0 - c == n_s0 - a && n_sp0 == b,
              $sformatf("AUX-2 samplez with every sampling since (%0d of %0d), samplep never (%0d)", n_sz0 - c, n_s0 - a, n_sp0 - b));
        check(n_held > h, $sformatf("AUX-2 the start was held back until the bit was taken (%0d ADC clock edges)", n_held - h));
        $display("INFO AUX-2 from an idle ADC, trigger to sample: %0d ns with nothing to take, %0d ns with the bit to take (ADC clock period %0d ns)",
                 dly_plain, dly_held, per_ck);
        check(dly_held <= dly_plain + 2 * per_ck, "AUX-2 from an idle ADC the hold costs one ADC clock period (two at most with the clock's phase)");
        // (b) and back, with the trigger while the ADC still runs its second conversion: from the end of
        // that conversion to the next sampling, with nothing to take and with the bit to take
        check(uut.u_adc.inst_wait === 2'b00, "AUX-2 the ADC is still converting (its second conversion)");
        a = n_s0; wr(A_TRIG, 32'h1);
        while (n_s0 == a) cyc(1);
        gap_plain = gap_done;
        take(r, ok); wait_idle();
        check(ok && mid(r[7:0]), "AUX-2 a second zero, triggered while the ADC was still converting");
        a = n_s0; b = n_sp0; c = n_sz0;
        wr(A_PLL, 32'h0); wr(A_TRIG, 32'h1);
        while (n_s0 == a) cyc(1);
        gap_held = gap_done;
        take(r, ok); wait_idle();
        check(ok && r[7:0] == ref0, $sformatf("AUX-2 bit cleared and a trigger at once: a normal conversion again (0x%02h)", r[7:0]));
        check(n_sp0 - b == n_s0 - a && n_sz0 == c, "AUX-2 samplep with every sampling since, samplez never");
        $display("INFO AUX-2 after a conversion, its end to the next sampling: %0d ns with nothing to take, %0d ns with the bit to take",
                 gap_plain, gap_held);
        check(gap_held == gap_plain + 2 * per_ck, "AUX-2 after a conversion the hold costs two ADC clock periods");

        // --------------------------------------------------------------- AUX-3
        $display("--- AUX-3 the zero bit written while a sampling runs ---");
        a = n_s0; b = n_sp0; c = n_sz0; d = n_sel_chg;
        wr(A_TRIG, 32'h1);
        while (n_s0 == a) cyc(1);               // sample is high now
        wr(A_PLL, 32'h0000_0001);
        check(s0 === 1'b1 && uut.pll_reg[0] === 1'b1, "AUX-3 the bit is in the register while sample is still high");
        check(sp0 === 1'b1 && sz0 === 1'b0 && n_sel_chg == d, "AUX-3 the running sampling keeps its input (samplep), the selection has not moved");
        take(r, ok);
        check(ok && r[7:0] == ref0, $sformatf("AUX-3 that conversion is the normal one it began as (0x%02h)", r[7:0]));
        wait_idle(); cyc(6 * 2 * SLOW);
        check(selz === 1'b1 && selp === 1'b0, "AUX-3 the bit is taken once the converter waits");
        conv(r, ok);
        check(ok && mid(r[7:0]), $sformatf("AUX-3 the next conversion is a zero (0x%02h)", r[7:0]));
        wr(A_PLL, 32'h0); cyc(6 * 2 * SLOW);

        // --------------------------------------------------------------- AUX-4
        $display("--- AUX-4 the lift bits ---");
        wr(A_PLL, 32'h0000_0100); cyc(6 * 2 * SLOW); check(lf1 == 2'b01, "AUX-4 pll_control[9:8] = 01: lift 01");
        wr(A_PLL, 32'h0000_0200); cyc(6 * 2 * SLOW); check(lf1 == 2'b10, "AUX-4 10: lift 10");
        wr(A_PLL, 32'h0000_0300); cyc(6 * 2 * SLOW); check(lf1 == 2'b11, "AUX-4 11: lift 11");
        check(selp === 1'b1 && selz === 1'b0, "AUX-4 converter 0's selection untouched by converter 1's bits");
        conv(r, ok);
        check(ok && r[7:0] == ref0 && r[15:8] == ref1, $sformatf("AUX-4 both convert with the lift set (0x%08h)", r));
        // written while converter 1 converts
        a = n_s1; d = n_lift_chg;
        wr(A_TRIG, 32'h1);
        while (n_s1 == a) cyc(1);
        wr(A_PLL, 32'h0000_0000);
        check(wait1 !== 1'b1 && uut.pll_reg[9:8] == 2'b00, "AUX-4 the bits are in the register while converter 1 converts");
        check(lf1 == 2'b11 && n_lift_chg == d, "AUX-4 the pins stand still meanwhile");
        take(r, ok); wait_idle(); cyc(6 * 2 * SLOW);
        check(ok && lf1 == 2'b00, "AUX-4 the pins follow when it has finished");
        // the bits that belong to nobody
        d = n_lift_chg; a = n_sel_chg;
        wr(A_PLL, 32'hFFFF_FCFE); cyc(6 * 2 * SLOW);
        conv(r, ok);
        check(ok && r[7:0] == ref0 && lf1 == 2'b00 && n_lift_chg == d && n_sel_chg == a,
              "AUX-4 every other bit of pll_control set: no control moves, a normal conversion");
        wr(A_PLL, 32'h0); cyc(4);

        // --------------------------------------------------------------- AUX-5
        $display("--- AUX-5 polling, the bits written at random moments ---");
        wr(A_CLKDIV, 32'd12); cyc(4 * 2 * 12);  // a conversion takes most of an RTC second
        wait_idle(); wr(A_FCLR, 32'h1);
        a = c_norm; b = c_zero;
        nz = 0; nn = 0; nbad = 0;
        wr(A_ALARM, 32'h1); wr(A_RTCCTRL, 32'h1);
        for (int i = 0; i < 400; i++) begin
            automatic logic [31:0] s;
            wr(A_PLL, {22'h0, 2'($urandom_range(0, 3)), 7'h0, 1'($urandom_range(0, 1))});
            cyc($urandom_range(0, 120));
            rd(A_STATUS, s);
            if (s[1:0] != 2'b00) begin
                rd(A_MEAS_LO, r);
                if (r[7:0] == ref0) nn++; else if (mid(r[7:0])) nz++; else nbad++;
                if (r[15:8] != ref1) nbad++;
            end
        end
        wr(A_RTCCTRL, 32'h0); wait_idle(); wr(A_PLL, 32'h0); wr(A_FCLR, 32'h1); wr(A_ALARM, 32'h5);
        $display("INFO AUX-5 %0d words read: %0d normal, %0d zero; the cell saw %0d normal and %0d zero samplings",
                 nn + nz, nn, nz, c_norm - a, c_zero - b);
        check(nbad == 0, $sformatf("AUX-5 every stored word is a whole normal or a whole zero conversion (%0d are neither)", nbad));
        check(nn >= 5 && nz >= 5, $sformatf("AUX-5 both kinds occur (%0d normal, %0d zero)", nn, nz));
        wr(A_CLKDIV, SLOW); cyc(6 * 2 * SLOW);

        // --------------------------------------------------------------- AUX-6
        $display("--- AUX-6 a converter held in reset does not hold the other up ---");
        wr(A_INST_EN, 32'h2); wr(A_INST_RST, 32'h1); cyc(6 * 2 * SLOW);
        wr(A_PLL, 32'h0000_0001); cyc(6 * 2 * SLOW);
        check(selz === 1'b0 && uut.pll_reg[0] === 1'b1, "AUX-6 converter 0, in reset, has not taken its changed bit");
        conv(r, ok);
        check(ok && r[15:8] == ref1 && r[7:0] == 8'h00, $sformatf("AUX-6 converter 1 converts alone (0x%08h)", r));
        wr(A_INST_RST, 32'h0); wr(A_INST_EN, 32'h3);
        conv(r, ok);
        check(ok && r[15:8] == ref1, $sformatf("AUX-6 both again (0x%08h)", r));
        conv(r, ok);
        check(ok && mid(r[7:0]) && selz === 1'b1, $sformatf("AUX-6 converter 0, released, has the bit: a zero (0x%02h)", r[7:0]));
        // disabled only (not in reset): it waits, and takes the bit there
        wr(A_INST_EN, 32'h2); cyc(6 * 2 * SLOW);
        wr(A_PLL, 32'h0); cyc(6 * 2 * SLOW);
        check(selz === 1'b0 && selp === 1'b1, "AUX-6 a disabled converter takes its bit while it waits");
        conv(r, ok);
        check(ok && r[15:8] == ref1, "AUX-6 converter 1 converts meanwhile");
        wr(A_INST_EN, 32'h3); cyc(4);

        // --------------------------------------------------------------- AUX-7
        $display("--- AUX-7 a system reset during a zero sampling ---");
        wr(A_PLL, 32'h0000_0001); cyc(6 * 2 * SLOW);
        a = n_sz0;
        wr(A_TRIG, 32'h1);
        while (n_sz0 == a) cyc(1);
        check(sz0 === 1'b1, "AUX-7 samplez is high");
        cyc(3); #3; PRESETn = 1'b0;
        #1; check(s0 === 1'b0 && sp0 === 1'b0 && sz0 === 1'b0 && selp === 1'b0 && selz === 1'b0, "AUX-7 in reset: sample and both enables low, no selection");
        cyc(6); PRESETn = 1'b1; cyc(20);
        setup(); wr(A_CLKDIV, SLOW); cyc(6 * 2 * SLOW);
        rd(A_PLL, r); check(r == 32'h0, "AUX-7 pll_control is 0 again");
        conv(r, ok);
        check(ok && r[7:0] == ref0 && r[15:8] == ref1, $sformatf("AUX-7 the first conversion after it is normal (0x%08h)", r));

        // --------------------------------------------------------------- AUX-8
        if ($test$plusargs("aux_cal")) begin
            automatic logic [31:0] t0, t1, t2;
            automatic logic [7:0]  zb;
            $display("--- AUX-8 a calibration in place with the zero bit set cancels the converter's own offset ---");
            wait_adc_idle();
            rd(A_TRIMB, t0);
            uut.u_adc.u_afe.u_core.vos = 0.021;         // 21 mV in converter 0's comparator: 1.5 LSB, inside the trim's range
            wr(A_PLL, 32'h1); conv(r, ok); zb = r[7:0];
            check(ok && zb > 8'h80 && !mid(zb), $sformatf("AUX-8 before: a zero reads the offset, not mid-scale (0x%02h)", zb));
            calibrate0(ok);                             // the zero bit is set: the sensor's 0.907 V stay connected
            rd(A_TRIMB, t1);
            check(ok, "AUX-8 the calibration with the zero bit set ends");
            conv(r, ok);
            check(ok && mid(r[7:0]), $sformatf("AUX-8 after it a zero reads mid-scale (0x%02h)", r[7:0]));
            check(t1[4:0] != t0[4:0] && t1[4:0] != 5'd0 && t1[4:0] != 5'd31,
                  $sformatf("AUX-8 the trim moved and is not at an end stop (adc_trimb lane 0: %0d before, %0d after)", t0[4:0], t1[4:0]));
            wr(A_PLL, 32'h0); conv(r, ok);
            check(ok && r[7:0] == ref0 && r[15:8] == ref1,
                  $sformatf("AUX-8 and a normal conversion reads its input's code again, the offset gone (0x%08h)", r));
            // the same calibration with the zero bit clear: on the live input
            calibrate0(ok);
            rd(A_TRIMB, t2);
            check(t2[4:0] == 5'd0 || t2[4:0] == 5'd31,
                  $sformatf("AUX-8 control: calibrated on the live input (the bit clear) the trim runs to an end stop (%0d)", t2[4:0]));
            $display("INFO AUX-8 adc_trimb lane 0: %0d at reset, %0d after the calibration with the zero, %0d after one on the live input",
                     t0[4:0], t1[4:0], t2[4:0]);
            // as found: no offset, and the trim of a true zero
            uut.u_adc.u_afe.u_core.vos = 0.0;
            wr(A_PLL, 32'h1); calibrate0(ok); wr(A_PLL, 32'h0); cyc(6 * 2 * SLOW);
        end

        // ------------------------------------------------------------- summary
        cyc(20);
        check(n_both == 0 && c_both == 0, $sformatf("ALWAYS never: samplep and samplez high together (%0d times)", n_both));
        check(n_follow_bad == 0, $sformatf("ALWAYS follow: one enable with sample high, none with it low (%0d violations)", n_follow_bad));
        check(n_edge_bad == 0, $sformatf("ALWAYS edges: the enables move only when sample moves (%0d violations)", n_edge_bad));
        check(n_sel_bad == 0, $sformatf("ALWAYS still: the selection changed only between two ADC clock edges with sample low (%0d violations in %0d changes)", n_sel_bad, n_sel_chg));
        check(n_lift_bad == 0, $sformatf("ALWAYS still: the lift changed only between two ADC clock edges with converter 1 waiting (%0d violations in %0d changes)", n_lift_bad, n_lift_chg));
        check(c_neither == 0 && c_mixed == 0,
              $sformatf("ALWAYS every sampling had one input for its whole length (%0d with none, %0d with both in turn)",
                        c_neither, c_mixed));
        check(n_sel_chg >= 20 && n_lift_chg >= 20, $sformatf("the controls did move (%0d selection changes, %0d lift changes)", n_sel_chg, n_lift_chg));
        check(n_timeout == 0, $sformatf("no conversion timed out (%0d)", n_timeout));
        $display("\n=== SENS-2ND-AUX: %0d PASSED, %0d FAILED ===", pass_count, fail_count);
        $finish;
    end
    initial begin
        #400_000_000;
        $display("WATCHDOG TIMEOUT\n=== SENS-2ND-AUX: %0d PASSED, %0d FAILED (TIMEOUT) ===", pass_count, fail_count + 1);
        $finish;
    end
endmodule
