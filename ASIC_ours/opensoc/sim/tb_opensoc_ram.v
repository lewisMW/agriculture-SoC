`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// tb_opensoc_ram.v -- directed and random test of rtl/opensoc_ram.v (the AHB
// slave on the DFFRAM blocks) with the block model sim/dffram512x32_model.v.
//
// An AHB-Lite master drives pipelined transfers (address phase of the next
// transfer during the data phase of the current one) and keeps a shadow copy
// of the memory; every read is checked against it, byte lane by byte lane.
// It also checks the wait states: a read takes exactly one, a write none.
// Phases:
//   1  fill every word of every block with word writes, back to back
//   2  directed: back-to-back reads; read after write to the same word and to
//      a word of another block; byte and halfword writes then word reads; a
//      write straight after a read; reads and writes alternating across the
//      blocks; idle cycles in between
//   3  20,000 random transfers (sizes, addresses over all blocks, reads and
//      writes, idle cycles, with a bias to re-use recent addresses)
// Ends with "TEST ram PASS" or "TEST ram FAIL (<n> errors)".
// -----------------------------------------------------------------------------
module tb_opensoc_ram;

`ifdef OPENSOC_RAM_2BLK
    localparam integer WORDS = 1024;
`else
    localparam integer WORDS = 2048;
`endif

    reg clk = 1'b0, rst_n = 1'b0;
    always #50 clk = ~clk;

    reg  [31:0] haddr = 0;
    reg         hwrite = 0;
    reg  [1:0]  htrans = 0;
    reg  [2:0]  hsize = 0;
    reg  [31:0] hwdata = 0;
    wire [31:0] hrdata;
    wire        hready, hresp;

    opensoc_ram dut (
        .clk(clk), .rst_n(rst_n),
        .ahbls_hready(hready), .ahbls_hready_resp(hready), .ahbls_hresp(hresp),
        .ahbls_haddr(haddr), .ahbls_hwrite(hwrite), .ahbls_htrans(htrans),
        .ahbls_hsize(hsize), .ahbls_hwdata(hwdata), .ahbls_hrdata(hrdata)
    );

    integer errors = 0;
    reg [31:0] shadow [0:WORDS-1];
    reg [3:0]  known  [0:WORDS-1];     // byte lanes written so far

    // ---- the master: a queue of transfers, issued one per accepted address phase
    localparam integer QMAX = 32768;
    reg [31:0] q_addr [0:QMAX-1];
    reg        q_wr   [0:QMAX-1];
    reg [2:0]  q_size [0:QMAX-1];
    reg [31:0] q_data [0:QMAX-1];
    reg        q_idle [0:QMAX-1];      // an idle cycle instead of a transfer
    integer q_n = 0, q_i = 0;

    task push(input idle, input wr, input [31:0] a, input [2:0] sz, input [31:0] d);
        begin
            q_idle[q_n] = idle; q_wr[q_n] = wr; q_addr[q_n] = a; q_size[q_n] = sz; q_data[q_n] = d;
            q_n = q_n + 1;
        end
    endtask

    function [3:0] lanes(input [31:0] a, input [2:0] sz);
        lanes = ((sz == 3'd0) ? 4'b0001 : (sz == 3'd1) ? 4'b0011 : 4'b1111) << a[1:0];
    endfunction

    // data phase bookkeeping
    reg        d_valid = 0, d_wr = 0;
    reg [31:0] d_addr = 0, d_data = 0;
    reg [2:0]  d_size = 0;
    integer    d_waits = 0;
    reg [31:0] d_data_next = 0;      // write data of the transfer now in its address phase
    integer    n_rd = 0, n_wr = 0, k, w;
    reg [3:0]  ln;
    reg [31:0] exp, got;

    always @(posedge clk) if (rst_n) begin
        if (!hready) begin
            d_waits = d_waits + 1;
        end else begin
            // the data phase in progress completes at this edge
            if (d_valid) begin
                w  = (d_addr - 32'h2000_0000) >> 2;
                ln = lanes(d_addr, d_size);
                if (d_wr) begin
                    if (d_waits != 0) begin $display("[%0t] ERROR: write with %0d wait states", $time, d_waits); errors = errors + 1; end
                    for (k = 0; k < 4; k = k + 1) if (ln[k]) shadow[w][8*k +: 8] = hwdata[8*k +: 8];
                    known[w] = known[w] | ln;
                    n_wr = n_wr + 1;
                end else begin
                    if (d_waits != 1) begin $display("[%0t] ERROR: read with %0d wait states", $time, d_waits); errors = errors + 1; end
                    for (k = 0; k < 4; k = k + 1) if (ln[k] && known[w][k] && hrdata[8*k +: 8] !== shadow[w][8*k +: 8]) begin
                        $display("[%0t] ERROR: read 0x%08h size %0d lane %0d: got %02h expected %02h", $time,
                                 d_addr, d_size, k, hrdata[8*k +: 8], shadow[w][8*k +: 8]);
                        errors = errors + 1;
                    end
                    n_rd = n_rd + 1;
                end
            end
            // the address phase on the bus is accepted at this edge
            d_valid <= htrans[1];
            d_wr    <= hwrite;
            d_addr  <= haddr;
            d_size  <= hsize;
            d_waits = 0;
            if (htrans[1] && hwrite) hwdata <= d_data_next;
            // next address phase
            if (q_i < q_n) begin
                htrans <= q_idle[q_i] ? 2'b00 : 2'b10;
                hwrite <= q_wr[q_i];
                haddr  <= q_addr[q_i];
                hsize  <= q_size[q_i];
                d_data_next <= q_data[q_i];
                q_i = q_i + 1;
            end else begin
                htrans <= 2'b00;
            end
        end
        if (hresp !== 1'b0) begin $display("[%0t] ERROR: HRESP", $time); errors = errors + 1; end
    end

    // ---- test content ---------------------------------------------------------------
    integer i, r, sz, a, last_a;
    reg [31:0] rnd;
    function [31:0] waddr(input integer word); waddr = 32'h2000_0000 + 4 * word; endfunction
    task push_rand_aligned(input wr, input integer near);
        integer s, aa;
        begin
            s  = $urandom % 3;
            aa = near >= 0 ? near : ($urandom % (WORDS * 4));
            aa = aa & ~((1 << s) - 1);
            push(0, wr, 32'h2000_0000 + aa, s, $urandom);
        end
    endtask

    initial begin
        for (i = 0; i < WORDS; i = i + 1) known[i] = 4'h0;
        // 1: fill
        for (i = 0; i < WORDS; i = i + 1) push(0, 1, waddr(i), 3'd2, i * 32'h01010101 ^ 32'hA5000000);
        // 2: directed
        for (i = 0; i < 16; i = i + 1) push(0, 0, waddr(i * 97 % WORDS), 3'd2, 0);           // back-to-back reads
        for (i = 0; i < WORDS; i = i + 517) begin
            push(0, 1, waddr(i), 3'd2, 32'h1111_0000 + i);                                    // write ...
            push(0, 0, waddr(i), 3'd2, 0);                                                    // ... read same word
            push(0, 1, waddr(i), 3'd2, 32'h2222_0000 + i);
            push(0, 0, waddr((i + 512) % WORDS), 3'd2, 0);                                    // ... read another block
            push(0, 0, waddr(i), 3'd2, 0);
        end
        for (i = 0; i < 8; i = i + 1) begin                                                   // bytes and halfwords
            push(0, 1, waddr(600 + i) + 0, 3'd0, 32'h0000_0011);
            push(0, 1, waddr(600 + i) + 1, 3'd0, 32'h0000_2200);
            push(0, 1, waddr(600 + i) + 2, 3'd1, 32'h4433_0000);
            push(0, 0, waddr(600 + i), 3'd2, 0);
            push(0, 0, waddr(600 + i) + 3, 3'd0, 0);
            push(0, 0, waddr(600 + i) + 2, 3'd1, 0);
        end
        for (i = 0; i < 8; i = i + 1) begin                                                   // write straight after a read
            push(0, 0, waddr(i * 300 % WORDS), 3'd2, 0);
            push(0, 1, waddr(i * 300 % WORDS), 3'd2, 32'hDEAD_0000 + i);
            push(0, 0, waddr(i * 300 % WORDS), 3'd2, 0);
            push(1, 0, 0, 3'd2, 0);                                                           // idle
            push(0, 0, waddr(i * 300 % WORDS), 3'd2, 0);
        end
        for (i = 0; i < 64; i = i + 1) push(0, i[0], waddr((i * 513) % WORDS), 3'd2, 32'hC0DE_0000 + i);  // across blocks
        // 3: random
        last_a = 0;
        for (i = 0; i < 20000; i = i + 1) begin
            r = $urandom % 10;
            if (r == 0)      push(1, 0, 0, 3'd2, 0);
            else if (r < 4)  push_rand_aligned($urandom % 2, last_a);
            else begin
                a = $urandom % (WORDS * 4);
                push_rand_aligned($urandom % 2, a);
                last_a = a;
            end
        end

        #333 rst_n = 1'b1;
        wait (q_i == q_n);
        repeat (5) @(posedge clk);
        $display("ram: %0d reads, %0d writes checked over %0d words", n_rd, n_wr, WORDS);
        if (errors == 0) $display("TEST ram PASS");
        else             $display("TEST ram FAIL (%0d errors)", errors);
        $finish;
    end
endmodule
