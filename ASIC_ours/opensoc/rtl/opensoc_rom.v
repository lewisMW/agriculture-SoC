//-----------------------------------------------------------------------------
// opensoc_rom: AHB-Lite slave for the synthesised boot ROM.
//
// The ROM contents are the module opensoc_bootrom (rtl/opensoc_bootrom.v,
// generated from the boot program by sw/bootrom/mkrom.py): a combinational
// table of 32-bit words. This block registers the word address in the address
// phase and reads the table in the data phase, like a synchronous memory, so
// every access completes with no wait state. Writes are ignored (they complete
// normally). Addresses past the end of the table read 0.
//-----------------------------------------------------------------------------
`default_nettype none

module opensoc_rom (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        ahbls_hready,
    output wire        ahbls_hready_resp,
    output wire        ahbls_hresp,
    // only the word address inside the 4 kbyte window and HTRANS[1] matter
    /* verilator lint_off UNUSEDSIGNAL */
    input  wire [31:0] ahbls_haddr,
    input  wire        ahbls_hwrite,
    input  wire [1:0]  ahbls_htrans,
    /* verilator lint_on UNUSEDSIGNAL */
    output wire [31:0] ahbls_hrdata
);

// 4 kbyte window: word address 10 bits
reg [9:0] addr_q;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n)
        addr_q <= 10'd0;
    else if (ahbls_htrans[1] && ahbls_hready && !ahbls_hwrite)
        addr_q <= ahbls_haddr[11:2];
end

opensoc_bootrom u_table (
    .addr (addr_q),
    .data (ahbls_hrdata)
);

assign ahbls_hready_resp = 1'b1;
assign ahbls_hresp       = 1'b0;

endmodule

`default_nettype wire
