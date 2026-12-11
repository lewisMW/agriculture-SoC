`timescale 1ns/1ps
// =============================================================================
// sar_adc_seam_tb.sv -- the seam between the converter control and the ADC
// macros: WHEN each control pin of each macro moves, measured at the macros'
// pins, against the comparator's decision edge and the sampling edges, and
// against what the macros' READMEs ask (ASIC_ours/macros/*/README.md).
//
// The DUT is sar_adc (four converters; with SEAM_2ND defined: sar_adc_2nd, the
// second peripheral's two converters with their samplep / samplez / lift pins)
// on the macros' behavioural model, PCLK 100 ns. Every run is made at ADC clock
// dividers 1, 2, 4, 8, 37 and 255, each with the sampling divider 0 (as the
// clock divider), 1 and 255: a conversion from idle, three back to back, a
// calibration of every converter, a conversion after it, a conversion on the
// trim override, (second peripheral) conversions with the zero and the lift
// set and taken while a conversion runs, a converter held in reset, and an
// asynchronous reset in the middle of a sampling.
//
//   A1  "controls change after the comparator clock falls": a macro's sample,
//       trima, trimb (and samplep, samplez) pin moves only while that macro's
//       clk is low and at least half a PCLK after it fell
//   A2  and at least half a PCLK before it rises again (the decision)
//   A3  at every decision edge the pins hold what the logic means at that edge:
//       trima / trimb = sarlogic's codes crossed (or the override), sample =
//       sarlogic's own sample: no decision sees an older value
//   A4  the bit controls (ctlp / ctln, not registered) stand still from the
//       instant the sampling switch closes until a PCLK after it opens, and the
//       plates are sampled with the MSB trial word (ctlp 0x80, ctln 0x7F)
//   A5  the sampling window at the pin is as long as the logic's own sample
//   A6  every conversion of one input gives one code, at every divider
//   A7  reset: while rstn is low, and until the logic's first edge, the pins
//       show sample 0, trima 31, trimb 0; nothing is unknown after it
//   A8  the read-back (mac_trima / mac_trimb) is what is on the pins, always
//   Z1  (second) samplep and samplez never both high; one of them high in
//       every sampling; both fall with sample: not before it, within 5 ns
//   Z2  (second) the selects behind samplep / samplez and the lift pins move
//       only while the sample pin has been low for a PCLK or more and stays
//       low for a PCLK or more (the lift: 30 ns after sample falls at least);
//       the model's own counters of a broken rule stay 0
// One line a divider pair gives the smallest times measured ("SEAM ...").
//
// PIN_REG = 0 builds the logic WITHOUT the pin registers (sar_adc's
// PIN_REG_TRIM / PIN_REG_SAMPLE = 0: the pins driven as before the registers
// existed): the control, which must FAIL A1 on sample and on a trim line (in
// RTL they then move at the very instant the comparator clock falls).
//
// PIN_REG_S = 0 with PIN_REG = 1 is the TRIM-ONLY build (sar_adc's
// PIN_REG_SAMPLE = 0, PIN_REG_TRIM = 1: the trim pins from their registers, the
// sample pin driven by the logic as in the submitted build): A1 is then not
// judged on the sample pin, nor on the second peripheral's samplep / samplez
// behind it, which move at the comparator clock's edge as they always did (the
// sample pins' edges are counted and printed). A2 IS judged on them, with a
// tracker of their own: each of their moves comes half a PCLK or more before
// the next decision (in the submitted logic a whole ADC clock half period).
// A3, A4, A5 (the pin's sampling window is the logic's) and Z1, Z2 stand as in
// the other mode; A1 and A2 on the trim lines too. The summary line is then
// "=== SAR_ADC_SEAM[trim-only]: ..." (make seam-trim, seam2nd-trim).
//
// Run:  make -C agriculture_soc_main/ADC seam seam2nd seam-neg seam-trim seam2nd-trim
// Ends with "=== SAR_ADC_SEAM: N PASSED, M FAILED ===" (SAR_ADC_SEAM_2ND for
// the second peripheral).
// =============================================================================
`ifdef SEAM_2ND
  `define SEAM_N 2
  `define CORE0 dut.u_afe.u_core
  `define CORE1 dut.\g_adc[1] .u_afe.u_core
`else
  `define SEAM_N 4
  `define CORE0 dut.u_afe
  `define CORE1 dut.\g_adc[1] .u_afe.u_core
  `define CORE2 dut.\g_adc[2] .u_afe
  `define CORE3 dut.\g_adc[3] .u_afe.u_core
`endif

module sar_adc_seam_tb;
    parameter real TCLK    = 100.0;  // ns: PCLK (the board's clock)
    parameter int  PIN_REG = 1;      // 0: the control (the logic without the pin registers)
    parameter int  PIN_REG_S = PIN_REG;  // the sample pin's register alone; 0 with PIN_REG = 1: the trim-only build
    localparam bit TRIM_ONLY = (PIN_REG != 0) && (PIN_REG_S == 0);
    int unsigned   n_sample_unreg = 0;   // trim-only: edges of a sample pin, not judged by A1
    localparam int N = `SEAM_N;
    localparam real HALF = TCLK / 2.0;
    localparam real EPS  = 0.001;

    logic           clk = 1'b0, rstn = 1'b1, en = 1'b0;
    logic [N-1:0]   cal = '0, inst_en = '1, inst_rst = '0, trim_ovr_en = '0;
    logic [5*N-1:0] trima_ovr = '0, trimb_ovr = '0;
    logic [7:0]     clk_div = 8'd0, sample_div = 8'd0;
    wire  [5*N-1:0] mac_trima, mac_trimb;
    wire            valid;
    wire  [8*N-1:0] result;

    always #(TCLK/2.0) clk = ~clk;

`ifdef SEAM_2ND
    logic [5:0] aux = '0;
    sar_adc_2nd #(.CLK_DIV(4), .NUM_ADC_INSTANCES(N), .PIN_REG_TRIM(PIN_REG), .PIN_REG_SAMPLE(PIN_REG_S)) dut (
        .clk(clk), .rstn(rstn), .en(en), .cal(cal), .clk_div(clk_div), .sample_div(sample_div),
        .inst_en(inst_en), .inst_rst(inst_rst),
        .trim_ovr_en(trim_ovr_en), .trima_ovr(trima_ovr), .trimb_ovr(trimb_ovr),
        .mac_trima(mac_trima), .mac_trimb(mac_trimb), .valid(valid), .result(result),
        .vinp(2'b00), .vinn(2'b00), .aux(aux));
    // the macros' pins
    wire [N-1:0]   p_sample = {dut.\g_adc[1] .u_afe.sample, dut.u_afe.sample};
    wire [N-1:0]   p_clk    = {dut.\g_adc[1] .u_afe.clk,    dut.u_afe.clk};
    wire [5*N-1:0] p_trima  = {dut.\g_adc[1] .u_afe.trima,  dut.u_afe.trima};
    wire [5*N-1:0] p_trimb  = {dut.\g_adc[1] .u_afe.trimb,  dut.u_afe.trimb};
    wire [8*N-1:0] p_ctlp   = {dut.\g_adc[1] .u_afe.ctlp,   dut.u_afe.ctlp};
    wire [8*N-1:0] p_ctln   = {dut.\g_adc[1] .u_afe.ctln,   dut.u_afe.ctln};
    wire [N-1:0]   p_samplep = {dut.\g_adc[1] .u_afe.samplep, dut.u_afe.samplep};
    wire [N-1:0]   p_samplez = {dut.\g_adc[1] .u_afe.samplez, dut.u_afe.samplez};
    wire [2*N-1:0] p_lift    = {dut.\g_adc[1] .u_afe.lift,    dut.u_afe.lift};
    wire [N-1:0]   l_selp    = {dut.\g_adc[1] .afe1_selp, dut.afe0_selp};
    wire [N-1:0]   l_selz    = {dut.\g_adc[1] .afe1_selz, dut.afe0_selz};
`else
    sar_adc #(.CLK_DIV(4), .NUM_ADC_INSTANCES(N), .PIN_REG_TRIM(PIN_REG), .PIN_REG_SAMPLE(PIN_REG_S)) dut (
        .clk(clk), .rstn(rstn), .en(en), .cal(cal), .clk_div(clk_div), .sample_div(sample_div),
        .inst_en(inst_en), .inst_rst(inst_rst),
        .trim_ovr_en(trim_ovr_en), .trima_ovr(trima_ovr), .trimb_ovr(trimb_ovr),
        .mac_trima(mac_trima), .mac_trimb(mac_trimb), .valid(valid), .result(result),
        .vinp(2'b00), .vinn(2'b00));
    wire [N-1:0]   p_sample = {dut.\g_adc[3] .u_afe.sample, dut.\g_adc[2] .u_afe.sample, dut.\g_adc[1] .u_afe.sample, dut.u_afe.sample};
    wire [N-1:0]   p_clk    = {dut.\g_adc[3] .u_afe.clk,    dut.\g_adc[2] .u_afe.clk,    dut.\g_adc[1] .u_afe.clk,    dut.u_afe.clk};
    wire [5*N-1:0] p_trima  = {dut.\g_adc[3] .u_afe.trima,  dut.\g_adc[2] .u_afe.trima,  dut.\g_adc[1] .u_afe.trima,  dut.u_afe.trima};
    wire [5*N-1:0] p_trimb  = {dut.\g_adc[3] .u_afe.trimb,  dut.\g_adc[2] .u_afe.trimb,  dut.\g_adc[1] .u_afe.trimb,  dut.u_afe.trimb};
    wire [8*N-1:0] p_ctlp   = {dut.\g_adc[3] .u_afe.ctlp,   dut.\g_adc[2] .u_afe.ctlp,   dut.\g_adc[1] .u_afe.ctlp,   dut.u_afe.ctlp};
    wire [8*N-1:0] p_ctln   = {dut.\g_adc[3] .u_afe.ctln,   dut.\g_adc[2] .u_afe.ctln,   dut.\g_adc[1] .u_afe.ctln,   dut.u_afe.ctln};
`endif
    // what the logic means: sarlogic's own outputs (its sense), and the override
    wire [N-1:0]   l_sample = dut.inst_sample;
    wire [5*N-1:0] l_trima  = dut.inst_trima;
    wire [5*N-1:0] l_trimb  = dut.inst_trimb;

    // ---- checks ------------------------------------------------------------
    int np = 0, nf = 0;
    int shown [string];
    task automatic check(input bit ok, input string id, input string what, input string key = "");
        if (ok) np++;
        else begin
            nf++;
            if (!shown.exists({id, key})) shown[{id, key}] = 0;
            shown[{id, key}]++;
            if (shown[{id, key}] <= 4) $display("FAIL [%0t] %s %s", $time, id, what);   // four lines a check and pin
        end
    endtask

    // ---- the smallest times of a divider pair --------------------------------
    real m_fall2ctl, m_ctl2dec, m_sfall2dec, m_word2srise, m_sfall2word, m_win, m_shift;
    real m_samp2dec = 1.0e12;            // trim-only: an unregistered sample-kind pin's move to the next decision (whole run)
    task automatic clear_min();
        m_fall2ctl = 1.0e12; m_ctl2dec = 1.0e12; m_sfall2dec = 1.0e12; m_word2srise = 1.0e12;
        m_sfall2word = 1.0e12; m_win = 1.0e12; m_shift = 1.0e12;
    endtask
    function automatic real min2(input real a, input real b); return (a < b) ? a : b; endfunction

    // ---- one monitor a converter ---------------------------------------------
    bit mon_on = 1'b0;                 // off around resets (A7 looks at those)
    genvar g;
    generate
        for (g = 0; g < N; g = g + 1) begin : g_mon
            realtime t_cfall = -1.0, t_ctl = -1.0, t_word = -1.0, t_srise = -1.0, t_sfall = -1.0;
            realtime t_lrise = -1.0, t_lfall = -1.0;
            bit      ctl_pend = 1'b0, sfall_pend = 1'b0, word_pend = 1'b0, seen_fall = 1'b0;
            string   last_pin = "";
            realtime t_sctl = -1.0;            // trim-only: the last move of an unregistered sample-kind pin
            bit      sctl_pend = 1'b0;
            string   last_spin = "";
            wire [4:0] ta = p_trima[5*g +: 5], tb = p_trimb[5*g +: 5];
            wire [7:0] cp = p_ctlp[8*g +: 8],  cn = p_ctln[8*g +: 8];
            wire [4:0] want_a = trim_ovr_en[g] ? trima_ovr[5*g +: 5] : l_trimb[5*g +: 5];
            wire [4:0] want_b = trim_ovr_en[g] ? trimb_ovr[5*g +: 5] : l_trima[5*g +: 5];

            // a registered control of this macro moved
            task automatic ctl_moved(input string pin);
                if (mon_on && rstn === 1'b1) begin
                    check(p_clk[g] === 1'b0 && (!seen_fall || ($realtime - t_cfall) >= HALF - EPS), "A1",
                          $sformatf("converter %0d %s moved %0.1f ns after the comparator clock fell (clk pin %b): not half a PCLK after it",
                                    g, pin, $realtime - t_cfall, p_clk[g]), pin);
                    if (seen_fall) m_fall2ctl = min2(m_fall2ctl, $realtime - t_cfall);
                    t_ctl = $realtime; ctl_pend = 1'b1; last_pin = pin;
                end
            endtask
            // trim-only: sample, samplep, samplez are driven by the logic as in the submitted build. They move at
            // the comparator clock's falling edge, so A1 does not apply to them; A2 does (below, at the decision).
            task automatic sample_moved(input string pin);
                if (mon_on && rstn === 1'b1) begin
                    n_sample_unreg++;
                    t_sctl = $realtime; sctl_pend = 1'b1; last_spin = pin;
                end
            endtask
            logic sq = 1'b0, lq = 1'b0, cq = 1'b0;
            logic [4:0] taq = 5'd31, tbq = 5'd0;
            logic [7:0] cpq = 8'h00, cnq = 8'hFF;
            always @(p_sample[g]) if (p_sample[g] !== sq) begin
                sq = p_sample[g];
                if (!TRIM_ONLY) ctl_moved("sample");
                else sample_moved("sample");
                if (mon_on && rstn === 1'b1) begin
                    if (p_sample[g] === 1'b1) begin
                        t_srise = $realtime;
                        if (t_word >= 0.0) m_word2srise = min2(m_word2srise, $realtime - t_word);
                    end else if (p_sample[g] === 1'b0) begin
                        t_sfall = $realtime; sfall_pend = 1'b1; word_pend = 1'b1;
                        check(cp === 8'h80 && cn === 8'h7F, "A4",
                              $sformatf("converter %0d: the plates were sampled with ctlp %02x ctln %02x, not the MSB trial word", g, cp, cn));
                        check(t_word < 0.0 || t_word <= t_srise, "A4",
                              $sformatf("converter %0d: a bit control moved while the sampling switch was closed", g));
                        if (t_srise >= 0.0 && t_lrise >= 0.0 && t_lfall > t_lrise) begin
                            check((($realtime - t_srise) - (t_lfall - t_lrise)) < EPS && (($realtime - t_srise) - (t_lfall - t_lrise)) > -EPS, "A5",
                                  $sformatf("converter %0d: the sampling window at the pin is %0.1f ns, the logic's %0.1f ns", g,
                                            $realtime - t_srise, t_lfall - t_lrise));
                            m_win = min2(m_win, $realtime - t_srise);
                            m_shift = min2(m_shift, $realtime - t_lfall);
                        end
                    end
                end
            end
            always @(l_sample[g]) if (l_sample[g] !== lq) begin
                lq = l_sample[g];
                if (l_sample[g] === 1'b1) t_lrise = $realtime;
                else if (l_sample[g] === 1'b0) t_lfall = $realtime;
            end
            always @(ta) if (ta !== taq) begin taq = ta; ctl_moved("trima"); end
            always @(tb) if (tb !== tbq) begin tbq = tb; ctl_moved("trimb"); end
            // the bit controls
            always @(cp or cn) if (cp !== cpq || cn !== cnq) begin
              cpq = cp; cnq = cn;
              if (mon_on && rstn === 1'b1) begin
                t_word = $realtime;
                if (word_pend) begin
                    word_pend = 1'b0;
                    check(($realtime - t_sfall) >= TCLK - EPS, "A4",
                          $sformatf("converter %0d: a bit control moved %0.1f ns after the sampling switch opened: under a PCLK", g, $realtime - t_sfall));
                    m_sfall2word = min2(m_sfall2word, $realtime - t_sfall);
                end
              end
            end
            // the comparator clock at the macro
            always @(p_clk[g]) if (p_clk[g] !== cq) begin
              cq = p_clk[g];
              if (mon_on && rstn === 1'b1) begin
                if (p_clk[g] === 1'b0) begin
                    if (t_ctl == $realtime) begin
                        check(1'b0, "A1", $sformatf("converter %0d %s moved 0.0 ns after the comparator clock fell (the same instant): not half a PCLK after it",
                                                    g, last_pin), last_pin);
                        m_fall2ctl = 0.0;
                    end
                    t_cfall = $realtime; seen_fall = 1'b1;
                end
                else if (p_clk[g] === 1'b1) begin       // the decision edge
                    if (ctl_pend) begin
                        ctl_pend = 1'b0;
                        check(($realtime - t_ctl) >= HALF - EPS, "A2",
                              $sformatf("converter %0d: a control moved %0.1f ns before the decision: under half a PCLK", g, $realtime - t_ctl));
                        m_ctl2dec = min2(m_ctl2dec, $realtime - t_ctl);
                    end
                    if (sctl_pend) begin        // trim-only: A2 on the unregistered sample-kind pins
                        sctl_pend = 1'b0;
                        check(($realtime - t_sctl) >= HALF - EPS, "A2",
                              $sformatf("converter %0d: %s moved %0.1f ns before the decision: under half a PCLK", g, last_spin, $realtime - t_sctl));
                        m_samp2dec = min2(m_samp2dec, $realtime - t_sctl);
                    end
                    if (sfall_pend) begin
                        sfall_pend = 1'b0;
                        m_sfall2dec = min2(m_sfall2dec, $realtime - t_sfall);
                    end
                    check(ta === want_a && tb === want_b && p_sample[g] === l_sample[g], "A3",
                          $sformatf("converter %0d: at a decision the pins hold trima %02x trimb %02x sample %b, the logic means %02x %02x %b",
                                    g, ta, tb, p_sample[g], want_a, want_b, l_sample[g]));
                end
              end
            end
            // the read-back is the pins
            always @(posedge clk) if (mon_on && rstn === 1'b1)
                check(mac_trima[5*g +: 5] === ta && mac_trimb[5*g +: 5] === tb, "A8",
                      $sformatf("converter %0d: read-back %02x / %02x, pins %02x / %02x", g, mac_trima[5*g +: 5], mac_trimb[5*g +: 5], ta, tb));
`ifdef SEAM_2ND
            realtime t_pfall = -1.0, t_zfall = -1.0, t_sel = -1.0;
            bit      sel_pend = 1'b0, saw_p = 1'b0, saw_z = 1'b0;
            logic pq = 1'b0, zq = 1'b0;
            always @(p_samplep[g]) if (p_samplep[g] !== pq) begin
                pq = p_samplep[g];
                if (!TRIM_ONLY) ctl_moved("samplep");
                else sample_moved("samplep");
                if (p_samplep[g] === 1'b1) saw_p = 1'b1;
                if (p_samplep[g] === 1'b0) t_pfall = $realtime;
            end
            always @(p_samplez[g]) if (p_samplez[g] !== zq) begin
                zq = p_samplez[g];
                if (!TRIM_ONLY) ctl_moved("samplez");
                else sample_moved("samplez");
                if (p_samplez[g] === 1'b1) saw_z = 1'b1;
                if (p_samplez[g] === 1'b0) t_zfall = $realtime;
            end
            always @(p_samplep[g] or p_samplez[g])
                if (mon_on) check(!(p_samplep[g] === 1'b1 && p_samplez[g] === 1'b1), "Z1", $sformatf("converter %0d: samplep and samplez both high", g));
            always @(negedge p_sample[g]) if (mon_on && rstn === 1'b1) begin
                realtime tf;
                tf = $realtime;
                #5.5;
                if (rstn === 1'b1 && mon_on) begin
                check(p_samplep[g] === 1'b0 && p_samplez[g] === 1'b0 && (!saw_p || (t_pfall >= tf - EPS && t_pfall <= tf + 5.0))
                      && (!saw_z || (t_zfall >= tf - EPS && t_zfall <= tf + 5.0)), "Z1",
                      $sformatf("converter %0d: sample fell at %0.2f, samplep at %0.2f, samplez at %0.2f ns (rule: both after sample, within 5 ns)",
                                g, tf, t_pfall, t_zfall));
                check(saw_p ^ saw_z, "Z1", $sformatf("converter %0d: in a sampling samplep was %s and samplez was %s", g,
                                                     saw_p ? "high" : "never high", saw_z ? "high" : "never high"));
                end
                saw_p = 1'b0; saw_z = 1'b0;
            end
            // the selects and the lift: only far from the sample pin's edges
            logic [3:0] selq = 4'b0;
            always @(l_selp[g] or l_selz[g] or p_lift[2*g +: 2]) if ({l_selp[g], l_selz[g], p_lift[2*g +: 2]} !== selq && mon_on && rstn === 1'b1) begin
                selq = {l_selp[g], l_selz[g], p_lift[2*g +: 2]};
                check(p_sample[g] === 1'b0 && (t_sfall < 0.0 || ($realtime - t_sfall) >= TCLK - EPS), "Z2",
                      $sformatf("converter %0d: a select or the lift moved %0.1f ns after the sample pin fell (sample pin %b)", g, $realtime - t_sfall, p_sample[g]));
                t_sel = $realtime; sel_pend = 1'b1;
            end
            always @(posedge p_sample[g]) if (mon_on && rstn === 1'b1 && sel_pend) begin
                sel_pend = 1'b0;
                check(($realtime - t_sel) >= TCLK - EPS, "Z2",
                      $sformatf("converter %0d: the sample pin rose %0.1f ns after a select or the lift moved", g, $realtime - t_sel));
            end
`endif
        end
    endgenerate

    // ---- stimulus ----------------------------------------------------------
    task automatic set_inputs(input real vp, input real vn);
        `CORE0.mode = 3; `CORE0.vext_p = vp; `CORE0.vext_n = vn;
        `CORE1.mode = 3; `CORE1.vext_p = vp; `CORE1.vext_n = vn;
`ifndef SEAM_2ND
        `CORE2.mode = 3; `CORE2.vext_p = vp; `CORE2.vext_n = vn;
        `CORE3.mode = 3; `CORE3.vext_p = vp; `CORE3.vext_n = vn;
`endif
    endtask

    function automatic bit pins_in_reset();
        return p_sample === '0 && p_trima === '1 && p_trimb === '0;
    endfunction

    task automatic do_reset();
        mon_on = 1'b0;
        #1 rstn = 1'b0; en = 1'b0; cal = '0;
        #3;
        check(pins_in_reset(), "A7", $sformatf("in reset the pins are sample %b trima %h trimb %h", p_sample, p_trima, p_trimb));
        repeat (3) @(posedge clk);
        check(pins_in_reset(), "A7", "the pins moved while rstn was low");
        #1 rstn = 1'b1;
        #1 check(pins_in_reset(), "A7", "the pins moved when rstn was released");
        mon_on = 1'b1;
    endtask

    int lim;
    // nconv conversions (or calibrations, calm) from idle; back to back when nconv > 1
    task automatic run(input logic [N-1:0] calm, input int nconv, output logic [8*N-1:0] res);
        int guard, seen;
        logic vq;
        cal = calm;
        @(posedge clk); #1 en = 1'b1;
        guard = 0; seen = 0;
        while (l_sample === '0 && guard < lim) begin @(posedge clk); #1; guard++; end
        if (nconv == 1) en = 1'b0;
        vq = 1'b0;
        while (seen < nconv && guard < lim) begin
            @(posedge clk); #1; guard++;
            if (valid === 1'b1 && vq !== 1'b1) begin
                seen++;
                if (seen == nconv - 1) begin
                    // let the last one start, then drop en
                    while (l_sample === '0 && guard < lim) begin @(posedge clk); #1; guard++; end
                    en = 1'b0;
                end
            end
            vq = valid;
        end
        check(seen == nconv, "RUN", $sformatf("%0d of %0d conversions completed (clk_div %0d sample_div %0d)", seen, nconv, clk_div, sample_div));
        res = result;
        cal = '0;
        repeat (4) @(posedge clk);
        #1;
    endtask

    logic [8*N-1:0] res, res0;
    bit   have0 = 1'b0;
    task automatic same_code(input string what);
        if (!have0) begin
            res0 = res; have0 = 1'b1;
            for (int i = 0; i < N; i++)
                check(res[8*i +: 8] >= 8'h98 && res[8*i +: 8] <= 8'hA8, "A6",
                      $sformatf("converter %0d reads %02x for +0.457 V (about A0 expected)", i, res[8*i +: 8]));
        end
        check(res === res0, "A6", $sformatf("%s: codes %h, the first run's %h (clk_div %0d sample_div %0d)", what, res, res0, clk_div, sample_div));
    endtask

    int divs [6] = '{1, 2, 4, 8, 37, 255};
    int sdivs [3] = '{0, 1, 255};
    initial begin
        foreach (divs[d]) foreach (sdivs[s]) one_pair(divs[d], sdivs[s]);
        one_pair(4, 8);                       // the registers' reset values
        one_pair(3, 4);                       // the fastest setting the macros' READMEs allow
        finish_up();
    end

    task automatic one_pair(input int dv, input int sv);
            int big;
            clk_div = dv[7:0]; sample_div = sv[7:0];
            big = (dv > sv) ? dv : sv;
            lim = 400 * big + 2000;
            clear_min();
            do_reset();
            set_inputs(1.1285, 0.6715);      // +0.457 V: mid-code, away from a threshold
            repeat (6 * dv + 4) @(posedge clk);
            #1 check(p_trima === {N{5'd15}} && p_trimb === {N{5'd16}} && p_sample === '0, "A7",
                     $sformatf("after reset the pins are trima %h trimb %h sample %b (15 / 16 / 0 expected)", p_trima, p_trimb, p_sample));
            check(^{p_trima, p_trimb, p_sample, p_ctlp, p_ctln} !== 1'bx, "A7", "a pin is unknown after reset");

            run('0, 1, res); same_code("a conversion from idle");
            run('0, 3, res); same_code("three back to back");
            run('1, 1, res);                 // every converter calibrates (inputs not equal: it runs to an end stop)
            run('0, 1, res);
            // the override on converter 0, set while idle
            @(posedge clk); #1 trim_ovr_en[0] = 1'b1; trima_ovr[4:0] = 5'h0A; trimb_ovr[4:0] = 5'h15;
            repeat (2) @(posedge clk);
            #1 check(p_trima[4:0] === 5'h0A && p_trimb[4:0] === 5'h15 && mac_trima[4:0] === 5'h0A && mac_trimb[4:0] === 5'h15, "A8",
                     $sformatf("the override reached the pins as %02x / %02x", p_trima[4:0], p_trimb[4:0]));
            run('0, 1, res);
            @(posedge clk); #1 trim_ovr_en[0] = 1'b0;
            repeat (2) @(posedge clk);
`ifdef SEAM_2ND
            // the zero and the lift: written while idle, then again while a conversion runs
            @(posedge clk); #1 aux = 6'b110_001;          // converter 0 zero; converter 1 lift 1x
            run('0, 1, res);
            @(posedge clk); #1 en = 1'b1;
            while (l_sample === '0) begin @(posedge clk); #1; end
            aux = 6'b001_100;                              // changed in mid-sampling: taken only once they wait
            en = 1'b0;
            repeat (30 * big + 40) @(posedge clk);
            run('1, 1, res);                               // a calibration with a zero
            @(posedge clk); #1 aux = 6'b000_000;
            run('0, 1, res);
`endif
            // a converter held in reset while the others convert
            @(posedge clk); #1 inst_rst[1] = 1'b1;
            repeat (4 * big + 4) @(posedge clk);
            #1 check(p_trima[9:5] === 5'd31 && p_trimb[9:5] === 5'd0 && p_sample[1] === 1'b0, "A7",
                     $sformatf("converter 1 held in reset: pins trima %02x trimb %02x sample %b", p_trima[9:5], p_trimb[9:5], p_sample[1]));
            run('0, 1, res);
            @(posedge clk); #1 inst_rst[1] = 1'b0;
            repeat (6 * big + 4) @(posedge clk);
            run('0, 1, res);                 // converter 1 is back on the reset trim: its first code again
            check(res[15:8] === res0[15:8], "A6", $sformatf("converter 1 after its reset reads %02x, at first %02x (clk_div %0d sample_div %0d)",
                                                           res[15:8], res0[15:8], clk_div, sample_div));
            // an asynchronous reset in the middle of a sampling
            @(posedge clk); #1 en = 1'b1;
            while (p_sample === '0) begin @(posedge clk); #1; end
            #(0.3 * TCLK);
            $display("SEAM clk_div %3d sample_div %3d: comparator clock fall -> control %7.1f ns | control -> decision %8.1f ns | switch opens -> first decision %8.1f ns | word reset -> switch closes %6.1f ns | switch opens -> next word %8.1f ns | shortest window %8.1f ns, pin behind the logic %5.1f ns",
                     clk_div, sample_div, m_fall2ctl, m_ctl2dec, m_sfall2dec, m_word2srise, m_sfall2word, m_win, m_shift);
            do_reset();
    endtask

    task automatic finish_up();
`ifdef SEAM_2ND
        check(`CORE0.n_glift_bad == 0 && `CORE1.n_glift_bad == 0 && `CORE0.n_zboth == 0 && `CORE1.n_zboth == 0, "Z2",
              $sformatf("the model counted a broken rule: lift %0d / %0d, both enables %0d / %0d",
                        `CORE0.n_glift_bad, `CORE1.n_glift_bad, `CORE0.n_zboth, `CORE1.n_zboth));
        if (TRIM_ONLY) $display("    trim-only: %0d edges of the sample pins, driven by the logic as in the submitted build, not judged by A1; judged by A2 (smallest time to the next decision %0.1f ns)", n_sample_unreg, m_samp2dec);
        if (TRIM_ONLY) $display("=== SAR_ADC_SEAM_2ND[trim-only]: %0d PASSED, %0d FAILED ===", np, nf);
        else           $display("=== SAR_ADC_SEAM_2ND: %0d PASSED, %0d FAILED ===", np, nf);
`else
        if (TRIM_ONLY) $display("    trim-only: %0d edges of the sample pins, driven by the logic as in the submitted build, not judged by A1; judged by A2 (smallest time to the next decision %0.1f ns)", n_sample_unreg, m_samp2dec);
        if (TRIM_ONLY) $display("=== SAR_ADC_SEAM[trim-only]: %0d PASSED, %0d FAILED ===", np, nf);
        else           $display("=== SAR_ADC_SEAM: %0d PASSED, %0d FAILED ===", np, nf);
`endif
        $finish;
    endtask

    initial begin
        #(2.0e9);
        $display("FAIL the bench did not end");
        $display("=== SAR_ADC_SEAM: %0d PASSED, %0d FAILED ===", np, nf + 1);
        $finish;
    end
endmodule
