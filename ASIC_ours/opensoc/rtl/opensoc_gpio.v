//-----------------------------------------------------------------------------
// opensoc_gpio: a minimal APB general-purpose I/O block.
//
// Registers (byte offsets, 32-bit accesses; bits above W read 0):
//   0x000 OUT  (RW) value driven on each pin whose output is enabled
//   0x004 OE   (RW) 1 = output enabled
//   0x008 IN   (RO) pin levels, through a two-flop synchroniser
// Every access completes at once and never errors. Unused offsets read 0 and
// ignore writes.
//-----------------------------------------------------------------------------
`default_nettype none

module opensoc_gpio #(
    parameter         W         = 23,
    parameter [W-1:0] OUT_RESET = {W{1'b0}},
    parameter [W-1:0] OE_RESET  = {W{1'b0}}
) (
    input  wire         clk,
    input  wire         rst_n,
    input  wire         psel,
    input  wire         penable,
    input  wire         pwrite,
    input  wire [11:0]  paddr,
    // bits above W are not implemented
    /* verilator lint_off UNUSEDSIGNAL */
    input  wire [31:0]  pwdata,
    /* verilator lint_on UNUSEDSIGNAL */
    output reg  [31:0]  prdata,
    output wire         pready,
    output wire         pslverr,
    input  wire [W-1:0] gpio_in,
    output reg  [W-1:0] gpio_out,
    output reg  [W-1:0] gpio_oe
);

localparam [11:0] ADDR_OUT = 12'h000;
localparam [11:0] ADDR_OE  = 12'h004;
localparam [11:0] ADDR_IN  = 12'h008;

wire wr = psel && penable && pwrite;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        gpio_out <= OUT_RESET;
        gpio_oe  <= OE_RESET;
    end else if (wr) begin
        if (paddr == ADDR_OUT) gpio_out <= pwdata[W-1:0];
        if (paddr == ADDR_OE)  gpio_oe  <= pwdata[W-1:0];
    end
end

// the pins are asynchronous to clk
reg [W-1:0] in_s1, in_s2;
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        in_s1 <= {W{1'b0}};
        in_s2 <= {W{1'b0}};
    end else begin
        in_s1 <= gpio_in;
        in_s2 <= in_s1;
    end
end

always @(*) begin
    prdata = 32'h0;
    case (paddr)
        ADDR_OUT: prdata[W-1:0] = gpio_out;
        ADDR_OE:  prdata[W-1:0] = gpio_oe;
        ADDR_IN:  prdata[W-1:0] = in_s2;
        default:  prdata = 32'h0;
    endcase
end

assign pready  = 1'b1;
assign pslverr = 1'b0;

endmodule

`default_nettype wire
