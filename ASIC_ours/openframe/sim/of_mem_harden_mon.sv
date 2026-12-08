// =====================================================================
// of_mem_harden_mon.sv -- what the memory wrapper's hardening switches
// (../rtl/sl_sram_dffram.v) are for, shown on the chip's RTL: a second top
// module beside the SoC Labs testbench (run_gl_sim.sh RTL=1 or
// run_board_sim.sh RTL=1, through XRUN_OPTS="<this file> -top of_mem_harden_mon
// +OF_..."). It reaches the four memory wrappers by their RTL names and the
// DFFRAM blocks through the run's path macros (openframe_gl_paths.vh).
//
// Always: counts the accesses to each wrapper and, in the data memory, the
// lowest word written (how far the stack came down) and prints them when the
// simulation ends:  [HARDEN] ...
// Plusargs:
//   +OF_DFFRAM_DEAD   the read data (Do0) of EVERY DFFRAM block is held at
//                     +OF_DEADVAL=<hex> (default 0) from time 0: all the
//                     pre-hardened blocks dead, only flip-flops work;
//   +OF_IDLE_X        RDATA of each wrapper is unknown in every cycle that does
//                     not follow an access (CS high at the edge before): shows
//                     that the bus bridge takes RDATA in no other cycle. (The
//                     128-word block returns 0 there, the larger blocks hold
//                     their last word.)
//   +OF_WRITE_X       RDATA of each wrapper is unknown in the cycle after a
//                     WRITE (CS and a byte enable high at the edge before):
//                     shows that the bridge does not take what a read during
//                     a write returns. (The blocks' gate netlists return the
//                     word as written, their behavioural model the word as it
//                     was; the flip-flop memories do as the netlists.)
//   +OF_ACCESS_X      the negative control of both: RDATA is unknown in the
//                     cycle after EVERY access instead. Nothing can run.
// Words read before any byte of them was written (flip-flops and latches
// power up unknown) are counted for the instruction and the data memory and
// the first few are printed:  [HARDEN] unwritten ...
// =====================================================================
`timescale 1ns/1ps
`include "openframe_gl_paths.vh"

module of_mem_harden_mon;
`define OHM_CHIP nanosoc_tb.u_nanosoc_chip_pads
`define OHM_SYS  `OHM_CHIP.u_openframe.u_nanosoc_chip.u_system
`define OHM_IMEM `OHM_SYS.u_ss_cpu.u_region_imem_0.u_imem_0.u_sram
`define OHM_DMEM `OHM_SYS.u_ss_cpu.u_region_dmem_0.u_dmem_0.u_sram
`define OHM_EXPL `OHM_SYS.u_ss_expansion.u_region_expram_l.u_expram_l.u_sram
`define OHM_EXPH `OHM_SYS.u_ss_expansion.u_region_expram_h.u_expram_h.u_sram
  reg [31:0] deadval;
  reg        idle_x, access_x, write_x;
  integer    n_dead = 0;
  integer    n_imem_lo = 0, n_imem_hi = 0, n_dmem = 0, n_expl = 0, n_exph = 0;
  integer    dmem_low_wr = 256, dmem_low_rd = 256;
  integer    dmem_words [0:3];          // accesses by quarter of the data memory
  initial begin
    dmem_words[0] = 0; dmem_words[1] = 0; dmem_words[2] = 0; dmem_words[3] = 0;
    deadval = 32'h0; idle_x = 1'b0; access_x = 1'b0; write_x = 1'b0;
    if ($test$plusargs("OF_WRITE_X")) begin
      write_x = 1'b1;
      $display("[HARDEN] RDATA of the four memory wrappers is unknown in the cycle after each write");
    end
    if ($test$plusargs("OF_ACCESS_X")) begin
      access_x = 1'b1;
      $display("[HARDEN] negative control: RDATA of the four memory wrappers is unknown in the cycle after each access");
    end
    if ($value$plusargs("OF_DEADVAL=%h", deadval)) ;
    if ($test$plusargs("OF_IDLE_X")) begin
      idle_x = 1'b1;
      $display("[HARDEN] RDATA of the four memory wrappers is unknown in every cycle that does not follow an access");
    end
    if ($test$plusargs("OF_DFFRAM_DEAD")) begin
      // (a path marked OF_<name>_FF is a memory of flip-flops: left alone)
`ifndef OF_IMEM_LO_FF
      force `OHM_CHIP.`OF_IMEM_LO .Do0 = deadval; n_dead = n_dead + 1;
`endif
`ifndef OF_IMEM_HI_FF
      force `OHM_CHIP.`OF_IMEM_HI .Do0 = deadval; n_dead = n_dead + 1;
`endif
`ifndef OF_DMEM_FF
`ifdef OF_DMEM
      force `OHM_CHIP.`OF_DMEM .Do0 = deadval; n_dead = n_dead + 1;
`endif
`endif
`ifdef OF_DMEM_LO
      force `OHM_CHIP.`OF_DMEM_LO .Do0 = deadval; n_dead = n_dead + 1;
`endif
`ifdef OF_DMEM_HI
      force `OHM_CHIP.`OF_DMEM_HI .Do0 = deadval; n_dead = n_dead + 1;
`endif
`ifndef OF_EXPRAM_L_FF
      force `OHM_CHIP.`OF_EXPRAM_L .Do0 = deadval; n_dead = n_dead + 1;
`endif
`ifndef OF_EXPRAM_H_FF
      force `OHM_CHIP.`OF_EXPRAM_H .Do0 = deadval; n_dead = n_dead + 1;
`endif
      $display("[HARDEN] every DFFRAM block (%0d of them) reads %08h from time 0", n_dead, deadval);
    end
  end

  // RDATA unknown except in the cycle after an access
`define OHM_IDLE_X(W, q) \
  reg q = 1'b0, q``_w = 1'b0; \
  always @(posedge W.CLK) begin q <= (W.CS === 1'b1); q``_w <= (W.CS === 1'b1) && (W.WREN !== 4'b0); end \
  always @(q or q``_w or idle_x or access_x or write_x) \
    if ((idle_x && !q) || (access_x && q) || (write_x && q``_w)) force W.RDATA = 32'bx; else release W.RDATA;
  `OHM_IDLE_X(`OHM_IMEM, q_imem)
  `OHM_IDLE_X(`OHM_DMEM, q_dmem)
  `OHM_IDLE_X(`OHM_EXPL, q_expl)
  `OHM_IDLE_X(`OHM_EXPH, q_exph)

  // which bytes have been written; reads of a word none of whose bytes has been
  reg [3:0]  imem_wr [0:1023];
  reg [3:0]  dmem_wr [0:255];
  integer    k, n_unw_imem = 0, n_unw_dmem = 0, n_part_imem = 0, n_part_dmem = 0;
  initial begin
    for (k = 0; k < 1024; k = k + 1) imem_wr[k] = 4'b0;
    for (k = 0; k < 256; k = k + 1) dmem_wr[k] = 4'b0;
  end
  // (a bench that preloads a memory by the back door has written it)
  task preloaded_imem; begin for (k = 0; k < 1024; k = k + 1) imem_wr[k] = 4'hF; end endtask
  initial if ($test$plusargs("OF_IMEM_PRELOADED")) preloaded_imem;
  wire remap = `OHM_SYS.SYSIO_REMAP_CTRL;
  always @(posedge `OHM_IMEM.CLK) begin
    if (`OHM_IMEM.CS === 1'b1) begin
      if (`OHM_IMEM.WREN !== 4'b0) imem_wr[`OHM_IMEM.ADDR[11:2]] = imem_wr[`OHM_IMEM.ADDR[11:2]] | `OHM_IMEM.WREN;
      else if (imem_wr[`OHM_IMEM.ADDR[11:2]] == 4'b0) begin
        n_unw_imem = n_unw_imem + 1;
        if (n_unw_imem <= 6) $display("[HARDEN] unwritten: instruction memory word %0d read at %0t (REMAP %b)", `OHM_IMEM.ADDR[11:2], $time, remap);
      end else if (imem_wr[`OHM_IMEM.ADDR[11:2]] != 4'hF) n_part_imem = n_part_imem + 1;
    end
    if (`OHM_DMEM.CS === 1'b1) begin
      if (`OHM_DMEM.WREN !== 4'b0) dmem_wr[`OHM_DMEM.ADDR[9:2]] = dmem_wr[`OHM_DMEM.ADDR[9:2]] | `OHM_DMEM.WREN;
      else if (dmem_wr[`OHM_DMEM.ADDR[9:2]] == 4'b0) begin
        n_unw_dmem = n_unw_dmem + 1;
        if (n_unw_dmem <= 6) $display("[HARDEN] unwritten: data memory word %0d read at %0t (REMAP %b)", `OHM_DMEM.ADDR[9:2], $time, remap);
      end else if (dmem_wr[`OHM_DMEM.ADDR[9:2]] != 4'hF) n_part_dmem = n_part_dmem + 1;
    end
  end
  // the data memory's written words as ranges: when the boot ROM hands over
  // (REMAP falls) and at the end. The top range is the stack.
  // (a function: a final block may not call a task)
  function automatic void dmem_ranges(input string when_);
    integer a, b;
    begin
      $write("[HARDEN] data memory words written, %0s:", when_);
      a = -1;
      for (b = 0; b <= 256; b = b + 1) begin
        if (b < 256 && dmem_wr[b] != 4'b0) begin if (a < 0) a = b; end
        else if (a >= 0) begin $write(" %0d-%0d", a, b - 1); a = -1; end
      end
      $write("\n");
    end
  endfunction
  always @(negedge remap) if ($time > 0) dmem_ranges("when REMAP fell");

  always @(posedge `OHM_IMEM.CLK) begin
    if (`OHM_IMEM.CS === 1'b1) begin if (`OHM_IMEM.ADDR[11]) n_imem_hi = n_imem_hi + 1; else n_imem_lo = n_imem_lo + 1; end
    if (`OHM_EXPL.CS === 1'b1) n_expl = n_expl + 1;
    if (`OHM_EXPH.CS === 1'b1) n_exph = n_exph + 1;
    if (`OHM_DMEM.CS === 1'b1) begin
      n_dmem = n_dmem + 1;
      dmem_words[`OHM_DMEM.ADDR[9:8]] = dmem_words[`OHM_DMEM.ADDR[9:8]] + 1;
      if (`OHM_DMEM.WREN != 4'b0) begin
        // word 0 is the boot ROM's skip word, not the stack
        if (`OHM_DMEM.ADDR[9:2] != 0 && `OHM_DMEM.ADDR[9:2] < dmem_low_wr) dmem_low_wr = `OHM_DMEM.ADDR[9:2];
      end else if (`OHM_DMEM.ADDR[9:2] != 0 && `OHM_DMEM.ADDR[9:2] < dmem_low_rd) dmem_low_rd = `OHM_DMEM.ADDR[9:2];
    end
  end
  final begin
    $display("[HARDEN] accesses: instruction memory lower half %0d, upper half %0d; data memory %0d; expansion RAM L %0d, H %0d",
             n_imem_lo, n_imem_hi, n_dmem, n_expl, n_exph);
    $display("[HARDEN] data memory, accesses by quarter (words 0-63, 64-127, 128-191, 192-255): %0d %0d %0d %0d",
             dmem_words[0], dmem_words[1], dmem_words[2], dmem_words[3]);
    $display("[HARDEN] data memory, word 0 apart: lowest word written %0d (%0d bytes from the top), lowest word read %0d",
             dmem_low_wr, 1024 - 4 * dmem_low_wr, dmem_low_rd);
    dmem_ranges("at the end");
    $display("[HARDEN] reads of a word no byte of which had been written: instruction memory %0d, data memory %0d (some bytes written: %0d, %0d)",
             n_unw_imem, n_unw_dmem, n_part_imem, n_part_dmem);
  end
endmodule
