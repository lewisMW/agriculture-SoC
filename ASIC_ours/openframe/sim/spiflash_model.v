// =====================================================================
// spiflash_model.v -- a small model of the development board's SPI flash, for
// the simulations of the boot ROM's loader and of the programming pass-through.
//
// Plain SPI, mode 0 (data taken on the rising clock edge, put out on the
// falling one, most significant bit first). 64 kbyte of contents, erased
// (0xFF) unless FILE names a hex file of bytes, one a line, from address 0.
// Commands:
//   0x03 read              0x0B fast read (one dummy byte)
//   0x9F JEDEC ID (EF 40 16)
//   0x05 read status       bit 0 busy (never), bit 1 write-enable latch
//   0x06 write enable      0x04 write disable
//   0x02 page program      bits can only go from 1 to 0; wraps within the 256-byte page
//   0x20 sector erase (4 kbyte)      0xC7, 0x60 chip erase
//   0xB9 power down        0xAB release from power down
// In power-down every command but 0xAB is ignored. IO3 is the hold input of a
// part in plain SPI mode: while it is low the part ignores the clock and
// releases its output. IO2 (write protect) is not modelled. Program and erase
// take effect when CSB rises, at once.
// Timing: the output changes TV ns after the falling edge and is released TDIS
// ns after CSB rises.
// Timing checks on what the part is given, with TIMING_CHECKS = 1: each failure
// one line "[OPENFRAME] ERROR: flash timing: ..." (the first 8) and one more in
// timing_errors. They are OFF unless OF_FLASH_TIMING is defined (run_gl_sim.sh
// defines it for the runs of a program from the flash, FLASH=xip and XIP_TEST;
// the flash read block's unit bench sets the parameter): a reset pin pulsed in
// the middle of a transfer takes the select and the clock away together, which
// the part does not mind in a read and which these checks would report. The
// limits are parameters, in ns, set to the W25Q32JV's figures or stricter (as
// the boot ROM's review of 5 Dec has them; check them against the datasheet of
// the part fitted):
//   TSHSL   CSB high between two commands (10; TSHSL_W, 50, after a program,
//           erase or write-enable command)
//   TSLCH   CSB low before the first rising clock edge (5)
//   TCHSH   last rising clock edge before CSB rises (5)
//   TCLH, TCLL  clock high and low (9: the 0x03 read's 50 MHz)
//   TSU, THD    IO0 stable before and after the rising clock edge (2, 3)
//   TRES1   after the 0xAB that ends a power-down the part takes no command
//           for this long (3000): a command sent sooner is ignored
// Reads may go on for as long as the clock does (the address counts up and
// wraps at the model's size), and the select may stay low with the clock
// stopped between two bytes: a controller that reads ahead does both.
// A read that goes wrong once: with OF_FLASH_BAD_READS defined as n, the first
// n read commands return one wrong bit (bit 7 of the byte at address
// OF_FLASH_BAD_ADDR, by default 20: the fifth byte of the program in a boot
// image) and the reads after them are right.
// A part left in power-down: with OF_FLASH_ASLEEP defined the part starts in
// its deep power-down, as a program that put it there leaves it when the chip
// is reset without a power cycle: it hears nothing but 0xAB, and after that no
// command for TRES1 (OF_FLASH_TRES1_NS overrides the parameter's 3,000 ns).
// A part that is busy: with OF_FLASH_BUSY_NS defined as n, for the first n ns
// the part behaves as it does while it erases or programs: it takes no command
// but the status read (whose bit 0 is then 1) and leaves its output released.
//
// A part that a program writes (OF_FLASH_FULL defined; off by default, so every
// other run is unchanged): what a program running on the chip needs from the
// W25Q32JV when it erases and programs the flash itself, as sw/flashprog.py's own
// model has it:
//   - the whole 4 Mbyte (addresses no longer wrap at 64 kbyte);
//   - status registers 1-3: 0x05 (SRP SEC TB BP2 BP1 BP0 WEL BUSY), 0x35 (SR2:
//     bit 0 SRL, bit 6 CMP) and 0x15 (SR3: bit 2 WPS), at power-up OF_FLASH_SR1,
//     OF_FLASH_SR2, OF_FLASH_SR3 (default 0x00, 0x02, 0x60: QE set, the drive
//     strength bits); writes 0x01 (SR1, or SR1 and SR2), 0x31 (SR2), 0x11 (SR3),
//     each after a write enable, ignored while SRL is set;
//   - BUSY for a realistic time after every program, erase and status write:
//     OF_FLASH_TPP_NS (page program, default 700,000: the part's typical 0.7 ms),
//     OF_FLASH_TSE_NS (4 kbyte sector erase, default 45,000,000: typical 45 ms),
//     OF_FLASH_TCE_NS (chip erase, default 100 ms: shorter than the part's 10 s),
//     OF_FLASH_TW_NS (status write, default 10,000,000: typical 10 ms); while
//     busy the part takes only the three status reads (BUSY is bit 0 of 0x05;
//     WEL is cleared when the command is taken, where the part clears it at the
//     end of the operation);
//   - protection: any BP bit set, or WPS set (the individual block locks, all
//     locked at power-up), protects the WHOLE array (stricter than the part, as
//     flashprog.py's model): a program or erase there is refused (nothing
//     changes, WEL is cleared, no BUSY) and counted in "refused";
//   - one line per program, erase and status write, and per refusal:
//     "[OPENFRAME] flash: ..." (the address and how long the part is busy).
// The page program still takes the AND of old and new (bits only go 1 -> 0).
// Controls (each only with OF_FLASH_FULL, each must make sim/of_flash_write FAIL):
// OF_FLASH_CTL_OVERWRITE (a page program writes the bytes as given, no AND),
// OF_FLASH_CTL_NOBUSY (no BUSY at all), OF_FLASH_CTL_NOPROTECT (protection ignored).
// Not modelled: suspend/resume, the 32/64 kbyte block erases, the individual
// block lock commands, the security registers, SRP's hardware protection (WP#
// is held high by every program), power loss in the middle of an operation (an
// erase or program here takes effect whole when CSB rises), the real timing
// spread (the times are fixed), quad modes.
//
// The second module in this file, of_boot_mon, is not part of the flash model:
// see there.
// =====================================================================
`timescale 1ns/1ps
`ifndef OF_FLASH_BAD_READS
`define OF_FLASH_BAD_READS 0
`endif
`ifndef OF_FLASH_BAD_ADDR
`define OF_FLASH_BAD_ADDR 20
`endif
`ifndef OF_FLASH_BUSY_NS
`define OF_FLASH_BUSY_NS 0
`endif
`ifndef OF_FLASH_SR1
`define OF_FLASH_SR1 8'h00
`endif
`ifndef OF_FLASH_SR2
`define OF_FLASH_SR2 8'h02
`endif
`ifndef OF_FLASH_SR3
`define OF_FLASH_SR3 8'h60
`endif
`ifndef OF_FLASH_TPP_NS
`define OF_FLASH_TPP_NS 700000
`endif
`ifndef OF_FLASH_TSE_NS
`define OF_FLASH_TSE_NS 45000000
`endif
`ifndef OF_FLASH_TCE_NS
`define OF_FLASH_TCE_NS 100000000
`endif
`ifndef OF_FLASH_TW_NS
`define OF_FLASH_TW_NS 10000000
`endif
module spiflash_model #(
  parameter FILE = "",
  parameter real TV = 7.0,
  parameter real TDIS = 9.0,
`ifdef OF_FLASH_TIMING
  parameter integer TIMING_CHECKS = 1,
`else
  parameter integer TIMING_CHECKS = 0,
`endif
  parameter real TSHSL = 10.0, parameter real TSHSL_W = 50.0,
  parameter real TSLCH = 5.0,  parameter real TCHSH = 5.0,
  parameter real TCLH = 9.0,   parameter real TCLL = 9.0,
  parameter real TSU = 2.0,    parameter real THD = 3.0,
`ifdef OF_FLASH_TRES1_NS
  parameter real TRES1 = `OF_FLASH_TRES1_NS
`else
  parameter real TRES1 = 3000.0
`endif
) (
  input  wire csb,
  input  wire clk,
  input  wire io0,     // to the flash
  output wire io1,     // from the flash
  input  wire io2,
  input  wire io3
);
`ifdef OF_FLASH_FULL
  localparam integer BYTES = 1 << 22;      // the W25Q32JV's 4 Mbyte
`else
  localparam integer BYTES = 1 << 16;
`endif
  reg [7:0] mem [0:BYTES-1];
  integer k;
  initial begin
    for (k = 0; k < BYTES; k = k + 1) mem[k] = 8'hFF;
    if (FILE != "") $readmemh(FILE, mem);
  end

`ifdef OF_FLASH_ASLEEP
  reg        powered  = 1'b0;
`else
  reg        powered  = 1'b1;
`endif
  reg        wel      = 1'b0;
  reg        busy     = 1'b0;
  initial if (`OF_FLASH_BUSY_NS > 0) begin busy = 1'b1; #(`OF_FLASH_BUSY_NS) busy = 1'b0; end
  reg [7:0]  cmd;
  reg [23:0] addr;
  reg [7:0]  shift_in;
  reg [7:0]  shift_out;
  integer    nbits;       // bits taken since CSB fell
  integer    nbytes;      // whole bytes taken since CSB fell
  reg        out_en;
  reg        out_bit;
  reg [7:0]  page [0:255];
  integer    page_n;
  reg [23:0] page_addr;
  integer    reads = 0, programs = 0, erases = 0;   // for the testbench
  integer    refused = 0, status_writes = 0;
  reg [7:0]  sr1 = `OF_FLASH_SR1 & 8'hFC;   // bits 7:2 (WEL and BUSY are wel and is_busy())
  reg [7:0]  sr2 = `OF_FLASH_SR2;
  reg [7:0]  sr3 = `OF_FLASH_SR3;
  reg [7:0]  wsr_a, wsr_b;                  // the data bytes of a status write
  realtime   busy_until = 0.0;              // the end of the program, erase or status write in progress
  // busy: the start-up case (OF_FLASH_BUSY_NS), or an operation in progress (OF_FLASH_FULL)
  function is_busy (input dummy);
    begin
`ifdef OF_FLASH_FULL
      is_busy = busy || ($realtime < busy_until);
`else
      is_busy = busy;
`endif
    end
  endfunction
  function is_status (input [7:0] c);
    begin
`ifdef OF_FLASH_FULL
      is_status = (c == 8'h05 || c == 8'h35 || c == 8'h15);
`else
      is_status = (c == 8'h05);
`endif
    end
  endfunction
  function prot (input dummy);
    begin
`ifdef OF_FLASH_CTL_NOPROTECT
      prot = 1'b0;
`else
      prot = (sr1[4:2] != 3'b000) || sr3[2];
`endif
    end
  endfunction
  task go_busy (input real t, input [8*24-1:0] what, input [23:0] a);
    begin
`ifdef OF_FLASH_CTL_NOBUSY
      busy_until = $realtime;
`else
      busy_until = $realtime + t;
`endif
      $display("[OPENFRAME] flash: %0s at 0x%06h, busy for %0.0f ns, at %0t", what, a, busy_until - $realtime, $time);
    end
  endtask

  wire hold = (io3 === 1'b0);
  wire [23:0] a16 = addr & (BYTES - 1);

  // ------------------------------------------------------------ timing checks
  integer  timing_errors = 0;
  realtime t_csb_rise = -1.0, t_csb_fall = -1.0, t_clk_rise = -1.0, t_clk_fall = -1.0, t_io0 = -1.0;
  realtime t_awake = 0.0;             // no command is taken before this (TRES1)
  reg      last_was_write = 1'b0;     // the command that ended at the last rise of CSB
  task tcheck (input [8*40-1:0] what, input real got, input real need);
    begin
      if (TIMING_CHECKS != 0 && got < need) begin
        timing_errors = timing_errors + 1;
        if (timing_errors <= 8)
          $display("[OPENFRAME] ERROR: flash timing: %0s %0.1f ns, at least %0.1f ns needed, at %0t", what, got, need, $time);
      end
    end
  endtask
  always @(io0) t_io0 = $realtime;
  always @(negedge csb) begin
    if (t_csb_rise >= 0.0) tcheck("CSB high between commands", $realtime - t_csb_rise, last_was_write ? TSHSL_W : TSHSL);
    t_csb_fall = $realtime; t_clk_rise = -1.0; t_clk_fall = -1.0;
  end
  always @(posedge clk) if (csb === 1'b0) begin
    if (t_clk_rise < 0.0) tcheck("CSB low before the first clock edge", $realtime - t_csb_fall, TSLCH);
    if (t_clk_fall >= 0.0) tcheck("clock low", $realtime - t_clk_fall, TCLL);
    if (t_io0 > t_csb_fall) tcheck("IO0 set up before the clock edge", $realtime - t_io0, TSU);
    t_clk_rise = $realtime;
  end
  always @(negedge clk) if (csb === 1'b0) begin
    if (t_clk_rise >= 0.0) tcheck("clock high", $realtime - t_clk_rise, TCLH);
    t_clk_fall = $realtime;
  end
  always @(io0) if (csb === 1'b0 && t_clk_rise >= 0.0) tcheck("IO0 held after the clock edge", $realtime - t_clk_rise, THD);
  always @(posedge csb) begin
    if (t_clk_rise >= 0.0) tcheck("last clock edge before CSB rises", $realtime - t_clk_rise, TCHSH);
    t_csb_rise = $realtime;
  end

  assign #(TV) io1 = (out_en && !hold) ? out_bit : 1'bz;
  wire out_off;
  assign #(TDIS) out_off = csb;

  // what the part answers with, one byte at a time
  function [7:0] next_out_byte (input integer n);
    begin
      case (cmd)
        8'h03, 8'h0B: next_out_byte = mem[a16] ^ ((reads <= `OF_FLASH_BAD_READS && a16 == `OF_FLASH_BAD_ADDR) ? 8'h80 : 8'h00);
        8'h9F:        next_out_byte = (n % 3 == 0) ? 8'hEF : (n % 3 == 1) ? 8'h40 : 8'h16;
`ifdef OF_FLASH_FULL
        8'h05:        next_out_byte = {sr1[7:2], wel, is_busy(0)};
        8'h35:        next_out_byte = sr2;
        8'h15:        next_out_byte = sr3;
`else
        8'h05:        next_out_byte = {6'b0, wel, busy};
`endif
        default:      next_out_byte = 8'hFF;
      endcase
    end
  endfunction

  integer out_n;          // bytes put out in this command
  reg     reading;

  always @(negedge csb) begin
    nbits = 0; nbytes = 0; out_en = 1'b0; reading = 1'b0; out_n = 0; page_n = 0; cmd = 8'h00;
  end

  always @(posedge clk) if (!csb && !hold) begin
    shift_in = {shift_in[6:0], io0};
    nbits = nbits + 1;
    if (nbits % 8 == 0) begin
      nbytes = nbytes + 1;
      if (nbytes == 1) begin
        cmd = shift_in;
        if (!powered && cmd != 8'hAB) cmd = 8'h00;
        if ($realtime < t_awake) cmd = 8'h00;          // still waking (TRES1)
        if (is_busy(0) && !is_status(cmd)) cmd = 8'h00;
        if (cmd == 8'h9F || is_status(cmd)) reading = 1'b1;
      end else if (nbytes <= 4 && (cmd == 8'h03 || cmd == 8'h0B || cmd == 8'h02 || cmd == 8'h20)) begin
        addr = {addr[15:0], shift_in};
        if (nbytes == 4 && cmd == 8'h03) begin reading = 1'b1; reads = reads + 1; end
        if (nbytes == 4 && cmd == 8'h02) page_addr = addr;
      end else if (nbytes == 5 && cmd == 8'h0B) begin
        reading = 1'b1; reads = reads + 1;
      end else if (cmd == 8'h02) begin
        page[page_n % 256] = shift_in;
        page_n = page_n + 1;
`ifdef OF_FLASH_FULL
      end else if (cmd == 8'h01 || cmd == 8'h31 || cmd == 8'h11) begin
        if (nbytes == 2) wsr_a = shift_in;
        if (nbytes == 3) wsr_b = shift_in;
`endif
      end
    end
  end

  always @(negedge clk) if (!csb && !hold && reading) begin
    if ((nbits % 8) == 0) begin
      shift_out = next_out_byte(out_n);
      out_n = out_n + 1;
      if (cmd == 8'h03 || cmd == 8'h0B) addr = addr + 1;
    end
    out_bit   = shift_out[7];
    shift_out = {shift_out[6:0], 1'b1};
    out_en    = 1'b1;
  end

  always @(posedge out_off) out_en = 1'b0;

  // commands that act when CSB rises on a byte boundary
  integer j;
  reg [23:0] pa;
`ifdef OF_FLASH_FULL
  always @(posedge csb) last_was_write = (cmd == 8'h02 || cmd == 8'h20 || cmd == 8'hC7 || cmd == 8'h60 || cmd == 8'h06
                                          || cmd == 8'h01 || cmd == 8'h31 || cmd == 8'h11);
`else
  always @(posedge csb) last_was_write = (cmd == 8'h02 || cmd == 8'h20 || cmd == 8'hC7 || cmd == 8'h60 || cmd == 8'h06);
`endif
  always @(posedge csb) if ((nbits % 8) == 0) begin
    case (cmd)
      8'hAB: begin if (!powered) t_awake = $realtime + TRES1; powered = 1'b1; end
      8'hB9: if (nbytes == 1) powered = 1'b0;
      8'h06: if (nbytes == 1) wel = 1'b1;
      8'h04: if (nbytes == 1) wel = 1'b0;
`ifdef OF_FLASH_FULL
      8'h01, 8'h31, 8'h11: if (wel && (nbytes == 2 || (nbytes == 3 && cmd == 8'h01))) begin
               if (sr2[0]) begin
                 $display("[OPENFRAME] flash: status write 0x%02h refused: the status registers are locked (SRL), at %0t", cmd, $time);
                 refused = refused + 1;
               end else begin
                 if (cmd == 8'h01) begin sr1 = wsr_a & 8'hFC; if (nbytes == 3) sr2 = wsr_b; end
                 else if (cmd == 8'h31) sr2 = wsr_a;
                 else sr3 = wsr_a;
                 status_writes = status_writes + 1;
                 go_busy(`OF_FLASH_TW_NS, "status write", {16'h0, cmd});
               end
               wel = 1'b0;
             end
`endif
      8'h02: if (wel && nbytes > 4) begin
`ifdef OF_FLASH_FULL
             if (prot(0)) begin
               $display("[OPENFRAME] flash: page program at 0x%06h refused: protected (SR1 0x%02h SR3 0x%02h), at %0t", page_addr, sr1, sr3, $time);
               refused = refused + 1;
             end else begin
`endif
               // byte j of the data goes to offset j within the page, wrapping; of
               // more than 256 bytes only the last 256 are kept
               for (j = (page_n > 256) ? page_n - 256 : 0; j < page_n; j = j + 1) begin
                 pa = {page_addr[23:8], page_addr[7:0] + j[7:0]} & (BYTES - 1);
`ifdef OF_FLASH_CTL_OVERWRITE
                 mem[pa] = page[j % 256];
`else
                 mem[pa] = mem[pa] & page[j % 256];
`endif
               end
               programs = programs + 1;
`ifdef OF_FLASH_FULL
               go_busy(`OF_FLASH_TPP_NS, "page program", page_addr);
             end
`endif
               wel = 1'b0;
             end
      8'h20: if (wel && nbytes == 4) begin
`ifdef OF_FLASH_FULL
             if (prot(0)) begin
               $display("[OPENFRAME] flash: sector erase at 0x%06h refused: protected (SR1 0x%02h SR3 0x%02h), at %0t", addr, sr1, sr3, $time);
               refused = refused + 1;
             end else begin
`endif
               for (j = 0; j < 4096; j = j + 1) mem[({addr[23:12], 12'h000} & (BYTES - 1)) + j] = 8'hFF;
               erases = erases + 1;
`ifdef OF_FLASH_FULL
               go_busy(`OF_FLASH_TSE_NS, "sector erase", {addr[23:12], 12'h000});
             end
`endif
               wel = 1'b0;
             end
      8'hC7, 8'h60: if (wel && nbytes == 1) begin
`ifdef OF_FLASH_FULL
             if (prot(0)) begin
               $display("[OPENFRAME] flash: chip erase refused: protected, at %0t", $time);
               refused = refused + 1;
             end else begin
`endif
               for (j = 0; j < BYTES; j = j + 1) mem[j] = 8'hFF;
               erases = erases + 1;
`ifdef OF_FLASH_FULL
               go_busy(`OF_FLASH_TCE_NS, "chip erase", 24'h0);
             end
`endif
               wel = 1'b0;
             end
      default: ;
    endcase
  end
endmodule

// =====================================================================
// of_boot_mon -- events and a UART2 listener for the boot ROM's scenarios in
// run_gl_sim.sh. It is in this file because the simulations' file lists read it
// already. It is in a simulation only when run_gl_sim.sh names it as a second
// top-level module (-top of_boot_mon), and then does only what plusargs ask:
//   +OF_STRAP_HI         hold the mode strap (P1[7]) high with the host still
//                        connected: FT1248 and UART2, the board's setting.
//                        UART2's pad (GPIO 6) is then decoded, and every line
//                        printed as  [UART2] "the line"
//   +OF_UART_BIT=<n>     clock cycles in one UART2 bit (default 260: 38,400 baud
//                        from the board's 10 MHz)
//   +OF_NRST_AT_NS=<t>   pulse the reset pin at t ns
//   +OF_NRST_ON_REMAP0   pulse it when REMAP falls for the first time, which is
//                        when the ROM starts a program or stops
//   +OF_SRQ_AT_NS=<t>, +OF_SRQ_ON_REMAP0
//                        the same for the processor's reset request, which is
//                        what a debugger's reset is (it sets RSTINFO bit 0);
//                        the second, 100,000 clock cycles after REMAP falls
//   +OF_IMEM_STUCK=<n>   one bit of word n (below 512) of the instruction memory
//                        keeps one value whatever is written there: bit
//                        +OF_IMEM_STUCK_BIT=<b> (default 0) keeps the value
//                        +OF_IMEM_STUCK_VAL=<v> (default 0). 1,000 clock cycles
//                        after REMAP first falls, what the memory itself then
//                        holds in word 0 and in word n is printed
// REMAP and the reset request are signals inside the design, by their RTL names:
// those plusargs need OF_RTL_SIM. The memory word needs the pre-hardened DFFRAM
// blocks as models (OF_MEM_DFFRAM, not OF_MEM_GATES).
// =====================================================================
`include "openframe_gl_paths.vh"
module of_boot_mon;
  wire clk   = nanosoc_tb.u_nanosoc_chip_pads.CLK;
  wire txd   = nanosoc_tb.u_nanosoc_chip_pads.gpio_out[6];
  wire txoeb = nanosoc_tb.u_nanosoc_chip_pads.gpio_oeb[6];
`ifdef OF_HARDEN_ADC2ND
  // with the second sensing peripheral pad 11 is an analog input and the mode strap is
  // pad 33 (UART2 is decoded while it is high)
  wire strap = nanosoc_tb.u_nanosoc_chip_pads.gpio_in[33];
`else
  wire strap = nanosoc_tb.u_nanosoc_chip_pads.gpio_in[11];
`endif
`ifdef OF_RTL_SIM
  wire remap = nanosoc_tb.u_nanosoc_chip_pads.u_openframe.u_nanosoc_chip.u_system.SYSIO_REMAP_CTRL;
`else
  wire remap = 1'b1;
`endif

  integer t_nrst = 0, t_srq = 0, n_stuck = -1, b_stuck = 0, v_stuck = 0, uart_bit = 260;
  reg     remap_fell = 1'b0;
  always @(negedge remap) remap_fell = 1'b1;

  task pulse_nrst;
    begin
      $display("[OF_BOOT_MON] reset pin pulsed at %0t (REMAP %b)", $time, remap);
      force nanosoc_tb.NRST = 1'b0;
      repeat (20) @(posedge clk);
      release nanosoc_tb.NRST;
    end
  endtask
  task pulse_srq;
    begin
`ifdef OF_RTL_SIM
      $display("[OF_BOOT_MON] reset request pulsed at %0t (REMAP %b)", $time, remap);
      force nanosoc_tb.u_nanosoc_chip_pads.u_openframe.u_nanosoc_chip.u_system.CPU_0_SYSRESETREQ = 1'b1;
      repeat (4) @(posedge clk);
      release nanosoc_tb.u_nanosoc_chip_pads.u_openframe.u_nanosoc_chip.u_system.CPU_0_SYSRESETREQ;
`else
      $display("[OF_BOOT_MON] ERROR: the reset request needs the RTL simulation");
`endif
    end
  endtask

  initial begin
    if ($value$plusargs("OF_UART_BIT=%d", uart_bit)) ;
    if ($test$plusargs("OF_STRAP_HI")) begin
      force nanosoc_tb.P1[7] = 1'b1;
      $display("[OF_BOOT_MON] mode strap held high");
    end
    if ($value$plusargs("OF_IMEM_STUCK_BIT=%d", b_stuck)) ;
    if ($value$plusargs("OF_IMEM_STUCK_VAL=%d", v_stuck)) ;
    if ($value$plusargs("OF_IMEM_STUCK=%d", n_stuck))
      $display("[OF_BOOT_MON] instruction memory word %0d: bit %0d stuck at %0d", n_stuck, b_stuck, v_stuck);
  end
  initial if ($value$plusargs("OF_NRST_AT_NS=%d", t_nrst)) begin #(t_nrst); pulse_nrst; end
  initial if ($test$plusargs("OF_NRST_ON_REMAP0")) begin wait (remap_fell); pulse_nrst; end
  initial if ($value$plusargs("OF_SRQ_AT_NS=%d", t_srq)) begin #(t_srq); pulse_srq; end
  // (not at once: the reset request does not reset the testbench's end of the
  // host link, which loses step if a character is cut. 100,000 cycles later the
  // ROM's line is out, and a ROM that has stopped is waiting to repeat it.)
  initial if ($test$plusargs("OF_SRQ_ON_REMAP0")) begin wait (remap_fell); repeat (100000) @(posedge clk); pulse_srq; end

`ifdef OF_MEM_DFFRAM
`ifndef OF_MEM_GATES
`ifndef OF_IMEM_LO_FLOPS      // (flops in a netlist have no model array: run_gl_sim.sh refuses FLASH=memfault there)
  always @(posedge clk) if (n_stuck >= 0) begin
    #1;     // after the memory's own write at this edge
    if (nanosoc_tb.u_nanosoc_chip_pads.`OF_IMEM_LO .m.RAM[n_stuck][b_stuck] !== v_stuck[0])
      nanosoc_tb.u_nanosoc_chip_pads.`OF_IMEM_LO .m.RAM[n_stuck][b_stuck] = v_stuck[0];
  end
  initial begin
    wait (remap_fell && n_stuck >= 0);
    repeat (1000) @(posedge clk);
    $display("[OF_BOOT_MON] after REMAP fell the memory holds %08h in word 0, %08h in word %0d",
             nanosoc_tb.u_nanosoc_chip_pads.`OF_IMEM_LO .m.RAM[0],
             nanosoc_tb.u_nanosoc_chip_pads.`OF_IMEM_LO .m.RAM[n_stuck], n_stuck);
  end
`endif
`endif
`endif

  // UART2 on its pad: start bit, eight bits (least significant first), stop bit
  integer   st = 0, cnt = 0, nb = 0;
  reg [7:0] sh;
  reg [8*100-1:0] line = 0;
  always @(posedge clk) if (strap === 1'b1) begin
    if (st == 0) begin
      if (txoeb === 1'b0 && txd === 1'b0) begin st = 1; cnt = uart_bit / 2; end
    end else begin
      cnt = cnt - 1;
      if (cnt == 0) begin
        cnt = uart_bit;
        if (st == 1) begin
          if (txd === 1'b0) begin st = 2; nb = 0; end else st = 0;
        end else if (st == 2) begin
          sh = {txd, sh[7:1]}; nb = nb + 1;
          if (nb == 8) st = 3;
        end else begin
          if (txd !== 1'b1 || txoeb !== 1'b0)
            $display("[UART2] framing error at %0t (byte %02h, line so far \"%0s\")", $time, sh, line);
          else if (sh == 8'h0A) begin
            $display("[UART2] \"%0s\"", line);
            line = 0;
          end else if (sh >= 8'h20 && sh < 8'h7F) line = {line[8*99-1:0], sh};
          else line = {line[8*99-1:0], 8'h3F};      // "?"
          st = 0;
        end
      end
    end
  end
endmodule
