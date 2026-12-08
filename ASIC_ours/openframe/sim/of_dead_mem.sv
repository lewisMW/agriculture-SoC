// =====================================================================
// of_dead_mem.sv -- memory blocks that do not work, and a start without the boot
// ROM, for sim/run_board_sim.sh ROMLESS=1 (a second top module beside the SoC
// Labs testbench; it reaches into the design by name).
//
// The dead blocks work on a netlist as well (the blocks' paths come from
// openframe_gl_paths.vh); +OF_ROMLESS and +OF_XIP_HANDOVER name signals of the RTL
// and exist only with OF_RTL_SIM.
// Plusargs:
//   +OF_KILL_DMEM, +OF_KILL_IMEM_HI, +OF_KILL_IMEM_LO, +OF_KILL_EXPRAM (both)
//        that block's read data (Do0) is forced to +OF_DEADVAL=<hex> (default 0)
//        from time 0: a block that does not work;
//   +OF_ROMLESS
//        the remap control is held at 0 from time 0, so that the processor
//        takes its stack pointer and first instruction from the image in the
//        instruction memory (preloaded by the frame model) and never runs the
//        boot ROM: the state a debug probe leaves when it starts a program
//        without the ROM (halt, load the image at 0, write 0 to REMAP at
//        0x4001F000, set SP and PC from the image's first two words, resume).
//        The SWD path itself is not simulated.
//   +OF_XIP_HANDOVER
//        the flash read block's hand-over bit (rtl/of_xip_flash.v) is set as the
//        system reset ends: the probe's write of 0x58495001 to 0x78000000 before
//        it starts a program that runs straight from the flash. With +OF_ROMLESS
//        and the program's stack pointer and entry in the instruction memory's
//        first two words (run_gl_sim.sh FLASH=xip) that is the probe's start of
//        such a program: register, stack pointer, program counter.
// =====================================================================
`timescale 1ns/1ps
`ifndef OF_EXPRAM_L
`include "openframe_gl_paths.vh"
`endif

module of_dead_mem;
`define ODM_CHIP nanosoc_tb.u_nanosoc_chip_pads
  reg [31:0] deadval;
  initial begin
    deadval = 32'h0;
    if ($value$plusargs("OF_DEADVAL=%h", deadval)) ;
    // A memory is killed in its pre-hardened blocks only. With the memory wrapper's hardening switches a
    // memory is one block, two, or part or all flip-flops (openframe_gl_paths.vh: OF_DMEM or OF_DMEM_LO and
    // OF_DMEM_HI; OF_<name>_FF marks a memory that is flip-flops and has no block): the flip-flops go on working.
    if ($test$plusargs("OF_KILL_DMEM")) begin
`ifdef OF_DMEM_FF
      $display("[DEADMEM] the data memory is flip-flops (no block): its 0 blocks read %08h", deadval);
`else
`ifdef OF_DMEM
      force `ODM_CHIP.`OF_DMEM .Do0 = deadval;
`endif
`ifdef OF_DMEM_LO
      force `ODM_CHIP.`OF_DMEM_LO .Do0 = deadval;
`endif
`ifdef OF_DMEM_HI
      force `ODM_CHIP.`OF_DMEM_HI .Do0 = deadval;
`endif
      $display("[DEADMEM] the data memory's blocks read %08h", deadval);
`endif
    end
    if ($test$plusargs("OF_KILL_IMEM_LO")) begin
`ifdef OF_IMEM_LO_FF
      $display("[DEADMEM] the instruction memory's lower half is flip-flops (no block): its 0 blocks read %08h", deadval);
`else
      force `ODM_CHIP.`OF_IMEM_LO .Do0 = deadval;
      $display("[DEADMEM] the instruction memory's lower block reads %08h", deadval);
`endif
    end
    if ($test$plusargs("OF_KILL_IMEM_HI")) begin
`ifdef OF_IMEM_HI_FF
      $display("[DEADMEM] the instruction memory's upper half is flip-flops (no block): its 0 blocks read %08h", deadval);
`else
      force `ODM_CHIP.`OF_IMEM_HI .Do0 = deadval;
      $display("[DEADMEM] the instruction memory's upper block reads %08h", deadval);
`endif
    end
    if ($test$plusargs("OF_KILL_EXPRAM")) begin
`ifdef OF_EXPRAM_L_FF
      $display("[DEADMEM] the expansion RAMs are flip-flops (no block): their 0 blocks read %08h", deadval);
`else
      force `ODM_CHIP.`OF_EXPRAM_L .Do0 = deadval;
      force `ODM_CHIP.`OF_EXPRAM_H .Do0 = deadval;
      $display("[DEADMEM] both expansion RAMs read %08h", deadval);
`endif
    end
`ifdef OF_RTL_SIM
    if ($test$plusargs("OF_ROMLESS")) begin
      force `ODM_CHIP.u_openframe.u_nanosoc_chip.u_system.SYSIO_REMAP_CTRL = 1'b0;
      $display("[DEADMEM] start without the boot ROM: remap held at 0, the image's own vectors");
    end
`endif
  end
`ifdef OF_RTL_SIM
`define ODM_ACC `ODM_CHIP.u_openframe.u_nanosoc_chip.u_system.u_ss_expansion.u_region_exp.u_ss_accelerator
  initial if ($test$plusargs("OF_XIP_HANDOVER")) begin
    @(posedge `ODM_ACC.HRESETn);
    force `ODM_ACC.g_xip.u_xip_flash.en = 1'b1;
    repeat (2) @(posedge `ODM_ACC.HCLK);
    release `ODM_ACC.g_xip.u_xip_flash.en;
    $display("[DEADMEM] the flash's pads handed to the flash read block at %0t, as a probe's write does", $time);
  end
`endif
endmodule
