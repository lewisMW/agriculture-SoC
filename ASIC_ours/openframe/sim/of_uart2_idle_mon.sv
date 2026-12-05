// =====================================================================
// of_uart2_idle_mon.sv -- UART2's receive input while the mode strap P1[7] is
// low (HOSTIO4, the mode the SoC Labs testbench runs in and the SoC Labs chip
// was proven in). The pad that is UART2 RXD with the strap high is a host-link
// data line in this mode, and the receiver must have exactly what it had
// before it was given the pad: port 1's own output bit 4 where a program
// drives it, otherwise 1. So it idles at 1 from reset onwards, whatever the
// pad, the host link or UART2's own transmitter do.
// (run_uart2_rx.sh; RTL only: it reaches into the design by name.)
//
// A second top module beside the SoC Labs testbench, which is left as it is.
// Checks at every change that the receiver's input equals that old source
// while the strap is low (and is never unknown once the power-on reset is
// over), and counts how often it left 1.
// OF_U2_SC names nanosoc_ss_systemctrl; the default is its place in the
// OpenFrame wrapper.
// =====================================================================
`timescale 1ns/1ps

module of_uart2_idle_mon;
`ifndef OF_U2_SC
`define OF_U2_SC nanosoc_tb.u_nanosoc_chip_pads.u_openframe.u_nanosoc_chip.u_system.u_ss_systemctrl
`endif

  wire rxd   = `OF_U2_SC.uart2_rxd;
  wire strap = `OF_U2_SC.P1_IN[7];
  wire old   = `OF_U2_SC.P1_OUTEN[4] ? `OF_U2_SC.P1_OUT[4] : 1'b1;

  integer n_bad = 0, n_low = 0, n_tx = 0;
  reg     running = 1'b0;       // the power-on reset is over

  // checked at every change, and 1 ns into the run for a level that is wrong
  // from the start: equal to the old source while the strap is low, and never
  // unknown once the power-on reset is over (before that the strap itself
  // may be unknown for a moment, in the SoC Labs pad models)
  function void check;
    if ((strap === 1'b0 && rxd !== old) || (running && rxd !== 1'b0 && rxd !== 1'b1)) begin
      n_bad = n_bad + 1;
      if (n_bad <= 3) $display("[U2] ERROR: strap %b, UART2's receive input is %b at %0t, port 1's output bit 4 gives %b", strap, rxd, $time, old);
    end
  endfunction
  always @(rxd or strap or old) if ($time > 0) #0 check();
  initial #1 check();
  always @(rxd) if ($time > 0 && strap === 1'b0 && rxd !== 1'b1) n_low = n_low + 1;
  always @(negedge `OF_U2_SC.uart2_txd) n_tx = n_tx + 1;

  function void report (input string when_);
    $display("[U2] %0s (%0t): strap %b, UART2 receive input %b; differed from the old source %0d times; left 1 %0d times; %0d falling edges on UART2 TXD",
             when_, $time, strap, rxd, n_bad, n_low, n_tx);
  endfunction
  initial begin
    @(posedge `OF_U2_SC.SYS_PORESETn);
    running = 1'b1;
    #1 report("reset released");
  end
  final report("end of run");
endmodule
