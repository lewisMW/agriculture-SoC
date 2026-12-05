`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// dffram512x32_model.v -- SIMULATION ONLY. Behavioural model of the
// DFFRAM512x32 hard macro (ChipFoundry's OL-DFFRAM block: 512 words of 32 bits,
// one read/write port, byte write enables, synchronous read).
//
// Same ports as the macro. Behaves like the hardened block in the two ways the
// RAM controller relies on:
//   - with EN0 high at a rising edge of CLK the word at A0 is read (the value
//     before any write in that cycle) and the bytes enabled by WE0 are written
//     from Di0;
//   - Do0 holds its value while EN0 is low (the block's output register is
//     clock-gated; OL-DFFRAM's own model clears it instead).
// An X on EN0, WE0 or A0 while the block is used makes Do0 X and reports it.
// The contents start as X, as a block's latches do at power-up.
//
// Edges, compared with the block's own Verilog (OL-DFFRAM hdl/rtl/DFFRAM.v,
// latch storage): a write's byte enables (WE0 AND the word select decoded
// from A0 and EN0) are latched by a clock gate on the inverted clock, i.e. at
// the FALLING edge; the selected latches are then transparent while CLK is low
// and close at the next RISING edge, so Di0 is taken at that rising edge. A
// read goes through the word select to the output register Do_FF, whose clock
// gate takes EN0 while CLK is low and which loads at the RISING edge; Do0 is
// launched from that edge. This model takes everything at the rising edge.
// It is equivalent as long as A0, EN0 and WE0 are stable from the falling
// edge to the rising edge and Di0 up to the rising edge, which opensoc_ram
// guarantees (A0, EN0, WE0 from its flops; Di0 is HWDATA, stable for the
// whole data phase). One difference does not matter there: in a write cycle
// the real Do0 register may load the newly written data, the model the old
// word; opensoc_ram never uses Do0 after a write.
// -----------------------------------------------------------------------------
module DFFRAM512x32 (
    input  wire        CLK,
    input  wire [3:0]  WE0,
    input  wire        EN0,
    input  wire [8:0]  A0,
    input  wire [31:0] Di0,
    output reg  [31:0] Do0
);
    reg [31:0] RAM [0:511];

    always @(posedge CLK) begin
        if (EN0 === 1'b1) begin
            if ((^A0 === 1'bx) || (^WE0 === 1'bx)) begin
                $display("DFFRAM512x32 model %m: X on A0 or WE0 at %0t", $time);
                Do0 <= 32'hxxxxxxxx;
            end else begin
                Do0 <= RAM[A0];
                if (WE0[0]) RAM[A0][ 7: 0] <= Di0[ 7: 0];
                if (WE0[1]) RAM[A0][15: 8] <= Di0[15: 8];
                if (WE0[2]) RAM[A0][23:16] <= Di0[23:16];
                if (WE0[3]) RAM[A0][31:24] <= Di0[31:24];
            end
        end else if (EN0 !== 1'b0) begin
            $display("DFFRAM512x32 model %m: X on EN0 at %0t", $time);
            Do0 <= 32'hxxxxxxxx;
        end
    end
endmodule
