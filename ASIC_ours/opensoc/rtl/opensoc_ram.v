//-----------------------------------------------------------------------------
// opensoc_ram: AHB-Lite slave on DFFRAM512x32 blocks (ChipFoundry's
// pre-hardened OL-DFFRAM, Apache-2.0; 512 words of 32 bits, one read/write
// port, byte write enables, latch storage, the read data in an output register
// that holds while EN0 is low).
//
// Blocks: u_blk0 .. u_blk3 (8 kbyte), or u_blk0 and u_blk1 (4 kbyte) with
// +define+OPENSOC_RAM_2BLK. They are plain instances (no generate block) so that
// their hierarchical names are fixed for the floorplan.
//
// Timing. The block's library checks A0, EN0 and WE0 (and Di0) against the
// FALLING clock edge: its write enables are latched there. So every one of
// those inputs comes straight from a flop of this module, loaded from the AHB
// address phase, and nothing from the processor reaches them in the same
// cycle. The block port is used in the cycle after the address phase:
//   read   address phase: address and block select into flops; next cycle:
//          the block is read (EN0 from its flop) and the slave inserts one wait
//          state; the cycle after that: the data is on Do0 (launched by the
//          rising edge) and the read completes. Two cycles per read.
//   write  address phase: address, block select and byte mask into flops;
//          next cycle (the data phase, no wait state): the block is written
//          with HWDATA on Di0. One cycle per write.
// An address phase is accepted only while HREADY is high, so the port is used
// by at most one transfer in any cycle: no conflict between a write and the
// transfer after it. Di0 is HWDATA itself: in Hazard3 it comes from pipeline
// flops through the store-data forwarding mux and the byte-lane replication
// (and, in opensoc, the AHB splitter, which is only wires).
//-----------------------------------------------------------------------------
`default_nettype none

module opensoc_ram (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        ahbls_hready,
    output wire        ahbls_hready_resp,
    output wire        ahbls_hresp,
    // the splitter decodes the upper address bits; only HTRANS[1] matters
    /* verilator lint_off UNUSEDSIGNAL */
    input  wire [31:0] ahbls_haddr,
    input  wire        ahbls_hwrite,
    input  wire [1:0]  ahbls_htrans,
    /* verilator lint_on UNUSEDSIGNAL */
    input  wire [2:0]  ahbls_hsize,
    input  wire [31:0] ahbls_hwdata,
    output wire [31:0] ahbls_hrdata
);

// word address: 9 bits inside a block, block number above them
localparam W_BLK_ADDR = 9;
`ifdef OPENSOC_RAM_2BLK
localparam W_SEL = 1;
localparam N_BLK = 2;
`else
localparam W_SEL = 2;
localparam N_BLK = 4;
`endif

wire [W_BLK_ADDR-1:0] haddr_word = ahbls_haddr[2 +: W_BLK_ADDR];
wire [W_SEL-1:0]      haddr_blk  = ahbls_haddr[2 + W_BLK_ADDR +: W_SEL];

// byte mask of the transfer (sizes up to a word)
wire [3:0] wmask_noshift = (ahbls_hsize == 3'd0) ? 4'b0001 :
                           (ahbls_hsize == 3'd1) ? 4'b0011 : 4'b1111;
wire [3:0] wmask = wmask_noshift << ahbls_haddr[1:0];

wire aphase = ahbls_htrans[1] && ahbls_hready;

// the block operation of this cycle, all from flops
reg  [W_BLK_ADDR-1:0] a_q;       // A0 of every block
reg  [3:0]            we_q;      // WE0 of every block (zero for a read)
reg  [N_BLK-1:0]      en_q;      // EN0, one per block
reg                   rd_q;      // this cycle reads: the wait state
reg  [W_SEL-1:0]      rd_sel_q;  // the block whose Do0 holds the last read

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        a_q      <= {W_BLK_ADDR{1'b0}};
        we_q     <= 4'h0;
        en_q     <= {N_BLK{1'b0}};
        rd_q     <= 1'b0;
        rd_sel_q <= {W_SEL{1'b0}};
    end else begin
        if (aphase) begin
            a_q  <= haddr_word;
            we_q <= ahbls_hwrite ? wmask : 4'h0;
            rd_q <= !ahbls_hwrite;
            if (!ahbls_hwrite)
                rd_sel_q <= haddr_blk;
        end else begin
            we_q <= 4'h0;
            rd_q <= 1'b0;
        end
        en_q[0] <= aphase && (haddr_blk == 0);
        en_q[1] <= aphase && (haddr_blk == 1);
`ifndef OPENSOC_RAM_2BLK
        en_q[2] <= aphase && (haddr_blk == 2);
        en_q[3] <= aphase && (haddr_blk == 3);
`endif
    end
end

wire [31:0] do0, do1;

DFFRAM512x32 u_blk0 (.CLK(clk), .WE0(we_q), .EN0(en_q[0]), .A0(a_q), .Di0(ahbls_hwdata), .Do0(do0));
DFFRAM512x32 u_blk1 (.CLK(clk), .WE0(we_q), .EN0(en_q[1]), .A0(a_q), .Di0(ahbls_hwdata), .Do0(do1));
`ifdef OPENSOC_RAM_2BLK
assign ahbls_hrdata = rd_sel_q[0] ? do1 : do0;
`else
wire [31:0] do2, do3;
DFFRAM512x32 u_blk2 (.CLK(clk), .WE0(we_q), .EN0(en_q[2]), .A0(a_q), .Di0(ahbls_hwdata), .Do0(do2));
DFFRAM512x32 u_blk3 (.CLK(clk), .WE0(we_q), .EN0(en_q[3]), .A0(a_q), .Di0(ahbls_hwdata), .Do0(do3));
assign ahbls_hrdata = (rd_sel_q == 2'd0) ? do0 :
                      (rd_sel_q == 2'd1) ? do1 :
                      (rd_sel_q == 2'd2) ? do2 : do3;
`endif

assign ahbls_hready_resp = !rd_q;
assign ahbls_hresp       = 1'b0;

endmodule

`default_nettype wire
