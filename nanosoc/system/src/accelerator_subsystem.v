//-----------------------------------------------------------------------------
// SoC Labs Accelerator Subsystem for SecWorks AES-128 Accelerator
// A joint work commissioned on behalf of SoC Labs; under Arm Academic Access license.
//
// Contributors
//
// David Mapstone (d.a.mapstone@soton.ac.uk)
// David Flynn    (d.w.flynn@soton.ac.uk)
//
// Copyright (C) 2023; SoC Labs (www.soclabs.org)
//-----------------------------------------------------------------------------
`include "gen_defines.v"

module accelerator_subsystem #(
  parameter SYS_ADDR_W = 32,
  parameter SYS_DATA_W = 32,
  parameter ACC_ADDR_W = 16,
  parameter IRQ_NUM    = 4,
  // 1: the board's SPI flash is read-only memory at 0x70000000 (of_xip_flash.v), for a program run straight from
  // the flash. 0: this subsystem is exactly what it was. Set by the OpenFrame wrapper (its OF_HARDEN_XIP).
  // 1: a second sensing peripheral beside the first (two more ADC converters,
  // each on an input pair of its own): block g_adc2nd at the end of this
  // file. 0: this subsystem as it was before that block existed.
  //
  // FPGA builds of the taped-out configuration (FPGA_TAPEOUT_CFG, from
  // fpga/makefile.targets, in gen_defines.v for that build only): on the chip the
  // OpenFrame wrapper sets these two and the first peripheral's converter count
  // with defparam, and that wrapper is not in an FPGA build, so the chip's values
  // are the defaults there: the flash block and the second peripheral present,
  // four converters in the first peripheral (at its instance below).
  // Without the define this file is, after the preprocessor, what it was.
`ifdef FPGA_TAPEOUT_CFG
  parameter OF_HARDEN_XIP = 1,
  parameter ADC2ND     = 1
`else
  parameter OF_HARDEN_XIP = 0,
  parameter ADC2ND     = 0
`endif
) (
  input  wire                      HCLK,       // Clock
  input  wire                      HRESETn,    // Reset
  input  wire                      PORESETn,   // Power-on reset: stays high through a system reset

  // AHB connection to Initiator
  input  wire                      HSEL,
  input  wire   [SYS_ADDR_W-1:0]   HADDR,
  input  wire   [1:0]              HTRANS,
  input  wire   [2:0]              HSIZE,
  input  wire   [3:0]              HPROT,
  input  wire                      HWRITE,
  input  wire                      HREADY,
  input  wire   [SYS_DATA_W-1:0]   HWDATA,

  output wire                      HREADYOUT,
  output wire                      HRESP,
  output wire   [SYS_DATA_W-1:0]   HRDATA,

  // The board's SPI flash, to the wrapper's pad multiplexer (all 0 without OF_HARDEN_XIP):
  // XIP_DO = {hand-over (the pads are the flash block's), IO0 to the flash, clock, select}; XIP_DI = the flash's IO1
  output wire   [3:0]              XIP_DO,
  input  wire                      XIP_DI,

  // Data Request Signal to DMAC
  output wire   [1:0]              EXP_DRQ,
  input  wire   [1:0]              EXP_DLAST,
   // DMAC Stream interfaces
`ifdef DMAC_DMA350
`ifdef DMA350_STREAM_2
  input  wire                      EXP_STR_IN_0_TVALID,
  output wire                      EXP_STR_IN_0_TREADY,
  input  wire [SYS_DATA_W-1:0]     EXP_STR_IN_0_TDATA,
  input  wire [3:0]               EXP_STR_IN_0_TSTRB,
  input  wire                      EXP_STR_IN_0_TLAST,

  output wire                      EXP_STR_OUT_0_TVALID,
  input  wire                      EXP_STR_OUT_0_TREADY,
  output wire [SYS_DATA_W-1:0]     EXP_STR_OUT_0_TDATA,
  output wire [3:0]               EXP_STR_OUT_0_TSTRB,
  output wire                      EXP_STR_OUT_0_TLAST,
  input  wire                      EXP_STR_OUT_0_FLUSH,

  input  wire                      EXP_STR_IN_1_TVALID,
  output wire                      EXP_STR_IN_1_TREADY,
  input  wire [SYS_DATA_W-1:0]     EXP_STR_IN_1_TDATA,
  input  wire [3:0]               EXP_STR_IN_1_TSTRB,
  input  wire                      EXP_STR_IN_1_TLAST,

  output wire                      EXP_STR_OUT_1_TVALID,
  input  wire                      EXP_STR_OUT_1_TREADY,
  output wire [SYS_DATA_W-1:0]     EXP_STR_OUT_1_TDATA,
  output wire [3:0]               EXP_STR_OUT_1_TSTRB,
  output wire                      EXP_STR_OUT_1_TLAST,
  input  wire                      EXP_STR_OUT_1_FLUSH,
`endif 
`ifdef DMA350_STREAM_3

  input  wire                      EXP_STR_IN_2_TVALID,
  output wire                      EXP_STR_IN_2_TREADY,
  input  wire [SYS_DATA_W-1:0]     EXP_STR_IN_2_TDATA,
  input  wire [3:0]               EXP_STR_IN_2_TSTRB,
  input  wire                      EXP_STR_IN_2_TLAST,

  output wire                      EXP_STR_OUT_2_TVALID,
  input  wire                      EXP_STR_OUT_2_TREADY,
  output wire [SYS_DATA_W-1:0]     EXP_STR_OUT_2_TDATA,
  output wire [3:0]               EXP_STR_OUT_2_TSTRB,
  output wire                      EXP_STR_OUT_2_TLAST,
  input  wire                      EXP_STR_OUT_2_FLUSH,
`endif 
`endif 

  // SAR ADC analog inputs: analog nets from the chip's analog pads, passed
  // through untouched to sensor_wrapper -> sar_adc -> the ADC macros. Pairs 0
  // and 1 are the first sensing peripheral's; pairs 2 and 3 the second's
  // (ADC2ND), one for each of its converters, and unconnected without it.
  input  wire [3:0]                ADC_VINP,
  input  wire [3:0]                ADC_VINN,

  // Interrupts
  output wire   [IRQ_NUM-1:0]      EXP_IRQ
);
  
  //-------------------------------------------
  // Instantiate your accelerator/wrapper here
  //-------------------------------------------
  // APB bridge <-> wrapper nets (declared before first use - strict Verilog)
  wire [SYS_DATA_W-1:0] PWDATA;
  wire PWRITE;
  wire [SYS_DATA_W-1:0] PRDATA;
  wire [ACC_ADDR_W-1:0] PADDR;
  wire PREADY;
  wire PSEL;
  wire PENABLE;
  wire PSLVERR;
  // what the APB bridge reads back: the first sensing peripheral's answer
  // (PRDATA, PREADY, PSLVERR above), or with ADC2ND the answer of whichever
  // peripheral the address selects (block g_adc2nd)
  wire [SYS_DATA_W-1:0] apb_prdata;
  wire apb_pready;
  wire apb_pslverr;
  wire [3:0] PSTRB;
  wire [2:0] PPROT;
  wire APBACTIVE;

  // The slot's two slaves. Without OF_HARDEN_XIP the bridge to the sensing peripheral is the only one and takes
  // the slot's signals as they are. With it, address bit 28 selects the flash block (0x70000000 to 0x7FFFFFFF);
  // the peripheral keeps 0x60000000 to 0x6FFFFFFF, where every program addresses it.
  wire                  apb_hsel;
  wire                  apb_hreadyout;
  wire                  apb_hresp;
  wire [SYS_DATA_W-1:0] apb_hrdata;
  generate if (OF_HARDEN_XIP != 0) begin : g_xip
    wire        xip_hreadyout;
    wire [31:0] xip_hrdata;
    wire        xip_en, xip_csb, xip_sck, xip_mosi;
    reg         dph_xip;            // the data phase on the bus belongs to the flash block
    always @(posedge HCLK or negedge HRESETn)
      if (!HRESETn)    dph_xip <= 1'b0;
      else if (HREADY) dph_xip <= HSEL & HADDR[28] & HTRANS[1];
    of_xip_flash u_xip_flash (
      .HCLK(HCLK), .HRESETn(HRESETn),
      .HSEL(HSEL & HADDR[28]), .HADDR(HADDR[27:0]), .HTRANS1(HTRANS[1]), .HWRITE(HWRITE), .HREADY(HREADY),
      .HWDATA(HWDATA), .HREADYOUT(xip_hreadyout), .HRDATA(xip_hrdata),
      .XIP_EN(xip_en), .FLASH_CSB(xip_csb), .FLASH_SCK(xip_sck), .FLASH_MOSI(xip_mosi), .FLASH_MISO(XIP_DI));
    assign apb_hsel  = HSEL & ~HADDR[28];
    assign HREADYOUT = dph_xip ? xip_hreadyout : apb_hreadyout;
    assign HRESP     = dph_xip ? 1'b0          : apb_hresp;
    assign HRDATA    = dph_xip ? xip_hrdata    : apb_hrdata;
    assign XIP_DO    = {xip_en, xip_mosi, xip_sck, xip_csb};
  end else begin : g_no_xip
    assign apb_hsel  = HSEL;
    assign HREADYOUT = apb_hreadyout;
    assign HRESP     = apb_hresp;
    assign HRDATA    = apb_hrdata;
    assign XIP_DO    = 4'b0000;
  end endgenerate

  cmsdk_ahb_to_apb  #(
  .ADDRWIDTH(SYS_ADDR_W),
  .REGISTER_RDATA(1),
  .REGISTER_WDATA(1)
) ahb_to_apb_bridge (
  /*input  wire*/.HCLK(HCLK),       // Main Clock
  /*input  wire*/.HRESETn(HRESETn), // Reset
  /*input  wire*/.PCLKEN(1),        // APB clock enable signal - If PCLK is same as HCLK, set PCLKEN to 1
// AHB Input
  /*input  wire*/.HSEL(apb_hsel),   // Device select
  /*input  wire*/.HADDR(HADDR),            // Address
  /*input  wire*/.HTRANS(HTRANS),          // Transfer control
  /*input  wire*/.HSIZE(HSIZE),            // Transfer size
  /*input  wire*/.HPROT(HPROT),            // Protection control
  /*input  wire*/.HWRITE(HWRITE),          // Write control
  /*input  wire*/.HREADY(HREADY),      // Transfer phase done
  /*input  wire*/.HWDATA(HWDATA),    // Write data
// AHB Output:
  /*output reg*/ .HREADYOUT(apb_hreadyout),  // Device ready
  /*output wire*/.HRESP(apb_hresp),     // Device response
  /*output wire*/.HRDATA(apb_hrdata),    // Read data output

// APB Output:
  /*output wire*/.PADDR(PADDR),     // APB Address
  /*output wire*/.PENABLE(PENABLE),   // APB Enable
  /*output wire*/.PWRITE(PWRITE),    // APB Write
  /*output wire*/.PSTRB(PSTRB),     // APB Byte Strobe
  /*output wire*/.PPROT(PPROT),     // APB Prot
  /*output wire*/.PWDATA(PWDATA),    // APB write data
  /*output wire*/.PSEL(PSEL),      // APB Select
  /*output wire*/.APBACTIVE(APBACTIVE), // APB bus is active, for clock gating of APB bus
// APB Input:
  /*input  wire*/.PRDATA(apb_prdata),    // Read data for each APB slave
  /*input  wire*/.PREADY(apb_pready),    // Ready for each APB slave
  /*input  wire*/.PSLVERR(apb_pslverr));  // Error state for each APB slave

// ---------------------------------------------------------------------------
// RTC support signals for the sensing peripheral (mirrors agriculture_soc.v):
// CLK1HZ is generated here; nPOR comes from the system.
// ---------------------------------------------------------------------------

// Power-on reset for the RTC: the system's PORESETn, which the reset pin and
// power-on assert and a system reset (the processor's or a debugger's
// SYSRESETREQ, the watchdog, lockup) does not. The RTC, its tick divider and the
// tick's prescale register are reset by it alone, so the time is kept, and keeps
// running, through a system reset.
wire nPOR = PORESETn;

// ~1 Hz tick for the RTC, divided from HCLK.
// Half period of the tick in clock cycles: the sensing peripheral's rtc_prescale
// register (0x22C), whose reset value is for the real clock. A value of 0 or 1
// toggles every cycle. Programs that count RTC seconds in simulation write a
// small value first.
wire [31:0] rtc_prescale;
wire        sensing_irq;
reg  [31:0] clk1hz_ctr;
reg         clk1hz_reg;
always @(posedge HCLK or negedge nPOR) begin
   if (~nPOR) begin
      clk1hz_ctr <= 32'd0;
      clk1hz_reg <= 1'b0;
   end else if ({1'b0, clk1hz_ctr} + 33'd1 >= {1'b0, rtc_prescale}) begin
      clk1hz_ctr <= 32'd0;
      clk1hz_reg <= ~clk1hz_reg;
   end else begin
      clk1hz_ctr <= clk1hz_ctr + 32'd1;
   end
end
wire clk1hz = clk1hz_reg;

// Reset value of rtc_prescale: half the HCLK frequency, so the tick is 1 Hz.
// FPGA targets whose HCLK differs from the wrapper's 10 MHz default set a
// define from fpga/makefile.targets (it lands in gen_defines.v for that build
// only). Simulations never set it, so they keep the wrapper's default.
`ifdef SENSING_HCLK_25MHZ
localparam [31:0] SENSING_RTC_PRESCALE_RESET = 32'd12_500_000;  // 25 MHz HCLK
`else
localparam [31:0] SENSING_RTC_PRESCALE_RESET = 32'd5_000_000;   // 10 MHz HCLK
`endif

adc_apb_wrapper_rev2 #(
   .ADDR_WIDTH(ACC_ADDR_W),
   .DATA_WIDTH(SYS_DATA_W),
`ifdef FPGA_TAPEOUT_CFG
   .NUM_ADC_INSTANCES(4),          // the chip's count (the OpenFrame wrapper's OF_ADC_INSTANCES)
`endif
   .RTC_PRESCALE_RESET(SENSING_RTC_PRESCALE_RESET)
) sensor_wrapper (
   // Clock and Reset
   .PCLK(HCLK),
   .CLK1HZ(clk1hz),      // ~1 Hz RTC tick (divided from HCLK)
   .RTC_PRESCALE(rtc_prescale),  // half period of that tick, in clock cycles
   .PRESETn(HRESETn),
   .nPOR(nPOR),          // power-on reset (survives warm HRESETn; keeps RTC time)
   // Address and Control
   .PSEL(PSEL),
   .PADDR(PADDR),
   .PENABLE(PENABLE),
   .PWRITE(PWRITE),
   // Data
   .PWDATA(PWDATA),
   // Other
   .APBACTIVE(APBACTIVE),
   .PPROT(PPROT),
   .PSTRB(PSTRB),
   // Handshake
   .PRDATA(PRDATA),
   .PREADY(PREADY),
   .PSLVERR(PSLVERR),
   // Interrupt: a sample is waiting in the FIFO (or the FIFO is full)
   .IRQ(sensing_irq),
   // SAR ADC analog inputs: input pairs 0 and 1
   .ADC_VINP(ADC_VINP[1:0]),
   .ADC_VINN(ADC_VINN[1:0])
);



// The sensing peripheral's interrupt is EXP_IRQ[0]: interrupt 11 of the processor
// (EXP0_Handler). The other lines are unused (with ADC2ND, EXP_IRQ[1] is the
// second sensing peripheral's).
wire sensing2_irq;
wire [IRQ_NUM+1:0] exp_irq_all = {{IRQ_NUM{1'b0}}, sensing2_irq, sensing_irq};
assign EXP_IRQ = exp_irq_all[IRQ_NUM-1:0];

// ---------------------------------------------------------------------------
// The second sensing peripheral (ADC2ND = 1): the first one's logic a second
// time (module adc_apb_wrapper_2nd, agriculture_soc_main/Wrapper/mk_2nd.py), with
// two converters, each on an input pair of its own (pairs 2 and 3 of the chip),
// its own registers, FIFO, state machine, RTC and ADC clock.
//   Address: the 4 kbyte window at offset 0x1000 of this subsystem's region
//     (sens_apb_split); its registers are at the first peripheral's offsets
//     from there. The first peripheral is connected to the bridge as before
//     and has nothing in that window.
//   Reset: as the first, except that adc_inst_en (0x11C) resets to 0: neither
//     converter takes part in anything until a program enables it.
//   Interrupt: EXP_IRQ[1], off at reset as the first's.
//   RTC tick: the first peripheral's (clk1hz above); the second's rtc_prescale
//     register (0x22C) is a plain register with no effect.
// With ADC2ND = 0 nothing of this exists and the bridge reads the first
// peripheral directly.
// ---------------------------------------------------------------------------
generate
  if (ADC2ND != 0) begin : g_adc2nd
    wire                  psel2, penable2, pready2, pslverr2;
    wire [SYS_DATA_W-1:0] prdata2;

    sens_apb_split #(
       .ADDR_WIDTH(ACC_ADDR_W),
       .DATA_WIDTH(SYS_DATA_W)
    ) u_apb_split (
       .PSEL(PSEL), .PENABLE(PENABLE), .PADDR(PADDR),
       .PRDATA(apb_prdata), .PREADY(apb_pready), .PSLVERR(apb_pslverr),
       .PRDATA_A(PRDATA), .PREADY_A(PREADY), .PSLVERR_A(PSLVERR),
       .PSEL_B(psel2), .PENABLE_B(penable2),
       .PRDATA_B(prdata2), .PREADY_B(pready2), .PSLVERR_B(pslverr2)
    );

    adc_apb_wrapper_2nd #(
       .ADDR_WIDTH(12),
       .DATA_WIDTH(SYS_DATA_W),
       .NUM_ADC_INSTANCES(2),
       .ADC_INST_EN_RESET(4'b0000),
       .RTC_PRESCALE_RESET(SENSING_RTC_PRESCALE_RESET)
    ) sensor2_wrapper (
       // Clock and Reset
       .PCLK(HCLK),
       .CLK1HZ(clk1hz),      // the first peripheral's ~1 Hz RTC tick
       .RTC_PRESCALE(),      // (so this one's prescale register drives nothing)
       .PRESETn(HRESETn),
       .nPOR(nPOR),
       // Address and Control
       .PSEL(psel2),
       .PADDR(PADDR[11:0]),
       .PENABLE(penable2),
       .PWRITE(PWRITE),
       // Data
       .PWDATA(PWDATA),
       // Other
       .APBACTIVE(APBACTIVE),
       .PPROT(PPROT),
       .PSTRB(PSTRB),
       // Handshake
       .PRDATA(prdata2),
       .PREADY(pready2),
       .PSLVERR(pslverr2),
       // Interrupt
       .IRQ(sensing2_irq),
       // SAR ADC analog inputs: input pair 2 for its converter 0, pair 3 for its converter 1
       .ADC_VINP(ADC_VINP[3:2]),
       .ADC_VINN(ADC_VINN[3:2])
    );
  end else begin : g_adc1st
    assign apb_prdata   = PRDATA;
    assign apb_pready   = PREADY;
    assign apb_pslverr  = PSLVERR;
    assign sensing2_irq = 1'b0;
  end
endgenerate
// Default DMA REQ
assign EXP_DRQ = 2'b00;

// Default DMA350 stream loopback
`ifdef DMAC_DMA350
`ifdef DMA350_STREAM_2
  assign EXP_STR_OUT_0_TVALID = EXP_STR_IN_0_TVALID;
  assign EXP_STR_IN_0_TREADY = EXP_STR_OUT_0_TREADY;
  assign EXP_STR_OUT_0_TDATA = EXP_STR_IN_0_TDATA;
  assign EXP_STR_OUT_0_TSTRB = EXP_STR_IN_0_TSTRB;
  assign EXP_STR_OUT_0_TLAST = EXP_STR_IN_0_TLAST;

  assign EXP_STR_OUT_1_TVALID = EXP_STR_IN_1_TVALID;
  assign EXP_STR_IN_1_TREADY = EXP_STR_OUT_1_TREADY;
  assign EXP_STR_OUT_1_TDATA = EXP_STR_IN_1_TDATA;
  assign EXP_STR_OUT_1_TSTRB = EXP_STR_IN_1_TSTRB;
  assign EXP_STR_OUT_1_TLAST = EXP_STR_IN_1_TLAST;
`endif 
`ifdef DMA350_STREAM_3

  assign EXP_STR_OUT_2_TVALID = EXP_STR_IN_2_TVALID;
  assign EXP_STR_IN_2_TREADY = EXP_STR_OUT_2_TREADY;
  assign EXP_STR_OUT_2_TDATA = EXP_STR_IN_2_TDATA;
  assign EXP_STR_OUT_2_TSTRB = EXP_STR_IN_2_TSTRB;
  assign EXP_STR_OUT_2_TLAST = EXP_STR_IN_2_TLAST;
`endif 
`endif 

endmodule
