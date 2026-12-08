`timescale 1ns/1ps
module tb;
  reg clk=0, en=0; reg [8:0] a=0; wire [31:0] q;
  reg [31:0] exp [0:511];
  integer i, bad=0, xs=0;
  bootrom dut(.clk(clk), .en(en), .word_addr(a), .out_data(q), .DFT_sdi(1'b0), .DFT_sen(1'b0));
  always #10 clk=~clk;
  initial begin
    $readmemh("expect.hex", exp);
    en=1;
    for (i=0;i<512;i=i+1) begin
      @(negedge clk); a=i;
      @(posedge clk); #2;
      if (^q === 1'bx) begin xs=xs+1; $display("X at %0d: %h", i, q); end
      else if (q !== exp[i]) begin bad=bad+1; if (bad<10) $display("MISMATCH word %0d: rom %h image %h", i, q, exp[i]); end
    end
    $display("ROMCHECK words=512 mismatches=%0d x=%0d", bad, xs);
    $finish;
  end
endmodule
