`timescale 1ns/1ps
// tb_ffscan_gl.v -- the memory wrapper with a flip-flop memory ON the scan chains
// (rtl/sl_sram_dffram.v with OF_HARDEN_FF_SCAN 1), as a flat gate netlist with its
// scan pins (Genus, mapped, scan inserted): the scan side of what tb_ffram_gl.v
// proves through the port. Run by run_ffscan_gl_unit.sh, which writes the files.
//
//   +define+DUTMOD=<module>   the netlist's top module (an sl_sram, uniquified)
//   +define+AW=<9|10|12>      the region's address width in bytes
//   +define+NCH=<n>           scan chains: ports si0.., so0.. and the scan enable SE
//   +define+LMAX=<n>          flops of the longest chain
//   +define+LENS={l0,l1,..}   each chain's length, 32 bits each, chain 0 first
//   files in the run directory: image1.hex, image2.hex (two memory images),
//   load1.bits (ffscan_image.py load of image1), and it writes dump2.bits
//
// Steps, each counted in errs:
//   1 SHIFT    a pseudo-random stream through every chain: each scan output is its
//              scan input delayed by exactly the chain's length, and never unknown
//              after that many clocks (every flop of the memory moved it on).
//   2 LOAD     load1.bits shifted in through the scan inputs only; then, the scan
//              enable low, every word read through the PORT must be image1's.
//   3 MISSION  the scan enable low: image2 written through the port word by word,
//              every word read back (a write must change its own word only).
//   4 DUMP     the scan enable high, LMAX clocks: the scan outputs go to dump2.bits
//              (the runner turns them back into an image: must be image2), while
//              each chain's output is fed back to its input, delayed so that after
//              LMAX clocks every flop holds what it held: the dump destroys nothing.
//   5 AFTER    the scan enable low: every word through the port is still image2.
//   +TEHIGH=1  (a control, not a pass case) step 3 holds the scan enable HIGH during
//              ONE write: what a test enable that is not low in mission mode does.
//              Step 3's read-back must then FAIL.
module tb_ffscan_gl;
`ifndef HALF
`define HALF 15
`endif
`ifndef TIN
`define TIN 3
`endif
    localparam AW   = `AW;
    localparam N    = 1 << (AW - 2);
    localparam NCH  = `NCH;
    localparam LMAX = `LMAX;
    localparam [32*NCH-1:0] LENS = `LENS;

    reg            clk = 1'b0;
    reg            cs  = 1'b0;
    reg  [3:0]     we  = 4'b0;
    reg  [AW-1:2]  a   = {(AW-2){1'b0}};
    reg  [31:0]    di  = 32'b0;
    wire [31:0]    dout;
    reg            se  = 1'b0;
    reg  [NCH-1:0] si  = {NCH{1'b0}};
    wire [NCH-1:0] so;

    `DUTMOD dut (.CLK(clk), .ADDR(a), .WDATA(di), .WREN(we), .CS(cs), .RDATA(dout), .SE(se)
                 , .si0(si[NCH-1]), .so0(so[NCH-1])
`ifdef CH2
                 , .si1(si[NCH-2]), .so1(so[NCH-2])
`endif
`ifdef CH3
                 , .si2(si[NCH-3]), .so2(so[NCH-3])
`endif
`ifdef CH4
                 , .si3(si[NCH-4]), .so3(so[NCH-4])
`endif
                 );
    // (chain c is bit NCH-1-c of si / so, so that a line of a .bits file, chain 0 on
    // the left, is the vector as $readmemb reads it)

    function integer len; input integer c; begin len = LENS[32*(NCH-1-c) +: 32]; end endfunction

    reg [31:0]    image1 [0:N-1];
    reg [31:0]    image2 [0:N-1];
    reg [NCH-1:0] load1  [0:LMAX-1];
    reg [NCH-1:0] hist   [0:2*LMAX+63];
    integer errs = 0, checks = 0, k, c, w, fd, step_errs;
    integer teh = 0;
    reg [31:0] prbs = 32'hace1_5eed;
    reg [NCH-1:0] sin;
    reg [31:0] got;

    task tick; begin #(`HALF) clk = 1'b1; #(`HALF) clk = 1'b0; end endtask

    // one access through the port, as the bus bridge makes it: inputs TIN after the
    // falling edge, RDATA taken just before the next rising edge
    task port_write; input integer wa; input [31:0] d; input [3:0] be; begin
        #(`TIN) cs = 1'b1; we = be; a = wa; di = d;
        #(`HALF - `TIN) clk = 1'b1; #(`HALF) clk = 1'b0;
        #(`TIN) cs = 1'b0; we = 4'b0; #(2 * `HALF - `TIN);
    end endtask
    task port_read; input integer wa; output [31:0] d; begin
        #(`TIN) cs = 1'b1; we = 4'b0; a = wa;
        #(`HALF - `TIN) clk = 1'b1; #(`HALF) clk = 1'b0;
        #(`TIN) cs = 1'b0; #(2 * `HALF - `TIN - 1) d = dout; #1;
    end endtask
    task check_image; input integer which; begin
        step_errs = 0;
        for (w = 0; w < N; w = w + 1) begin
            port_read(w, got);
            checks = checks + 1;
            if (got !== (which == 1 ? image1[w] : image2[w])) begin
                step_errs = step_errs + 1;
                if (step_errs <= 3) $display("    word %0d: read %h, expected %h", w, got, which == 1 ? image1[w] : image2[w]);
            end
        end
        errs = errs + step_errs;
    end endtask

    initial begin
        if (!$value$plusargs("TEHIGH=%d", teh)) teh = 0;
        $readmemh("image1.hex", image1);
        $readmemh("image2.hex", image2);
        $readmemb("load1.bits", load1);
        #(4 * `HALF);

        // ---- 1 SHIFT
        se = 1'b1; step_errs = 0;
        for (k = 0; k < 2 * LMAX + 32; k = k + 1) begin
            prbs = {prbs[30:0], prbs[31] ^ prbs[21] ^ prbs[1] ^ prbs[0]};
            sin  = prbs[NCH-1:0];
            hist[k] = sin;
            #(`TIN) si = sin; #(`HALF - `TIN);
            // the outputs before this clock: what went in len clocks ago
            for (c = 0; c < NCH; c = c + 1)
                if (k >= len(c)) begin
                    checks = checks + 1;
                    if (so[NCH-1-c] !== hist[k - len(c)][NCH-1-c]) begin
                        step_errs = step_errs + 1;
                        if (step_errs <= 3) $display("    chain %0d clock %0d: scan out %b, expected %b", c, k, so[NCH-1-c], hist[k - len(c)][NCH-1-c]);
                    end
                end
            clk = 1'b1; #(`HALF) clk = 1'b0;
        end
        errs = errs + step_errs;
        $display("FFSCAN 1 SHIFT: %0d chains through %0d clocks, %0d wrong", NCH, 2 * LMAX + 32, step_errs);

        // ---- 2 LOAD
        for (k = 0; k < LMAX; k = k + 1) begin
            #(`TIN) si = load1[k]; #(`HALF - `TIN) clk = 1'b1; #(`HALF) clk = 1'b0;
        end
        #(`TIN) se = 1'b0; si = {NCH{1'b0}}; #(2 * `HALF - `TIN);
        check_image(1);
        $display("FFSCAN 2 LOAD: image1 shifted in (%0d clocks), %0d words read through the port, %0d wrong", LMAX, N, step_errs);

        // ---- 3 MISSION
        for (w = 0; w < N; w = w + 1) begin
            if (teh != 0 && w == N / 2) begin
                // the control: the test enable high during this one write
                #(`TIN) se = 1'b1; cs = 1'b1; we = 4'hF; a = w; di = image2[w];
                #(`HALF - `TIN) clk = 1'b1; #(`HALF) clk = 1'b0;
                #(`TIN) se = 1'b0; cs = 1'b0; we = 4'b0; #(2 * `HALF - `TIN);
            end else
                port_write(w, image2[w], 4'hF);
        end
        check_image(2);
        if (teh != 0)
            $display("FFSCAN 3 MISSION: image2 written through the port (the scan enable HIGH during one write), %0d words read back, %0d wrong", N, step_errs);
        else
            $display("FFSCAN 3 MISSION: image2 written through the port, %0d words read back, %0d wrong", N, step_errs);

        // ---- 4 DUMP, with each chain's output fed back so that nothing is lost
        fd = $fopen("dump2.bits", "w");
        #(`TIN) se = 1'b1; #(`HALF - `TIN);
        for (k = 0; k < LMAX; k = k + 1) begin
            hist[k] = so;
            $fdisplay(fd, "%b", so);
            // chain c's first output bit goes back in before clock LMAX - len(c)
            for (c = 0; c < NCH; c = c + 1)
                sin[NCH-1-c] = (k >= LMAX - len(c)) ? hist[k - (LMAX - len(c))][NCH-1-c] : 1'b0;
            si = sin;
            #(`TIN) clk = 1'b1; #(`HALF) clk = 1'b0; #(`HALF - `TIN);
        end
        $fclose(fd);
        #(`TIN) se = 1'b0; si = {NCH{1'b0}}; #(2 * `HALF - `TIN);

        // ---- 5 AFTER
        check_image(2);
        $display("FFSCAN 5 AFTER: %0d words read through the port after the dump, %0d wrong", N, step_errs);

        $display("FFSCAN: %0d checks, %0d FAILED", checks, errs);
        $finish;
    end
endmodule
