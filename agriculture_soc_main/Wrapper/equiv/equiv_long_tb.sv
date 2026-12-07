`timescale 1ns/1ps
// equiv_long_tb: long random stimulus on adc_apb_wrapper_rev2.v (uut) and
// adc_apb_wrapper_rev1.v (uut_x, module renamed adc_apb_wrapper_rev1_dut), the
// same inputs on both, every output and the register state compared in every
// cycle (equiv_cmp.vh). Stimulus: legal APB transfers biased to the register map
// (RTC region, unmapped offsets, random byte strobes, wait states honoured),
// idle stretches for conversions and RTC alarms, bursts of random APB pins
// (protocol violations), and asynchronous PRESETn and nPOR pulses at random
// moments, also in the middle of transfers.
//   +seed=<n>  +ops=<n>; parameter N = NUM_ADC_INSTANCES (1..4)
module equiv_long_tb;
    parameter ADDR_WIDTH = 12;
    parameter N = 1;                        // NUM_ADC_INSTANCES

    reg                   PCLK = 0, CLK1HZ = 0, PRESETn = 0, nPOR = 0;
    reg                   PSEL = 0, PENABLE = 0, PWRITE = 0, APBACTIVE = 1;
    reg  [ADDR_WIDTH-1:0] PADDR = 0;
    reg  [31:0]           PWDATA = 0;
    reg  [2:0]            PPROT = 0;
    reg  [3:0]            PSTRB = 4'hF;
    wire [31:0]           PRDATA, X_PRDATA, R_PRESC, X_PRESC;
    wire                  PREADY, PSLVERR, R_IRQ, X_PREADY, X_PSLVERR, X_IRQ;

    adc_apb_wrapper_rev2 #(.ADDR_WIDTH(ADDR_WIDTH), .DATA_WIDTH(32), .DEFAULT_ALARM_OFFSET(32'd1),
                           .NUM_ADC_INSTANCES(N)) uut (
        .PCLK(PCLK), .CLK1HZ(CLK1HZ), .RTC_PRESCALE(R_PRESC), .PRESETn(PRESETn), .nPOR(nPOR),
        .PSEL(PSEL), .PADDR(PADDR), .PENABLE(PENABLE), .PWRITE(PWRITE), .PWDATA(PWDATA),
        .PRDATA(PRDATA), .PREADY(PREADY), .PSLVERR(PSLVERR),
        .APBACTIVE(APBACTIVE), .PPROT(PPROT), .PSTRB(PSTRB), .IRQ(R_IRQ),
        .ADC_VINP(2'b00), .ADC_VINN(2'b00));
    adc_apb_wrapper_rev1_dut #(.ADDR_WIDTH(ADDR_WIDTH), .DATA_WIDTH(32), .DEFAULT_ALARM_OFFSET(32'd1),
                               .NUM_ADC_INSTANCES(N)) uut_x (
        .PCLK(PCLK), .CLK1HZ(CLK1HZ), .RTC_PRESCALE(X_PRESC), .PRESETn(PRESETn), .nPOR(nPOR),
        .PSEL(PSEL), .PADDR(PADDR), .PENABLE(PENABLE), .PWRITE(PWRITE), .PWDATA(PWDATA),
        .PRDATA(X_PRDATA), .PREADY(X_PREADY), .PSLVERR(X_PSLVERR),
        .APBACTIVE(APBACTIVE), .PPROT(PPROT), .PSTRB(PSTRB), .IRQ(X_IRQ),
        .ADC_VINP(2'b00), .ADC_VINN(2'b00));

    `define EQ_R_PRDATA PRDATA
    `define EQ_R_PREADY PREADY
    `define EQ_R_PSLVERR PSLVERR
    `define EQ_R_IRQ R_IRQ
    `define EQ_R_PRESC R_PRESC
    `include "equiv_cmp.vh"

    always #5 PCLK = ~PCLK;                 // 100 MHz
    always #370 CLK1HZ = ~CLK1HZ;           // a fast "1 Hz" tick: 740 ns per RTC second

    integer seed = 1, n_ops = 20000;
    integer n_wr = 0, n_rd = 0, n_rtc = 0, n_unm = 0, n_part = 0, n_garb = 0, n_rst = 0, n_por = 0;
    integer n_stall = 0, n_push = 0, n_irq = 0, n_rtrig = 0, n_mtrig = 0, n_clr = 0, n_drop = 0;
    integer n_full = 0, n_tmo = 0;
    reg irq_q = 0;

    // activity counters on the reference (equal on the candidate, or the compare fails)
    always @(posedge PCLK) begin
        if (uut.fifo_write_en) n_push = n_push + 1;
        if (uut.rtc_trig)      n_rtrig = n_rtrig + 1;
        if (uut.manual_trig)   n_mtrig = n_mtrig + 1;
        if (uut.fifo_clear)    n_clr = n_clr + 1;
        if (uut.fifo_full)     n_full = n_full + 1;
        if (uut.status_reg[4]) n_drop = n_drop + 1;
        if (uut.status_reg[6]) n_tmo = n_tmo + 1;
        if (PSEL && PENABLE && !PREADY) n_stall = n_stall + 1;
        if (R_IRQ && !irq_q) n_irq = n_irq + 1;
        irq_q = R_IRQ;
    end

    function [31:0] rnd(input integer m); begin rnd = $unsigned($random(seed)) % m; end endfunction

    // an address: mostly the map, sometimes the RTC region, unmapped or anywhere
    function [ADDR_WIDTH-1:0] pick_addr(input integer dummy);
        integer k;
        reg [ADDR_WIDTH-1:0] a;
        begin
            k = rnd(100);
            if (k < 60) begin
                case (rnd(19))
                    0: a = 'h004;  1: a = 'h008;  2: a = 'h00C;  3: a = 'h00C;
                    4: a = 'h100;  5: a = 'h104;  6: a = 'h108;  7: a = 'h10C;
                    8: a = 'h110;  9: a = 'h114; 10: a = 'h118; 11: a = 'h220;
                   12: a = 'h224; 13: a = 'h228; 14: a = 'h22C; 15: a = 'h11C;
                   16: a = 'h120; 17: a = 'h124; default: a = 'h004;
                endcase
            end else if (k < 85) a = 'h200 + 4 * rnd(8);                 // PL031 registers
            else if (k < 95) begin                                          // unmapped
                case (rnd(6))
                    0: a = 'h000; 1: a = 'h010; 2: a = 'h128; 3: a = 'h230; 4: a = 'h300; default: a = 'h0FC;
                endcase
            end else a = rnd(1 << ADDR_WIDTH);                              // anywhere (also unaligned)
            pick_addr = a;
        end
    endfunction

    // data that makes the registers do something within a short run
    function [31:0] pick_data(input [ADDR_WIDTH-1:0] a);
        begin
            pick_data = $random(seed);
            if (rnd(4) != 0) case (a)
                'h108, 'h228:       pick_data = rnd(4);
                'h10C, 'h11C:       pick_data = rnd(16);             // adc_cal, adc_inst_en: per instance
                'h124:              pick_data = (rnd(4) == 0) ? rnd(16) : 0;   // adc_inst_rst, mostly released
                'h110, 'h114:       pick_data = (rnd(8) == 0) ? (rnd(2) ? 32'd0 : 32'd255) : 1 + rnd(6);
                'h118:              pick_data = rnd(4);
                'h224:              pick_data = rnd(4);
                'h208:              pick_data = rnd(1000);         // RTCLR
                'h204:              pick_data = rnd(50);           // RTCMR
                'h20C:              pick_data = rnd(2);            // RTCCR
                'h210, 'h21C:       pick_data = rnd(2);            // RTCIMSC, RTCICR
                default: ;
            endcase
        end
    endfunction

    task apb(input wr, input [ADDR_WIDTH-1:0] a, input [31:0] d, input [3:0] strb);
        integer g;
        begin
            @(posedge PCLK); #1; PSEL = 1; PADDR = a; PWRITE = wr; PWDATA = d; PSTRB = strb; PENABLE = 0;
            PPROT = rnd(8);
            @(posedge PCLK); #1; PENABLE = 1;
            @(posedge PCLK); g = 0;
            while (!PREADY && g < 200) begin @(posedge PCLK); g = g + 1; end
            #1; PSEL = 0; PENABLE = 0;
            if (rnd(2)) begin PWRITE = 0; PADDR = 0; end              // sometimes leave the bus as it was
            if (wr) n_wr = n_wr + 1; else n_rd = n_rd + 1;
        end
    endtask

    task idle(input integer n); begin repeat (n) @(posedge PCLK); end endtask

    // asynchronous reset pulse at a random moment inside a cycle
    task reset_pulse(input por);
        begin
            #(1 + rnd(9));
            PRESETn = 0; if (por) nPOR = 0;
            if (rnd(2)) begin PSEL = 0; PENABLE = 0; end
            repeat (1 + rnd(4)) @(posedge PCLK);
            #(1 + rnd(9));
            if (por) begin nPOR = 1; if (rnd(2)) repeat (1 + rnd(3)) @(posedge PCLK); end
            PRESETn = 1;
            if (por) n_por = n_por + 1; else n_rst = n_rst + 1;
        end
    endtask

    integer i, k, j;
    reg [ADDR_WIDTH-1:0] a;
    reg [3:0] s;
    initial begin
        if ($value$plusargs("seed=%d", seed)) ;
        if ($value$plusargs("ops=%d", n_ops)) ;
        $display("equiv_long_tb: seed %0d, %0d operations", seed, n_ops);
        #23 nPOR = 1; #17 PRESETn = 1;
        // a fast prescale and a short alarm period, as the firmware tests set them
        apb(1, 'h22C, 32'd50, 4'hF);
        for (i = 0; i < n_ops; i = i + 1) begin
            k = rnd(1000);
            if (k < 640) begin
                a = pick_addr(0);
                s = (rnd(5) == 0) ? rnd(16) : 4'hF;
                if (s != 4'hF) n_part = n_part + 1;
                if (a[ADDR_WIDTH-1:5] == ('h200 >> 5)) n_rtc = n_rtc + 1;
                if (rnd(2)) apb(1, a, pick_data(a), s); else apb(0, a, 0, s);
            end else if (k < 900) begin
                idle(1 + rnd((rnd(10) == 0) ? 3000 : 60));
            end else if (k < 975) begin
                // drain: read measurement_lo several times
                for (j = 0; j < 1 + rnd(17); j = j + 1) apb(0, 'h00C, 0, 4'hF);
            end else if (k < 990) begin
                // random bus pins for a few cycles (protocol violations included)
                n_garb = n_garb + 1;
                for (j = 0; j < 1 + rnd(6); j = j + 1) begin
                    @(posedge PCLK); #1;
                    PSEL = rnd(2); PENABLE = rnd(2); PWRITE = rnd(2); PADDR = pick_addr(0);
                    PWDATA = $random(seed); PSTRB = rnd(16); APBACTIVE = rnd(2);
                end
                @(posedge PCLK); #1; PSEL = 0; PENABLE = 0; APBACTIVE = 1;
            end else if (k < 998) begin
                reset_pulse(0);
            end else begin
                reset_pulse(1);
                apb(1, 'h22C, 32'd50, 4'hF);
            end
        end
        idle(100);
        $display("equiv_long_tb: %0d writes, %0d reads (%0d RTC region, %0d partial strobes), %0d pin bursts, %0d PRESETn and %0d nPOR pulses",
                 n_wr, n_rd, n_rtc, n_part, n_garb, n_rst, n_por);
        $display("equiv_long_tb: %0d samples pushed, %0d RTC triggers, %0d manual triggers, %0d FIFO clears, %0d IRQ rises, %0d stall cycles, %0d cycles full, %0d cycles drop flag, %0d cycles timeout flag",
                 n_push, n_rtrig, n_mtrig, n_clr, n_irq, n_stall, n_full, n_drop, n_tmo);
        $finish;
    end
endmodule
