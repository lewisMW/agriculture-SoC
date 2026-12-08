`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// sens_apb_split.v: one APB port shared by two sensing peripherals.
//
// The subsystem's APB bridge has one port. With a second sensing peripheral
// (accelerator_subsystem, parameter ADC2ND) the second has the 4 kbyte window at
// offset 0x1000 of the bridge's address range (PADDR[ADDR_WIDTH-1:12] == 1).
// Combinational, no state.
//
// Nothing stands in front of the first peripheral: PSEL, PADDR, PENABLE, PWRITE,
// PWDATA and PSTRB go from the bridge to it as before, and it has no register in
// 0x1000-0x1FFF (it decodes the whole address: there it reads 0, ignores writes
// and is always ready), so it takes no notice of an access to the second.
//
//   PSEL_B  the second peripheral's select: the bridge's, in its window. The
//           second peripheral takes PADDR[11:0], so its registers are at the
//           first's offsets from 0x1000.
//   PENABLE_B  its enable: the bridge's, in its window. So the second
//           peripheral never sees PENABLE without PSEL, as a peripheral that
//           has the bridge to itself never does (the first peripheral's
//           benches and assertions rest on that; an access to the first would
//           otherwise show the second an enable without a select).
//   PRDATA, PREADY, PSLVERR to the bridge: the second peripheral's while the
//           address is in its window, else the first's. PADDR is stable for a
//           whole transfer, so the choice does not change inside one.
// -----------------------------------------------------------------------------
module sens_apb_split #(
    parameter ADDR_WIDTH = 16,   // of the bridge's PADDR; 13 at least
    parameter DATA_WIDTH = 32
)(
    // from and to the bridge
    input  wire                  PSEL,
    input  wire                  PENABLE,
    input  wire [ADDR_WIDTH-1:0] PADDR,
    output wire [DATA_WIDTH-1:0] PRDATA,
    output wire                  PREADY,
    output wire                  PSLVERR,
    // from the first peripheral
    input  wire [DATA_WIDTH-1:0] PRDATA_A,
    input  wire                  PREADY_A,
    input  wire                  PSLVERR_A,
    // the second peripheral
    output wire                  PSEL_B,
    output wire                  PENABLE_B,
    input  wire [DATA_WIDTH-1:0] PRDATA_B,
    input  wire                  PREADY_B,
    input  wire                  PSLVERR_B
);
    // the second peripheral's window: 0x1000-0x1FFF
    wire sel_b = (PADDR[ADDR_WIDTH-1:12] == {{(ADDR_WIDTH-13){1'b0}}, 1'b1});

    assign PSEL_B    = PSEL    & sel_b;
    assign PENABLE_B = PENABLE & sel_b;
    assign PRDATA  = sel_b ? PRDATA_B  : PRDATA_A;
    assign PREADY  = sel_b ? PREADY_B  : PREADY_A;
    assign PSLVERR = sel_b ? PSLVERR_B : PSLVERR_A;

endmodule
