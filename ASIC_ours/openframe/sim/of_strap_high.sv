// =====================================================================
// of_strap_high.sv -- the mode strap P1[7] (GPIO 11, or 33) high with the SoC Labs
// testbench as it is: FT1248 mode, the testbench's FT1248 host connected
// (run_pad_pullups.sh). A second top module beside the testbench. The
// testbench pulls the strap low; the board's strap setting is high.
// =====================================================================
`timescale 1ns/1ps

module of_strap_high;
  initial begin
    force nanosoc_tb.P1[7] = 1'b1;
    $display("[STRAP] mode strap (GPIO 11; GPIO 33 with the second sensing peripheral) high: FT1248, the testbench's host connected");
  end
endmodule
