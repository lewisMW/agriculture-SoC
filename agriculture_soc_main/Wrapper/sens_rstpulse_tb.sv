`timescale 1ns/1ps
// sens_rstpulse_tb (make -f fix_benches.mk rstpulse): a converter reset written as a PULSE must be taken.
// adc_inst_rst (0x124) reaches a converter only as a synchronous reset at a rising edge of the ADC clock (period
// 2 x divider PCLK cycles), so a write of the bit followed at once by a write of 0 was missed at most phases
// (board rule F4: "hold it for 2 x max(adc_clkdiv, adc_samplediv) + 4 PCLK cycles"). With the hold made in
// hardware (adc_apb_wrapper_rev1.v, INST_RST_STRETCH) every pulse must reset its converter. On the peripheral
// with four converters on the macro model:
//   RP-1 the pulse (the bit, then 0 on the next access) at 16 phases against the ADC clock, at adc_clkdiv 1, 4,
//        37 and 255 with adc_samplediv 0, 8 and 255: the converter's state machine goes through its reset state
//        once, 0x124 reads 0 straight after the pulse (the register reads what was written), and after the hold
//        the converter waits again, its trim read-back shows 15 / 16 and the reset no longer reaches it;
//   RP-2 a divider written straight after the pulse (4 -> 255, and 255 -> 1): the pulse is still taken;
//   RP-3 a pulse on converter 0 while converter 1 is held in reset: 0 comes back, 1 stays in reset;
//   RP-4 a reset HELD for the rule's time and then released (what the firmware's helper does): the converter is
//        out of reset in the cycle after the register clears, as before the hold was added (no added wait);
//   RP-5 a calibrated converter loses its trim by a pulse (0x134 back to 16), and converts afterwards.
// Ends with "=== RSTPULSE: P PASSED, F FAILED ===". It uses no signal that the hold adds, so it builds on the
// logic without it (there RP-1, RP-2, RP-3 and RP-5 fail).
module sens_rstpulse_tb;
    localparam int N = 4, AW = 16;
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
    adc_apb_wrapper_rev2 #(.ADDR_WIDTH(AW), .NUM_ADC_INSTANCES(N)) uut (
        .PCLK(PCLK), .CLK1HZ(CLK1HZ), .RTC_PRESCALE(RTC_PRESCALE), .PRESETn(PRESETn), .nPOR(nPOR),
        .PSEL(PSEL), .PADDR(PADDR), .PENABLE(PENABLE), .PWRITE(PWRITE), .PWDATA(PWDATA),
        .PRDATA(PRDATA), .PREADY(PREADY), .PSLVERR(PSLVERR),
        .APBACTIVE(1'b1), .PPROT(3'b0), .PSTRB(PSTRB), .IRQ(IRQ),
        .ADC_VINP(2'b00), .ADC_VINN(2'b00));

    // ---- the converters' state machines (sarlogic: 0 = its reset state, 1 = waiting)
    wire [2:0] st [4];
    assign st[0] = uut.u_adc.u_logic.state;
    assign st[1] = uut.u_adc.g_adc[1].u_logic.state;
    assign st[2] = uut.u_adc.g_adc[2].u_logic.state;
    assign st[3] = uut.u_adc.g_adc[3].u_logic.state;
    int n_init [4];                               // entries into the reset state
    logic [2:0] st_q [4];
    initial for (int i = 0; i < 4; i++) begin n_init[i] = 0; st_q[i] = 3'd0; end
    always @(st[0] or st[1] or st[2] or st[3]) for (int i = 0; i < N; i++) begin
        if (st[i] == 3'd0 && st_q[i] != 3'd0) n_init[i]++;
        st_q[i] = st[i];
    end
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

    int np = 0, nf = 0;
    task automatic check(input bit c, input string what);
        if (c) np++; else begin nf++; if (nf <= 40) $display("FAIL: %s", what); end
    endtask
    task automatic xfer(input bit w, input [AW-1:0] a, input [31:0] d, input [3:0] s, output [31:0] r);
        @(posedge PCLK); #1 PSEL = 1; PWRITE = w; PADDR = a; PWDATA = d; PSTRB = s; PENABLE = 0;
        @(posedge PCLK); #1 PENABLE = 1;
        @(posedge PCLK); while (!PREADY) @(posedge PCLK);
        r = PRDATA; #1 PSEL = 0; PENABLE = 0;
    endtask
    task automatic wr(input [AW-1:0] a, input [31:0] d); logic [31:0] r; xfer(1, a, d, 4'hF, r); endtask
    task automatic rd(input [AW-1:0] a, output [31:0] r); xfer(0, a, 0, 4'h0, r); endtask
    task automatic cyc(input int n); repeat (n) @(posedge PCLK); endtask

    int cd = 4, sd = 8;                               // adc_clkdiv, adc_samplediv as written
    function automatic int mx(); return (sd > cd) ? sd : cd; endfunction
    function automatic int hold_rule(); return 2 * mx() + 4; endfunction   // F4's time, PCLK cycles
    task automatic set_div(input int c, input int s2);
        wr(16'h110, c); wr(16'h114, s2); cd = c; sd = s2;
        cyc(4 * mx() + 8);                            // the ADC clock at the new dividers
    endtask
    task automatic wait_all_waiting();
        int i = 0;
        while (!(st[0] == 3'd1 && st[1] == 3'd1 && st[2] == 3'd1 && st[3] == 3'd1) && i < 200000) begin cyc(1); i++; end
    endtask
    // after a pulse: wait the rule's hold and three ADC clock periods, then the converter must be as after a reset
    task automatic after_pulse(input int k, input int n0, input string tag);
        logic [31:0] r;
        cyc(hold_rule() + 3 * 2 * mx() + 8);
        check(n_init[k] == n0 + 1, $sformatf("%s: converter %0d went through reset once (%0d times)", tag, k, n_init[k] - n0));
        check(st[k] == 3'd1, $sformatf("%s: converter %0d waits again (state %0d)", tag, k, st[k]));
        check(uut.u_adc.inst_rst[k] == 1'b0, $sformatf("%s: converter %0d's reset has ended", tag, k));
        rd(16'h134, r); check(r[8*k +: 8] == 8'd16, $sformatf("%s: 0x134 lane %0d reads 16 (%0d)", tag, k, r[8*k +: 8]));
        rd(16'h130, r); check(r[8*k +: 8] == 8'd15, $sformatf("%s: 0x130 lane %0d reads 15 (%0d)", tag, k, r[8*k +: 8]));
    endtask
    // the pulse: the bit, then 0 on the next access, `ph` PCLK cycles after a rising edge of the ADC clock
    task automatic pulse(input int k, input int ph, input [31:0] keep, output int n0);
        logic [31:0] r;
        wait_all_waiting();
        @(posedge uut.u_adc.sar_clk);
        cyc(ph);
        n0 = n_init[k];
        wr(16'h124, keep | (32'h1 << k));
        wr(16'h124, keep);
        rd(16'h124, r);
        check(r == keep, $sformatf("0x124 reads what was written after the pulse (0x%0h, expected 0x%0h)", r, keep));
    endtask
    task automatic convert(output logic [31:0] smp);
        logic [31:0] s; int i = 0;
        wr(16'h108, 1);
        rd(16'h004, s);
        while (s[1:0] == 0 && i < 400000) begin rd(16'h004, s); i++; end
        rd(16'h00C, smp);
        rd(16'h004, s);
        while (s[3:2] != 0) rd(16'h004, s);
        cyc(2 * (sd ? sd : cd) + 20 * cd + 8);        // the hidden second conversion (sens_quiet_tb)
    endtask

    int divs [4] = '{1, 4, 37, 255};
    int sdivs [3] = '{0, 8, 255};
    initial begin
        logic [31:0] r, smp;
        int n0, n1, ph, per;
        realtime t0;
        repeat (4) @(posedge PCLK); nPOR = 1; PRESETn = 1; repeat (4) @(posedge PCLK);
        wr(16'h228, 0);                               // polling off
        wr(16'h220, 1);
        for (int i = 0; i < N; i++) set_in(i, 0.1 + 0.05 * i, 0.0);
        cyc(40);

        // ------------------------------------------------------------ RP-1
        $display("--- RP-1 the pulse at 16 phases, adc_clkdiv 1, 4, 37, 255 x adc_samplediv 0, 8, 255 ---");
        foreach (divs[di]) foreach (sdivs[si]) begin
            int taken;
            taken = 0;
            set_div(divs[di], sdivs[si]);
            per = 2 * divs[di];
            for (int p = 0; p < 16; p++) begin
                automatic int k = p % N;
                ph = (per >= 16) ? (p * per) / 16 : p;
                pulse(k, ph, 0, n0);
                n1 = n_init[k];
                after_pulse(k, n0, $sformatf("RP-1 clkdiv %0d samplediv %0d phase %0d", divs[di], sdivs[si], p));
                if (n_init[k] != n0) taken++;
            end
            $display("RP-1 adc_clkdiv %0d adc_samplediv %0d: the pulse reset its converter in %0d of 16 tries",
                     divs[di], sdivs[si], taken);
        end

        // ------------------------------------------------------------ RP-2
        $display("--- RP-2 a divider written straight after the pulse ---");
        for (int p = 0; p < 16; p++) begin
            set_div(4, 0);
            pulse(0, p, 0, n0);
            wr(16'h110, 255); cd = 255;               // raised inside the hold
            after_pulse(0, n0, $sformatf("RP-2 4 -> 255, phase %0d", p));
            set_div(255, 0);
            pulse(1, (p * 510) / 16, 0, n0);
            wr(16'h110, 1); cd = 1;                   // lowered inside the hold
            after_pulse(1, n0, $sformatf("RP-2 255 -> 1, phase %0d", p));
        end

        // ------------------------------------------------------------ RP-3
        $display("--- RP-3 a pulse on converter 0 while converter 1 is held ---");
        set_div(4, 8);
        wr(16'h124, 32'h2);
        cyc(hold_rule() + 16);
        check(st[1] == 3'd0, "RP-3: converter 1 is held in reset");
        for (int p = 0; p < 8; p++) begin
            // (converter 1 is held: wait for the others only)
            @(posedge uut.u_adc.sar_clk); cyc(p);
            n0 = n_init[0];
            wr(16'h124, 32'h3); wr(16'h124, 32'h2);
            rd(16'h124, r); check(r == 32'h2, $sformatf("RP-3 phase %0d: 0x124 reads 2 (0x%0h)", p, r));
            cyc(hold_rule() + 3 * 2 * mx() + 8);
            check(n_init[0] == n0 + 1, $sformatf("RP-3 phase %0d: converter 0 went through reset once (%0d)", p, n_init[0] - n0));
            check(st[0] == 3'd1 && uut.u_adc.inst_rst[0] == 1'b0, $sformatf("RP-3 phase %0d: converter 0 is back (state %0d)", p, st[0]));
            check(st[1] == 3'd0 && uut.u_adc.inst_rst[1] == 1'b1, $sformatf("RP-3 phase %0d: converter 1 still held", p));
        end
        rd(16'h134, r); check(r[15:8] == 8'd0, $sformatf("RP-3: held converter 1 reads 0 at 0x134 (%0d)", r[15:8]));
        rd(16'h130, r); check(r[15:8] == 8'd31, $sformatf("RP-3: held converter 1 reads 31 at 0x130 (%0d)", r[15:8]));
        wr(16'h124, 32'h0);
        cyc(1);
        check(uut.u_adc.inst_rst[1] == 1'b0, "RP-3: converter 1 released with the register (it was held long enough)");
        cyc(3 * 2 * mx());
        check(st[1] == 3'd1, "RP-3: converter 1 waits again");

        // ------------------------------------------------------------ RP-4
        $display("--- RP-4 a reset held for the rule's time: released with the register ---");
        foreach (divs[di]) begin
            set_div(divs[di], 8);
            for (int k = 0; k < N; k++) begin
                wait_all_waiting();
                n0 = n_init[k];
                wr(16'h124, 32'h1 << k);
                cyc(hold_rule());
                rd(16'h130, r); check(r[8*k +: 8] == 8'd31, $sformatf("RP-4 clkdiv %0d converter %0d held: 0x130 reads 31 (%0d)", divs[di], k, r[8*k +: 8]));
                rd(16'h134, r); check(r[8*k +: 8] == 8'd0, $sformatf("RP-4 clkdiv %0d converter %0d held: 0x134 reads 0 (%0d)", divs[di], k, r[8*k +: 8]));
                wr(16'h124, 32'h0);
                cyc(1);
                check(uut.u_adc.inst_rst[k] == 1'b0, $sformatf("RP-4 clkdiv %0d converter %0d: out of reset in the cycle after the register clears", divs[di], k));
                cyc(3 * 2 * mx());
                check(n_init[k] == n0 + 1 && st[k] == 3'd1, $sformatf("RP-4 clkdiv %0d converter %0d: reset once, waits again", divs[di], k));
            end
        end

        // ------------------------------------------------------------ RP-5
        $display("--- RP-5 a calibrated converter loses its trim by a pulse, and converts afterwards ---");
        set_div(4, 8);
        set_in(0, 0.0, 0.012);                        // an offset for the calibration to find
        wr(16'h10C, 32'h1); convert(smp); wr(16'h10C, 32'h0);
        cyc(82 * 8 + 4 * 4 + 16);                     // the hidden second calibration
        rd(16'h134, r);
        check(r[7:0] != 8'd16, $sformatf("RP-5: the calibration moved converter 0's trim off 16 (%0d)", r[7:0]));
        set_in(0, 0.1, 0.012);
        for (int p = 0; p < 8; p++) begin
            if (p != 0) begin                         // calibrate again for the next try
                set_in(0, 0.0, 0.012);
                wr(16'h10C, 32'h1); convert(smp); wr(16'h10C, 32'h0);
                cyc(82 * 8 + 4 * 4 + 16);
                set_in(0, 0.1, 0.012);
            end
            pulse(0, p, 0, n0);
            after_pulse(0, n0, $sformatf("RP-5 phase %0d", p));
            convert(smp);
            check(smp[7:0] != 8'h00 && smp[15:8] != 8'h00, $sformatf("RP-5 phase %0d: converters 0 and 1 convert after the pulse (0x%08h)", p, smp));
        end

        $display("=== RSTPULSE: %0d PASSED, %0d FAILED ===", np, nf);
        $finish;
    end
    initial begin #2.0e10; $display("FAIL: time-out"); $display("=== RSTPULSE: %0d PASSED, %0d FAILED ===", np, nf + 1); $finish; end
endmodule
