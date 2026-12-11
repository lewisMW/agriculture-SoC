// =============================================================================
// chip_fix_dir_tb.sv - directed cases for cover points of
// chip_fix_assertions.sv that the benches of the fixes (sens_rstpulse_tb,
// sens_prescale_rst_tb, sens_flags_tb) do not reach:
//
//   DIR-1  rst_second_bit      a converter's reset bit rises while another
//                              converter's bit is still held: one counter holds
//                              both for the new count (two converters)
//   DIR-2  trig_drop_in_pre    a trigger in the cycle right after a taken one.
//                              Two bus writes are at least two cycles apart, so
//                              only the RTC's alarm can come there: the alarm is
//                              forced for one cycle at a swept distance behind a
//                              written trigger
//   DIR-3  (an attempt)        a trigger around the end of the capture whose
//                              sample fills the FIFO. The follower's fifth state
//                              (a sample that FINDS the FIFO full) is not reached
//                              by it or by any other bench: chip_fix_assertions.sv
//                              reports that state as information, not as a gated
//                              point. The case stays for the flag's check there
//
// After every forced trigger status bit 8 is compared with what the state
// machine itself did (idle or not in that cycle); the assertions of
// chip_fix_assertions.sv are bound and judge every cycle.
// Run: make -f ../verif/chip/Makefile.chip sva (from Wrapper/).
// Ends with "=== CHIP-FIX-DIR: P PASSED, F FAILED ===".
// =============================================================================
`timescale 1ns/1ps
module chip_fix_dir_tb;
    localparam int N = 2, AW = 16;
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

    int np = 0, nf = 0;
    task automatic check(input bit c, input string what);
        if (c) np++; else begin nf++; if (nf <= 40) $display("FAIL: %s", what); end
    endtask
    // the state machine itself (FSM/wrapper_control.v: state 0 is its idle state)
    wire fsm_idle = (uut.u_ctrl.current_state == 5'd0);
    // what the state machine did with the last trigger, seen from outside the wrapper's new logic
    logic last_trig_dropped = 0;
    int n_trig = 0, n_drop = 0;
    always @(posedge PCLK) if (PRESETn && uut.sample_trig) begin
        last_trig_dropped <= !fsm_idle; n_trig++; if (!fsm_idle) n_drop++;
    end

    task automatic xfer(input bit w, input [AW-1:0] a, input [31:0] d, input [3:0] s, output [31:0] r);
        @(posedge PCLK); #1 PSEL = 1; PWRITE = w; PADDR = a; PWDATA = d; PSTRB = s; PENABLE = 0;
        @(posedge PCLK); #1 PENABLE = 1;
        @(posedge PCLK); while (!PREADY) @(posedge PCLK);
        r = PRDATA; #1 PSEL = 0; PENABLE = 0;
    endtask
    task automatic wr(input [AW-1:0] a, input [31:0] d); logic [31:0] r; xfer(1, a, d, 4'hF, r); endtask
    task automatic rd(input [AW-1:0] a, output [31:0] r); xfer(0, a, 0, 4'h0, r); endtask
    task automatic cyc(input int n); repeat (n) @(posedge PCLK); endtask
    task automatic wait_done();
        int i = 0;
        cyc(4);
        while (!fsm_idle && i < 100000) begin cyc(1); i++; end
        cyc(150);
    endtask
    // the RTC's alarm for one clock cycle, d cycles from now
    task automatic alarm_in(input int d);
        cyc(d);
        #1 force uut.rtc_trig = 1'b1;
        @(posedge PCLK);
        #1 release uut.rtc_trig;
    endtask
    task automatic check_flag(input string what);
        logic [31:0] s;
        wait_done();
        rd(16'h004, s);
        check(s[8] === last_trig_dropped, $sformatf("%s: status bit 8 is %0d, the state machine %s the last trigger",
                                                    what, s[8], last_trig_dropped ? "dropped" : "took"));
    endtask

    initial begin
        logic [31:0] s, r;
        int n0, k;
        cyc(4); nPOR = 1; PRESETn = 1; cyc(4);
        wr(16'h228, 0);                               // polling off: every trigger is the bench's

        // ---------------------------------------------------------------- DIR-1
        // adc_clkdiv 37: the hold is 2 x 37 + 4 = 78 cycles. Bit 0 pulsed, then bit 1 pulsed 20
        // cycles later: both are held, and for 78 cycles more from the second rise.
        wr(16'h110, 37);
        wr(16'h124, 32'h1); wr(16'h124, 32'h0);
        cyc(20);
        check(uut.adc_inst_rst_hold === 2'b01, $sformatf("DIR-1 bit 0 is held after its pulse (%b)", uut.adc_inst_rst_hold));
        wr(16'h124, 32'h2); wr(16'h124, 32'h0);
        check(uut.adc_inst_rst_hold === 2'b11, $sformatf("DIR-1 both bits are held after the second pulse (%b)", uut.adc_inst_rst_hold));
        rd(16'h124, r);
        check(r === 32'h0, $sformatf("DIR-1 0x124 reads the register, 0 (0x%08h)", r));
        cyc(60);
        check(uut.adc_inst_rst_hold === 2'b11, $sformatf("DIR-1 both bits still held 60 cycles after the second pulse (%b)", uut.adc_inst_rst_hold));
        cyc(40);
        check(uut.adc_inst_rst_hold === 2'b00, $sformatf("DIR-1 no bit held 100 cycles after the second pulse (%b)", uut.adc_inst_rst_hold));
        wr(16'h110, 4);
        cyc(600);

        // ---------------------------------------------------------------- DIR-2
        // a written trigger, then the alarm 0 to 7 cycles behind the end of the write
        // (an alarm in the trigger's own cycle is one trigger, taken: not counted as dropped)
        n0 = n_drop;
        for (int d = 0; d < 8; d++) begin
            wr(16'h220, 1);
            wait_done();
            wr(16'h108, 1);
            alarm_in(d);
            check_flag($sformatf("DIR-2 alarm %0d cycles behind a trigger", d));
        end
        check(n_drop - n0 >= 6, $sformatf("DIR-2 the state machine dropped at least 6 of the 8 alarms (%0d)", n_drop - n0));

        // ---------------------------------------------------------------- DIR-3
        // fill the FIFO to one below full, then for k = 0..5: the sample that fills it, and the
        // alarm k cycles after the ADC's enable is seen low; one entry is read before the next round
        wr(16'h220, 1);
        wait_done();
        k = 0;
        while (uut.status_reg[1:0] !== 2'b10 && k < 40) begin wr(16'h108, 1); wait_done(); k++; end
        check(uut.status_reg[1:0] === 2'b10, "DIR-3 the FIFO is full after the fill");
        for (int d = 0; d < 6; d++) begin
            rd(16'h00C, r);                           // one entry out: one below full
            cyc(4);
            wr(16'h108, 1);
            k = 0;
            while (uut.adc_en !== 1'b1 && k < 1000) begin cyc(1); k++; end
            while (uut.adc_en === 1'b1 && k < 100000) begin cyc(1); k++; end
            alarm_in(d);
            check_flag($sformatf("DIR-3 alarm %0d cycles after the capture that fills the FIFO", d));
            check(uut.status_reg[1:0] === 2'b10, $sformatf("DIR-3 the FIFO is full again (round %0d)", d));
        end

        $display("    (%0d triggers, %0d dropped by the state machine)", n_trig, n_drop);
        $display("=== CHIP-FIX-DIR: %0d PASSED, %0d FAILED ===", np, nf);
        $finish;
    end
    initial begin #2.0e10; $display("FAIL: time-out"); $display("=== CHIP-FIX-DIR: %0d PASSED, %0d FAILED ===", np, nf + 1); $finish; end
endmodule
