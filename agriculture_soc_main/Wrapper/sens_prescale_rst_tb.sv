`timescale 1ns/1ps
// sens_prescale_rst_tb (make -f fix_benches.mk prescale): rtc_prescale (0x22C) returns to its reset value at
// every SYSTEM reset, and the RTC's time is kept through it.
// rtc_prescale was reset by power-on only, while polling (rtc_ctrl) and the converters' enables come back at
// every system reset: a warm, watchdog or debugger reset that found a small prescale polled at that rate on
// every converter while the boot ROM ran, before any program could stop it. With PRESCALE_SYSRST (the wrapper's
// switch) the register is reset by the system reset too. On the peripheral:
//   PR-1 after power-on: 0x22C and the RTC_PRESCALE output hold the reset value;
//   PR-2 a small value written, then a system reset (PRESETn alone): the output is the reset value while the
//        reset is held and after it, 0x22C reads the reset value; polling is on again (the reason for the fix);
//   PR-3 the RTC's time is kept through that reset: the time register reads no less than before it, and
//        goes on counting;
//   PR-4 the register works after the reset: a value written reads back, all four byte lanes;
//   PR-5 a power-on reset alone (nPOR low, PRESETn high) still resets it.
// Ends with "=== PRESCALE-RST: P PASSED, F FAILED ===". On the logic without the switch PR-2 fails.
module sens_prescale_rst_tb;
    localparam int N = 1, AW = 16;
    localparam [31:0] PRESC_RST = 32'd5_000_000;
    localparam real TP = 100.0;                  // PCLK period, ns
    logic PCLK = 0, CLK1HZ = 0, PRESETn = 0, nPOR = 0;
    logic PSEL = 0, PENABLE = 0, PWRITE = 0;
    logic [AW-1:0] PADDR = 0;
    logic [31:0] PWDATA = 0;
    logic [3:0] PSTRB = 4'hF;
    wire [31:0] PRDATA, RTC_PRESCALE;
    wire PREADY, PSLVERR, IRQ;
    always #(TP/2) PCLK = ~PCLK;
    always #(TP*32) CLK1HZ = ~CLK1HZ;            // an RTC "second" of 64 PCLK cycles
    adc_apb_wrapper_rev2 #(.ADDR_WIDTH(AW), .NUM_ADC_INSTANCES(N)) uut (
        .PCLK(PCLK), .CLK1HZ(CLK1HZ), .RTC_PRESCALE(RTC_PRESCALE), .PRESETn(PRESETn), .nPOR(nPOR),
        .PSEL(PSEL), .PADDR(PADDR), .PENABLE(PENABLE), .PWRITE(PWRITE), .PWDATA(PWDATA),
        .PRDATA(PRDATA), .PREADY(PREADY), .PSLVERR(PSLVERR),
        .APBACTIVE(1'b1), .PPROT(3'b0), .PSTRB(PSTRB), .IRQ(IRQ),
        .ADC_VINP(2'b00), .ADC_VINN(2'b00));

    int np = 0, nf = 0;
    task automatic check(input bit c, input string what);
        if (c) np++; else begin nf++; $display("FAIL: %s", what); end
    endtask
    task automatic xfer(input bit w, input [AW-1:0] a, input [31:0] d, input [3:0] s, output [31:0] r);
        int i = 0;
        @(posedge PCLK); #1 PSEL = 1; PWRITE = w; PADDR = a; PWDATA = d; PSTRB = s; PENABLE = 0;
        @(posedge PCLK); #1 PENABLE = 1;
        @(posedge PCLK); while (!PREADY && i < 2000) begin @(posedge PCLK); i++; end
        r = PRDATA; #1 PSEL = 0; PENABLE = 0;
    endtask
    task automatic wr(input [AW-1:0] a, input [31:0] d); logic [31:0] r; xfer(1, a, d, 4'hF, r); endtask
    task automatic rd(input [AW-1:0] a, output [31:0] r); xfer(0, a, 0, 4'h0, r); endtask
    task automatic cyc(input int n); repeat (n) @(posedge PCLK); endtask

    initial begin
        logic [31:0] r, t0, t1, t2;
        cyc(4); nPOR = 1; PRESETn = 1; cyc(4);
        wr(16'h228, 0);                               // polling off: the bench has no use for conversions

        // ------------------------------------------------------------ PR-1
        rd(16'h22C, r);
        check(r == PRESC_RST && RTC_PRESCALE == PRESC_RST, $sformatf("PR-1 reset value after power-on (0x%08h, output 0x%08h)", r, RTC_PRESCALE));

        // ------------------------------------------------------------ PR-2, PR-3
        wr(16'h208, 32'd1000);                        // a time, to see it kept
        cyc(64 * 8);                                  // (a load is taken some ticks after the write)
        wr(16'h22C, 32'd20);
        rd(16'h22C, r); check(r == 32'd20 && RTC_PRESCALE == 32'd20, $sformatf("PR-2 a small prescale written reads back (%0d)", r));
        rd(16'h200, t0);
        check(t0 >= 32'd1000, $sformatf("PR-3 the time was set (%0d)", t0));
        @(negedge PCLK); PRESETn = 0;                 // a system reset: the power-on reset stays high
        cyc(1);
        check(RTC_PRESCALE == PRESC_RST, $sformatf("PR-2 the output is the reset value while the system reset is held (%0d)", RTC_PRESCALE));
        cyc(5);
        @(negedge PCLK); PRESETn = 1;
        cyc(2);
        check(RTC_PRESCALE == PRESC_RST, $sformatf("PR-2 the output is the reset value after the system reset (%0d)", RTC_PRESCALE));
        rd(16'h22C, r); check(r == PRESC_RST, $sformatf("PR-2 0x22C reads the reset value after the system reset (%0d)", r));
        rd(16'h228, r); check(r == 32'd1, "PR-2 polling is on again after the system reset (why the prescale must not stay small)");
        wr(16'h228, 0);
        rd(16'h200, t1);
        check(t1 >= t0 && t1 < t0 + 32'd8, $sformatf("PR-3 the time is kept through the system reset (%0d before, %0d after)", t0, t1));
        cyc(64 * 6);
        rd(16'h200, t2);
        check(t2 > t1, $sformatf("PR-3 the time goes on counting (%0d, then %0d)", t1, t2));

        // ------------------------------------------------------------ PR-4
        wr(16'h22C, 32'hA5C3_0F69);
        rd(16'h22C, r); check(r == 32'hA5C3_0F69 && RTC_PRESCALE == 32'hA5C3_0F69, $sformatf("PR-4 the register works after the reset (0x%08h)", r));
        xfer(1, 16'h22C, 32'h1122_3344, 4'b0100, r);
        rd(16'h22C, r); check(r == 32'hA522_0F69, $sformatf("PR-4 a byte-lane write changes its lane only (0x%08h)", r));

        // ------------------------------------------------------------ PR-5
        @(negedge PCLK); nPOR = 0; cyc(1);
        check(RTC_PRESCALE == PRESC_RST, $sformatf("PR-5 a power-on reset alone resets it (%0d)", RTC_PRESCALE));
        PRESETn = 0; cyc(3); @(negedge PCLK); nPOR = 1; PRESETn = 1; cyc(3);
        rd(16'h22C, r); check(r == PRESC_RST, $sformatf("PR-5 0x22C reads the reset value after power-on (%0d)", r));

        $display("=== PRESCALE-RST: %0d PASSED, %0d FAILED ===", np, nf);
        $finish;
    end
    initial begin #5.0e7; $display("FAIL: time-out"); $display("=== PRESCALE-RST: %0d PASSED, %0d FAILED ===", np, nf + 1); $finish; end
endmodule
