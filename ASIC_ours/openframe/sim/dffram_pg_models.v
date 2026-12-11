`timescale 1ns/1ps
// dffram_pg_models.v -- behavioural models of the DFFRAM macros for the
// gate-level simulation, with the supply pins the powered netlist connects.
//
// OL-DFFRAM's own models (hdl/sim) have no VPWR/VGND ports. These give Do0 as the
// blocks themselves do, cycle for cycle (each block's gate netlist with its SDF
// against this model, Do0 compared before every rising edge over 6,000 random
// cycles of reads, writes with random byte enables and cycles with EN0 low: 0
// mismatches for DFFRAM128x32, DFFRAM256x32 and both hardenings of DFFRAM512x32;
// the 128 and 256 also at transistor level):
//   - a read: the word addressed;
//   - a WRITE cycle: the word as written (the merged word for a byte write; the
//     block writes while the clock is low, before the edge that takes its output);
//   - after a rising edge with EN0 low: DFFRAM128x32 and the RELEASED DFFRAM512x32
//     (v1.0.1) give 0; DFFRAM256x32 and the repository's DFFRAM512x32 hold the
//     last word (their output register is clock-gated). Which 512 a design has is
//     not in its netlist (one module name for both): the runner says it with
//     OF_DFFRAM512_IDLE0 (1: release, 0: repository) from the design's own record
//     (run_gl_sim.sh); without it this model's 512 gives X after an idle edge and
//     says so, so that nothing passes by relying on either.
// Nothing works unless the supplies are connected, as with the powered
// standard-cell models. RAM is the array the frame model preloads.
// IDLE0: 0 hold, 1 zero, 2 unknown (X) after a rising edge with EN0 low.
//
// +OF_DEAD_DFFRAM=<kind> (DFFRAM512x32, DFFRAM256x32 or DFFRAM128x32): every
// block of that kind is dead from time 0: its read data is 0 whatever is
// written (a block that does not work on silicon). Each such block prints one
// "[DEADMEM] a <kind> block reads 0" line, so a bench can count them. Without
// the plusarg nothing changes. (tb_swd.v: +KILL_DMEM, +EXPECT_IMEM_DEAD.)
module dffram_pg_model #(parameter AW = 9, parameter IDLE0 = 0, parameter KIND = "") (
    inout  wire          VPWR,
    inout  wire          VGND,
    input  wire          CLK,
    input  wire [3:0]    WE0,
    input  wire          EN0,
    input  wire [AW-1:0] A0,
    input  wire [31:0]   Di0,
    output wire [31:0]   Do0
);
    reg [31:0] RAM [0:(1<<AW)-1];
    reg [31:0] do_q;
    reg [8*16-1:0] dead_kind;
    reg        dead;
    initial begin
        dead = 1'b0;
        if ($value$plusargs("OF_DEAD_DFFRAM=%s", dead_kind) && dead_kind == KIND) begin
            dead = 1'b1;
            $display("[DEADMEM] a %0s block reads 0", KIND);
        end
    end
`ifdef OF_RTL_SIM
    wire       powered = 1'b1;      // RTL has no supply pins: the ports are left open
`else
    wire       powered = (VPWR === 1'b1) && (VGND === 1'b0);
`endif
    reg [31:0] nw;
    always @(posedge CLK)
        if (EN0 === 1'b1) begin
            // the word after this edge's write (on a read the word itself) is what Do0 shows
            nw = RAM[A0];
            if (WE0[0]) nw[ 7: 0] = Di0[ 7: 0];
            if (WE0[1]) nw[15: 8] = Di0[15: 8];
            if (WE0[2]) nw[23:16] = Di0[23:16];
            if (WE0[3]) nw[31:24] = Di0[31:24];
            do_q <= nw;
            if (WE0[0]) RAM[A0][ 7: 0] <= Di0[ 7: 0];
            if (WE0[1]) RAM[A0][15: 8] <= Di0[15: 8];
            if (WE0[2]) RAM[A0][23:16] <= Di0[23:16];
            if (WE0[3]) RAM[A0][31:24] <= Di0[31:24];
        end else if (EN0 === 1'b0) begin
            if (IDLE0 == 1) do_q <= 32'b0;
            else if (IDLE0 == 2) do_q <= 32'bx;
        end else
            do_q <= 32'bx;
    assign Do0 = !powered ? 32'bx : dead ? 32'h0 : do_q;
endmodule

// Which hardening of the 512-word block (see the top): OF_DFFRAM512_IDLE0 from the runner.
`ifdef OF_DFFRAM512_IDLE0
`define DFFRAM_PG_IDLE0_512 `OF_DFFRAM512_IDLE0
`else
`define DFFRAM_PG_IDLE0_512 2
`endif
module DFFRAM512x32 (inout wire VPWR, inout wire VGND, input wire CLK, input wire [3:0] WE0, input wire EN0,
                     input wire [8:0] A0, input wire [31:0] Di0, output wire [31:0] Do0);
    dffram_pg_model #(.AW(9), .IDLE0(`DFFRAM_PG_IDLE0_512), .KIND("DFFRAM512x32")) m (.VPWR(VPWR), .VGND(VGND), .CLK(CLK), .WE0(WE0), .EN0(EN0), .A0(A0), .Di0(Di0), .Do0(Do0));
    initial if (`DFFRAM_PG_IDLE0_512 == 2)
        $display("dffram_pg_models: %m: which DFFRAM512x32 (the repository's holds Do0 after an edge with EN0 low, the released one gives 0) is not known: OF_DFFRAM512_IDLE0 is not defined; Do0 is X after such an edge");
endmodule

module DFFRAM256x32 (inout wire VPWR, inout wire VGND, input wire CLK, input wire [3:0] WE0, input wire EN0,
                     input wire [7:0] A0, input wire [31:0] Di0, output wire [31:0] Do0);
    dffram_pg_model #(.AW(8), .IDLE0(0), .KIND("DFFRAM256x32")) m (.VPWR(VPWR), .VGND(VGND), .CLK(CLK), .WE0(WE0), .EN0(EN0), .A0(A0), .Di0(Di0), .Do0(Do0));
endmodule

module DFFRAM128x32 (inout wire VPWR, inout wire VGND, input wire CLK, input wire [3:0] WE0, input wire EN0,
                     input wire [6:0] A0, input wire [31:0] Di0, output wire [31:0] Do0);
    dffram_pg_model #(.AW(7), .IDLE0(1), .KIND("DFFRAM128x32")) m (.VPWR(VPWR), .VGND(VGND), .CLK(CLK), .WE0(WE0), .EN0(EN0), .A0(A0), .Di0(Di0), .Do0(Do0));
endmodule

// -----------------------------------------------------------------------------
// Blocks built with the DFFRAM compiler (RAM512, RAM1024). They differ from the
// pre-hardened ones above in one way that matters: there is an output register
// per 16 words, every one of them clocked each cycle (an unselected block's
// lines are driven low, so its register takes zero), and Do0 is whichever
// register the address pins point at NOW. The model keeps that behaviour, so a
// bridge that moves the address before taking the data reads wrong data here
// as it would on silicon. With USE_POWER_PINS they have VPWR/VGND, as in the
// powered netlist; without it (unit tests) the supplies are tied inside.
// -----------------------------------------------------------------------------
module dffram_compiler_model #(parameter AW = 9) (
    inout  wire          VPWR,
    inout  wire          VGND,
    input  wire          CLK,
    input  wire [3:0]    WE0,
    input  wire          EN0,
    input  wire [AW-1:0] A0,
    input  wire [31:0]   Di0,
    output wire [31:0]   Do0
);
    localparam NB = 1 << (AW - 4);              // 16-word blocks
    reg [31:0] RAM [0:(1<<AW)-1];
    reg [31:0] outreg [0:NB-1];
    wire       powered = (VPWR === 1'b1) && (VGND === 1'b0);
    integer b;
    always @(posedge CLK) begin
        for (b = 0; b < NB; b = b + 1)
            outreg[b] <= (EN0 === 1'b1 && A0[AW-1:4] == b) ? RAM[A0] :
                         (EN0 === 1'b0 || A0[AW-1:4] != b)  ? 32'b0 : 32'bx;
        if (EN0 === 1'b1) begin
            if (WE0[0]) RAM[A0][ 7: 0] <= Di0[ 7: 0];
            if (WE0[1]) RAM[A0][15: 8] <= Di0[15: 8];
            if (WE0[2]) RAM[A0][23:16] <= Di0[23:16];
            if (WE0[3]) RAM[A0][31:24] <= Di0[31:24];
        end
    end
    assign Do0 = powered ? outreg[A0[AW-1:4]] : 32'bx;
endmodule

`ifdef USE_POWER_PINS
module RAM1024 (inout wire VPWR, inout wire VGND, input wire CLK, input wire [3:0] WE0, input wire EN0,
                input wire [9:0] A0, input wire [31:0] Di0, output wire [31:0] Do0);
    dffram_compiler_model #(.AW(10)) m (.VPWR(VPWR), .VGND(VGND), .CLK(CLK), .WE0(WE0), .EN0(EN0), .A0(A0), .Di0(Di0), .Do0(Do0));
endmodule
module RAM512 (inout wire VPWR, inout wire VGND, input wire CLK, input wire [3:0] WE0, input wire EN0,
               input wire [8:0] A0, input wire [31:0] Di0, output wire [31:0] Do0);
    dffram_compiler_model #(.AW(9)) m (.VPWR(VPWR), .VGND(VGND), .CLK(CLK), .WE0(WE0), .EN0(EN0), .A0(A0), .Di0(Di0), .Do0(Do0));
endmodule
`else
module RAM1024 (input wire CLK, input wire [3:0] WE0, input wire EN0,
                input wire [9:0] A0, input wire [31:0] Di0, output wire [31:0] Do0);
    supply1 vp; supply0 vg;
    dffram_compiler_model #(.AW(10)) m (.VPWR(vp), .VGND(vg), .CLK(CLK), .WE0(WE0), .EN0(EN0), .A0(A0), .Di0(Di0), .Do0(Do0));
endmodule
module RAM512 (input wire CLK, input wire [3:0] WE0, input wire EN0,
               input wire [8:0] A0, input wire [31:0] Di0, output wire [31:0] Do0);
    supply1 vp; supply0 vg;
    dffram_compiler_model #(.AW(9)) m (.VPWR(vp), .VGND(vg), .CLK(CLK), .WE0(WE0), .EN0(EN0), .A0(A0), .Di0(Di0), .Do0(Do0));
endmodule
`endif
