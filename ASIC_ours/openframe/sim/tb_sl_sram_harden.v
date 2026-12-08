`timescale 1ns/1ps
// tb_sl_sram_harden.v -- the memory wrapper (../rtl/sl_sram_dffram.v) with its
// hardening switches on, side by side with the same wrapper with every switch
// at 0 (the memory as it was built before), cycle by cycle at the wrapper's pins.
//
// run_sram_harden.sh compiles it. It writes harden_cfg.vh, which defines
//   REF_PARAMS   the reference's parameter overrides (every switch 0)
//   DUT_PARAMS   the overrides of the wrapper under test (none: the file's defaults)
// and gives  +define+AW=<10|12>  the region's address width in bytes
//            +define+HALF=<ns>   half the clock period (default 15)
//            +define+TIN=<ns>    the inputs change this long after the rising
//                                edge, as a bus driven by flops does (default 3)
//            +define+BLOCK_GL    the DFFRAM blocks are ChipFoundry's gate netlists
//                                (renamed <block>_gl; the shims at the end of this
//                                file give them their supplies).
// Plusargs: +OPS=<n> random operations (default 20000), +SEED=<n>,
//   +NEG=1  negative control: one bit of the data of ONE write differs at the
//           wrapper under test;
//   +NEG=2  negative control: the wrapper under test is compared one cycle late.
//
// What is compared: RDATA of both, just before EVERY rising edge from the first
// access on (before it the blocks' output registers are unknown), with !==, so
// an unknown bit must be unknown in both. That covers the cycle after a read,
// the cycle after a write (what a read during a write returns), and the cycles
// after a cycle with CS low. Mismatches are counted apart for the cycle after
// an access (CS high: the only cycle in which the bus bridge takes RDATA) and
// for the cycle after an idle one: there the blocks themselves differ (the
// 256- and 512-word netlists hold their output, the 128-word netlist's output
// register is not gated and returns 0; such a difference is counted apart: the
// wrapper under test all 0). The reference is also checked against
// an array here in the cycle after each read, and the bench counts what it
// showed in the cycle after each write: the word as written, or as it was.
module tb_sl_sram_harden;
`include "harden_cfg.vh"
`ifndef HALF
`define HALF 15
`endif
`ifndef TIN
`define TIN 3
`endif
    localparam AW = `AW;
    localparam NW = 1 << (AW - 2);
    reg            clk   = 1'b0;
    reg            cs    = 1'b0;
    reg  [3:0]     wren  = 4'b0;
    reg  [AW-1:2]  addr  = {(AW-2){1'b0}};
    reg  [31:0]    wdata = 32'b0;
    reg  [31:0]    wdata_dut = 32'b0;       // = wdata, but for +NEG=1
    wire [31:0]    rd_ref, rd_dut;

    sl_sram #(.AW(AW) `REF_PARAMS) u_ref (.CLK(clk), .ADDR(addr), .WDATA(wdata),     .WREN(wren), .CS(cs), .RDATA(rd_ref));
    sl_sram #(.AW(AW) `DUT_PARAMS) u_dut (.CLK(clk), .ADDR(addr), .WDATA(wdata_dut), .WREN(wren), .CS(cs), .RDATA(rd_dut));

    always #(`HALF) clk = ~clk;

    integer neg = 0, ops = 20000, seed = 32'h5eed1234;
    integer cmp = 0, cmp_known = 0, mism = 0, mism_idle = 0, mism_idle0 = 0, ref_errs = 0, ref_checks = 0;
    integer wr_new = 0, wr_old = 0, wr_same = 0, wr_other = 0, writes = 0, reads = 0, idles = 0;
    integer k, r;
    reg     started = 1'b0;
    reg [31:0] ref_mem [0:NW-1];
    reg [31:0] s_ref, s_dut, s_dut_q;

    // what was on the pins at the last rising edge
    reg          p_cs = 1'b0;
    reg [3:0]    p_we = 4'b0;
    reg [AW-1:2] p_a;
    reg [31:0]   p_old, p_new;

    always @(posedge clk) begin
        // 1. the outputs as they stood just before this edge, against each other
        //    and against what the last edge's operation owes
        if (started) begin
            cmp = cmp + 1;
            if (^s_ref !== 1'bx) cmp_known = cmp_known + 1;
            if (((neg == 2) ? s_dut_q : s_dut) !== s_ref) begin
                if (p_cs) mism = mism + 1; else mism_idle = mism_idle + 1;
                // (after an idle cycle: is it the 128-word netlist's zero, or something else?)
                if (!p_cs && ((neg == 2) ? s_dut_q : s_dut) === 32'b0) mism_idle0 = mism_idle0 + 1;
                if ((p_cs ? mism : mism_idle) <= 5) $display("MISMATCH @%0t after %s word %0d: wrapper under test %h, reference %h",
                                         $time, !p_cs ? "idle" : (p_we != 0) ? "write" : "read", p_a, s_dut, s_ref);
            end
            if (p_cs && p_we == 4'b0) begin
                ref_checks = ref_checks + 1;
                if (s_ref !== p_new) begin
                    ref_errs = ref_errs + 1;
                    if (ref_errs <= 10) $display("REFERENCE @%0t read word %0d: %h, the array has %h", $time, p_a, s_ref, p_new);
                end
            end
            if (p_cs && p_we != 4'b0) begin
                if (p_old === p_new)       wr_same  = wr_same + 1;
                else if (s_ref === p_new)  wr_new   = wr_new + 1;
                else if (s_ref === p_old)  wr_old   = wr_old + 1;
                else                       wr_other = wr_other + 1;
            end
        end
        s_dut_q = s_dut;
        // 2. this edge's operation
        p_cs = (cs === 1'b1); p_we = wren; p_a = addr; p_old = ref_mem[addr];
        if (cs === 1'b1) begin
            started = 1'b1;
            if (wren != 4'b0) writes = writes + 1; else reads = reads + 1;
            if (wren[0]) ref_mem[addr][ 7: 0] = wdata[ 7: 0];
            if (wren[1]) ref_mem[addr][15: 8] = wdata[15: 8];
            if (wren[2]) ref_mem[addr][23:16] = wdata[23:16];
            if (wren[3]) ref_mem[addr][31:24] = wdata[31:24];
        end else idles = idles + 1;
        p_new = ref_mem[addr];
        #(2 * `HALF - 0.3) begin s_ref = rd_ref; s_dut = rd_dut; end
    end

    integer nflip = -1;
    task cyc(input e, input [3:0] w, input [AW-3:0] ad, input [31:0] d);
        begin
            @(posedge clk); #(`TIN);
            cs = e; wren = w; addr = ad; wdata = d; wdata_dut = d;
            if (neg == 1 && e && w[0] && nflip == 0) begin wdata_dut = d ^ 32'h1; $display("NEG=1: bit 0 of one write to word %0d differs", ad); end
            if (e && w[0]) nflip = nflip - 1;
        end
    endtask

    reg [AW-3:0] last_a = 0;
    reg [AW-3:0] a_r;
    initial begin
        if ($value$plusargs("NEG=%d", neg)) ;
        if ($value$plusargs("OPS=%d", ops)) ;
        if ($value$plusargs("SEED=%d", seed)) ;
        if (neg == 1) nflip = NW + 100;         // a write somewhere in the random traffic
        repeat (4) cyc(1'b0, 4'b0, 0, 32'b0);
        // words nobody has written: the same unknowns on both sides
        for (k = 0; k < 8; k = k + 1) cyc(1'b1, 4'b0, (k * 37) % NW, 32'h0);
        cyc(1'b1, 4'b0101, 3, 32'hAABBCCDD); cyc(1'b1, 4'b0, 3, 32'h0); cyc(1'b0, 4'b0, 0, 32'b0);
        // every word written, then read
        for (k = 0; k < NW; k = k + 1) cyc(1'b1, 4'b1111, k, (k * 32'h9E3779B1) ^ 32'hA5A5A5A5);
        for (k = 0; k < NW; k = k + 1) cyc(1'b1, 4'b0, k, 32'hx);
        // random traffic: idle with the other inputs moving, writes with every
        // byte-enable pattern, reads; one access in four goes to the word of the
        // access before it (read after write, write after write, read after read)
        for (k = 0; k < ops; k = k + 1) begin
            r = $random(seed);
            a_r = (r[21:20] == 2'b00) ? last_a : r[8 +: (AW-2)];
            case (r[3:0])
                0, 1, 2:          cyc(1'b0, r[7:4], a_r, $random(seed));
                3, 4, 5, 6, 7, 8: begin cyc(1'b1, (r[7:4] == 4'b0) ? 4'b1111 : r[7:4], a_r, $random(seed)); last_a = a_r; end
                default:          begin cyc(1'b1, 4'b0, a_r, $random(seed)); last_a = a_r; end
            endcase
        end
        repeat (3) cyc(1'b0, 4'b0, 0, 32'b0);
        for (k = 0; k < NW; k = k + 1) cyc(1'b1, 4'b0, k, 32'hx);
        repeat (3) cyc(1'b0, 4'b0, 0, 32'b0);
        $display("%0d writes, %0d reads, %0d idle cycles; reference against the array: %0d reads checked, %0d wrong", writes, reads, idles, ref_checks, ref_errs);
        $display("the cycle after a write, reference: the word as written %0d times, as it was before %0d, neither %0d (%0d writes changed nothing)", wr_new, wr_old, wr_other, wr_same);
        $display("SIDE BY SIDE: %0d cycles compared (%0d with every bit known): %0d MISMATCHES after an access, %0d after an idle cycle (%0d of them: all 0 at the wrapper under test), reference errors %0d", cmp, cmp_known, mism, mism_idle, mism_idle0, ref_errs);
        $finish;
    end
endmodule

`ifdef BLOCK_GL
// ChipFoundry's gate netlists have supply pins; the wrapper's RTL does not connect any
module DFFRAM512x32 (input wire CLK, input wire [3:0] WE0, input wire EN0, input wire [8:0] A0, input wire [31:0] Di0, output wire [31:0] Do0);
    supply1 vp; supply0 vg;
    DFFRAM512x32_gl g (.CLK(CLK), .EN0(EN0), .VGND(vg), .VPWR(vp), .A0(A0), .Di0(Di0), .Do0(Do0), .WE0(WE0));
endmodule
module DFFRAM256x32 (input wire CLK, input wire [3:0] WE0, input wire EN0, input wire [7:0] A0, input wire [31:0] Di0, output wire [31:0] Do0);
    supply1 vp; supply0 vg;
    DFFRAM256x32_gl g (.CLK(CLK), .EN0(EN0), .VGND(vg), .VPWR(vp), .A0(A0), .Di0(Di0), .Do0(Do0), .WE0(WE0));
endmodule
module DFFRAM128x32 (input wire CLK, input wire [3:0] WE0, input wire EN0, input wire [6:0] A0, input wire [31:0] Di0, output wire [31:0] Do0);
    supply1 vp; supply0 vg;
    DFFRAM128x32_gl g (.CLK(CLK), .EN0(EN0), .VGND(vg), .VPWR(vp), .A0(A0), .Di0(Di0), .Do0(Do0), .WE0(WE0));
endmodule
`endif
