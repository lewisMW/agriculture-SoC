`timescale 1ns/1ps
// sens_trim_tb (make trim): the trim read-back (0x130 adc_trima, 0x134 adc_trimb) and the trim
// override (0x138 adc_trima_ovr, 0x13C adc_trimb_ovr, 0x140 adc_trim_ovr) of the
// sensing peripheral, at NUM_ADC_INSTANCES = 4 on the macro model. Checks:
//   T1 reset values: override registers 0, the read-back = the macros' pins =
//      sarlogic's reset trim crossed (trima 15, trimb 16 in every lane)
//   T2 override: codes and enables written, read back, on the macros' pins
//   T3 byte lanes: a write strobing only lane 2 changes only instance 2's code;
//      adc_trim_ovr ignores a write without lane 0
//   T4 calibration with the override off: the read-back follows sarlogic
//      (adc_trimb = sarlogic's trima, adc_trima = its complement) and every
//      code is inside its range at the model's comparator offset
//   T5 override on during a conversion of a dc input: the code moves with the
//      trim the macro gets (a larger trima on the macro lowers the threshold)
// Built as the other wrapper benches (SENS_CFG picks the wrapper and FSM files)
// with the bound SVA. Ends with "=== TRIM: P PASSED, F FAILED ===".
module sens_trim_tb;
    localparam int N = 4, AW = 16;
    logic PCLK = 0, CLK1HZ = 0, PRESETn = 0, nPOR = 0;
    logic PSEL = 0, PENABLE = 0, PWRITE = 0;
    logic [AW-1:0] PADDR = 0;
    logic [31:0] PWDATA = 0;
    logic [3:0] PSTRB = 4'hF;
    wire [31:0] PRDATA, RTC_PRESCALE;
    wire PREADY, PSLVERR, IRQ;
    always #50 PCLK = ~PCLK;
    always #5000 CLK1HZ = ~CLK1HZ;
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
        @(posedge PCLK); #1 PSEL = 1; PWRITE = w; PADDR = a; PWDATA = d; PSTRB = s; PENABLE = 0;
        @(posedge PCLK); #1 PENABLE = 1;
        @(posedge PCLK); while (!PREADY) @(posedge PCLK);
        r = PRDATA; #1 PSEL = 0; PENABLE = 0; PSTRB = 4'hF;
    endtask
    task automatic wr(input [AW-1:0] a, input [31:0] d, input [3:0] s = 4'hF); logic [31:0] r; xfer(1, a, d, s, r); endtask
    task automatic rd(input [AW-1:0] a, output [31:0] r); xfer(0, a, 0, 4'h0, r); endtask
    // the codes on the macros' pins, lane i = instance i
    function automatic [31:0] pins_a();
        pins_a = {3'b0, uut.u_adc.\g_adc[3] .u_afe.trima, 3'b0, uut.u_adc.\g_adc[2] .u_afe.trima,
                  3'b0, uut.u_adc.\g_adc[1] .u_afe.trima, 3'b0, uut.u_adc.u_afe.trima};
    endfunction
    function automatic [31:0] pins_b();
        pins_b = {3'b0, uut.u_adc.\g_adc[3] .u_afe.trimb, 3'b0, uut.u_adc.\g_adc[2] .u_afe.trimb,
                  3'b0, uut.u_adc.\g_adc[1] .u_afe.trimb, 3'b0, uut.u_adc.u_afe.trimb};
    endfunction
    function automatic [31:0] logic_a();   // sarlogic's own trima, lane i = instance i
        logic_a = {3'b0, uut.u_adc.g_adc[3].trima, 3'b0, uut.u_adc.g_adc[2].trima,
                   3'b0, uut.u_adc.g_adc[1].trima, 3'b0, uut.u_adc.trima};
    endfunction
    logic [31:0] d, d2;
    int code_lo, code_hi;
    initial begin
        #300 nPOR = 1; #300 PRESETn = 1;
        repeat (40) @(posedge PCLK);
        // ---- T1
        rd(16'h138, d); check(d == 0, "T1 adc_trima_ovr resets to 0");
        rd(16'h13C, d); check(d == 0, "T1 adc_trimb_ovr resets to 0");
        rd(16'h140, d); check(d == 0, "T1 adc_trim_ovr resets to 0");
        rd(16'h130, d); check(d == 32'h0F0F0F0F, $sformatf("T1 adc_trima after reset 0x0f per lane (read %08h)", d));
        check(d == pins_a(), "T1 adc_trima = the macros' trima pins");
        rd(16'h134, d); check(d == 32'h10101010, $sformatf("T1 adc_trimb after reset 0x10 per lane (read %08h)", d));
        check(d == pins_b(), "T1 adc_trimb = the macros' trimb pins");
        // ---- T2
        wr(16'h138, 32'h1F_03_11_05);
        wr(16'h13C, 32'h00_1C_02_0A);
        rd(16'h138, d); check(d == 32'h1F031105, $sformatf("T2 adc_trima_ovr reads back (%08h)", d));
        rd(16'h13C, d); check(d == 32'h001C020A, $sformatf("T2 adc_trimb_ovr reads back (%08h)", d));
        wr(16'h138, 32'hFFFF_FFFF);                     // only bits [4:0] of each lane exist
        rd(16'h138, d); check(d == 32'h1F1F1F1F, $sformatf("T2 adc_trima_ovr keeps 5 bits a lane (%08h)", d));
        wr(16'h138, 32'h1F_03_11_05);
        rd(16'h130, d); check(d == 32'h0F0F0F0F, "T2 read-back unchanged while the override is off");
        wr(16'h140, 32'h0000_000F);
        rd(16'h140, d); check(d == 32'hF, "T2 adc_trim_ovr reads back");
        rd(16'h130, d); check(d == 32'h1F031105 && d == pins_a(), $sformatf("T2 macros take the trima override (%08h, pins %08h)", d, pins_a()));
        rd(16'h134, d); check(d == 32'h001C020A && d == pins_b(), $sformatf("T2 macros take the trimb override (%08h, pins %08h)", d, pins_b()));
        wr(16'h140, 32'h0000_0005);                     // instances 0 and 2 only
        rd(16'h130, d); check(d == 32'h0F030F05 && d == pins_a(), $sformatf("T2 override per instance (%08h)", d));
        // ---- T3
        wr(16'h13C, 32'h1E1E1E1E, 4'b0100);              // lane 2 only
        rd(16'h13C, d); check(d == 32'h001E020A, $sformatf("T3 only the strobed lane changes (%08h)", d));
        wr(16'h140, 32'h0000_000F, 4'b0010);             // no lane 0: ignored
        rd(16'h140, d); check(d == 32'h5, $sformatf("T3 adc_trim_ovr needs lane 0 (%08h)", d));
        wr(16'h140, 32'h0);
        rd(16'h130, d); check(d == 32'h0F0F0F0F, "T3 override off: back to sarlogic's codes");
        // ---- T4: calibrate all four, then read back
        wr(16'h10C, 32'hF);                              // adc_cal, all instances
        wr(16'h108, 32'h1);                              // trigger
        repeat (20000) @(posedge PCLK);
        rd(16'h134, d); d2 = logic_a();
        check(d == d2, $sformatf("T4 adc_trimb = sarlogic's trima after calibration (%08h, logic %08h)", d, d2));
        rd(16'h130, d2); check(d2 == (~d & 32'h1F1F1F1F), $sformatf("T4 adc_trima = its complement (%08h)", d2));
        for (int i = 0; i < 4; i++)
            check(d[8*i +: 5] != 5'd0 && d[8*i +: 5] != 5'd31,
                  $sformatf("T4 instance %0d calibrated inside the range (code %0d)", i, d[8*i +: 5]));
        $display("T4 calibrated codes (adc_trimb): %0d %0d %0d %0d", d[4:0], d[12:8], d[20:16], d[28:24]);
        // ---- T5: one instance, conversions with the override at two codes
        wr(16'h10C, 32'h0);
        wr(16'h220, 32'h1);                              // fifo_clear
        wr(16'h13C, 32'h0); wr(16'h138, 32'h0);
        wr(16'h138, 32'h0000_0000); wr(16'h13C, 32'h0000_001F); wr(16'h140, 32'h1);  // trimb 31: threshold up
        wr(16'h220, 32'h1); wr(16'h108, 32'h1); repeat (3000) @(posedge PCLK);
        rd(16'h00C, d); code_lo = d[7:0];
        wr(16'h138, 32'h0000_001F); wr(16'h13C, 32'h0000_0000);                     // trima 31: threshold down
        wr(16'h220, 32'h1); wr(16'h108, 32'h1); repeat (3000) @(posedge PCLK);
        rd(16'h00C, d); code_hi = d[7:0];
        check(code_hi > code_lo + 4, $sformatf("T5 the code follows the trim the macro gets (trimb 31: 0x%02h, trima 31: 0x%02h)", code_lo, code_hi));
        wr(16'h140, 32'h0);
        $display("=== TRIM: %0d PASSED, %0d FAILED ===", np, nf);
        $finish;
    end
    initial begin #50_000_000 $display("TIMEOUT"); $display("=== TRIM: %0d PASSED, %0d FAILED ===", np, nf + 1); $finish; end
endmodule
