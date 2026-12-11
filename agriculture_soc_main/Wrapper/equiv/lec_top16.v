`timescale 1ns/1ps
// The wrapper as the nanosoc chip instantiates it: ADDR_WIDTH 16.
module lec_top16 (
    input  wire        PCLK, CLK1HZ, PRESETn, nPOR, PSEL, PENABLE, PWRITE, APBACTIVE,
    input  wire [1:0]  ADC_VINP, ADC_VINN,   // two input pairs
    input  wire [15:0] PADDR,
    input  wire [31:0] PWDATA,
    input  wire [2:0]  PPROT,
    input  wire [3:0]  PSTRB,
    output wire [31:0] PRDATA, RTC_PRESCALE,
    output wire        PREADY, PSLVERR, IRQ
);
    adc_apb_wrapper_rev2 #(.ADDR_WIDTH(16), .DATA_WIDTH(32)) sensor_wrapper (
        .PCLK(PCLK), .CLK1HZ(CLK1HZ), .RTC_PRESCALE(RTC_PRESCALE), .PRESETn(PRESETn), .nPOR(nPOR),
        .PSEL(PSEL), .PADDR(PADDR), .PENABLE(PENABLE), .PWRITE(PWRITE), .PWDATA(PWDATA),
        .APBACTIVE(APBACTIVE), .PPROT(PPROT), .PSTRB(PSTRB),
        .PRDATA(PRDATA), .PREADY(PREADY), .PSLVERR(PSLVERR), .IRQ(IRQ),
        .ADC_VINP(ADC_VINP), .ADC_VINN(ADC_VINN));
endmodule
