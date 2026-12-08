`timescale 1ns/1ps
// AW: the ROM's word-address width, as the synthesised module has it (run_romcheck.sh
// reads it from the netlist and gives it with -Ptb.AW=<n>; 9 = 512 words)
module tb;
  parameter AW = 9;
  localparam WORDS = 1 << AW;
  reg clk=0, en=0; reg [AW-1:0] a=0; wire [31:0] q;
  reg [31:0] exp [0:WORDS-1];
  integer i, bad=0, xs=0;
  bootrom dut(.clk(clk), .en(en), .word_addr(a), .out_data(q), .DFT_sdi(1'b0), .DFT_sen(1'b0));
  always #10 clk=~clk;
  initial begin
    $readmemh("expect.hex", exp);
    en=1;
    for (i=0;i<WORDS;i=i+1) begin
      @(negedge clk); a=i;
      @(posedge clk); #2;
      if (^q === 1'bx) begin xs=xs+1; $display("X at %0d: %h", i, q); end
      else if (q !== exp[i]) begin bad=bad+1; if (bad<10) $display("MISMATCH word %0d: rom %h image %h", i, q, exp[i]); end
    end
    $display("ROMCHECK words=%0d mismatches=%0d x=%0d", WORDS, bad, xs);
    $finish;
  end
endmodule
