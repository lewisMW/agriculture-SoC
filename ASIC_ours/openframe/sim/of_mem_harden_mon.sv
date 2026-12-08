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
//   +OF_ACCESS_X      the negative control of +OF_IDLE_X: RDATA is unknown in
//                     the cycle AFTER each access instead. Nothing can run.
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
  reg        idle_x, access_x;
  integer    n_imem_lo = 0, n_imem_hi = 0, n_dmem = 0, n_expl = 0, n_exph = 0;
  integer    dmem_low_wr = 256, dmem_low_rd = 256;
  integer    dmem_words [0:3];          // accesses by quarter of the data memory
  initial begin
    dmem_words[0] = 0; dmem_words[1] = 0; dmem_words[2] = 0; dmem_words[3] = 0;
    deadval = 32'h0; idle_x = 1'b0; access_x = 1'b0;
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
`ifdef OF_IMEM_LO_FF
      $display("[HARDEN] the instruction memory's lower half is flip-flops: not held");
`else
      force `OHM_CHIP.`OF_IMEM_LO .Do0 = deadval;
`endif
      force `OHM_CHIP.`OF_IMEM_HI .Do0 = deadval;
`ifdef OF_DMEM
      force `OHM_CHIP.`OF_DMEM .Do0 = deadval;
`endif
`ifdef OF_DMEM_LO
      force `OHM_CHIP.`OF_DMEM_LO .Do0 = deadval;
`endif
`ifdef OF_DMEM_HI
      force `OHM_CHIP.`OF_DMEM_HI .Do0 = deadval;
`endif
      force `OHM_CHIP.`OF_EXPRAM_L .Do0 = deadval;
      force `OHM_CHIP.`OF_EXPRAM_H .Do0 = deadval;
      $display("[HARDEN] every DFFRAM block reads %08h from time 0", deadval);
    end
  end

  // RDATA unknown except in the cycle after an access
`define OHM_IDLE_X(W, q) \
  reg q = 1'b0; \
  always @(posedge W.CLK) q <= (W.CS === 1'b1); \
  always @(q or idle_x or access_x) if ((idle_x && !q) || (access_x && q)) force W.RDATA = 32'bx; else release W.RDATA;
  `OHM_IDLE_X(`OHM_IMEM, q_imem)
  `OHM_IDLE_X(`OHM_DMEM, q_dmem)
  `OHM_IDLE_X(`OHM_EXPL, q_expl)
  `OHM_IDLE_X(`OHM_EXPH, q_exph)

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
  end
endmodule
