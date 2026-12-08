`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// sar_macro_model_tb.v -- unit bench of the behavioural model of the ADC hard
// macros (ADC/sim/sar_macro_model.v): all four cells (sar_macro, sar_macro_hv
// and their mirrored sar_macro_r, sar_macro_hv_r) side by side on the same
// inputs. An event-driven simulator is needed (X on the clock): Icarus or
// Xcelium. Without USE_POWER_PINS:
//   K1  latch_out starts unknown (the latch has no reset) and takes the
//       decision TDEC + TLATCH (2.8 ns) after the rising edge of clk, not
//       before; 1 when the vp side wins
//   K2  latch_out holds while clk is low, and through a later reset phase
//   K3  the other decision: 0 when the vn side wins
//   K4  trim sense of the core: raising trima LOWERS the threshold on vp - vn
//       (favours vp), raising trimb raises it -- the opposite of sar_afe's
//   K5  a clk pulse shorter than TDEC gives no decision (latch_out keeps its
//       value), also when clk rises again within TDEC
//   K6  X on clk makes latch_out X; the next clean decision restores it
//   K7  with the switches open the comparator sees the held top plates: the
//       sampled input plus the CDAC code steps (vtop = vin + VREF*(cs - c)/256)
//   K8  the four cells always agree
//   K4 runs on the linear law (set by the bench); the model's default is the
//   core's law:
//   K9  the default is the core's trim law (trim_law 1, 2.1 mV a unit):
//       ceil(code/2) units a side, so trima 17 and 18 give the same threshold
//       and 19 one unit more
// With +define+USE_POWER_PINS (a second build):
//   P1  supplies good: decisions as K1
//   P2  vref low at a rising edge: latch_out X (+sar_macro_supply_nofatal)
// Ends with "=== SAR_MACRO_MODEL: <p> PASSED, <f> FAILED ===".
// -----------------------------------------------------------------------------
module sar_macro_model_tb;
    reg        clk = 1'b0, sample = 1'b1;
    reg  [7:0] ctlp = 8'h80, ctln = 8'h7f;
    reg  [4:0] trima = 5'd16, trimb = 5'd16;
    wire [3:0] lo;
    integer    np = 0, nf = 0, n_disagree = 0;
`ifdef USE_POWER_PINS
    reg        vdda_r = 1'b1, vref_r = 1'b1, vssa_r = 1'b0;
    wire       vdda = vdda_r, vref = vref_r, vssa = vssa_r;
`define SUP .vdda(vdda), .vref(vref), .vssa(vssa),
`else
`define SUP
`endif

    // dc input vp - vn = +0.1 V until a test changes it (written into each cell)
    sar_macro      #(.MODE(2), .VDC(0.1)) u0 (`SUP .vp(1'b0), .vn(1'b0), .sample(sample), .clk(clk),
        .ctlp(ctlp), .ctln(ctln), .trima(trima), .trimb(trimb), .latch_out(lo[0]));
    sar_macro_hv   u1 (`SUP .vp(1'b0), .vn(1'b0), .sample(sample), .clk(clk),
        .ctlp(ctlp), .ctln(ctln), .trima(trima), .trimb(trimb), .latch_out(lo[1]));
    sar_macro_r    u2 (`SUP .vp(1'b0), .vn(1'b0), .sample(sample), .clk(clk),
        .ctlp(ctlp), .ctln(ctln), .trima(trima), .trimb(trimb), .latch_out(lo[2]));
    sar_macro_hv_r u3 (`SUP .vp(1'b0), .vn(1'b0), .sample(sample), .clk(clk),
        .ctlp(ctlp), .ctln(ctln), .trima(trima), .trimb(trimb), .latch_out(lo[3]));

    // the wrappers' inner models take the default parameters: set all four alike
    task set_in(input real vd);
        begin
            u0.mode = 2;        u0.vdc = vd;
            u1.u_core.mode = 2; u1.u_core.vdc = vd;
            u2.u_core.mode = 2; u2.u_core.vdc = vd;
            u3.u_core.mode = 2; u3.u_core.vdc = vd;
        end
    endtask

    task set_law(input integer l);
        begin
            u0.trim_law = l; u1.u_core.trim_law = l; u2.u_core.trim_law = l; u3.u_core.trim_law = l;
        end
    endtask

    // K8, all the time: the four cells give the same output
    always @(lo) #0.01 if (lo !== {4{lo[0]}}) n_disagree = n_disagree + 1;

    task check(input ok, input [8*80-1:0] what);
        begin
            if (ok) np = np + 1;
            else begin
                nf = nf + 1;
                $display("FAIL [%0t] %0s (latch_out=%b)", $time, what, lo);
            end
        end
    endtask

    initial begin
        set_in(0.1);
        #10;
`ifdef USE_POWER_PINS
        // P1: supplies good, a decision as K1
        clk = 1'b1; #3; check(lo === 4'b1111, "P1 supplies good: vp side wins -> 1");
        clk = 1'b0; #10;
        // P2: no reference at a rising edge: X, and the model says so
        vref_r = 1'b0; #1;
        check(lo === 4'bxxxx, "P2 vref low: latch_out X");
        clk = 1'b1; #3; clk = 1'b0; #5;
        check(lo === 4'bxxxx, "P2 vref low, clocked: latch_out still X");
        vref_r = 1'b1; #1;
        clk = 1'b1; #3; clk = 1'b0; #5;
        check(lo === 4'b1111, "P2 vref back: decisions again");
`else
        // K1: a decision, vp side wins (sample high: the inputs themselves)
        check(lo === 4'bxxxx, "K1 latch_out unknown before any decision (no reset)");
        clk = 1'b1; #2.7;
        check(lo === 4'bxxxx, "K1 no change before TDEC + TLATCH");
        #0.2;
        check(lo === 4'b1111, "K1 latch_out 1 at TDEC + TLATCH (vp side wins)");
        // K2: held while clk is low
        #5; clk = 1'b0; #20;
        check(lo === 4'b1111, "K2 latch_out held while clk is low");
        // K3: the vn side wins
        set_in(-0.1);
        clk = 1'b1; #3;
        check(lo === 4'b0000, "K3 latch_out 0 when the vn side wins");
        clk = 1'b0; #10;
        // K4: trim sense, on the linear law (5 mV a code, set here: the
        // model's default is the core's law, K9). vp - vn = +20 mV
        set_law(0);
        set_in(0.020);
        trima = 5'd16; trimb = 5'd31; #1;     // +15 codes on trimb: threshold +75 mV
        clk = 1'b1; #3; clk = 1'b0; #10;
        check(lo === 4'b0000, "K4 raising trimb raises the threshold: +20 mV loses");
        trima = 5'd31; trimb = 5'd16; #1;     // +15 codes on trima: threshold -75 mV
        set_in(-0.020);
        clk = 1'b1; #3; clk = 1'b0; #10;
        check(lo === 4'b1111, "K4 raising trima lowers the threshold: -20 mV wins");
        trima = 5'd16; trimb = 5'd16; #1;
        clk = 1'b1; #3; clk = 1'b0; #10;
        check(lo === 4'b0000, "K4 balanced trims: -20 mV loses");
        set_law(1);
        // K5: a pulse shorter than TDEC gives no decision
        set_in(0.1);
        clk = 1'b1; #1.0; clk = 1'b0; #10;
        check(lo === 4'b0000, "K5 1-ns pulse: no decision, latch_out kept");
        clk = 1'b1; #1.0; clk = 1'b0; #0.5; clk = 1'b1; #2.0;   // rises again within TDEC of the first edge
        check(lo === 4'b0000, "K5 a second rising edge: no decision from the first one");
        #1.0;                                                    // TDEC + TLATCH after the second edge
        check(lo === 4'b1111, "K5 the second edge decides on its own time");
        clk = 1'b0; #10;
        // K6: X on clk
        set_in(-0.1);
        clk = 1'bx; #1;
        check(lo === 4'bxxxx, "K6 X on clk: latch_out X");
        clk = 1'b0; #10;
        check(lo === 4'bxxxx, "K6 latch_out stays X until a decision");
        clk = 1'b1; #3; clk = 1'b0; #10;
        check(lo === 4'b0000, "K6 the next decision restores latch_out");
        // K7: switches open, held top plates and CDAC steps
        set_in(0.010);                         // +10 mV sampled with ctlp = 0x80, ctln = 0x7f
        ctlp = 8'h80; ctln = 8'h7f; #1;
        sample = 1'b0; #1;                     // hold
        set_in(-0.5);                          // the live input no longer matters
        clk = 1'b1; #3; clk = 1'b0; #10;
        check(lo === 4'b1111, "K7 held +10 mV, code unchanged: vp side wins");
        ctlp = 8'h81; ctln = 8'h7e; #1;        // +1 code on p, -1 on n: vtop_p - vtop_n -= 2*VREF/256 = -14 mV
        clk = 1'b1; #3; clk = 1'b0; #10;
        check(lo === 4'b0000, "K7 one code step each side (-14.1 mV): vn side wins");
        sample = 1'b1; #1;
        // K9: the core's trim law, the default, vp - vn = -4 mV with trimb 16 (8 units)
        check(u0.trim_law == 1 && u0.vtrim_unit > 2.09e-3 && u0.vtrim_unit < 2.11e-3,
              "K9 the model's default is the core's trim law at 2.1 mV a unit");
        set_law(1);
        set_in(-0.004);
        trima = 5'd16; trimb = 5'd16; #1;
        clk = 1'b1; #3; clk = 1'b0; #10;
        check(lo === 4'b0000, "K9 core law, trima 16 (8 units): -4 mV loses");
        trima = 5'd17; #1;
        clk = 1'b1; #3; clk = 1'b0; #10;
        check(lo === 4'b0000, "K9 core law, trima 17 (9 units, +2.1 mV): -4 mV still loses");
        trima = 5'd18; #1;
        clk = 1'b1; #3; clk = 1'b0; #10;
        check(lo === 4'b0000, "K9 core law, trima 18 (9 units): the same threshold as 17");
        trima = 5'd19; #1;
        clk = 1'b1; #3; clk = 1'b0; #10;
        check(lo === 4'b1111, "K9 core law, trima 19 (10 units, +4.2 mV): -4 mV wins");
        trima = 5'd16; #1;
`endif
        check(n_disagree == 0, "K8 the four cells always agree");
        $display("=== SAR_MACRO_MODEL: %0d PASSED, %0d FAILED ===", np, nf);
        $finish;
    end
endmodule
