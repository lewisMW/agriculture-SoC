// =====================================================================
// of_uart2_rx_mon.sv -- the development board's USB serial port, for a simulation
// of the chip as it sits on the board (run_uart2_rx.sh).
//
// A second top module beside the SoC Labs testbench, which is left as it is.
// It reaches the testbench's pad nets only, so it works on the RTL and on a
// netlist alike.
//   - The board: the mode strap P1[7] (GPIO 11) high, which selects FT1248 +
//     UART2, and nothing on the host link (its data line P1[2] and its "host
//     has data" line P1[0] idle high), so nothing the chip sends to the stream
//     port is taken.
//   - UART2's transmit pad, P1[5] (GPIO 6), is decoded at the boot ROM's 260
//     clocks a bit and every line is printed as it is, so the boot ROM's and
//     the program's messages appear in the log as they do with a host.
//   - On the line "of_uart2_rx_test: send" it drives four frames (55 AA 31 C3,
//     8 data bits, no parity, one stop bit) on UART2's receive pad, P1[4]
//     (GPIO 5). Until then the pad idles high.
//   - The character 0x04 ends the simulation.
// OF_UART2_RX_SCALE=<r> makes the sender's bit time r times the chip's (default
// 1.0; 0.97 and 1.03 are a sender 3 % fast and 3 % slow: the receiver's
// tolerance). The decoder of what the chip sends keeps the chip's bit time.
// =====================================================================
`timescale 1ns/1ps

module of_uart2_rx_mon;
  localparam integer CLKS_PER_BIT = 260;   // sw/bootrom/of_boot.c: OF_CLK_HZ / 38400
`ifndef OF_UART2_RX_SCALE
`define OF_UART2_RX_SCALE 1.0
`endif
  localparam real TX_SCALE = `OF_UART2_RX_SCALE;   // the sender's bit time / the chip's

  // the board: strap high, no host
  initial begin
    force nanosoc_tb.P1[7] = 1'b1;
    force nanosoc_tb.P1[2] = 1'b1;
    force nanosoc_tb.P1[0] = 1'b1;
    $display("[BOARD] mode strap (GPIO 11) high, no host on the host link");
  end

  // one bit, from the testbench's clock
  realtime bit_ns = 0;
  initial begin : measure
    realtime t0;
    @(posedge nanosoc_tb.NRST);
    @(posedge nanosoc_tb.CLK) t0 = $realtime;
    @(posedge nanosoc_tb.CLK) bit_ns = CLKS_PER_BIT * ($realtime - t0);
  end

  // UART2 RXD: the board's serial port to the chip. Drives the pad (the
  // testbench loops TXD back onto it in this mode: the force takes that off).
  reg u2_rxd = 1'b1;
  initial force nanosoc_tb.P1[4] = u2_rxd;

  task send (input [7:0] c);
    integer b;
    begin
      u2_rxd = 1'b0; #(bit_ns * TX_SCALE);
      for (b = 0; b < 8; b = b + 1) begin u2_rxd = c[b]; #(bit_ns * TX_SCALE); end
      u2_rxd = 1'b1; #(2 * bit_ns * TX_SCALE);
    end
  endtask

  // UART2 TXD: the chip to the board's serial port
  wire      u2_txd = nanosoc_tb.P1[5];
  reg [7:0] ch;
  integer   i, n_frame_err = 0;
  string    line = "";
  event     send_now;
  always begin
    @(negedge u2_txd);
    if (bit_ns > 0) begin
      #(bit_ns / 2.0);
      if (u2_txd === 1'b0) begin
        for (i = 0; i < 8; i = i + 1) begin #(bit_ns); ch[i] = u2_txd; end
        #(bit_ns);
        if (u2_txd !== 1'b1) begin
          n_frame_err = n_frame_err + 1;
          $display("[BOARD] ERROR: framing error on UART2 TXD at %0t (data %02h)", $time, ch);
          wait (u2_txd === 1'b1);
        end else if (ch == 8'h04) begin
          $display("[BOARD] end-of-test character on UART2 at %0t", $time);
          $finish;
        end else if (ch == 8'h0A) begin
          $display("%s", line);
          if (line == "of_uart2_rx_test: send") -> send_now;
          line = "";
        end else if (ch >= 8'h20 && ch < 8'h7F) line = {line, string'(ch)};
        else line = {line, $sformatf("<%02h>", ch)};
      end
    end
  end

  initial begin
    @(send_now);
    #(3 * bit_ns);
    $display("[BOARD] sending 55 AA 31 C3 on UART2 RXD (GPIO 5) at %0t, a bit %.1f ns (%.3f of the chip's)", $time, bit_ns * TX_SCALE, TX_SCALE);
    send(8'h55); send(8'hAA); send(8'h31); send(8'hC3);
  end
endmodule
