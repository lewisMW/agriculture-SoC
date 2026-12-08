// =====================================================================
// of_dead_mem.sv -- memory blocks that do not work, and a start without the boot
// ROM, for sim/run_board_sim.sh DEADMEM= and ROMLESS=1 (a second top module
// beside the SoC Labs testbench; it reaches into the design by name; RTL and
// gate level, the blocks as models or as their gate netlists).
//
// Plusargs:
//   +OF_KILL_DMEM, +OF_KILL_IMEM_HI, +OF_KILL_IMEM_LO, +OF_KILL_EXPRAM (both)
//        that block's read data (Do0) is forced to +OF_DEADVAL=<hex> (default 0)
//        from time 0: a block that does not work. Where the data memory is two
//        blocks (the path macros OF_DMEM_LO and OF_DMEM_HI in place of OF_DMEM)
//        +OF_KILL_DMEM kills both, +OF_KILL_DLO and +OF_KILL_DHI one each.
//        Only the pre-hardened blocks are killed: flip-flops that stand in for
//        part of a memory keep working, which is the point of them. A block
//        the design does not have (its path macro is not defined: that part
//        of the memory is flip-flops) is reported as absent, not killed;
//   +OF_STUCK31_DMEM, +OF_STUCK31_DLO, +OF_STUCK31_DHI
//        bit 31 of that data-memory block's read data is held at 0 from time 0
//        (the rest works; +OF_STUCK31_DMEM also where the whole data memory is
//        flip-flops: there it is a control of the test, not a dead block): a
//        fault a program survives (its stack holds no word
//        with that bit set) and a memory test must find. The negative control
//        of of_mem_test's data-memory ranges;
//   +OF_ROMLESS
//        the remap control is held at 0 from time 0, so that the processor
//        takes its stack pointer and first instruction from the image in the
//        instruction memory (preloaded by the frame model) and never runs the
//        boot ROM: the state a debug probe leaves when it starts a program
//        without the ROM (halt, load the image at 0, write 0 to REMAP at
//        0x4001F000, set SP and PC from the image's first two words, resume).
//        The SWD path itself is not simulated.
//   +OF_XIP_HANDOVER
//        (RTL only) the flash read block's hand-over bit (rtl/of_xip_flash.v) is
//        set as the system reset ends: the probe's write of 0x58495001 to
//        0x78000000 before it starts a program that runs straight from the
//        flash. With +OF_ROMLESS and the program's stack pointer and entry in
//        the instruction memory's first two words (run_gl_sim.sh FLASH=xip)
//        that is the probe's start of such a program: register, stack pointer,
//        program counter.
// =====================================================================
`timescale 1ns/1ps
`ifndef OF_GL_PATHS_VH
`define OF_GL_PATHS_VH
`include "openframe_gl_paths.vh"
`endif

module of_dead_mem;
`define ODM_CHIP nanosoc_tb.u_nanosoc_chip_pads
  reg [31:0] deadval;
  initial begin
    deadval = 32'h0;
    if ($value$plusargs("OF_DEADVAL=%h", deadval)) ;
`ifdef OF_DMEM
    if ($test$plusargs("OF_KILL_DMEM")) begin
  `ifdef OF_DMEM_FF
      $display("[DEADMEM] ABSENT: the data memory has no block (flip-flops)");
  `else
      force `ODM_CHIP.`OF_DMEM .Do0 = deadval;
      $display("[DEADMEM] the data memory reads %08h", deadval);
  `endif
    end
`else
    if ($test$plusargs("OF_KILL_DMEM") || $test$plusargs("OF_KILL_DLO")) begin
  `ifdef OF_DMEM_LO
      force `ODM_CHIP.`OF_DMEM_LO .Do0 = deadval;
      $display("[DEADMEM] the data memory's lower block reads %08h", deadval);
  `else
      $display("[DEADMEM] ABSENT: the data memory has no lower block (flip-flops)");
  `endif
    end
    if ($test$plusargs("OF_KILL_DMEM") || $test$plusargs("OF_KILL_DHI")) begin
  `ifdef OF_DMEM_HI
      force `ODM_CHIP.`OF_DMEM_HI .Do0 = deadval;
      $display("[DEADMEM] the data memory's upper block reads %08h", deadval);
  `else
      $display("[DEADMEM] ABSENT: the data memory has no upper block (flip-flops)");
  `endif
    end
`endif
    // (a memory the runner marks OF_<name>_FF is flip-flops under a block's pins: not a
    // pre-hardened block, so it is not killed)
    if ($test$plusargs("OF_KILL_IMEM_LO")) begin
`ifdef OF_IMEM_LO_FF
      $display("[DEADMEM] ABSENT: the instruction memory has no lower block (flip-flops)");
`elsif OF_IMEM_LO
      force `ODM_CHIP.`OF_IMEM_LO .Do0 = deadval;
      $display("[DEADMEM] the instruction memory's lower block reads %08h", deadval);
`else
      $display("[DEADMEM] ABSENT: the instruction memory has no lower block (flip-flops)");
`endif
    end
    if ($test$plusargs("OF_KILL_IMEM_HI")) begin
`ifdef OF_IMEM_HI_FF
      $display("[DEADMEM] ABSENT: the instruction memory has no upper block (flip-flops)");
`elsif OF_IMEM_HI
      force `ODM_CHIP.`OF_IMEM_HI .Do0 = deadval;
      $display("[DEADMEM] the instruction memory's upper block reads %08h", deadval);
`else
      $display("[DEADMEM] ABSENT: the instruction memory has no upper block (flip-flops)");
`endif
    end
    if ($test$plusargs("OF_KILL_EXPRAM")) begin
`ifdef OF_EXPRAM_L_FF
      $display("[DEADMEM] ABSENT: the expansion RAMs have no block (flip-flops)");
`elsif OF_EXPRAM_L
      force `ODM_CHIP.`OF_EXPRAM_L .Do0 = deadval;
      force `ODM_CHIP.`OF_EXPRAM_H .Do0 = deadval;
      $display("[DEADMEM] both expansion RAMs read %08h", deadval);
`else
      $display("[DEADMEM] ABSENT: the expansion RAMs have no block (flip-flops)");
`endif
    end
`ifdef OF_DMEM
    if ($test$plusargs("OF_STUCK31_DMEM")) begin
      force `ODM_CHIP.`OF_DMEM .Do0[31] = 1'b0;
      $display("[DEADMEM] bit 31 of the data memory's read data is stuck at 0");
    end
`endif
`ifdef OF_DMEM_LO
    if ($test$plusargs("OF_STUCK31_DLO")) begin
      force `ODM_CHIP.`OF_DMEM_LO .Do0[31] = 1'b0;
      $display("[DEADMEM] bit 31 of the data memory's lower block's read data is stuck at 0");
    end
`endif
`ifdef OF_DMEM_HI
    if ($test$plusargs("OF_STUCK31_DHI")) begin
      force `ODM_CHIP.`OF_DMEM_HI .Do0[31] = 1'b0;
      $display("[DEADMEM] bit 31 of the data memory's upper block's read data is stuck at 0");
    end
`endif
`ifdef OF_RTL_SIM
    // (an RTL name: a netlist has no such hierarchy, and run_board_sim.sh asks for RTL=1)
    if ($test$plusargs("OF_ROMLESS")) begin
      force `ODM_CHIP.u_openframe.u_nanosoc_chip.u_system.SYSIO_REMAP_CTRL = 1'b0;
      $display("[DEADMEM] start without the boot ROM: remap held at 0, the image's own vectors");
    end
`endif
  end
// (compiled only when run_board_sim.sh asks for the hand-over, OF_DEADMEM_XIP: a design
// with the flash read block switched off has no g_xip, and every other run of this
// module, the dead-memory controls among them, must still elaborate there)
`ifdef OF_DEADMEM_XIP
`define ODM_ACC `ODM_CHIP.u_openframe.u_nanosoc_chip.u_system.u_ss_expansion.u_region_exp.u_ss_accelerator
  initial if ($test$plusargs("OF_XIP_HANDOVER")) begin
    @(posedge `ODM_ACC.HRESETn);
    force `ODM_ACC.g_xip.u_xip_flash.en = 1'b1;
    repeat (2) @(posedge `ODM_ACC.HCLK);
    release `ODM_ACC.g_xip.u_xip_flash.en;
    $display("[DEADMEM] the flash's pads handed to the flash read block at %0t, as a probe's write does", $time);
  end
`endif
  // what the boot ROM did with the flash, for the dead-memory verdicts
  final $display("[DEADMEM] at the end: the flash was read %0d times", `ODM_CHIP.u_flash.reads);
endmodule
