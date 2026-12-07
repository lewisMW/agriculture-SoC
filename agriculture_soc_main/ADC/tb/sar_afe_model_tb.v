`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// sar_afe_model_tb.v -- unit bench of the macro's behavioural model
// (ADC/sim/sar_afe_model.v), its comparator outputs only. An event-driven
// simulator is needed (X on the clock): Icarus or Xcelium.
//
// The comparator: on a rising edge of clk ONE output falls TDEC (1.0 ns) later,
// outn when the vinp side wins; TRST (0.3 ns) after clk falls both are high.
//   M1  a normal pulse (5 ns): the right output falls at TDEC, both high after
//       the fall, never both low
//   M2  the other decision (vinp side loses): outp falls
//   M3  a pulse shorter than TDEC (0.5 ns): no decision, both outputs high
//       after it and stay high (the macro cannot decide in a pulse that short;
//       a model that lets the pending decision land after the reset leaves an
//       output low with clk low)
//   M4  a pulse that ends just after TDEC (1.2 ns): decides as M1
//   M5  X on clk (0 -> X -> 1 -> 0, the decision input changing in between):
//       the outputs are never both low, and both are high after clk is low
//       again (two rising edges without a reset in between used to leave both
//       low, and a NAND latch released from both-low oscillates at zero delay)
//   M6  a normal pulse after M5 decides as M1
//   M7  a 0.1-ns low glitch inside a high phase: reset, then a new decision,
//       never both low
// Ends with "=== SAR_AFE_MODEL: <p> PASSED, <f> FAILED ===".
// -----------------------------------------------------------------------------
module sar_afe_model_tb;
    reg        clk = 1'b0, sample = 1'b1;
    reg  [7:0] ctlp = 8'h80, ctln = 8'h7f;
    reg  [4:0] trima = 5'd16, trimb = 5'd15;
    wire       outp, outn;
    integer    np = 0, nf = 0, both_low = 0;

    // dc input: vinp - vinn = +0.5 V (the vinp side wins) until a test changes it
    sar_afe #(.MODE(2), .VDC(0.5)) u_afe (
        .vinp(1'b0), .vinn(1'b0), .sample(sample), .clk(clk),
        .ctlp(ctlp), .ctln(ctln), .trima(trima), .trimb(trimb),
        .outp(outp), .outn(outn));

    always @(outp or outn) if (outp === 1'b0 && outn === 1'b0) both_low = both_low + 1;

    task check(input ok, input [8*72-1:0] what);
        begin
            if (ok) np = np + 1;
            else begin
                nf = nf + 1;
                $display("FAIL [%0t] %0s (outp=%b outn=%b)", $time, what, outp, outn);
            end
        end
    endtask

    task pulse(input real high_ns);      // a clean pulse, then 10 ns low
        begin
            clk = 1'b1; #(high_ns); clk = 1'b0; #10;
        end
    endtask

    integer b0;
    initial begin
        #10;
        check(outp === 1'b1 && outn === 1'b1, "M0 both outputs high with clk low");

        // M1: a normal pulse, the vinp side wins: outn falls at TDEC
        b0 = both_low;
        clk = 1'b1; #0.9;
        check(outp === 1'b1 && outn === 1'b1, "M1 no output has fallen before TDEC");
        #0.2;
        check(outp === 1'b1 && outn === 1'b0, "M1 outn fell at TDEC (vinp side wins)");
        #3.9; clk = 1'b0; #0.2;
        check(outp === 1'b1 && outn === 1'b0, "M1 outn still low before TRST");
        #0.2;
        check(outp === 1'b1 && outn === 1'b1, "M1 both high TRST after the fall");
        #10;
        check(both_low == b0, "M1 never both low");

        // M2: the vinp side loses: outp falls
        u_afe.vdc = -0.5;
        clk = 1'b1; #1.1;
        check(outp === 1'b0 && outn === 1'b1, "M2 outp fell at TDEC (vinp side loses)");
        #3.9; clk = 1'b0; #0.4;
        check(outp === 1'b1 && outn === 1'b1, "M2 both high after the fall");
        #10;
        u_afe.vdc = 0.5;

        // M3: a pulse shorter than the decision time
        b0 = both_low;
        clk = 1'b1; #0.5; clk = 1'b0; #0.2;
        check(outp === 1'b1 && outn === 1'b1, "M3 0.5-ns pulse: both high just after it");
        #0.5;
        check(outp === 1'b1 && outn === 1'b1, "M3 0.5-ns pulse: no decision after the reset (1.2 ns)");
        #10;
        check(outp === 1'b1 && outn === 1'b1, "M3 0.5-ns pulse: both still high 10 ns later");
        check(both_low == b0, "M3 never both low");

        // M4: a pulse just longer than the decision time
        clk = 1'b1; #1.1;
        check(outp === 1'b1 && outn === 1'b0, "M4 1.2-ns pulse: outn fell at TDEC");
        #0.1; clk = 1'b0; #0.4;
        check(outp === 1'b1 && outn === 1'b1, "M4 1.2-ns pulse: both high after the fall");
        #10;

        // M5: X on clk, the decision input changing in between
        b0 = both_low;
        clk = 1'bx; #3;
        u_afe.vdc = -0.5;
        clk = 1'b1; #3;
        clk = 1'b0; #0.4;
        check(outp === 1'b1 && outn === 1'b1, "M5 X on clk: both high once clk is low again");
        #10;
        check(outp === 1'b1 && outn === 1'b1, "M5 X on clk: both still high 10 ns later");
        check(both_low == b0, "M5 X on clk: never both low");
        u_afe.vdc = 0.5;

        // M6: decisions as before after M5
        clk = 1'b1; #1.1;
        check(outp === 1'b1 && outn === 1'b0, "M6 after X: outn fell at TDEC");
        #3.9; clk = 1'b0; #0.4;
        check(outp === 1'b1 && outn === 1'b1, "M6 after X: both high after the fall");
        #10;

        // M7: a 0.1-ns low glitch in the middle of a high phase
        b0 = both_low;
        clk = 1'b1; #2; clk = 1'b0; #0.1; clk = 1'b1; #0.6;
        check(outp === 1'b1 && outn === 1'b1, "M7 glitch: reset 0.3 ns after the low glitch");
        #0.6;
        check(outp === 1'b1 && outn === 1'b0, "M7 glitch: new decision TDEC after the glitch");
        #3; clk = 1'b0; #0.4;
        check(outp === 1'b1 && outn === 1'b1, "M7 glitch: both high after the fall");
        check(both_low == b0, "M7 never both low");

        $display("=== SAR_AFE_MODEL: %0d PASSED, %0d FAILED ===", np, nf);
        $finish;
    end
endmodule
