`timescale 1ns/1ps
// eq_rand_tb.sv - long random co-simulation of the 2026 FSM (wc_2026, a renamed
// copy of FSM/wrapper_control_2.v) and the first team's FSM carried forward
// (wc_v1core, a renamed copy of FSM/wrapper_control.v; "v1core" is that file's
// marker for its edits) on the same inputs, every output compared
// at mid-cycle, just after every clock edge and just after every reset edge.
//   MODE 0: fifo_full from a FIFO model fed by the FSM's own writes (as in the
//           wrapper): the two must agree everywhere; SIGNAL_FIFO_FULL must
//           never be entered.
//   MODE 1: fifo_full unconstrained: a difference is allowed only after the
//           v1core FSM has entered SIGNAL_FIFO_FULL (FIFO full in the write
//           cycle), until the next reset resynchronises the two.
// Inputs change 1 ns after the rising edge (synchronous, like the wrapper's);
// resets are asserted and released asynchronously at random points of the
// cycle, including glitches shorter than a cycle with no clock edge inside.
// +seed=N +cycles=N
module eq_rand_tb;
    parameter integer TMO  = 13;
    parameter integer MODE = 0;

    reg clk = 1'b0, rstn = 1'b0, sample_trig = 1'b0, fifo_full = 1'b0, adc_valid = 1'b0;
    wire w1, en1, ff1, to1, w2, en2, ff2, to2;
    wc_2026  #(.CONV_TIMEOUT(TMO)) uut  (.clk(clk), .rstn(rstn), .sample_trig(sample_trig), .fifo_full(fifo_full),
        .fifo_write_en(w1), .adc_en(en1), .adc_valid(adc_valid), .err_fifo_full(ff1), .err_adc_timeout(to1));
`ifdef GL
    wc_v1core uut2 (
`else
    wc_v1core #(.CONV_TIMEOUT(TMO)) uut2 (
`endif.clk(clk), .rstn(rstn), .sample_trig(sample_trig), .fifo_full(fifo_full),
        .fifo_write_en(w2), .adc_en(en2), .adc_valid(adc_valid), .err_fifo_full(ff2), .err_adc_timeout(to2));

    always #5 clk = ~clk;

    integer seed, seed0, seed_r, cycles;
    integer n_cyc = 0, n_cmp = 0, n_mism = 0, n_imism = 0, n_allowed = 0, n_div = 0;
    integer n_rst = 0, n_glitch = 0, n_wr = 0, n_drop = 0, n_tmo = 0, n_stale = 0, n_tmoq = 0, n_trig_busy = 0;
    integer n_rst_busy = 0;
    integer st_seen [0:7];
    integer arc_seen [0:63];
    reg     diverged = 1'b0;
    reg [2:0] st_prev = 3'd0;
    integer k;

    function integer rnd(input integer n);   // 0..n-1
        begin rnd = ($random(seed) & 32'h7fffffff) % n; end
    endfunction
    function integer rndr(input integer n);  // reset process: own stream
        begin rndr = ($random(seed_r) & 32'h7fffffff) % n; end
    endfunction

    // ---- comparison -------------------------------------------------------
    task cmp(input [8*10-1:0] when);
        begin
            n_cmp = n_cmp + 1;
`ifndef GL
            if (uut2.current_state == 5'd6) begin
                if (!diverged) n_div = n_div + 1;
                diverged = 1'b1;
            end
`endif
            if ({w1, en1, ff1, to1} !== {w2, en2, ff2, to2}) begin
                if (diverged) n_allowed = n_allowed + 1;
                else begin
                    n_mism = n_mism + 1;
                    if (n_mism <= 20)
                        $display("EQUIV MISMATCH [%0t] %0s rstn=%b 2026 w/en/ff/to=%b%b%b%b v1core=%b%b%b%b (2026 state %0d, v1core code %0d)",
                                 $time, when, rstn, w1, en1, ff1, to1, w2, en2, ff2, to2, uut.state, uut2.current_state);
                end
            end
`ifndef GL
            // the internal registers that have a counterpart, and the state map
            if (!diverged && ({uut.state, uut.tmo_cnt, uut.adc_quiet, uut.adc_valid_q, uut.tmo_q} !==
                              {uut2.state, uut2.tmo_cnt, uut2.adc_quiet, uut2.adc_valid_q, uut2.tmo_q})) begin
                n_imism = n_imism + 1;
                if (n_imism <= 20)
                    $display("EQUIV INTERNAL [%0t] %0s 2026 st=%0d cnt=%0d q=%b vq=%b tq=%b  v1core st=%0d(code %0d) cnt=%0d q=%b vq=%b tq=%b",
                             $time, when, uut.state, uut.tmo_cnt, uut.adc_quiet, uut.adc_valid_q, uut.tmo_q,
                             uut2.state, uut2.current_state, uut2.tmo_cnt, uut2.adc_quiet, uut2.adc_valid_q, uut2.tmo_q);
            end
`endif
        end
    endtask
    always @(negedge rstn) diverged = 1'b0;          // a reset resynchronises the two
    always @(posedge clk) begin #0.5; cmp("edge+0.5"); end
    always @(rstn) begin #0.05; cmp("rstn+0.05"); end

    // ---- mid-cycle: compare, coverage, sample the FSM outputs for the models
    reg wr_mid = 1'b0, en_mid = 1'b0, rst_seen = 1'b0;
    always @(negedge rstn) rst_seen = 1'b1;
    always @(negedge clk) begin
        cmp("negedge");
        n_cyc = n_cyc + 1;
        wr_mid = w1; en_mid = en1;
        if (rstn) begin
            st_seen[uut.state] = st_seen[uut.state] + 1;
            arc_seen[{st_prev, uut.state}] = arc_seen[{st_prev, uut.state}] + 1;
            st_prev = uut.state;
            if (w1) n_wr = n_wr + 1;
            if (uut.state == 3'd6) n_drop = n_drop + 1;
            if (uut.state == 3'd7) n_tmo = n_tmo + 1;
            if (uut.state == 3'd3 && !adc_valid && !uut.adc_quiet) n_stale = n_stale + 1;
            if (uut.tmo_q && adc_valid && !uut.adc_valid_q) n_tmoq = n_tmoq + 1;
            if (sample_trig && uut.state != 3'd0) n_trig_busy = n_trig_busy + 1;
        end else st_prev = 3'd0;
    end

    // ---- random asynchronous resets ---------------------------------------
    initial begin : rst_proc
        integer gap, off, len;
        #23.3 rstn = 1'b1;
        forever begin
            gap = (rndr(4) == 0) ? 3 + rndr(60) : 100 + rndr(8000);
            repeat (gap) @(posedge clk);
            off = 500 + rndr(3500);                   // 0.5 .. 4.0 ns after the edge
            #(off * 0.001);
            rstn = 1'b0; n_rst = n_rst + 1;
            if (uut.state != 3'd0) n_rst_busy = n_rst_busy + 1;
            if (rndr(3) == 0) begin                   // glitch: released before the next edge
                len = 100 + rndr(4900);               // 0.1 .. 5.0 ns
                #(len * 0.001);
                n_glitch = n_glitch + 1;
            end else begin
                repeat (1 + rndr(30)) @(posedge clk);
                off = 500 + rndr(9000);               // released 0.5 .. 9.5 ns after an edge
                #(off * 0.001);
            end
            rstn = 1'b1;
        end
    end

    // ---- input models -------------------------------------------------------
    integer phase_left = 0;
    integer tmode, amode, fmode;     // trigger / ADC / fifo_full behaviour of the phase
    // ADC: a SAR-like converter with a 2-flop view of its valid
    integer a_busy = 0, a_len = 0, a_delay = 0, a_lo = 3, a_hi = 20;
    reg     a_v = 1'b0, a_s1 = 1'b0, a_s2 = 1'b0, a_started = 1'b0;
    // FIFO
    integer f_cnt = 0, f_depth = 2;

    always @(posedge clk) begin
        // FIFO model (MODE 0): push = the FSM's write in the cycle just ended,
        // unless a reset came since; random pops and rare clears
        if (!rstn || rst_seen) f_cnt = 0;
        else begin
            if (wr_mid && f_cnt < f_depth) f_cnt = f_cnt + 1;
            if (f_cnt > 0 && rnd(fmode == 0 ? 3 : (fmode == 1 ? 40 : 400)) == 0) f_cnt = f_cnt - 1;
            if (rnd(2000) == 0) f_cnt = 0;
        end
        // ADC model: advances on the clock, sees en of the cycle just ended
        if (!rstn || rst_seen) begin
            a_busy = 0; a_v = 1'b0; a_s1 = 1'b0; a_s2 = 1'b0; a_delay = 0;
        end else begin
            a_s2 = a_s1; a_s1 = a_v;
            if (a_busy == 0) begin
                if (en_mid) begin
                    if (a_delay == 0) a_delay = 1 + rnd(3);
                    a_delay = a_delay - 1;
                    if (a_delay == 0) begin a_busy = 1; a_len = a_lo + rnd(a_hi - a_lo + 1); a_v = 1'b0; end
                end else a_delay = 0;
            end else begin
                a_len = a_len - 1;
                if (a_len <= 0) begin
                    a_v = 1'b1;
                    if (en_mid) begin a_busy = 1; a_len = a_lo + rnd(a_hi - a_lo + 1) + 1; end   // restarts, like sarlogic
                    else a_busy = 0;
                end else if (a_v) a_v = 1'b0;                     // the restarted one falls a cycle later
            end
        end
        rst_seen = 1'b0;
        #1;
        // new phase?
        if (phase_left == 0) begin
            phase_left = 20 + rnd(3000);
            tmode = rnd(7); amode = rnd(8); fmode = rnd(4);
            if (f_cnt == 0) f_depth = 1 + rnd(4);   // a FIFO does not change size while it holds data
            case (rnd(4))
                0: begin a_lo = 1; a_hi = 6; end
                1: begin a_lo = 3; a_hi = 20; end
                2: begin a_lo = (TMO > 4) ? TMO - 4 : 1; a_hi = TMO + 4; end    // around the timeout
                default: begin a_lo = 1; a_hi = 2 * TMO + 4; end
            endcase
        end
        phase_left = phase_left - 1;
        case (tmode)
            0: sample_trig = (rnd(200) == 0);
            1: sample_trig = (rnd(30) == 0);
            2: sample_trig = (rnd(5) == 0);
            3: sample_trig = (rnd(2) == 0);
            4: sample_trig = 1'b1;                  // held
            5: sample_trig = 1'b0;
            default: sample_trig = (rnd(12) == 0);
        endcase
        case (amode)
            0, 1, 2: adc_valid = a_s2;              // SAR-like, through 2 flops
            3: adc_valid = a_s1;                    // SAR-like, 1 flop
            4: adc_valid = 1'b0;                    // dead, valid low
            5: adc_valid = 1'b1;                    // dead, valid high
            6: adc_valid = (rnd(3) == 0) ? ~adc_valid : adc_valid;
            default: adc_valid = (rnd(20) == 0) ? ~adc_valid : adc_valid;
        endcase
        if (MODE == 0) fifo_full = (f_cnt == f_depth);
        else case (fmode)
            0: fifo_full = (rnd(2) == 0);
            1: fifo_full = (rnd(10) == 0) ? ~fifo_full : fifo_full;
            2: fifo_full = 1'b0;
            default: fifo_full = (f_cnt == f_depth);
        endcase
    end

    initial begin
        if (!$value$plusargs("seed=%d", seed)) seed = 1;
        seed0 = seed;
        if (!$value$plusargs("cycles=%d", cycles)) cycles = 200000;
        seed_r = seed * 7919 + 17;
        for (k = 0; k < 8; k = k + 1) st_seen[k] = 0;
        for (k = 0; k < 64; k = k + 1) arc_seen[k] = 0;
        repeat (cycles) @(posedge clk);
        #2;
        $display("states seen (the 2026 codes 0..7): %0d %0d %0d %0d %0d %0d %0d %0d",
                 st_seen[0], st_seen[1], st_seen[2], st_seen[3], st_seen[4], st_seen[5], st_seen[6], st_seen[7]);
        begin : arcs
            integer na; na = 0;
            for (k = 0; k < 64; k = k + 1) if (arc_seen[k] > 0) na = na + 1;
            $display("distinct state arcs seen (incl. self-loops): %0d", na);
        end
        $display("resets %0d (glitches %0d, in a busy state %0d), writes %0d, drop cycles %0d, timeouts %0d, starts held off by adc_quiet %0d, valid rises right after a timeout %0d, triggers while busy %0d",
                 n_rst, n_glitch, n_rst_busy, n_wr, n_drop, n_tmo, n_stale, n_tmoq, n_trig_busy);
        $display("=== EQUIV-RAND MODE=%0d TMO=%0d seed=%0d: %0d cycles, %0d comparisons, %0d output mismatches, %0d internal mismatches, SIGNAL_FIFO_FULL entries %0d, differences after them %0d ===",
                 MODE, TMO, seed0, n_cyc, n_cmp, n_mism, n_imism, n_div, n_allowed);
        $finish;
    end
endmodule
