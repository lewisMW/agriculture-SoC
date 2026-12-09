// =====================================================================
// of_timer_tap.sv -- pulses for ../sw/testcodes/of_timer_tap: once the program pulls
// port 0 bit 5 (pad 29) low, TAP_PULSES rising edges on port 0 bit 6 (pad 30), 1 us
// low and 1 us high each, then the pin is left to the testbench's pull-up again. A
// second top module beside the SoC Labs testbench (XRUN_OPTS="of_timer_tap.sv -top
// of_timer_tap"). +OF_TAP_PIN=7 pulses port 0 bit 7 (pad 31) instead.
// =====================================================================
`timescale 1ns/1ps

module of_timer_tap;
  localparam integer TAP_PULSES = 20;
  integer k, pin;
  initial begin
    pin = 6;
    if ($value$plusargs("OF_TAP_PIN=%d", pin)) ;
    wait (nanosoc_tb.NRST === 1'b1);
    #20000;
    wait (nanosoc_tb.P0[5] === 1'b0);
    $display("[TAP] the program is ready at %0t: %0d pulses on port 0 bit %0d (pad %0d)", $time, TAP_PULSES, pin, 24 + pin);
    for (k = 0; k < TAP_PULSES; k = k + 1) begin
      if (pin == 7) force nanosoc_tb.P0[7] = 1'b0; else force nanosoc_tb.P0[6] = 1'b0;
      #1000;
      if (pin == 7) force nanosoc_tb.P0[7] = 1'b1; else force nanosoc_tb.P0[6] = 1'b1;
      #1000;
    end
    if (pin == 7) release nanosoc_tb.P0[7]; else release nanosoc_tb.P0[6];
    $display("[TAP] pulses done at %0t", $time);
  end
endmodule
