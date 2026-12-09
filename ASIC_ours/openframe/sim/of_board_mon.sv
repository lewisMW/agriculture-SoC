// =====================================================================
// of_board_mon.sv -- the development board, for run_board_sim.sh: a second top
// module beside the SoC Labs testbench (xrun -top of_board_mon -top nanosoc_tb).
//
// The SoC Labs testbench is a host. It ties the mode strap low (HOSTIO4), takes
// every character the chip sends to the stream port, pulls every other port
// pin up, and loops UART2's output back to its input. All the other
// simulations here run that way. The board is different: the strap is high
// (FT1248 + UART2), there is no host on the header pins, and what a program
// prints is seen only if it comes out of UART2, the board's USB serial port.
//
// This module puts the testbench's pads in the board's situation and listens
// where the board listens. The testbench and the frame model are not changed:
//   - each port pad (P0[15:0], P1[15:0] but the flash's data and clock pins)
//     is forced to what it would be on the board: the chip's output while the
//     chip drives it, else what the board puts there, else the pad's own pull,
//     else FLOAT, what a pin with nothing on it reads (0 or 1: a program has
//     to work with either);
//   - a 38,400 baud receiver on UART2's transmit pad (GPIO 6) writes what it
//     gets to logs/board_uart2.log and, a line at a time, to the run log;
//   - the host link's pads are watched: transfers begun and transfers finished;
//   - the run ends when the program has printed OF_BOARD_LINES lines after the
//     boot ROM's last one, or has been silent for OF_BOARD_SILENT_MS.
// run_board_sim.sh makes the verdict from the "[BOARD]" lines.
//
// Defines: OF_BOARD_LINES=<n>      program lines that end the run (default 5);
//          OF_BOARD_SILENT_MS=<n>  silence that ends it, in ms of the board's
//                                  time, counted once the program has started
//                                  (default 30);
//          OF_BOARD_FLOAT=<0|1>    what a floating pin reads (default 1), on
//                                  every header pin. 0 is also what a pull-down
//                                  on GPIO 8 would give;
//          OF_BOARD_ROMLESS        the program was started without the boot ROM
//                                  (of_dead_mem.sv +OF_ROMLESS): every line on
//                                  UART2 is the program's.
//          OF_BOARD_END_ON_STOP    the run also ends when the boot ROM prints a
//                                  line that ends in ", stopped" (the runs
//                                  that expect a dead memory's failure);
//          OF_BOARD_SETTLE_NS=<n>  how long the chip may drive a pin the board
//                                  drives after a change, once the frame's
//                                  power-on reset has ended (default 1 at RTL,
//                                  10 on a gate netlist: see below).
// Not with OF_FLASH_PROG (the frame model's own USB chip then drives GPIO 1-4).
// With OF_RTL_SIM it also counts the program's writes to UART2 and to the
// stream port (wires at the top of the SoC Labs system level), to say why a
// program is silent.
// =====================================================================
`timescale 1ns/1ps

module of_board_mon;
`define BRD_TB   nanosoc_tb
`define BRD_PADS nanosoc_tb.u_nanosoc_chip_pads
`ifndef OF_BOARD_LINES
`define OF_BOARD_LINES 5
`endif
`ifndef OF_BOARD_SILENT_MS
`define OF_BOARD_SILENT_MS 30
`endif
`ifndef OF_BOARD_FLOAT
`define OF_BOARD_FLOAT 1
`endif
// How long a pin the board drives may be driven by the chip after a change: the
// settling of one change of a pad's output enable, drive mode and value. At RTL
// the three move in one time step: 1 ns. On a gate netlist they reach the pad
// through different numbers of cells: 10 ns, ten cell delays at unit delay
// (a pad's three are one or two cells from their common source; on the
// netlists with the second peripheral GPIO 5's change in the same nanosecond),
// and well under the shortest clock period the chip is timed for (30 ns; the
// board runs use 100 ns), so that a drive held by a register for one clock
// cycle is caught.
`ifndef OF_BOARD_SETTLE_NS
`ifdef OF_RTL_SIM
`define OF_BOARD_SETTLE_NS 1
`else
`define OF_BOARD_SETTLE_NS 10
`endif
`endif

  // ------------------------------------------------------------ the board
  // ChipFoundry's development board as the chip's pads see it. This is the one
  // place that says so: change it here.
  //   GPIO 38       the oscillator, 10 MHz
  //   GPIO 6        to the USB chip's serial input, through a buffer: UART2's
  //                 TXD. The port is opened at 38,400 baud
  //   GPIO 5        from the USB chip's serial output, through a buffer: high
  //                 while nothing is typed (UART2's RXD)
  //   GPIO 1-4      the USB chip's own lines: the chip must leave them inputs
  //                 unless FLASH_PROG (GPIO 14; GPIO 35 on a chip with the second
  //                 sensing peripheral) is high. In UART mode the USB
  //                 chip drives GPIO 4 (its TXD, idle high) and GPIO 1 (its
  //                 RTS#, deasserted: high); GPIO 2 carries U2's copy of UART2's
  //                 TXD (GPIO 6) to the USB chip; GPIO 3 is the USB chip's CTS#
  //                 input: nothing drives it
  //   GPIO 39       the flash's select: R7, 10 kohm to 3.3 V
  //   GPIO 36, 37, 40-42  the flash's other pins (the flash model)
  //   GPIO 43       the LED, through its resistor to ground: nothing holds it
  //   GPIO 0, 7-35  header pins and nothing else: NO pull-up and no pull-down
  //                 on the board. A pin the chip does not drive is at the level
  //                 of the pad's own pull where the pad map gives it one (up:
  //                 0, 3, 11, 39; down: 14, 18, 19, 20) and floats where it has
  //                 none. That includes GPIO 8, the host link's data line. (On a
  //                 chip with the second sensing peripheral 14 is its reference and
  //                 FLASH_PROG, with the pull-down, is 35: P0[11] reaches no pad)
  // Modelled here: every port pin but the flash's data and clock, P0[15:0] and
  // P1[15:0]. (SWDIO, SWDCK, TEST and SE stay as the testbench has them.)
  localparam real  BOARD_CLK_NS = 100.0;
  localparam real  BOARD_BAUD   = 38400.0;
  localparam [0:0] FLOAT        = `OF_BOARD_FLOAT;      // what a floating pin reads

  // P1[7:0] and what the board has on each: NONE, or HIGH (driven high)
  localparam integer NONE = 0, HIGH = 1, COPY6 = 2, PULLUP = 3, FLASH = 4, PULLDOWN = 5;
  //                                    P1[0] P1[1] P1[2] P1[3] P1[4] P1[5] P1[6] P1[7]
`ifdef OF_HARDEN_ADC2ND
  // (the second sensing peripheral: data 3 and the mode strap on GPIO 32 and 33; P0[8] and
  // P0[9] below then reach no pad, and what is forced on them from those pads goes nowhere)
  localparam integer P1_GPIO  [0:7] = '{0,    7,    8,    9,    5,    6,    32,   33  };
`else
  localparam integer P1_GPIO  [0:7] = '{0,    7,    8,    9,    5,    6,    10,   11  };
`endif
  localparam integer P1_BOARD [0:7] = '{NONE, NONE, NONE, NONE, HIGH, NONE, NONE, NONE};
  // the other port pins: P0[15:0] then P1[15:8]. HIGH: driven high by the
  // board; COPY6: U2's copy of GPIO 6; PULLUP: R7; FLASH: the flash model's
  //                                     P0[0] .. P0[11]                                   P0[12] P0[13] P0[14] P0[15]
  localparam integer PX_GPIO  [0:23] = '{24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 1,     2,     3,     4,
  //                                     P1[8]   P1[9]  P1[10] P1[11] P1[12] P1[13] P1[14] P1[15]
                                         39,     40,    41,    42,    23,    36,    37,    43};
`ifdef OF_AMS_CHIP
  // the mixed-signal runs (run_ams_chip.sh): P0[0] and P0[1] drive the zero switches of pairs 0 and 1
  // (BOARD.md A7), with a pull-down on the board that keeps each switch open while its pin is not driven
  localparam integer PX_BOARD [0:23] = '{PULLDOWN, PULLDOWN, NONE, NONE, NONE, NONE, NONE, NONE, NONE, NONE, NONE, NONE,
                                         HIGH,   COPY6,  NONE,  HIGH,
                                         PULLUP, FLASH,  FLASH, FLASH,  NONE,  FLASH,  FLASH,  NONE};
`else
  localparam integer PX_BOARD [0:23] = '{NONE, NONE, NONE, NONE, NONE, NONE, NONE, NONE, NONE, NONE, NONE, NONE,
                                         HIGH,   COPY6,  NONE,  HIGH,
                                         PULLUP, FLASH,  FLASH, FLASH,  NONE,  FLASH,  FLASH,  NONE};
`endif

  // ------------------------------------------- the pads in that situation
  // what each frame pad does, as openframe_gpio_pad_model has it
  wire [43:0] oeb = `BRD_PADS.gpio_oeb, out = `BRD_PADS.gpio_out;
  wire [43:0] dm2 = `BRD_PADS.gpio_dm2, dm1 = `BRD_PADS.gpio_dm1, dm0 = `BRD_PADS.gpio_dm0;
  wire [43:0] pad_drv, pad_pull;
  // A pin the board drives must not be driven by the chip (g_drv below). It is
  // judged once the frame's power-on reset has ended: until then the frame's
  // pads drive nothing, whatever the wrapper asks for (their ENABLE_H is the
  // frame model's porb), and a gate netlist's flops are unknown until the reset
  // has reached them. (On a chip with the second sensing peripheral GPIO 5's
  // output enable is a constant 0, there from time 0, and its drive mode is
  // unknown until port 1's output enable is reset: 4 ns at unit delay, which
  // this expression takes for a drive.) With OF_VCCD_LATE_NS the frame model's
  // checks wait for the reset press (of_chk): so does this one.
  wire por_done = (`BRD_PADS.porb === 1'b1) && (`BRD_PADS.of_chk === 1'b1);
  genvar g;
  generate
    for (g = 0; g < 44; g = g + 1) begin : g_pad
      wire [2:0] dm = {dm2[g], dm1[g], dm0[g]};
      assign pad_pull[g] = (oeb[g] === 1'b0) && (dm === 3'b111);
      assign pad_drv[g]  = (oeb[g] === 1'b0) && (dm !== 3'b000) && (dm !== 3'b001) && (dm !== 3'b111);
    end
    for (g = 0; g < 8; g = g + 1) begin : g_p1
      localparam integer N = P1_GPIO[g];
      wire level = pad_drv[N]            ? out[N]    // the chip drives the pin
                 : (P1_BOARD[g] == HIGH) ? 1'b1      // the board does
                 : pad_pull[N]           ? out[N]    // the pad's own pull-up or pull-down
                 :                         FLOAT;    // nothing does
      initial force `BRD_TB.P1[g] = level;
      if (P1_BOARD[g] == HIGH) begin : g_drv
        // Judged from the end of the frame's power-on reset (por_done, above)
        // and OF_BOARD_SETTLE_NS after each rising edge: a pad with the pull-up
        // arrangement (OF_GPIO_PU in the wrapper) gets its output enable, its
        // drive mode and its output value from the same signal, so when that
        // signal changes the three move together and this expression can pass
        // through "enabled, strong mode" while they settle. A pad still driven
        // after the settling time is driven.
        realtime t_on;
        always @(posedge pad_drv[N] or posedge por_done)
          if (por_done && pad_drv[N] === 1'b1) begin
            t_on = $realtime;
            #(`OF_BOARD_SETTLE_NS);
            if (pad_drv[N] === 1'b1)
              $display("[BOARD] ERROR: the chip drives GPIO %0d, which the board drives, at %0t (since %0t)", N, $time, t_on);
          end
      end
    end
    for (g = 0; g < 24; g = g + 1) begin : g_px
      localparam integer N = PX_GPIO[g];
      if (PX_BOARD[g] != FLASH) begin : g_f
        wire level = pad_drv[N]               ? out[N]                // the chip drives the pin
                   : (PX_BOARD[g] == HIGH)    ? 1'b1                  // the board does
                   : (PX_BOARD[g] == COPY6)   ? `BRD_TB.P1[5]         // U2: GPIO 6 as the board has it
                   : (PX_BOARD[g] == PULLUP)  ? 1'b1                  // R7
                   : (PX_BOARD[g] == PULLDOWN) ? 1'b0                 // a pull-down (OF_AMS_CHIP: the zero switches)
                   : pad_pull[N]              ? out[N]                // the pad's own pull
                   :                            FLOAT;                // nothing does
        if (g < 16) begin : g_p0
          initial force `BRD_TB.P0[g] = level;
        end else begin : g_p1h
          initial force `BRD_TB.P1[g - 8] = level;
        end
      end
    end
  endgenerate
`ifdef OF_HARDEN_ADC2ND
  localparam integer FLASH_PROG_GPIO = 35;
`else
  localparam integer FLASH_PROG_GPIO = 14;
`endif
  always @(pad_drv[4:1])
    if (`BRD_TB.NRST === 1'b1 && `BRD_PADS.gpio_in[FLASH_PROG_GPIO] !== 1'b1 && pad_drv[4:1] !== 4'b0)
      $display("[BOARD] ERROR: the chip drives the USB chip's lines (GPIO 4-1: %b) at %0t", pad_drv[4:1], $time);

  // the testbench's clock against the board's: a simulation at another period
  // is the board with time scaled, and the receiver's bit time scales with it
  realtime t_ck, clk_ns;
  real     bit_ns, scale;
  initial begin
    repeat (4) @(posedge `BRD_TB.CLK);          // the testbench's first periods are irregular
    t_ck = $realtime;
    @(posedge `BRD_TB.CLK) clk_ns = $realtime - t_ck;
    scale  = clk_ns / BOARD_CLK_NS;
    bit_ns = (1.0e9 / BOARD_BAUD) * scale;
    $display("[BOARD] board mode: strap (GPIO %0d) by the pad's own pull-up, no host, floating pins read %b; UART2 receiver %0.0f baud", P1_GPIO[7], FLOAT, BOARD_BAUD);
    $display("[BOARD] the USB chip in UART mode: GPIO 4 (TXD) and GPIO 1 (RTS#) high, GPIO 5 its TXD through U3, GPIO 2 U2's copy of GPIO 6; R7 on GPIO 39");
    if (scale == 1.0) $display("[BOARD] clock %0.0f ns, the board's 10 MHz", clk_ns);
    else              $display("[BOARD] clock %0.0f ns: the board's is %0.0f ns, so time is scaled, the receiver's bit time with it", clk_ns, BOARD_CLK_NS);
    @(posedge `BRD_TB.NRST);
`ifdef OF_HARDEN_ADC2ND
    // the second sensing peripheral: pad 11 is an analog input (its input buffer is off)
    // and the mode strap is pad 33, with the pad's pull-up
    #(2 * clk_ns) $display("[BOARD] the mode strap (GPIO 33) reads %b (1: FT1248 + UART2); pad 11 is an analog input and reads %b", `BRD_PADS.gpio_in[33], `BRD_PADS.gpio_in[11]);
    if (`BRD_PADS.gpio_in[33] !== 1'b1) $display("[BOARD] ERROR: the mode strap is not high");
`else
    #(2 * clk_ns) $display("[BOARD] the mode strap reads %b (1: FT1248 + UART2)", `BRD_PADS.gpio_in[11]);
    if (`BRD_PADS.gpio_in[11] !== 1'b1) $display("[BOARD] ERROR: the mode strap is not high");
`endif
  end

  // ------------------------------------------------- the USB serial port
  wire      txd = `BRD_TB.P1[5];        // GPIO 6
  integer   fd, i;
  integer   n_chars = 0, n_frame = 0, prog_chars = 0, prog_lines = 0;
`ifdef OF_BOARD_ROMLESS
  reg       rom_done = 1'b1;            // no boot ROM: the program from the start
`else
  reg       rom_done = 1'b0;            // the boot ROM has handed over to the program
`endif
`ifdef OF_BOARD_END_ON_STOP
  reg       rom_stopped = 1'b0;         // the boot ROM has said that it stopped
`endif
  reg [7:0] ch;
  string    line = "";
  realtime  t_last = 0, t_flash = 0;

  task take (input [7:0] c);
    begin
      n_chars = n_chars + 1;
      t_last  = $realtime;
      if (rom_done) prog_chars = prog_chars + 1;
      $fwrite(fd, "%c", c);
      if (c == 8'h0A) begin
        $fflush(fd);
        if (rom_done) begin
          $display("[BOARD] UART2 prog: %s", line);
          prog_lines = prog_lines + 1;
        end else begin
          $display("[BOARD] UART2 rom : %s", line);
          // of_boot.c: after its "flash: " line (unless that says it stopped) the
          // ROM prints "REMAP->IMEM0" and starts the program
          // (or "flash: in place", and runs a program straight from the flash)
          if (line == "REMAP->IMEM0" || line == "flash: in place") rom_done = 1'b1;
`ifdef OF_BOARD_END_ON_STOP
          else if (line.len() >= 9 && line.substr(line.len() - 9, line.len() - 1) == ", stopped") rom_stopped = 1'b1;
`endif
          else if (line.len() > 7 && line.substr(0, 6) == "flash: " && line.substr(7, 7) != "B") t_flash = $realtime;
        end
        line = "";
      end
      else if (line.len() > 160) ;        // rubbish: the raw log has it all
      else if (c >= 8'h20 && c < 8'h7F) line = {line, $sformatf("%c", c)};
      else if (c != 8'h0D) line = {line, $sformatf("<%02h>", c)};
    end
  endtask

  initial begin
    fd = $fopen("logs/board_uart2.log", "w");
    @(posedge `BRD_TB.NRST);
    wait (txd === 1'b1);                // the pin floats until the boot ROM hands it to UART2
    forever begin
      @(negedge txd);
      #(bit_ns / 2.0);
      if (txd === 1'b0) begin           // a start bit
        for (i = 0; i < 8; i = i + 1) begin #(bit_ns) ch[i] = txd; end
        #(bit_ns);
        if (txd === 1'b1 && ^ch !== 1'bx) take(ch);
        else begin
          n_frame = n_frame + 1;
          t_last  = $realtime;
          if (n_frame <= 3)
            $display("[BOARD] ERROR: UART2 framing error at %0t (bits %b, stop bit %b): not %0.0f baud for this clock", $time, ch, txd, BOARD_BAUD);
          if (n_frame == 20) begin
            $display("[BOARD] end: 20 framing errors on UART2");
            $finish;
          end
          wait (txd === 1'b1);
        end
      end
    end
  end

  // ----------------------------------------------- the host link, no host
  // FT1248: select on GPIO 9 (P1[3]), clock on GPIO 7 (P1[1]), data on GPIO 8,
  // the host's answer on GPIO 0. A transfer of a character is 16 clocks; one
  // the chip abandons at the host's answer is 9.
  integer ft_begun = 0, ft_done = 0, ft_ck = 0, ft_short = 0;
  always @(negedge `BRD_TB.P1[3]) if (`BRD_TB.NRST === 1'b1) begin ft_begun = ft_begun + 1; ft_ck = 0; end
  always @(posedge `BRD_TB.P1[1]) if (`BRD_TB.P1[3] === 1'b0) ft_ck = ft_ck + 1;
  always @(posedge `BRD_TB.P1[3]) if (`BRD_TB.NRST === 1'b1 && ft_begun > 0) begin
    if (ft_ck >= 16) ft_done = ft_done + 1;
    else ft_short = ft_ck;              // clocks of the last one abandoned
  end

`ifdef OF_RTL_SIM
  // ------------------------------- RTL only: where the program's characters go
`define BRD_SYS `BRD_PADS.u_openframe.u_nanosoc_chip.u_system
  reg        dp_v = 1'b0, dp_w;
  reg [31:0] dp_a;
  integer    u2_wr = 0, sp_wr = 0, sp_poll = 0;
  wire       prog = (`BRD_SYS.SYSIO_REMAP_CTRL === 1'b0) && (`BRD_TB.NRST === 1'b1);
  always @(posedge `BRD_SYS.SYS_HCLK) if (`BRD_SYS.SYSIO_HREADY === 1'b1) begin
    if (dp_v && prog) begin
      if      ( dp_w && dp_a == 32'h40006000) u2_wr = u2_wr + 1;                   // UART2 data
      else if ( dp_w && dp_a == 32'h4000E000) begin sp_wr = sp_wr + 1; sp_poll = 0; end  // stream port data
      else if (!dp_w && dp_a == 32'h4000E004) sp_poll = sp_poll + 1;               // stream port status
    end
    dp_v <= (`BRD_SYS.SYSIO_HSEL === 1'b1) && (`BRD_SYS.SYSIO_HTRANS[1] === 1'b1);
    dp_a <= `BRD_SYS.SYSIO_HADDR;
    dp_w <= `BRD_SYS.SYSIO_HWRITE;
  end
`endif

  // ---------------------------------------------------------- end of run
  always @(prog_lines) if (prog_lines == `OF_BOARD_LINES) begin
    #(12.0 * bit_ns) $display("[BOARD] end: the program has printed %0d lines", prog_lines);
    $finish;
  end
`ifdef OF_BOARD_END_ON_STOP
  // (run_board_sim.sh EXPECT_DEAD: a chip whose memory does not work) the boot
  // ROM stops and says so; it would go on saying so until the timeout
  always @(posedge rom_stopped) begin
    #(12.0 * bit_ns) $display("[BOARD] end: the boot ROM has stopped");
    $finish;
  end
`endif
  // A program that sets UART2 up again at once cuts the ROM's last line short
  // (UartStdOutInit() does): the program has started 20 character times after
  // the "flash: " line at the latest.
  // (Cut short means a line begun and then left for 2,000 bit times, 52 ms. Two
  // things in a ROM with the flash read block look like it and are not: silence
  // with no line begun (the ROM sums the program in the flash between "flash: no
  // image" and "flash: in place": 15 ms for the logger), and a pause after a
  // line's first character (where the ROM would stop it prints on every channel it
  // started with, and with no host the stream port holds that character for
  // 20,000 polls, about 27 ms, before the ROM gives the port up and prints on).)
  initial begin : cut_short
    wait (t_flash != 0);
    forever begin
      #(20.0 * bit_ns);
      if (rom_done) disable cut_short;
      if (line != "" && $realtime - t_last > 2000.0 * bit_ns) begin
        $display("[BOARD] UART2 rom : %s   <- cut short (a program that sets UART2 up again at once does this)", line);
        line = "";
        rom_done = 1'b1;
      end
    end
  end
  initial begin
    wait (rom_done && bit_ns > 0.0);    // (with OF_BOARD_ROMLESS rom_done is 1 before the clock is measured)
    forever begin
      #(10.0 * bit_ns);
      if ($realtime - t_last > `OF_BOARD_SILENT_MS * 1.0e6 * scale) begin
        $display("[BOARD] end: UART2 has been silent for %0d ms", `OF_BOARD_SILENT_MS);
        $finish;
      end
    end
  end

  final begin
    $display("[BOARD] UART2: %0d characters, %0d framing errors; from the program: %0d characters, %0d lines",
             n_chars, n_frame, prog_chars, prog_lines);
    if (line != "") $display("[BOARD] UART2 unfinished line: %s", line);
    if (ft_begun == ft_done) $display("[BOARD] host link: %0d transfers begun, %0d finished", ft_begun, ft_done);
    else $display("[BOARD] host link: %0d transfers begun, %0d finished (16 clocks or more); the last one abandoned had %0d clocks",
                  ft_begun, ft_done, ft_short);
`ifdef OF_RTL_SIM
    $display("[BOARD] program: wrote %0d characters to UART2 and %0d to the stream port, and has read the stream port's status %0d times since",
             u2_wr, sp_wr, sp_poll);
`endif
    if (!rom_done) $display("[BOARD] the boot ROM did not get as far as starting the program");
    $fclose(fd);
  end
endmodule
