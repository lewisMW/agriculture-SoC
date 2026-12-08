`timescale 1ns/1ps
// tb_ffram_gl.v -- the memory wrapper with a memory of flip-flops, as a flat gate
// netlist (Genus, mapped), against a reference array: what tb_dffram_gl.v is for
// a DFFRAM block's netlist. It also proves the flop backdoor a gate-level run of
// the chip needs to put a program into such a memory (ffram_gl_preload.py).
//
//   +define+DUTMOD=<module>    the netlist's top module (an sl_sram, uniquified)
//   +define+AW=<9|10|12>       the region's address width in bytes
//   +define+HALF=15 +define+TIN=3   as tb_dffram_gl.v
// Needs preload.vh from ffram_gl_preload.py (name u, prefix dut; for AW 12, with
// +define+TWO_HALVES, names u_lo and u_hi) on the include path.
//
// Checks: (1) the backdoor preload (deposit into the flops) reads back through
// the port; (2) random writes (all byte-enable patterns), reads and idle cycles,
// every cycle's RDATA against what the last access owes (after a write: the word
// as written; after an idle cycle: held, or 0 with +define+IDLE0, the 512 byte
// memory); (3) every word again at the end, through the port and the backdoor.
module tb_ffram_gl;
`ifndef HALF
`define HALF 15
`endif
`ifndef TIN
`define TIN 3
`endif
    localparam AW = `AW;
    localparam N  = 1 << (AW - 2);
    reg            clk = 1'b0;
    reg            cs  = 1'b0;
    reg  [3:0]     we  = 4'b0;
    reg  [AW-1:2]  a   = {(AW-2){1'b0}};
    reg  [31:0]    di  = 32'b0;
    wire [31:0]    dout;

    `DUTMOD dut (.CLK(clk), .ADDR(a), .WDATA(di), .WREN(we), .CS(cs), .RDATA(dout)
`ifdef DUT_SE
                 , .SE(1'b0)
`endif
                 );

    `include "preload.vh"
`ifdef TWO_HALVES
    // the 4 kbyte memory is two arrays (g_4k.u_ff_lo, g_4k.u_ff_hi): preload.vh has
    // a back door for each (names u_lo and u_hi)
    task of_dep_u(input integer aa, input [31:0] dd);
        begin if (aa < N / 2) of_dep_u_lo(aa, dd); else of_dep_u_hi(aa - N / 2, dd); end
    endtask
    task of_peek_u(input integer aa, output [31:0] dd);
        begin if (aa < N / 2) of_peek_u_lo(aa, dd); else of_peek_u_hi(aa - N / 2, dd); end
    endtask
`endif

    always #(`HALF) clk = ~clk;

    reg [31:0] ref_mem [0:N-1];
    integer    errs = 0, checks = 0, writes = 0, k, seed = 32'h5eed1234;
    reg [31:0] t;

    reg [31:0] dout_s;
    always @(posedge clk) begin #(2 * `HALF - 0.3) dout_s = dout; end

    // what the memory owes after each rising edge: the word of the last access
    // as it now is; after an idle cycle the same (or 0)
    reg          started = 1'b0;
    reg [AW-3:0] last_a;
    reg          p_cs = 1'b0;
    reg [31:0]   exp;
    always @(posedge clk) begin
        if (started) begin
`ifdef IDLE0
            exp = p_cs ? ref_mem[last_a] : 32'b0;
`else
            exp = ref_mem[last_a];
`endif
            checks = checks + 1;
            if (dout_s !== exp) begin
                errs = errs + 1;
                if (errs <= 12) $display("FAIL @%0t word %0d after %s: got %h, expected %h", $time, last_a, p_cs ? "an access" : "an idle cycle", dout_s, exp);
            end
        end
        p_cs = (cs === 1'b1);
        if (cs === 1'b1) begin
            started = 1'b1; last_a = a;
            if (we !== 4'b0) writes = writes + 1;
            if (we[0]) ref_mem[a][ 7: 0] = di[ 7: 0];
            if (we[1]) ref_mem[a][15: 8] = di[15: 8];
            if (we[2]) ref_mem[a][23:16] = di[23:16];
            if (we[3]) ref_mem[a][31:24] = di[31:24];
        end
    end

    task cyc(input e, input [3:0] w, input [AW-3:0] ad, input [31:0] d);
        begin @(posedge clk); #(`TIN); cs = e; we = w; a = ad; di = d; end
    endtask

    integer r, neg = 0;
    initial begin
        if ($value$plusargs("NEG=%d", neg)) ;
        repeat (4) cyc(1'b0, 4'b0, 0, 32'b0);
        #1;
        for (k = 0; k < N; k = k + 1) begin
            t = (k * 32'h9E3779B1) ^ 32'hA5A5A5A5;
            ref_mem[k] = t;
            // +NEG=1: one bit of one word deposited wrong (the checks must see it)
            of_dep_u(k, (neg == 1 && k == N / 3) ? (t ^ 32'h00010000) : t);
        end
        repeat (2) cyc(1'b0, 4'b0, 0, 32'b0);
        // (1) the preload, through the port
        for (k = 0; k < N; k = k + 1) cyc(1'b1, 4'b0, k, 32'hx);
        repeat (3) cyc(1'b0, 4'b0, 0, 32'b0);
        $display("after preload read-back: %0d checks, %0d errors", checks, errs);
        // (2) random traffic
        for (k = 0; k < 6000; k = k + 1) begin
            r = $random(seed);
            case (r[3:0])
                0, 1, 2:          cyc(1'b0, r[7:4], r[8 +: (AW-2)], $random(seed));
                3, 4, 5, 6, 7, 8: cyc(1'b1, (r[7:4] == 4'b0) ? 4'b1111 : r[7:4], r[8 +: (AW-2)], $random(seed));
                default:          cyc(1'b1, 4'b0, r[8 +: (AW-2)], $random(seed));
            endcase
        end
        repeat (3) cyc(1'b0, 4'b0, 0, 32'b0);
        $display("after random traffic: %0d writes, %0d checks, %0d errors", writes, checks, errs);
        // (3) every word again, through the port and through the backdoor
        for (k = 0; k < N; k = k + 1) cyc(1'b1, 4'b0, k, 32'hx);
        repeat (3) cyc(1'b0, 4'b0, 0, 32'b0);
        for (k = 0; k < N; k = k + 1) begin
            of_peek_u(k, t);
            checks = checks + 1;
            if (t !== ref_mem[k]) begin
                errs = errs + 1;
                if (errs <= 12) $display("FAIL backdoor word %0d: the flops hold %h, expected %h", k, t, ref_mem[k]);
            end
        end
        $display("%0d writes, %0d checks: %0d PASSED, %0d FAILED", writes, checks, checks - errs, errs);
        $finish;
    end
endmodule
