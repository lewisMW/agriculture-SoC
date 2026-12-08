// =====================================================================
// of_no_tarmac.v -- the processor's instruction trace of the testbench
// (tarmac1.log, written when USE_TARMAC is defined, which the SoC Labs
// simulation set-up does on the simulator's command line): OFF in the
// OpenFrame runs unless OF_TARMAC is defined (sim/run_gl_sim.sh TARMAC=1).
//
// The trace is one or more lines of text for every instruction the processor
// executes: 12 MB for hello, over 100 MB for a board run (and 3 s of hello's
// 25). Nothing in these benches reads it. This file is the first source of
// both file lists (openframe_gl.flist, openframe_rtl.flist), so the macro is
// gone before the testbench is compiled.
// =====================================================================
`ifndef OF_TARMAC
`undef USE_TARMAC
`endif
