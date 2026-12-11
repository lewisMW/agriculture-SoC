`timescale 1ns/1ps
// sens_flags_tb (make -f fix_benches.mk flags): the two status flags added after the review of build 17m.
//   status[7]  the last read of the sample register (0x00C) found the FIFO empty (what it returned, 0, is no sample)
//   status[8]  the last trigger was not taken (it came while a capture was under way, and was dropped)
// Both change only as the register documentation says: bit 7 at a read of 0x00C (set: empty; cleared: a sample
// was read), bit 8 at a trigger (set: dropped; cleared: taken), both cleared by fifo_clear (0x220) and by the
// system reset; a read of the status register changes neither. On the peripheral with one converter:
//   FL-1 after reset both read 0, and the bits above them read 0;
//   FL-2 bit 7: an empty read sets it; status reads, reads of other registers and an arriving sample leave it;
//        the read that takes a sample clears it; the read after the last sample sets it; fifo_clear clears it;
//   FL-3 bit 8: a trigger during a capture sets it and adds no sample; the next trigger taken clears it; a
//        trigger with the FIFO full is TAKEN (bit 8 stays 0; bit 4 says the sample was dropped), and a second
//        trigger two cycles behind it is dropped (bit 8); a trigger into a capture that ends in the conversion
//        time-out is dropped too, and the first trigger after the time-out is taken; fifo_clear clears bit 8;
//   FL-4 the system reset clears both;
//   FL-5 random triggers, sample reads and FIFO clears (SEEDed): after every trigger the bit says whether the
//        state machine was idle in the trigger's cycle; after every sample read bit 7 says whether the FIFO was
//        empty at the read; and, with FL_MIRROR defined (the fixed logic), the wrapper's follower of the state
//        machine is idle in exactly the cycles the state machine is, through the whole bench.
// Ends with "=== FLAGS: P PASSED, F FAILED ===". Without FL_MIRROR it builds on the logic without the flags
// (there every check of a set flag fails).
module sens_flags_tb;
    localparam int N = 1, AW = 16;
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
    int n_wr = 0;                                 // samples written into the FIFO
    always @(posedge PCLK) if (PRESETn && uut.fifo_write_en && !uut.fifo_full) n_wr++;
    // what happened at the last trigger and at the last read of 0x00C, seen from outside the wrapper
    logic last_trig_dropped = 0, last_rd_empty = 0;
    int n_trig = 0, n_drop = 0;
    always @(posedge PCLK) if (PRESETn) begin
        if (uut.sample_trig) begin last_trig_dropped <= !fsm_idle; n_trig++; if (!fsm_idle) n_drop++; end
        if (PSEL && PENABLE && !PWRITE && PADDR == 16'h00C) last_rd_empty <= uut.fifo_empty;
    end
`ifdef FL_MIRROR
    int n_mirror_bad = 0;
    always @(negedge PCLK) if (PRESETn && ((uut.g_st_trig_drop.m_state == 3'd0) != fsm_idle)) n_mirror_bad++;
`endif

    task automatic xfer(input bit w, input [AW-1:0] a, input [31:0] d, input [3:0] s, output [31:0] r);
        @(posedge PCLK); #1 PSEL = 1; PWRITE = w; PADDR = a; PWDATA = d; PSTRB = s; PENABLE = 0;
        @(posedge PCLK); #1 PENABLE = 1;
        @(posedge PCLK); while (!PREADY) @(posedge PCLK);
        r = PRDATA; #1 PSEL = 0; PENABLE = 0;
    endtask
    task automatic wr(input [AW-1:0] a, input [31:0] d); logic [31:0] r; xfer(1, a, d, 4'hF, r); endtask
    task automatic rd(input [AW-1:0] a, output [31:0] r); xfer(0, a, 0, 4'h0, r); endtask
    task automatic cyc(input int n); repeat (n) @(posedge PCLK); endtask
    // two triggers with no idle cycle between the two transfers (the second's access two cycles after the first's)
    task automatic trig_twice();
        @(posedge PCLK); #1 PSEL = 1; PWRITE = 1; PADDR = 16'h108; PWDATA = 1; PSTRB = 4'hF; PENABLE = 0;
        @(posedge PCLK); #1 PENABLE = 1;
        @(posedge PCLK); #1 PENABLE = 0;
        @(posedge PCLK); #1 PENABLE = 1;
        @(posedge PCLK); #1 PSEL = 0; PENABLE = 0;
    endtask
    task automatic st(output logic [31:0] s); rd(16'h004, s); endtask

    // the capture under way has ended: the state machine idle again (bounded), then the hidden second conversion
    task automatic wait_done();
        int i = 0;
        cyc(4);
        while (!fsm_idle && i < 100000) begin cyc(1); i++; end
        cyc(150);
    endtask

    int seed = 1;
    initial begin
        logic [31:0] s, r;
        int w0, d0;
        void'($value$plusargs("seed=%d", seed));
        cyc(4); nPOR = 1; PRESETn = 1; cyc(4);
        wr(16'h228, 0);                               // polling off: every trigger is the bench's
        uut.u_adc.u_afe.mode = 2; uut.u_adc.u_afe.vdc = 0.1; uut.u_adc.u_afe.vos = 0.0;

        // ------------------------------------------------------------ FL-1
        st(s); check(s[31:7] == 0, $sformatf("FL-1 status bits 31:7 read 0 after reset (0x%08h)", s));

        // ------------------------------------------------------------ FL-2
        $display("--- FL-2 bit 7: the last read of 0x00C found the FIFO empty ---");
        rd(16'h00C, r); st(s);
        check(r == 0 && s[7] == 1'b1, $sformatf("FL-2 an empty read returns 0 and sets bit 7 (data 0x%0h, status 0x%08h)", r, s));
        check(s[31:9] == 0, $sformatf("FL-2 status bits 31:9 read 0 (0x%08h)", s));
        st(s); st(s); check(s[7] == 1'b1, "FL-2 reading status does not clear bit 7");
        rd(16'h008, r); rd(16'h120, r); st(s); check(s[7] == 1'b1, "FL-2 reads of other registers leave bit 7");
        wr(16'h108, 1); wait_done(); st(s);
        check(s[1:0] == 2'b01 && s[7] == 1'b1, $sformatf("FL-2 a sample arriving leaves bit 7 (status 0x%08h)", s));
        rd(16'h00C, r); st(s);
        check(r[7:0] != 0 && s[7] == 1'b0, $sformatf("FL-2 the read that takes a sample clears bit 7 (data 0x%0h, status 0x%08h)", r, s));
        rd(16'h00C, r); st(s);
        check(r == 0 && s[7] == 1'b1, "FL-2 the read after the last sample sets bit 7 again");
        wr(16'h220, 1); st(s);
        check(s[7] == 1'b0, $sformatf("FL-2 fifo_clear clears bit 7 (status 0x%08h)", s));

        // ------------------------------------------------------------ FL-3
        $display("--- FL-3 bit 8: the last trigger was not taken ---");
        w0 = n_wr;
        wr(16'h108, 1); st(s);
        check(s[8] == 1'b0, $sformatf("FL-3 a trigger taken: bit 8 is 0 (status 0x%08h)", s));
        wr(16'h108, 1); st(s);
        check(s[8] == 1'b1, $sformatf("FL-3 a trigger during the capture sets bit 8 (status 0x%08h)", s));
        st(s); check(s[8] == 1'b1, "FL-3 reading status does not clear bit 8");
        wait_done(); st(s);
        check(n_wr - w0 == 1 && s[8] == 1'b1, $sformatf("FL-3 one sample for the two triggers, bit 8 still set (%0d samples, status 0x%08h)", n_wr - w0, s));
        wr(16'h108, 1); st(s);
        check(s[8] == 1'b0, "FL-3 the next trigger, taken, clears bit 8");
        wait_done();
        check(n_wr - w0 == 2, "FL-3 and brings its sample");
        wr(16'h108, 1); wr(16'h108, 1); st(s); check(s[8] == 1'b1, "FL-3 dropped again");
        wr(16'h220, 1); st(s); check(s[8] == 1'b0, "FL-3 fifo_clear clears bit 8");
        wait_done(); wr(16'h220, 1);
        // the FIFO full: a trigger is taken (and its sample refused), a second one two cycles later is dropped
        for (int i = 0; i < 16; i++) begin wr(16'h108, 1); wait_done(); end
        st(s); check(s[1:0] == 2'b10, $sformatf("FL-3 the FIFO is full (status 0x%08h)", s));
        wr(16'h108, 1); cyc(6); st(s);
        check(s[8] == 1'b0 && s[4] == 1'b1, $sformatf("FL-3 FIFO full: the trigger is taken (bit 8 = 0), its sample dropped (bit 4) (status 0x%08h)", s));
        d0 = n_drop;
        trig_twice(); cyc(6); st(s);
        check(n_drop - d0 == 1 && s[8] == 1'b1, $sformatf("FL-3 FIFO full: a second trigger two cycles behind is dropped and flagged (%0d dropped, status 0x%08h)", n_drop - d0, s));
        wait_done(); wr(16'h220, 1);
        // a capture that ends in the conversion time-out (the converter held in reset)
        wr(16'h124, 1); cyc(40);
        wr(16'h108, 1); st(s); check(s[8] == 1'b0, "FL-3 time-out capture: its trigger is taken");
        wr(16'h108, 1); st(s); check(s[8] == 1'b1, "FL-3 time-out capture: a trigger during it is dropped");
        begin int i = 0; st(s); while (s[6] == 0 && i < 100000) begin st(s); i++; end end
        check(s[6] == 1'b1, "FL-3 the capture timed out (bit 6)");
        wait_done();
        wr(16'h124, 0); cyc(60);
        wr(16'h108, 1); st(s); check(s[8] == 1'b0, "FL-3 the first trigger after the time-out is taken");
        wait_done(); wr(16'h220, 1);

        // ------------------------------------------------------------ FL-4
        wait_done();
        rd(16'h00C, r); wr(16'h108, 1); wr(16'h108, 1); st(s);
        check(s[8:7] == 2'b11, $sformatf("FL-4 both flags set (status 0x%08h)", s));
        @(negedge PCLK); PRESETn = 0; cyc(3); @(negedge PCLK); PRESETn = 1; cyc(3);
        st(s); check(s[31:7] == 0, $sformatf("FL-4 the system reset clears both (status 0x%08h)", s));
        wr(16'h228, 0);
        uut.u_adc.u_afe.mode = 2; uut.u_adc.u_afe.vdc = 0.1; uut.u_adc.u_afe.vos = 0.0;

        // ------------------------------------------------------------ FL-5
        $display("--- FL-5 random triggers, reads and clears (seed %0d) ---", seed);
        void'($urandom(seed));
        for (int i = 0; i < 4000; i++) begin
            int op = $urandom_range(0, 9);
            if (op < 5) begin
                wr(16'h108, 1); cyc(1); st(s);
                if (n_trig != 0) check(s[8] == last_trig_dropped, $sformatf("FL-5 op %0d: bit 8 = %0b after a trigger that was %s", i, s[8], last_trig_dropped ? "dropped" : "taken"));
            end else if (op < 8) begin
                rd(16'h00C, r); st(s);
                check(s[7] == last_rd_empty, $sformatf("FL-5 op %0d: bit 7 = %0b after a read with the FIFO %s", i, s[7], last_rd_empty ? "empty" : "not empty"));
                check(!(last_rd_empty && r != 0), "FL-5 an empty read returns 0");
            end else if (op == 8) begin
                wr(16'h220, 1); st(s);
                check(s[8:7] == 2'b00, $sformatf("FL-5 op %0d: fifo_clear clears both (status 0x%08h)", i, s));
            end else begin
                trig_twice();
            end
            cyc($urandom_range(0, 12));
            if ($urandom_range(0, 40) == 0) cyc(400);
        end
        check(n_drop > 50 && n_trig - n_drop > 50, $sformatf("FL-5 the traffic dropped and took triggers (%0d dropped of %0d)", n_drop, n_trig));
`ifdef FL_MIRROR
        check(n_mirror_bad == 0, $sformatf("FL-5 the wrapper's follower is idle exactly when the state machine is (%0d cycles differ)", n_mirror_bad));
`endif
        $display("=== FLAGS: %0d PASSED, %0d FAILED ===", np, nf);
        $finish;
    end
    initial begin #2.0e10; $display("FAIL: time-out"); $display("=== FLAGS: %0d PASSED, %0d FAILED ===", np, nf + 1); $finish; end
endmodule
