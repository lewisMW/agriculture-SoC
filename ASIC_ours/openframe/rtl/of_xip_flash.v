//-----------------------------------------------------------------------------
// of_xip_flash.v -- the board's SPI flash as read-only memory on the bus, so that a program can run straight from
// the flash (execute in place) and needs no instruction memory.
//
// An AHB-Lite slave around PicoRV32's spimemio (spimemio.v, used unchanged in function: plain single-bit SPI,
// command 0x03, the flash's clock at half the system clock). It sits in the expansion slot beside the sensing
// peripheral (accelerator_subsystem.v selects it with address bit 28: 0x70000000 to 0x7FFFFFFF).
//
//   HADDR[27] = 0   the flash, read only: address bits 23:0 are the address in the flash (16 Mbyte, repeating).
//                   A read waits (HREADYOUT low) while the flash answers: about 130 clock cycles for a word at a
//                   new address, about 64 for the word after the last one (the controller reads ahead). Words are
//                   little-endian, as a program is stored. A write does nothing.
//                   While the hand-over is off a read returns 0 at once and nothing moves on the pads.
//   HADDR[27] = 1   the control register (0x78000000 in the map), one bit:
//                   bit 0  hand-over: 1 gives the flash's pads to this block (the wrapper's multiplexer: CSB, clock
//                          and IO0 driven from here, IO1 read, IO2/IO3 held high) and starts the controller, which
//                          first sends 0xFF and 0xAB (leave any continuous-read mode, wake from power-down).
//                          0 after a system reset: the pads are the port pins they are today.
//                   A write counts only with 0x584950 ("XIP") in bits 31:8: 0x58495001 on, 0x58495000 off.
//                   A read returns bit 0.
// The flash must be idle (its select high, no program or erase in progress) when the hand-over is switched on, and
// the processor must not be executing from the window when it is switched off.
// Never an error response; a flash that is absent reads as whatever its data pad holds.
//-----------------------------------------------------------------------------
module of_xip_flash (
  input  wire        HCLK,
  input  wire        HRESETn,
  input  wire        HSEL,          // an address phase for this block (the slot's select and its window bit)
  input  wire [27:0] HADDR,
  input  wire        HTRANS1,       // HTRANS[1]: a transfer
  input  wire        HWRITE,
  input  wire        HREADY,
  input  wire [31:0] HWDATA,
  output wire        HREADYOUT,
  output wire [31:0] HRDATA,

  output wire        XIP_EN,        // the pads are this block's
  output wire        FLASH_CSB,
  output wire        FLASH_SCK,
  output wire        FLASH_MOSI,    // the flash's IO0
  input  wire        FLASH_MISO     // the flash's IO1
);
  localparam [23:0] KEY = 24'h584950;

  reg         en;
  reg         dp_mem;               // the data phase is a read of the flash
  reg         dp_ctl_rd;            // ... a read of the control register
  reg         dp_ctl_wr;            // ... a write to it
  reg  [21:0] addr_q;               // the word's address in the flash

  wire acc = HSEL & HREADY & HTRANS1;

  always @(posedge HCLK or negedge HRESETn)
    if (!HRESETn) begin
      en        <= 1'b0;
      dp_mem    <= 1'b0;
      dp_ctl_rd <= 1'b0;
      dp_ctl_wr <= 1'b0;
      addr_q    <= 22'd0;
    end else begin
      if (HREADY) begin
        dp_mem    <= acc & ~HWRITE & ~HADDR[27];
        dp_ctl_rd <= acc & ~HWRITE &  HADDR[27];
        dp_ctl_wr <= acc &  HWRITE &  HADDR[27];
        if (acc) addr_q <= HADDR[23:2];
      end
      if (dp_ctl_wr && HWDATA[31:8] == KEY) en <= HWDATA[0];
    end

  // The controller is held in its reset while the hand-over is off: its select is then high and nothing toggles.
  wire        mem_valid = dp_mem & en;
  wire        mem_ready;
  wire [31:0] mem_rdata;
  wire        io0_do;
  wire        csb;

  spimemio u_spimemio (
    .clk          (HCLK),
    .resetn       (en),
    .valid        (mem_valid),
    .ready        (mem_ready),
    .addr         ({addr_q, 2'b00}),
    .rdata        (mem_rdata),
    .flash_csb    (csb),
    .flash_clk    (FLASH_SCK),
    .flash_io0_oe (),
    .flash_io1_oe (),
    .flash_io2_oe (),
    .flash_io3_oe (),
    .flash_io0_do (io0_do),
    .flash_io1_do (),
    .flash_io2_do (),
    .flash_io3_do (),
    .flash_io0_di (1'b0),
    .flash_io1_di (FLASH_MISO),
    .flash_io2_di (1'b1),
    .flash_io3_di (1'b1),
    .cfgreg_we    (4'b0000),
    .cfgreg_di    (32'd0),
    .cfgreg_do    ()
  );

  assign XIP_EN     = en;
  assign FLASH_CSB  = csb;
  assign FLASH_MOSI = io0_do & ~csb;        // low while the flash is not selected

  assign HREADYOUT = mem_valid ? mem_ready : 1'b1;
  assign HRDATA    = mem_valid ? mem_rdata : {31'd0, dp_ctl_rd & en};
endmodule
