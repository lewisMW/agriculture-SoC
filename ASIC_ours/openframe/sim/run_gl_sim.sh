#!/bin/bash
# =====================================================================
# run_gl_sim.sh -- gate-level simulation of the OpenFrame wrapper with the
# SoC Labs testbench and Xcelium.
#
# Usage: ./run_gl_sim.sh <netlist_dir> <run_dir> [TESTNAME] [sdf]
#   <netlist_dir>  output of write_sim_netlist.tcl (openframe_project_wrapper.sim.v, .sim.sdf)
#   <run_dir>      simulation output, <run_dir>/<TESTNAME>/ (outside the repo)
#   TESTNAME       a test in nanosoc_tech/testcodes (default hello)
#   sdf            annotate the netlist's delays (default: unit-delay cells, no timing),
#                  at the corner SDF_CORNER names: slow (default), typical or fast.
#                  The testbench's clock is then 50 ns, the period the design is
#                  constrained to (CLK_HALF_NS=25; the variable also works without
#                  sdf). The testbench's own generator is fixed at 20 ns, so a copy
#                  of the testbench with that one delay changed is made in the run
#                  directory. Timing violations do not corrupt state (xrun
#                  -nonotifier): inputs from the testbench are asynchronous to the
#                  clock, and static timing analysis is the sign-off for setup and
#                  hold. XRUN_OPTS adds to or replaces that option. They are judged
#                  (timing_violation_judge.py): one at the first stage of a
#                  synchroniser fed only by input ports passes, any other fails.
# Env: TIMEOUT_NS ends a run that never reaches the end of the test (default: 3300000,
#      or with FLASH set 6,000,000 clock cycles, which is time for a 4 kbyte program
#      to be copied from the flash three times; less for the scenarios in which the
#      ROM stops, whose runs always end this way);
#      HEARTBEAT_NS=<n> prints the simulation time every n ns;
#      PADLOG=1 logs every change on the host-link pads to padlog.txt;
#      MAKE_ARGS adds make variables: the project's own tests (nanosoc/system/testcodes)
#      need MAKE_ARGS=TOOL_CHAIN=gcc;
#      MEM_GATES=1 simulates ChipFoundry's pre-hardened DFFRAM blocks as their gate
#      netlists (OL-DFFRAM hdl/gl) and not as models, and with sdf gives each block
#      ChipFoundry's SDF for the same corner: every latch, clock gate and tri-state
#      line of the memories is then in the simulation with its delays. Needs the
#      netlists and SDF files (../fetch_dffram.sh --sim). The program is put into
#      the instruction memory's latches by deposit (dffram_gl_preload.py);
#      SW_DEFS="<NAME> ..." (with SMALL_SW=1) builds the test program with -D<NAME>:
#      SW_DEFS=OF_ADC2ND_QUICK is the short of_adc2nd_test for runs with delays;
#      SMALL_SW=1 builds the test program with gcc for size (newlib-nano, unused
#      sections dropped, ../sw/small_puts.c) and for the real memory sizes
#      (../sw/openframe.ld: 4 kbyte and 1 kbyte, the stack at the top of the data
#      memory), and implies TOOL_CHAIN=gcc: a program built the default way is
#      12 kbyte and does not fit the instruction memory; OF_LD=<linker script>
#      replaces ../sw/openframe.ld (../sw/openframe_expram.ld: a program for a
#      chip whose data memory does not work);
#      RTL=1 simulates the wrapper's RTL in the same frame model and testbench, in
#      place of a netlist (<netlist_dir> is then not used: give -). The sources are
#      the ones synthesis reads (make flist_genus_nanosoc, genus_flist_to_xrun.py),
#      with the OpenFrame boot ROM built from ../sw/bootrom and ChipFoundry's
#      pre-hardened DFFRAM blocks as models. The run stops if the ROM built is not
#      the reference image (../sw/bootrom/of_bootrom.ref, make check there), unless
#      BOOTROM_UNCHECKED=1: for trying a change to the ROM;
#      FLASH= where the program is and what the boot ROM is to do with the board's
#      flash (spiflash_model.v). The run fails unless the ROM prints the line given:
#        (unset)  flash erased, program preloaded, and the host's skip word in
#                 the data memory: what a host leaves behind when it has loaded
#                 a program. The ROM does not look at the flash
#                                                          "flash: skipped, host"
#        blank    flash erased, program preloaded, no skip word: the ROM looks at
#                 the flash three times, 200,000 clock cycles apart, before it
#                 starts the program                       "flash: no image"
#        boot     program in the flash only                "flash: loaded"
#        prog     as boot, but the flash starts erased and is first written
#                 through the chip with FLASH_PROG high    "flash: loaded"
#                 (FLASH_TOOL=1: with the programming tool's own SPI transfers,
#                 sw/flashprog.py --trace, in place of the bench's)
#        skip     program in the flash and preloaded, and the host's skip word
#                 in the data memory                       "flash: skipped, host"
#        staleskip  as boot, with the host's skip word left in the data memory
#                 from some earlier time and nothing in the instruction memory
#                 (IMEM_VECTORS, as for none). The ROM must load from the flash
#                 and must not leave the word behind: the reset pin is pulsed
#                 as the program starts (PINRESET=remap0, so RTL=1), and the ROM
#                 must load from the flash again            "flash: loaded"
#        badsum   as boot with one byte of the image wrong: the ROM must read
#                 three times, stop and go on saying so ("flash: BAD SUM, stopped"
#                 at least twice), so the test's pass line must NOT appear;
#        swapped  as badsum, but the image's third and fourth words (two
#                 exception vectors, which the test programs never use) have
#                 changed places: a plain sum would not notice;
#        memfault as boot, but one bit of one word of the instruction memory
#                 does not take what is written. MEMFAULT="<word> [<bit>]" names
#                 it: word a number, "last" or "last-1" (of the image); the bit
#                 by default the highest that is 1 in that word of the image,
#                 and it is held at the other value. Default "1 0". The ROM must
#                 notice when it reads the memory back, stop and go on saying
#                 so ("memory: BAD SUM, stopped" at least twice), and with RTL=1
#                 the memory's word 0 must be 0 when it has stopped;
#        busy     as boot, but for the first FLASH_BUSY_NS (default 250,000 clock
#                 cycles) the flash is busy, as after an erase or a program
#                 command, and answers nothing: the ROM's first two looks find
#                 no image, the third must              "flash: loaded"
#        glitch   as boot, but the first read of the flash comes back with one
#                 bit wrong (FLASH_BAD_ADDR: the byte's address in the flash,
#                 default 20, in the program; below 16 it is in the header):
#                 the ROM must read again                  "flash: loaded"
#        none     flash erased and no program anywhere: the instruction memory
#                 is not preloaded, and its first two words are given the values
#                 IMEM_VECTORS names (two hex words, default "ffffffff ffffffff")
#                 where the memory would be unknown. The ROM must not start
#                 anything: it stops and goes on saying so ("flash: no image,
#                 memory: no program, stopped" at least twice);
#        upload   as none, and the testbench loads the program over the host
#                 link (ADP's U command) and resets the system with ADP's reset
#                 bit, as a host does (the testbench's FAST_LOAD parameter set
#                 to 0: the other runs have FAST_SIM, which skips that upload).
#                 The ROM must then start it                "flash: no image"
#                 (the program's hex must be one byte a line: not SMALL_SW)
#        rescue   the flash holds the image with one byte wrong, as for badsum,
#                 and the ROM stops. The host (an ADP command file, host.cmd in
#                 the run directory) waits until the ROM has stopped (it polls
#                 REMAP until it reads 0), loads the program over the host link,
#                 writes the skip word to 0x30000000 and resets with ADP's reset
#                 bit: the ROM must start it          "flash: skipped, host";
#        xip      the flash holds only the program, linked to run straight from
#                 it (../sw/openframe_xip.ld, the default linker script here;
#                 mkflashimg.py --xip; needs SMALL_SW=1). Nothing is in the
#                 instruction memory but its first two words, which are given
#                 the program's stack pointer and entry (they matter only to a
#                 start without the boot ROM, run_board_sim.sh ROMLESS=1). The
#                 ROM finds no ordinary image and no program in the memory, and
#                 must start the one in the flash         "flash: in place";
#      XIP_TEST=<program> (with FLASH=boot and the like, and SMALL_SW=1) a second
#      program, linked with ../sw/openframe_xip.ld, is put into the flash beside
#      the first (mkflashimg.py --xip): the one the boot ROM runs straight from
#      the flash where it cannot start the first (with FLASH=prog FLASH_TOOL=1
#      the programming tool writes both, flashprog.py --xip);
#      XIP_EXPECT=1 says that the ROM must do so in this run: the line the run
#      needs is then "flash: in place" (and the flash program's own pass line);
#      XIP_LD=<script> links it with
#      another script of ../sw (openframe_xip_ff.ld: its data and stack in the
#      data memory's flip-flop part); XIP_BAD=1 (with XIP_TEST, or with
#      FLASH=xip) then makes one bit of that program wrong in the flash: the
#      ROM must not start it;
#      FLASH_ASLEEP=1 (with FLASH set) starts the flash in its deep power-down, as
#      a program that put it there leaves it at a reset without a power cycle;
#      FLASH_TRES1_NS=<n> is then the time the part takes to wake after 0xAB
#      (default 3,000 ns: the W25Q32JV's 3 us; the ROM waits 40 us at 10 MHz);
#      FLASH_GONE=<0|1> no flash on the board (of_xip_board.sv): its data line
#      reads the level given, whatever the chip asks;
#      ROM_TIMES=1 (RTL) prints, in clock cycles from the end of reset, when the
#      ROM first selects the flash, each of its looks, and when REMAP falls: for
#      comparing two boot ROMs to the cycle;
#      DEADMEM="<blocks>" holds the read data of memory blocks at 0 from time 0
#      (of_dead_mem.sv; any of dmem imem_lo imem_hi expram dlo dhi, separated by
#      spaces or commas): a chip whose blocks do not work, under the host
#      testbench. run_board_sim.sh has the same option and passes it its own way;
#      FLASH_TINY=1 (with FLASH set) puts a 12-byte program in the flash in place
#      of the test's: for scenarios in which the ROM must not start anything, or
#      in which only the ROM's own lines matter (the program is a branch to
#      itself and prints nothing), so that the three reads take 36 bytes' time;
#      BOARD=1 holds the mode strap high with the host still connected: FT1248
#      and UART2, the board's setting. UART2's pad is decoded (of_boot_mon in
#      spiflash_model.v, 260 clock cycles a bit), and the run also fails unless the
#      ROM's lines arrive whole there: "nanosoc OpenFrame boot", the FLASH line,
#      and "REMAP->IMEM0" where a program is started from the instruction memory
#      (a program run in place from the flash has "flash: in place" as the ROM's
#      last line, and a remap line then fails the run). A design with the second
#      sensing peripheral runs this way unless HOSTIO4=1;
#      HOSTIO4=1 (a design with the second sensing peripheral, whose strap is pad 33)
#      leaves the strap to the testbench's pull-down: HOSTIO4, the testbench's HOSTIO4
#      host, as a design without that peripheral runs by default;
#      PINRESET=<ns> pulses the reset pin at that time, PINRESET=remap0 when REMAP
#      falls for the first time (the ROM starts a program, or stops). With
#      FLASH=skip the ROM must then load from the flash: the skip word counts once;
#      DBGRESET=<ns> or remap0 does the same with the processor's reset request,
#      which is what a debugger's reset is (remap0: 100,000 clock cycles after
#      REMAP falls, when a ROM that has stopped has said so and waits). It is for
#      moments when the instruction
#      memory does not hold a whole program that the ROM has accepted (in the
#      middle of the copy; after a stop): the run fails if the ROM then skips the
#      flash ("flash: skipped, warm reset"). remap0 and DBGRESET need RTL=1;
#      NOHOST=1 disconnects the host-link pads from the testbench (a board with
#      nothing on those header pins) and stalls the chip's stream port. Nothing
#      the chip prints is then seen; the run passes when the frame model sees
#      the processor fetch the program's first word. Use it with FLASH=boot;
#      NO_GLITCH_MON=1 leaves the ADC glitch monitor (adc_glitch_mon.sv) out;
#      TARMAC=1 turns the processor's instruction trace on (tarmac1.log in the run
#      directory, for debugging: a line or more of text for every instruction
#      executed: 12 MB for hello, over 100 MB for a board run). It is OFF by default here
#      (of_no_tarmac.v, the first source of both file lists), although the SoC
#      Labs set-up defines USE_TARMAC on the simulator's command line;
#      HARDEN="<X>=<n> ..." (RTL only) sets hardening switches of the memory
#      wrapper (../rtl/sl_sram_dffram.v, OF_HARDEN_<X>) for this run, e.g.
#      HARDEN="DMEM_128=0" or HARDEN="IMEM_FF=4096 DMEM_FF=1024 EXPRAM_FF=512"
#      (every memory flip-flops); without it the file's own values are
#      simulated. A netlist has what it was built with: its blocks are found
#      by name.
#      OF_EXPRAM_2K=0|1 (RTL only): the expansion memories at 512 byte or 2 kbyte
#      each for this run; without it config.tcl's of_expram_2k is simulated. A
#      netlist has the blocks it was built with (DFFRAM512x32 in the expansion
#      regions: 2 kbyte).
#
# The testbench is SoC Labs' nanosoc_tb_GATE.v, unchanged. The design under
# test is the module in nanosoc_chip_pads_openframe.v: the gate netlist inside a
# model of ChipFoundry's frame. Software build, ADP upload and the pass/fail
# message are those of the RTL simulation (make run_xr), so the two logs compare
# line for line.
# Prints the test's result lines and exits 0 only when the test passed, the
# frame model and the ADC macros' model reported no error, every ADC sample
# word the program printed holds codes its converters converted
# (adc_lane_check.py) and the glitch monitor counted nothing at the macros'
# inputs (adc_glitch_check.py).
# =====================================================================
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 2 ] || { sed -n '2,29p' "$0"; exit 2; }
TOP=openframe_project_wrapper
if [ -n "${RTL:-}" ]; then
    NET=
    [ "${4:-}" = sdf ] && { echo "RTL=1 has no SDF"; exit 2; }
    [ -n "${MEM_GATES:-}" ] && { echo "RTL=1 uses memory models (no MEM_GATES)"; exit 2; }
else
    NET="$(cd "$1" && pwd)" || exit 2
    [ -f "$NET/$TOP.sim.v" ] || { echo "no $TOP.sim.v in $NET (run write_sim_netlist.tcl)"; exit 2; }
fi
mkdir -p "$2"; RUN="$(cd "$2" && pwd)"
TEST="${3:-hello}"; MODE="${4:-}"

source "$SD/../Cadence/scripts/setup_env.sh" > /dev/null || { echo "environment setup failed"; exit 2; }
command -v xrun > /dev/null || { echo "xrun not on PATH"; exit 2; }

export OPENFRAME_DIR="$(cd "$SD/.." && pwd)"
export OPENFRAME_GL_NETLIST="$NET/$TOP.sim.v"
export OPENFRAME_PDK="${OPENFRAME_PDK:-/opt/pdk/sky130A}"
SRAM=sky130_sram_8kbyte_1rw_32x2048_8
export OPENFRAME_GL_NETLIST_DIR="$NET"
export OPENFRAME_SRAM_DIR="${OPENFRAME_SRAM_DIR:-${SRAM_ROOT:-/opt/pdk/sram_macros}/$SRAM}"
export OPENFRAME_GL_RUN="$RUN/$TEST"
mkdir -p "$OPENFRAME_GL_RUN"

# Which memories the netlist has, and their instance names (escaped identifiers:
# each ends at a space). openframe_gl_paths.vh gives the frame model the names;
# openframe_mem_model.v pulls in the matching simulation model.
inst () { grep -o -E "^ *$1 +\\\\[^ ]*$2[^ ]* " "$OPENFRAME_GL_NETLIST" | head -1 | awk '{print $2}'; }
if [ -n "${RTL:-}" ]; then
    MEMDEF=OF_MEM_DFFRAM; MEMMODEL="$SD/dffram_pg_models.v"; PAIRS=()
elif grep -q -E "^ *RAM1024 " "$OPENFRAME_GL_NETLIST"; then
    MEMDEF=OF_MEM_COMPILER; MEMMODEL="$SD/dffram_pg_models.v"
    PAIRS=("OF_IMEM:RAM1024:region_imem_0" "OF_DMEM:RAM512:region_dmem_0" "OF_EXPRAM_L:RAM512:region_expram_l" "OF_EXPRAM_H:RAM512:region_expram_h")
elif grep -q -E "^ *DFFRAM(512|256|128)x32 |g_(4k|1k|512)\\.u_ff[^ ]*RAM_reg\\[0\\]\\[0\\] " "$OPENFRAME_GL_NETLIST"; then
    # ChipFoundry's pre-hardened blocks, any of them replaced by flip-flops (the
    # memory wrapper's OF_HARDEN_*_FF switches, ../rtl/sl_sram_dffram.v). A block is
    # an instance with a model (PAIRS); a memory of flip-flops is flops among the
    # netlist's cells, reached through the back door ffram_gl_preload.py writes (FFMEM).
    MEMDEF=OF_MEM_DFFRAM; MEMMODEL="$SD/dffram_pg_models.v"; PAIRS=(); FFMEM=()
    has ()   { grep -q -E "^ *$1 +\\\\[^ ]*$2" "$OPENFRAME_GL_NETLIST"; }
    hasff () { grep -q -E "^ *sky130_fd_sc_hd__[a-z0-9_]+ +\\\\[^ ]*$1[^ ]*RAM_reg\\[0\\]\\[0\\] " "$OPENFRAME_GL_NETLIST"; }
    # mem <macro> <block's cell> <block's instance pattern> <flip-flops' instance pattern> <words>
    mem () {
        if has "$2" "$3"; then PAIRS+=("$1:$2:$3")
        elif hasff "$4"; then FFMEM+=("$1:$4:$5")
        else echo "the netlist has neither a $2 matching $3 nor flip-flops matching $4"; exit 2; fi
    }
    mem OF_IMEM_LO  DFFRAM512x32 'region_imem_0[^ ]*ram_lo' 'region_imem_0[^ ]*g_4k\.u_ff_lo' 512
    mem OF_IMEM_HI  DFFRAM512x32 'region_imem_0[^ ]*ram_hi' 'region_imem_0[^ ]*g_4k\.u_ff_hi' 512
    # the expansion memories: a 512 byte block each, or its flip-flops; or a 2 kbyte
    # block each (DFFRAM512x32 g_2k.u_ram: config.tcl's of_expram_2k)
    if has DFFRAM512x32 'region_expram_l'; then
        has DFFRAM512x32 'region_expram_h' || { echo "the netlist has a DFFRAM512x32 in expansion region L and none in H"; exit 2; }
        PAIRS+=("OF_EXPRAM_L:DFFRAM512x32:region_expram_l" "OF_EXPRAM_H:DFFRAM512x32:region_expram_h"); X2K=1
    else
        mem OF_EXPRAM_L DFFRAM128x32 'region_expram_l'          'region_expram_l[^ ]*g_512\.u_ff'  128
        mem OF_EXPRAM_H DFFRAM128x32 'region_expram_h'          'region_expram_h[^ ]*g_512\.u_ff'  128
    fi
    # the data memory: one 256-word block; two of 128 words (OF_HARDEN_DMEM_128), or
    # only the lower one under 128 words of flip-flops; or all flip-flops. (Flip-flops
    # at the top of a memory that still has a block are not reached by the frame model.)
    if has DFFRAM256x32 'region_dmem_0'; then PAIRS+=("OF_DMEM:DFFRAM256x32:region_dmem_0")
    elif has DFFRAM128x32 'region_dmem_0[^ ]*ram_lo'; then
        PAIRS+=("OF_DMEM_LO:DFFRAM128x32:region_dmem_0[^ ]*ram_lo")
        has DFFRAM128x32 'region_dmem_0[^ ]*ram_hi' && PAIRS+=("OF_DMEM_HI:DFFRAM128x32:region_dmem_0[^ ]*ram_hi")
    else mem OF_DMEM DFFRAM256x32 'region_dmem_0' 'region_dmem_0[^ ]*g_1k\.u_ff' 256; fi
else
    MEMDEF=OF_MEM_OPENRAM; MEMMODEL="$OPENFRAME_SRAM_DIR/$SRAM.v"
    PAIRS=("OF_IMEM:$SRAM:region_imem_0" "OF_DMEM:$SRAM:region_dmem_0" "OF_EXPRAM_L:$SRAM:region_expram_l" "OF_EXPRAM_H:$SRAM:region_expram_h")
fi
[ -f "$MEMMODEL" ] || { echo "no memory model $MEMMODEL"; exit 2; }
# The expansion memories' size: an RTL run takes it from config.tcl's of_expram_2k, or
# from OF_EXPRAM_2K=0|1 for this run; a netlist has the blocks it was built with (above).
if [ -n "${RTL:-}" ]; then
    X2K="${OF_EXPRAM_2K:-$(sed -n 's/^set of_expram_2k \([01]\)$/\1/p' "$SD/../Cadence/scripts/config.tcl" | head -1)}"
    case "$X2K" in 0|1) ;; *) echo "the expansion memories' size: OF_EXPRAM_2K or config.tcl's of_expram_2k must be 0 or 1 (got '$X2K')"; exit 2;; esac
else
    [ -n "${OF_EXPRAM_2K:-}" ] && { echo "OF_EXPRAM_2K needs RTL=1 (a netlist has the memories it was built with)"; exit 2; }
fi
[ "${X2K:-0}" = 1 ] || X2K=0
XAW=9; [ "$X2K" = 1 ] && XAW=11
echo "    expansion memories: $([ "$X2K" = 1 ] && echo "2 kbyte each (DFFRAM512x32 g_2k.u_ram)" || echo "512 byte each")"
# The second sensing peripheral (two converters of its own on pads 22/23 and
# 10/11; the switch OF_HARDEN_ADC2ND): a netlist has it or not; an RTL run takes
# it from config.tcl's adc_2nd, or from OF_ADC2ND=0|1 for this run.
if [ -n "${RTL:-}" ]; then
    A2ND="${OF_ADC2ND:-$(sed -n 's/^set adc_2nd \([0-9]*\).*/\1/p' "$SD/../Cadence/scripts/config.tcl" | head -1)}"
    # (config.tcl may have the switch on before the RTL has the peripheral: then there is none)
    if [ "$A2ND" = 1 ] && ! grep -q "g_adc2nd" "$SOCLABS_PROJECT_DIR/system/src/accelerator_subsystem.v"; then
        echo "    note: adc_2nd is 1 but accelerator_subsystem.v has no g_adc2nd: no second sensing peripheral in this RTL"
        A2ND=0
    fi
else
    [ -n "${OF_ADC2ND:-}" ] && { echo "OF_ADC2ND needs RTL=1 (a netlist has the peripherals it was built with)"; exit 2; }
    A2ND=0; grep -q -E "^ *sar_macro[a-z0-9_]* +\\\\[^ ]*sensor2_wrapper" "$OPENFRAME_GL_NETLIST" && A2ND=1
fi
[ "$A2ND" = 1 ] || A2ND=0
if [ -n "${HOSTIO4:-}" ] && [ -n "${BOARD:-}" ]; then
    echo "HOSTIO4=1 (the strap low) and BOARD=1 (the strap high) exclude each other"; exit 2
fi
if [ "$A2ND" = 1 ] && [ -z "${BOARD:-}" ] && [ -z "${HOSTIO4:-}" ]; then
    # With the second peripheral the mode strap is pad 33 (pad 11 is its converter's
    # input; in builds before the strap moved there it was tied high inside the chip).
    # Such runs are FT1248 + UART2, the strap open as on the board, as with BOARD=1;
    # HOSTIO4=1 runs them with the testbench's HOSTIO4 host and its pull-down on the
    # strap instead (a design whose strap is tied high then fails: the host and the
    # chip speak different modes).
    echo "    note: the design has the second sensing peripheral: run as with BOARD=1 (FT1248 + UART2; HOSTIO4=1 for the strap low)"
    BOARD=1
fi
[ -n "${HOSTIO4:-}" ] && echo "    note: HOSTIO4=1: the testbench's HOSTIO4 host, the mode strap low by its pull-down"
# hsw <X>: the value of the wrapper's hardening switch OF_HARDEN_<X> in an RTL run
hsw () {
    local v kv
    v="$(sed -n -E "s/^\`define +OF_HARDEN_$1 +([0-9]+).*/\1/p" "$SD/../rtl/sl_sram_dffram.v" | head -1)"
    for kv in ${HARDEN:-}; do [ "${kv%%=*}" = "$1" ] && v="${kv#*=}"; done
    echo "${v:-0}"
}
[ -n "${HARDEN:-}" ] && [ -z "${RTL:-}" ] && { echo "HARDEN needs RTL=1 (a netlist has the switches it was built with)"; exit 2; }

# the corner of a timing-annotated run: which of the SDF's three values, and
# which of ChipFoundry's SDF files for the memory blocks
case "${SDF_CORNER:-slow}" in
    slow)    MTM=MAXIMUM; C512=max_ss_100C_1v60; CDIR=max; CNAME=Slowest;;
    typical) MTM=TYPICAL; C512=nom_tt_025C_1v80; CDIR=nom; CNAME=Typical;;
    fast)    MTM=MINIMUM; C512=min_ff_n40C_1v95; CDIR=min; CNAME=Fastest;;
    *) echo "SDF_CORNER: slow, typical or fast"; exit 2;;
esac
DFFRAM_DIR="${DFFRAM_ROOT:-$SD/../ip/OL-DFFRAM}"
# The 512-word block may be another hardening than the repository's (the released
# DFFRAM512x32 v1.0.1 has its own gate netlist and SDF, named as the small blocks'; its
# views: DFFRAM512_ROOT, or DFFRAM512x32-v1.0.1 beside DFFRAM_ROOT).
# Which hardening of DFFRAM512x32 the DESIGN has. It decides the block's views for MEM_GATES
# and its model's read data after an edge with EN0 low (the released block's Do0 is 0 there,
# the repository's holds: dffram_pg_models.v); the netlist does not say which (one module
# name). From the design's own record: an RTL run is this tree's design (config.tcl's
# of_dffram512, signoff/dffram512.sh); a netlist is the database its SIM_NETLIST_OK names
# (that database's own LEF, signoff/build_config.py), and DFFRAM512_KIND (or OF_DFFRAM512)
# given for it must agree; where that database is gone, DFFRAM512_KIND or OF_DFFRAM512 is
# the record. None of them, with a 512-word block in the design: stop, not guess.
K512=""; K512_FROM=""
if [ -n "${RTL:-}" ]; then
    K512="$("$SD/../signoff/dffram512.sh" which 2> /dev/null)"; K512_FROM="this tree's config.tcl (an RTL run)"
else
    K512_DB="$(awk 'NR == 1 {print $NF}' "$NET/SIM_NETLIST_OK" 2> /dev/null)"
    if [ -n "$K512_DB" ] && [ -d "$K512_DB" ]; then
        K512="$(OF_DFFRAM512= python3 "$SD/../signoff/build_config.py" dffram512 --db "$K512_DB" --other-build 2> /dev/null | tail -1)"
        K512_FROM="the netlist's database, $K512_DB"
    fi
fi
GIVEN512="${DFFRAM512_KIND:-${OF_DFFRAM512:-}}"
if [ -n "$GIVEN512" ]; then
    case "$GIVEN512" in repository|release) ;; *) echo "DFFRAM512_KIND / OF_DFFRAM512: repository or release"; exit 2;; esac
    case "$K512" in
        repository|release) [ "$K512" = "$GIVEN512" ] || { echo "DFFRAM512_KIND/OF_DFFRAM512 says $GIVEN512, $K512_FROM says $K512: the netlist is not the build named"; exit 2; };;
        *) K512="$GIVEN512"; K512_FROM="DFFRAM512_KIND/OF_DFFRAM512 (no other record)";;
    esac
fi
case "$K512" in
    repository) IDLE512=0; D512="$DFFRAM_DIR";;
    release)    IDLE512=1; D512="${DFFRAM512_ROOT:-$(dirname "$DFFRAM_DIR")/DFFRAM512x32-v1.0.1}";;
    *)  if [ -n "${RTL:-}" ] || grep -q -E "^ *DFFRAM512x32 " "$OPENFRAME_GL_NETLIST"; then
            echo "which DFFRAM512x32 the design has is not known (${K512_FROM:-no record}${K512:+: $K512}): the released block's read data is 0 after an idle cycle, the repository's holds, and its model and views must be the design's. Give DFFRAM512_KIND=repository|release for this netlist, or a SIM_NETLIST_OK that names the database it came from (sim/write_sim_netlist.tcl writes one)"; exit 2
        fi; K512=""; IDLE512=0; D512="$DFFRAM_DIR";;
esac
if [ -n "${MEM_GATES:-}" ] && [ -n "$D512" ] && [ ! -d "$D512" ]; then
    # never the other hardening's netlist and delays in silence
    echo "MEM_GATES=1: the 512-word block's views are not at $D512 ($K512_FROM names that hardening): set DFFRAM512_ROOT, or fetch them (../fetch_dffram.sh --sim)"; exit 2
fi
[ -n "$D512" ] && [ -d "$D512" ] || D512="$DFFRAM_DIR"
GL512="$D512/hdl/gl/DFFRAM512x32.v"
if [ -n "${MEM_GATES:-}" ]; then
    [ "$MEMDEF" = OF_MEM_DFFRAM ] || { echo "MEM_GATES=1 needs a netlist with the pre-hardened DFFRAM blocks"; exit 2; }
    SDF512="$D512/timing/sdf/$CDIR/DFFRAM512x32.$CNAME.sdf"                                   # the release's name
    [ -f "$SDF512" ] || SDF512="$D512/timing/sdf/$C512/DFFRAM512x32__$C512.sdf"               # the repository's
    SDF256="$DFFRAM_DIR/timing/sdf/$CDIR/DFFRAM256x32.$CNAME.sdf"
    SDF128="$DFFRAM_DIR/timing/sdf/$CDIR/DFFRAM128x32.$CNAME.sdf"
    for f in "$GL512" "$DFFRAM_DIR"/hdl/gl/DFFRAM{256,128}x32.v "$SDF512" "$SDF256" "$SDF128"; do
        [ -f "$f" ] || { echo "MEM_GATES=1: no $f (run ../fetch_dffram.sh --sim)"; exit 2; }
    done
fi
{
  echo "// written by run_gl_sim.sh from $OPENFRAME_GL_NETLIST"
  echo "\`define $MEMDEF"
  echo "\`define OF_SDF_MTM \"$MTM\""
  if [ -n "${MEM_GATES:-}" ]; then
      echo "\`define OF_MEM_GATES"
      echo "\`define OF_SDF_512 \"$SDF512\""
      echo "\`define OF_SDF_256 \"$SDF256\""
      echo "\`define OF_SDF_128 \"$SDF128\""
  fi
  for t in ${PAIRS[@]+"${PAIRS[@]}"}; do
      IFS=: read -r def cell pat <<< "$t"
      name="$(inst "$cell" "$pat")"
      [ -n "$name" ] || { echo "no $cell instance matching $pat in the netlist" >&2; exit 2; }
      printf '`define %s u_openframe.%s \n' "$def" "$name"
  done
  # a memory that is flops in the netlist: no instance to name; the frame model
  # uses the tasks and wires of openframe_ff_preload.vh (written below)
  for t in ${FFMEM[@]+"${FFMEM[@]}"}; do printf '`define %s_FLOPS\n' "${t%%:*}"; done
  # the expansion memories' size (the frame model's word counts and SDF for them)
  [ "$X2K" = 1 ] && echo '`define OF_EXPRAM_2K'
  [ ${#FFMEM[@]} -gt 0 ] 2>/dev/null && echo '`define OF_FF_PRELOAD'
  # the ADC macros' models (the plain sar_macro is the model itself; sar_macro_hv,
  # the improved macros and the mirrored cells are wrappers around it, as u_core):
  # the frame model gives each converter its own input, and adc_lane_check.py reads
  # their codes. Converters 0-3 are the first sensing peripheral's (sensor_wrapper);
  # 4 and 5 are the second peripheral's two (g_adc2nd.sensor2_wrapper), when the
  # design has it (A2ND, above).
  if [ -n "${RTL:-}" ]; then
      A=u_openframe.u_nanosoc_chip.u_system.u_ss_expansion.u_region_exp.u_ss_accelerator.sensor_wrapper.u_adc
      NA=$(sed -n 's/^set adc_instances \([0-9]*\).*/\1/p' "$SD/../Cadence/scripts/config.tcl")
      for i in $(seq 0 $(( ${NA:-1} - 1 ))); do
          if [ $i = 0 ]; then n="$A.u_afe"; else n="$A.\\g_adc[$i] .u_afe"; fi
          [ $((i % 2)) = 1 ] && n="$n.u_core"      # odd converters: sar_macro_hv (unmirrored)
          printf '`define OF_ADC_MODEL_%s %s \n' $i "$n"
      done
      if [ "$A2ND" = 1 ]; then
          # (both of its macros are wrapper cells: sar_macro_hv, or an improved macro)
          A2=u_openframe.u_nanosoc_chip.u_system.u_ss_expansion.u_region_exp.u_ss_accelerator.g_adc2nd.sensor2_wrapper.u_adc
          printf '`define OF_ADC_MODEL_4 %s \n' "$A2.u_afe.u_core"
          printf '`define OF_ADC_MODEL_5 %s \n' "$A2.\\g_adc[1] .u_afe.u_core"
      fi
  else
      for i in 0 1 2 3 4 5; do
          # (sensor2_wrapper does not contain sensor_wrapper: each pattern finds its own peripheral)
          case $i in
              0) pat='sensor_wrapper[^ ]*u_adc/u_afe';;
              4) pat='sensor2_wrapper[^ ]*u_adc/u_afe';;
              5) pat='sensor2_wrapper[^ ]*u_adc/g_adc\[1\]\.u_afe';;
              *) pat="sensor_wrapper[^ ]*u_adc/g_adc\\[$i\\]\\.u_afe";;
          esac
          line="$(grep -o -E "^ *sar_macro[a-z0-9_]* +\\\\[^ ]*${pat} " "$OPENFRAME_GL_NETLIST" | head -1)"
          [ -n "$line" ] || continue
          cell="$(echo $line | awk '{print $1}')"; n="$(echo $line | awk '{print $2}')"
          sfx=""; [ "$cell" != sar_macro ] && sfx=".u_core "
          printf '`define OF_ADC_MODEL_%s u_openframe.%s %s\n' $i "$n" "$sfx"
      done
  fi
  if [ -n "${RTL:-}" ]; then
      # the same memories by their RTL names (../rtl/sl_sram_dffram.v and its hardening
      # switches). A memory of flip-flops has a block's pins and the array m.RAM, so
      # the frame model reaches it as it reaches a block's model; OF_<name>_FF marks
      # it as no block. OF_DMEM_WIN: the flip-flops at the top of a data memory that
      # is part block.
      S=u_openframe.u_nanosoc_chip.u_system
      I=$S.u_ss_cpu.u_region_imem_0.u_imem_0.u_sram.g_4k
      DM=$S.u_ss_cpu.u_region_dmem_0.u_dmem_0.u_sram.g_1k
      case "$(hsw IMEM_FF)" in
          0)    echo "\`define OF_IMEM_LO $I.u_ram_lo "; echo "\`define OF_IMEM_HI $I.u_ram_hi ";;
          2048) echo "\`define OF_IMEM_LO $I.u_ff_lo ";  echo "\`define OF_IMEM_HI $I.u_ram_hi "; echo "\`define OF_IMEM_LO_FF";;
          4096) echo "\`define OF_IMEM_LO $I.u_ff_lo ";  echo "\`define OF_IMEM_HI $I.u_ff_hi ";  echo "\`define OF_IMEM_LO_FF"; echo "\`define OF_IMEM_HI_FF";;
          *) echo "OF_HARDEN_IMEM_FF: 0, 2048 or 4096" >&2; exit 2;;
      esac
      case "$(hsw DMEM_FF):$(hsw DMEM_128)" in
          1024:*)       echo "\`define OF_DMEM $DM.u_ff "; echo "\`define OF_DMEM_FF";;
          512:0|256:0)  echo "\`define OF_DMEM $DM.u_ram ";    echo "\`define OF_DMEM_WIN $DM.u_ff ";;
          512:*)        echo "\`define OF_DMEM_LO $DM.u_ram_lo "; echo "\`define OF_DMEM_WIN $DM.u_ff ";;
          256:*)        echo "\`define OF_DMEM_LO $DM.u_ram_lo "; echo "\`define OF_DMEM_HI $DM.u_ram_hi "; echo "\`define OF_DMEM_WIN $DM.u_ff ";;
          0:0)          echo "\`define OF_DMEM $DM.u_ram ";;
          0:*)          echo "\`define OF_DMEM_LO $DM.u_ram_lo "; echo "\`define OF_DMEM_HI $DM.u_ram_hi ";;
          *) echo "OF_HARDEN_DMEM_FF: 0, 256, 512 or 1024" >&2; exit 2;;
      esac
      case "$(hsw EXPRAM_FF):$X2K" in
          0:0)   X=g_512.u_ram;;
          512:0) X=g_512.u_ff; echo "\`define OF_EXPRAM_L_FF"; echo "\`define OF_EXPRAM_H_FF";;
          0:1)   X=g_2k.u_ram;;
          *:1) echo "OF_HARDEN_EXPRAM_FF must be 0 with 2 kbyte expansion memories (of_expram_2k 1: a DFFRAM512x32 each, no flip-flop variant)" >&2; exit 2;;
          *) echo "OF_HARDEN_EXPRAM_FF: 0 or 512" >&2; exit 2;;
      esac
      echo "\`define OF_EXPRAM_L $S.u_ss_expansion.u_region_expram_l.u_expram_l.u_sram.$X "
      echo "\`define OF_EXPRAM_H $S.u_ss_expansion.u_region_expram_h.u_expram_h.u_sram.$X "
  fi
} > "$OPENFRAME_GL_RUN/openframe_gl_paths.vh" || exit 2
if [ -n "${MEM_GATES:-}" ]; then
    # the blocks' gate netlists in place of the models, and the backdoor to their latches
    { echo "// written by run_gl_sim.sh: the DFFRAM blocks' gate netlists"
      printf '`include "%s"\n' "$GL512"
      for n in 256 128; do printf '`include "%s"\n' "$DFFRAM_DIR/hdl/gl/DFFRAM${n}x32.v"; done
    } > "$OPENFRAME_GL_RUN/openframe_mem_model.v"
    # (one argument per block the netlist has: <macro>=`<macro> :<words>)
    BLK=()
    for t in "${PAIRS[@]}"; do IFS=: read -r def cell pat <<< "$t"; w="${cell#DFFRAM}"; BLK+=("$def=\`$def :${w%x32}"); done
    python3 "$SD/dffram_gl_preload.py" "$OPENFRAME_GL_RUN/openframe_mem_preload.vh" "${BLK[@]}" || exit 2
else
    # (the 512-word block's behaviour after an idle cycle: which hardening, from the record above)
    printf '// written by run_gl_sim.sh: the memory model for this netlist\n// DFFRAM512x32: the %s block (%s)\n`define OF_DFFRAM512_IDLE0 %s\n`include "%s"\n' \
        "${K512:-none}" "${K512_FROM:-no 512-word block}" "$IDLE512" "$MEMMODEL" > "$OPENFRAME_GL_RUN/openframe_mem_model.v"
    echo "    DFFRAM512x32 model: ${K512:-none} (${K512_FROM:-no 512-word block}): Do0 after an idle edge $([ "$IDLE512" = 1 ] && echo 0 || echo held)"
fi
if [ ${#FFMEM[@]} -gt 0 ] 2>/dev/null; then
    # the back door to the flip-flop memories' flops, and their address registers
    FFA=()
    for t in "${FFMEM[@]}"; do IFS=: read -r def pat words <<< "$t"; FFA+=("$def=u_openframe:$pat:$words"); done
    python3 "$SD/ffram_gl_preload.py" "$OPENFRAME_GL_RUN/openframe_ff_preload.vh" "$OPENFRAME_GL_NETLIST" "${FFA[@]}" || exit 2
fi

# power-aware models: the netlist connects every cell's supply pins
DEFS="+define+OF_GATE_SIM +define+USE_POWER_PINS"
FLIST="$SD/openframe_gl.flist"; MKARGS=()
if [ -n "${RTL:-}" ]; then
    # RTL: no supply pins. The boot ROM, the memory sizes of the pre-hardened
    # blocks, and the sources synthesis reads (without its boot ROM and its
    # sl_sram, which openframe_rtl.flist replaces).
    # The design's defines (gen_defines.v) are made here as synthesis has them:
    # the simulation's own make target adds IMEM_0_RAM_PRELOAD, which swaps the
    # instruction memory for a ROM model, and leaves out ASIC_TEST_PORTS. The
    # file is put first on the include path. (ASIC=yes is not passed to the
    # simulation's make: it would add the pad-ring chip's boot ROM and memory
    # wrapper to the file list.) The ADC macros are simulated by their
    # behavioural model (the list's sar_macro_model.v), as at gate level.
    DEFS="+define+OF_RTL_SIM +define+FUNCTIONAL +define+UNIT_DELAY=#1"
    for kv in ${HARDEN:-}; do DEFS="$DEFS +define+OF_HARDEN_$kv"; done
    FLIST="$SD/openframe_rtl.flist"
    B="$OPENFRAME_GL_RUN/rtl_build"; mkdir -p "$B"
    # (the ADC instances as the build has them: config.tcl's adc_instances)
    NADC=$(sed -n 's/^set adc_instances \([0-9]*\).*/\1/p' "$SD/../Cadence/scripts/config.tcl")
    [ -n "$NADC" ] || { echo "no adc_instances in Cadence/scripts/config.tcl"; exit 2; }
    printf '`define OF_IMEM_AW 12\n`define OF_DMEM_AW 10\n`define OF_EXPRAM_L_AW %s\n`define OF_EXPRAM_H_AW %s\n`define OF_ADC_INSTANCES %s\n' "$XAW" "$XAW" "$NADC" > "$OPENFRAME_GL_RUN/of_mem_config.vh"
    # (as config.tcl writes it for the flow when adc_2nd is 1)
    [ "$A2ND" = 1 ] && echo '`define OF_HARDEN_ADC2ND' >> "$OPENFRAME_GL_RUN/of_mem_config.vh"
    ROMT=check; [ -n "${BOOTROM_UNCHECKED:-}" ] && ROMT=all
    { make -C "$SD/../sw/bootrom" OUT="$B" $ROMT &&
      make -C "$SOCLABS_PROJECT_DIR/nanosoc_tech" ASIC=yes NODE=SKY130 BOOTROM_ADDRW=9 \
           BOOTROM_HEX="$B/of_bootrom.hex" BOOTROM_BUILD_DIR="$B/bootrom" bootrom &&
      make -C "$SOCLABS_PROJECT_DIR/nanosoc_tech" ASIC=yes NODE=SKY130 flist_genus_nanosoc &&
      make -C "$SOCLABS_PROJECT_DIR/nanosoc_tech" ASIC=yes NODE=SKY130 DEFINES_DIR="$B/defines" \
           DEFINES_FILE="$B/defines/gen_defines.v" gen_defs &&
      python3 "$SD/genus_flist_to_xrun.py" "$SOCLABS_PROJECT_DIR/imp/ASIC/nanosoc/flist/genus_flist.tcl" \
           "$OPENFRAME_GL_RUN/openframe_rtl_design.flist" --drop '/bootrom\.s?v$' --drop '/sl_sram\.v$' \
           --drop '/gen_defines\.v$' --drop '/system/src/defines$'
    } > "$RUN/rtl_build_$TEST.log" 2>&1 || { echo "RTL build failed:"; tail -10 "$RUN/rtl_build_$TEST.log"; exit 2; }
    grep -a "^boot ROM: " "$RUN/rtl_build_$TEST.log" || echo "boot ROM: NOT compared with the reference image (BOOTROM_UNCHECKED)"
    export OPENFRAME_BOOTROM_SV="$B/bootrom/verilog" OPENFRAME_RTL_DEFINES="$B/defines"
fi
# the frame model is told of the second peripheral (pads 22, 23, 10, 11 are then analog);
# in an RTL run the same define is the wrapper's switch (of_mem_config.vh has it as well)
[ "$A2ND" = 1 ] && DEFS="$DEFS +define+OF_HARDEN_ADC2ND"
# FLASH: what the flash holds, whether the program is preloaded, and the line the boot ROM must print
MON=
case "${FLASH:-}" in
    "")     EXPECT="flash: skipped, host"; DEFS="$DEFS +define+OF_BOOT_SKIP";;
    blank)  EXPECT="flash: no image";;
    boot)   EXPECT="flash: loaded";        DEFS="$DEFS +define+OF_FLASH +define+OF_NO_IMEM_PRELOAD";;
    prog)   EXPECT="flash: loaded";        DEFS="$DEFS +define+OF_FLASH +define+OF_NO_IMEM_PRELOAD +define+OF_FLASH_PROG";;
    skip)   EXPECT="flash: skipped, host"; DEFS="$DEFS +define+OF_FLASH +define+OF_BOOT_SKIP";;
    staleskip) EXPECT="flash: loaded";     DEFS="$DEFS +define+OF_FLASH +define+OF_NO_IMEM_PRELOAD +define+OF_BOOT_SKIP"; PINRESET=remap0;;
    badsum|swapped) EXPECT="flash: BAD SUM, stopped"; DEFS="$DEFS +define+OF_FLASH +define+OF_NO_IMEM_PRELOAD";;
    memfault) EXPECT="memory: BAD SUM, stopped"; DEFS="$DEFS +define+OF_FLASH +define+OF_NO_IMEM_PRELOAD"; MON="$MON +OF_IMEM_FAULT";;   # which word and bit: below
    busy)   EXPECT="flash: loaded";        DEFS="$DEFS +define+OF_FLASH +define+OF_NO_IMEM_PRELOAD";;   # OF_FLASH_BUSY_NS below
    glitch) EXPECT="flash: loaded";        DEFS="$DEFS +define+OF_FLASH +define+OF_NO_IMEM_PRELOAD +define+OF_FLASH_BAD_READS=1 +define+OF_FLASH_BAD_ADDR=${FLASH_BAD_ADDR:-20}";;
    none)   EXPECT="flash: no image, memory: no program, stopped"; DEFS="$DEFS +define+OF_NO_IMEM_PRELOAD";;
    upload) EXPECT="flash: no image";      DEFS="$DEFS +define+OF_NO_IMEM_PRELOAD"; XUP="-defparam nanosoc_tb.FAST_LOAD=0";;
    xip)    EXPECT="flash: in place";      DEFS="$DEFS +define+OF_FLASH +define+OF_NO_IMEM_PRELOAD"
            OF_LD="${OF_LD:-$SD/../sw/openframe_xip.ld}"; XIN="-input $OPENFRAME_GL_RUN/imem_vectors.tcl";;
    rescue) EXPECT="flash: skipped, host"; DEFS="$DEFS +define+OF_FLASH +define+OF_NO_IMEM_PRELOAD"
            # (the testbench plays an ADP file in step only with its own upload first)
            XUP="-defparam nanosoc_tb.FAST_LOAD=0"; MKARGS+=("ADP_FILE=$OPENFRAME_GL_RUN/host.cmd");;
    *) echo "FLASH: blank, boot, prog, skip, staleskip, badsum, swapped, memfault, busy, glitch, none, upload, rescue or xip"; exit 2;;
esac
# BOARD, PINRESET, DBGRESET: of_boot_mon as a second top-level module, told what to do by plusargs
[ -n "${BOARD:-}" ] && MON="$MON +OF_STRAP_HI"
case "${PINRESET:-}" in "") ;; remap0) MON="$MON +OF_NRST_ON_REMAP0";; *) MON="$MON +OF_NRST_AT_NS=$PINRESET";; esac
# DEADMEM: of_dead_mem as one more top-level module, with the blocks to kill
XDEAD=
if [ -n "${DEADMEM:-}" ]; then
    XDEAD="$SD/of_dead_mem.sv -top of_dead_mem"
    for b in ${DEADMEM//,/ }; do
        case "$b" in
            dmem|imem_lo|imem_hi|expram|dlo|dhi) XDEAD="$XDEAD +OF_KILL_$(echo "$b" | tr a-z A-Z)";;
            *) echo "DEADMEM: any of dmem, imem_lo, imem_hi, expram, dlo, dhi"; exit 2;;
        esac
    done
fi
# FLASH_GONE, ROM_TIMES: of_xip_board as one more top-level module
if [ -n "${FLASH_GONE:-}${ROM_TIMES:-}" ]; then
    XDEAD="$XDEAD $SD/of_xip_board.sv -top of_xip_board${FLASH_GONE:+ +OF_FLASH_GONE=$FLASH_GONE}${ROM_TIMES:+ +OF_ROM_TIMES}"
fi
[ -n "${XIP_EXPECT:-}" ] && { [ -n "${XIP_TEST:-}" ] || { echo "XIP_EXPECT needs XIP_TEST"; exit 2; }; EXPECT="flash: in place"; }
case "${DBGRESET:-}" in "") ;; remap0) MON="$MON +OF_SRQ_ON_REMAP0";;  *) MON="$MON +OF_SRQ_AT_NS=$DBGRESET";; esac
case "$MON" in *REMAP0*|*OF_SRQ*) [ -n "${RTL:-}" ] || { echo "PINRESET=remap0 and DBGRESET need RTL=1"; exit 2; };; esac
[ "${FLASH:-}" = xip ] || XIN=
if [ "${FLASH:-}" = xip ] || [ -n "${XIP_TEST:-}" ]; then
    [ -n "${SMALL_SW:-}" ] || { echo "FLASH=xip and XIP_TEST need SMALL_SW=1"; exit 2; }
    [ -n "${FLASH:-}" ] || { echo "XIP_TEST needs FLASH (boot, memfault, ...)"; exit 2; }
    DEFS="$DEFS +define+OF_FLASH_TIMING"        # the flash model's timing checks (spiflash_model.v)
fi
case "${FLASH:-}" in none|upload|rescue|busy|staleskip)
    # The first two words of the instruction memory, which the ROM reads before it
    # starts anything from there, deposited at time 0 (the rest stays unknown).
    [ -n "${MEM_GATES:-}" ] && { echo "FLASH=$FLASH needs the memory models (no MEM_GATES)"; exit 2; }
    read -r V0 V1 <<< "${IMEM_VECTORS:-ffffffff ffffffff}"
    if grep -q '^`define OF_IMEM_LO_FLOPS' "$OPENFRAME_GL_RUN/openframe_gl_paths.vh"; then
        # the lower half is flops in the netlist: the frame model deposits the two
        # words through the back door, once the flops' clock gates are known
        XIN="+OF_IMEM_VEC0=$V0 +OF_IMEM_VEC1=$V1"; DEFS="$DEFS +define+OF_IMEM_VECTORS"
    else
    IMEM0="$(sed -n -E 's/^`define (OF_IMEM_LO|OF_IMEM) (.*[^ ]) *$/\2/p' "$OPENFRAME_GL_RUN/openframe_gl_paths.vh" | head -1)"
    [ -n "$IMEM0" ] || { echo "no instruction memory path in openframe_gl_paths.vh"; exit 2; }
    case "$IMEM0" in *\\*) IMEM0="$IMEM0 ";; esac     # a netlist's escaped name ends at a space
    ARR=m.RAM; [ "$MEMDEF" = OF_MEM_OPENRAM ] && ARR=mem
    { for k in 0 1; do V=V$k; echo "deposit {nanosoc_tb.u_nanosoc_chip_pads.$IMEM0.$ARR[$k]} = 32'h${!V}"; done
      echo run; } > "$OPENFRAME_GL_RUN/imem_vectors.tcl"
    XIN="-input $OPENFRAME_GL_RUN/imem_vectors.tcl"
    fi;;
esac
[ -n "${NOHOST:-}" ] && { DEFS="$DEFS +define+OF_NO_HOST"; EXPECT="\\[OPENFRAME\\] no host: the program started"; }
[ -n "${HEARTBEAT_NS:-}" ] && DEFS="$DEFS +define+OF_HEARTBEAT_NS=$HEARTBEAT_NS"
[ -n "${TARMAC:-}" ] && DEFS="$DEFS +define+OF_TARMAC"
[ -n "${PADLOG:-}" ] && DEFS="$DEFS +define+OF_PADLOG"
# SMALL_SW=1: the software build's compiler flags, replaced as one make variable
SWARGS=()
# SW_DEFS="<NAME> ...": preprocessor names for the test program (-D<NAME>), e.g. the short variant of
# of_adc2nd_test for runs with delays (SW_DEFS=OF_ADC2ND_QUICK); they go in with SMALL_SW's flags
SWD=""; for d in ${SW_DEFS:-}; do SWD="$SWD -D$d"; done
[ -z "$SWD" ] || [ -n "${SMALL_SW:-}" ] || { echo "SW_DEFS needs SMALL_SW=1"; exit 2; }
[ -n "${SMALL_SW:-}" ] && SWARGS=(TOOL_CHAIN=gcc "GNU_CC_FLAGS=-g -mthumb -mcpu=cortex-m0 -Os --specs=nano.specs -ffunction-sections -fdata-sections -Wl,--gc-sections$SWD $SD/../sw/small_puts.c" "LINKER_SCRIPT=${OF_LD:-$SD/../sw/openframe.ld}")
if [ "$MODE" = sdf ]; then
    [ -f "$NET/$TOP.sim.sdf" ] || { echo "no $TOP.sim.sdf in $NET"; exit 2; }
    DEFS="$DEFS +define+OF_SDF"
    # the SDF names instances by hierarchy; the netlist is flat (see sdf_flat_names.py)
    # (with MEM_GATES the blocks' own entries are left out: their delays come from their SDF)
    python3 "$SD/sdf_flat_names.py" "$NET/$TOP.sim.sdf" "$OPENFRAME_GL_RUN/$TOP.sim.flat.sdf" ${MEM_GATES:+'^DFFRAM[0-9]+x32$'} || exit 2
    CLK_HALF_NS="${CLK_HALF_NS:-25}"
    # The bench's own memory model has no delay from clock to output, and the
    # layout brings the memory blocks' clocks about 3 ns ahead of the flops'
    # (the blocks have that delay inside them). With the netlist's delays the
    # model's read data can then be captured a cycle early; at the fast corner
    # it is (hello does not finish). The blocks' own gate netlists and SDF have
    # the delay: an SDF run means something only with MEM_GATES=1.
    [ -n "${MEM_GATES:-}" ] || echo "    WARNING: sdf without MEM_GATES=1: the memory model has no clock-to-output delay and the layout advances the memories' clocks; a failure of this run, the fast corner's above all, says nothing about the chip"
    XOPTS="${XRUN_OPTS--nonotifier}"
else
    DEFS="$DEFS +define+FUNCTIONAL +define+UNIT_DELAY=#1"
fi
if [ -n "${CLK_HALF_NS:-}" ]; then
    # a copy of the testbench with its clock at 2 x CLK_HALF_NS
    sed -E '/always @\(osc_q\)/{n;s/#10/#'"$CLK_HALF_NS"'/}' \
        "$SOCLABS_NANOSOC_TECH_DIR/verif/tb/verilog/nanosoc_tb_GATE.v" > "$OPENFRAME_GL_RUN/nanosoc_tb_GATE.v"
    grep -q "#$CLK_HALF_NS\$" "$OPENFRAME_GL_RUN/nanosoc_tb_GATE.v" || { echo "could not set the testbench clock"; exit 2; }
    export OPENFRAME_TB_DIR="$OPENFRAME_GL_RUN"
fi

export OPENFRAME_TB_DIR="${OPENFRAME_TB_DIR:-$SOCLABS_NANOSOC_TECH_DIR/verif/tb/verilog}"
LOG="$RUN/make_$TEST.log"
if [ -n "${FLASH:-}" ]; then
    # the program first (image.hex in the simulation directory), then the flash's contents from it
    make -C "$SOCLABS_PROJECT_DIR/nanosoc_tech" testcode TESTNAME="$TEST" SIM_TOP_DIR="$RUN" \
         ${MAKE_ARGS:-} ${SWARGS[@]+"${SWARGS[@]}"} < /dev/null > "$RUN/make_sw_$TEST.log" 2>&1
    FIMG="$OPENFRAME_GL_RUN/image.hex"
    # A test of the project's own tree whose hex is not the committed file: a SMALL_SW=1 build rewrites it in
    # place, and a later run without SMALL_SW then takes that program (the default build copies whatever is there)
    if [ -z "${SMALL_SW:-}" ]; then
        GITP="$(bash "$SD/../signoff/git_state.sh" git 2> /dev/null)"
        for h in "$SOCLABS_PROJECT_DIR/nanosoc_tech/testcodes/$TEST/$TEST.hex" "$SD/../sw/testcodes/$TEST/$TEST.hex"; do
            [ -n "$GITP" ] && [ -f "$h" ] && "$GITP" -C "$(dirname "$h")" status --porcelain -- "$(basename "$h")" 2> /dev/null | grep -q '^ M' \
                && echo "    note: $TEST.hex in the tree is not the committed file (a SMALL_SW=1 build rewrites it): this run uses that program; git checkout restores it"
        done
    fi
    # FLASH=upload: the testbench's own uploader (FAST_LOAD=0) reads the program's hex one byte a line and takes the
    # file's length / 3 for the program's length. A hex with address lines or several bytes a line (objcopy's verilog
    # form, which a SMALL_SW=1 build writes) stops its reader at the first line: the host then uploads a buffer that
    # was never filled, the instruction memory holds unknown words, and the ROM, after "flash: no image", reads them
    # and goes silent in simulation (8 Dec: the same program passes once given one byte a line). Refused, with why.
    if [ "$FLASH" = upload ] && grep -q -E '^@|^[[:xdigit:]]+[[:space:]]+[[:xdigit:]]' "$OPENFRAME_GL_RUN/image.hex"; then
        echo "FLASH=upload: $TEST's hex has address lines or several bytes a line (a SMALL_SW=1 build?), which the testbench's uploader cannot read: it would upload nothing. Use a program built without SMALL_SW (git checkout its hex if such a build rewrote it)."
        exit 2
    fi
    if [ -n "${FLASH_TINY:-}" ]; then
        # 12 bytes in place of the test program: a stack pointer at the top of the data
        # memory, the entry at 8 (Thumb) and a branch to itself
        printf '%s\n' 00 04 00 30 09 00 00 00 fe e7 fe e7 > "$OPENFRAME_GL_RUN/image_tiny.hex"
        FIMG="$OPENFRAME_GL_RUN/image_tiny.hex"
    fi
    if [ "$FLASH" = xip ]; then
        # the program is the one to run from the flash; its first two words for the instruction memory
        python3 "$SD/../sw/mkflashimg.py" --xip "$OPENFRAME_GL_RUN/image.hex" --hex "$OPENFRAME_GL_RUN/flash.hex" \
            || { echo "no flash image (see $RUN/make_sw_$TEST.log)"; exit 2; }
        IMEM0="$(sed -n -E 's/^`define (OF_IMEM_LO|OF_IMEM) (.*[^ ]) *$/\2/p' "$OPENFRAME_GL_RUN/openframe_gl_paths.vh" | head -1)"
        case "$IMEM0" in *\\*) IMEM0="$IMEM0 ";; esac
        python3 - "$OPENFRAME_GL_RUN/flash.hex" "nanosoc_tb.u_nanosoc_chip_pads.$IMEM0.m.RAM" > "$OPENFRAME_GL_RUN/imem_vectors.tcl" <<'PYEOF' || exit 2
import sys
b = bytes(int(line, 16) for line in open(sys.argv[1]))[0x2010:0x2018]
for k in (0, 1):
    print("deposit {%s[%d]} = 32'h%08x" % (sys.argv[2], k, int.from_bytes(b[4 * k:4 * k + 4], "little")))
print("run")
PYEOF
    elif [ -n "${XIP_TEST:-}" ]; then
        XLD="${XIP_LD:-openframe_xip.ld}"; case "$XLD" in */*) ;; *) XLD="$SD/../sw/$XLD";; esac
        [ -f "$XLD" ] || { echo "XIP_LD: no linker script $XLD"; exit 2; }
        XSW=("${SWARGS[@]}"); XSW[${#XSW[@]}-1]="LINKER_SCRIPT=$XLD"
        # (the second program is found in ../sw/testcodes even where the first is one of the project's own)
        XPD=; [ -d "$SD/../sw/testcodes/$XIP_TEST" ] && XPD="PROJ_SW_DIR=$(cd "$SD/../sw/testcodes" && pwd)"
        make -C "$SOCLABS_PROJECT_DIR/nanosoc_tech" testcode TESTNAME="$XIP_TEST" SIM_TOP_DIR="$RUN" \
             ${MAKE_ARGS:-} $XPD "${XSW[@]}" < /dev/null > "$RUN/make_sw_$XIP_TEST.log" 2>&1
        python3 "$SD/../sw/mkflashimg.py" "$FIMG" --xip "$RUN/$XIP_TEST/image.hex" --hex "$OPENFRAME_GL_RUN/flash.hex" \
            || { echo "no flash image (see $RUN/make_sw_$TEST.log, $RUN/make_sw_$XIP_TEST.log)"; exit 2; }
    else
    python3 "$SD/../sw/mkflashimg.py" "$FIMG" --hex "$OPENFRAME_GL_RUN/flash.hex" \
        || { echo "no flash image (see $RUN/make_sw_$TEST.log)"; exit 2; }
    fi
    if [ -n "${XIP_BAD:-}" ]; then
        # one bit of the program that runs from the flash wrong (its 21st byte; flash address 0x2024)
        python3 - "$OPENFRAME_GL_RUN/flash.hex" <<'PYEOF' || exit 2
import sys
b = open(sys.argv[1]).read().split()
if len(b) <= 0x2024:
    sys.exit("XIP_BAD: the flash holds no program to run in place")
b[0x2024] = "%02x" % (int(b[0x2024], 16) ^ 1)
open(sys.argv[1], "w").write("".join(x + "\n" for x in b))
PYEOF
    fi
    if [ "$FLASH" = prog ] && [ -n "${FLASH_TOOL:-}" ]; then
        # the programming tool's own transfers (against its flash model), replayed through the chip
        python3 "$SD/../sw/flashprog.py" "$OPENFRAME_GL_RUN/image.hex" ${XIP_TEST:+--xip "$RUN/$XIP_TEST/image.hex"} --trace "$OPENFRAME_GL_RUN/flash_trace.txt" \
            || { echo "sw/flashprog.py --trace failed"; exit 2; }
        DEFS="$DEFS +define+OF_FLASH_PROG_TRACE"
    fi
    if [ "$FLASH" = rescue ]; then
        # what the host sends once the ROM has stopped: wait for REMAP to read 0,
        # the program (the flash image without its 16-byte header) as a binary
        # upload to the instruction memory, the skip word, ADP's reset bit
        python3 - "$OPENFRAME_GL_RUN/flash.hex" "$OPENFRAME_GL_RUN/host.cmd" <<'PYEOF' || exit 2
import sys
prog = bytes(int(line, 16) for line in open(sys.argv[1]))[16:]
with open(sys.argv[2], "wb") as f:
    f.write(b"\n\n\x1bA 0x4001F000\nM 0x00000001\nV 0x00000000\nP 0x04000000\n")
    f.write(b"A 0x20000000\nU 0x%x\n" % len(prog) + prog)
    f.write(b"A 0x30000000\nW 0x50494B53\nC 0x201\n")
PYEOF
    fi
    if [ "$FLASH" = badsum ] || [ "$FLASH" = rescue ]; then
        # one byte of the program wrong (line 21 is the image's fifth byte)
        sed -i '21s/.*/5a/' "$OPENFRAME_GL_RUN/flash.hex"
    fi
    if [ "$FLASH" = memfault ] && grep -q '^`define OF_IMEM_LO_FLOPS' "$OPENFRAME_GL_RUN/openframe_gl_paths.vh"; then
        echo "FLASH=memfault needs the instruction memory's lower half as a model (a block, or RTL=1): in this netlist it is flops"; exit 2
    fi
    if [ "$FLASH" = memfault ]; then
        # the word and the bit that will not take the image's value
        MON="$MON $(python3 - "$OPENFRAME_GL_RUN/flash.hex" ${MEMFAULT:-1 0} <<'PYEOF'
import sys
img = bytes(int(line, 16) for line in open(sys.argv[1]))[16:]
n = len(img) // 4
w = sys.argv[2]
k = n - 1 if w == "last" else n - 2 if w == "last-1" else int(w, 0)
if not 0 <= k < min(n, 512):
    sys.exit(f"MEMFAULT: word {k} is not in the first 512 words of the image ({n} words)")
v = int.from_bytes(img[4 * k:4 * k + 4], "little")
b = int(sys.argv[3], 0) if len(sys.argv) > 3 else max(v.bit_length() - 1, 0)
print(f"+OF_IMEM_STUCK={k} +OF_IMEM_STUCK_BIT={b} +OF_IMEM_STUCK_VAL={1 - (v >> b & 1)}")
PYEOF
)" || exit 2
        case "$MON" in *OF_IMEM_STUCK=*) ;; *) echo "MEMFAULT: no word chosen"; exit 2;; esac
    fi
    if [ "$FLASH" = swapped ]; then
        # the image's third and fourth words (bytes 24-27 and 28-31 of the flash) exchanged
        python3 - "$OPENFRAME_GL_RUN/flash.hex" <<'PYEOF' || exit 2
import sys
b = open(sys.argv[1]).read().split()
if b[24:28] == b[28:32]:
    sys.exit("FLASH=swapped: the image's third and fourth words are the same")
b[24:28], b[28:32] = b[28:32], b[24:28]
open(sys.argv[1], "w").write("".join(x + "\n" for x in b))
PYEOF
    fi
fi
# The timeout, in clock cycles unless TIMEOUT_NS gives it. The ROM takes 420
# cycles for a byte of the flash image (read, sum, read back), waits 200,000
# between two looks at the flash and 1.25 million between two stop messages.
CYC_NS=$(( 2 * ${CLK_HALF_NS:-10} ))
if [ "${FLASH:-}" = busy ]; then DEFS="$DEFS +define+OF_FLASH_BUSY_NS=${FLASH_BUSY_NS:-$(( 250000 * CYC_NS ))}"
elif [ -n "${FLASH_BUSY_NS:-}" ]; then DEFS="$DEFS +define+OF_FLASH_BUSY_NS=$FLASH_BUSY_NS"; fi    # (any scenario, when given)
[ -n "${FLASH_ASLEEP:-}" ] && DEFS="$DEFS +define+OF_FLASH_ASLEEP"
[ -n "${FLASH_TRES1_NS:-}" ] && DEFS="$DEFS +define+OF_FLASH_TRES1_NS=$FLASH_TRES1_NS"
if [ -z "${TIMEOUT_NS:-}" ]; then
    TRY=0; [ -f "$OPENFRAME_GL_RUN/flash.hex" ] && TRY=$(( 420 * $(wc -l < "$OPENFRAME_GL_RUN/flash.hex") ))
    case "${FLASH:-}" in
        # (with the strap high the host link is FT1248, one bit at a time where HOSTIO4
        # carries four: a program's output takes many times longer to reach the testbench;
        # the run ends when the test does, so the longer limit costs a passing run nothing)
        "")     TIMEOUT_NS=3300000; [ -n "${BOARD:-}" ] && TIMEOUT_NS=200000000;;
        blank)  TIMEOUT_NS=$(( 3300000 + 400000 * CYC_NS )); [ -n "${BOARD:-}" ] && TIMEOUT_NS=$(( 200000000 + 400000 * CYC_NS ));;
        # three reads and the stop message twice; or, with a debugger's reset at the stop, one more read
        badsum|swapped|memfault)
                TIMEOUT_NS=$(( (3 * TRY + 400000 + 1750000) * CYC_NS ))
                [ "${DBGRESET:-}" = remap0 ] && TIMEOUT_NS=$(( (4 * TRY + 800000) * CYC_NS ));;
        none)   TIMEOUT_NS=$(( (400000 + 1750000) * CYC_NS ));;
        *)      TIMEOUT_NS=$(( 6000000 * CYC_NS ));;
    esac
fi
DEFS="$DEFS +define+OF_TIMEOUT_NS=$TIMEOUT_NS"
KIND=gate-level; [ -n "${RTL:-}" ] && KIND=RTL
# the ADC glitch monitor (adc_glitch_mon.sv), bound into every macro model
# unless NO_GLITCH_MON=1; its counts are checked after the run
GMON=""; [ -z "${NO_GLITCH_MON:-}" ] && GMON="$SD/adc_glitch_mon.sv -top adc_glitch_bind"
echo "=== $KIND $TEST ${MODE:+($MODE, ${SDF_CORNER:-slow} corner) }${MEM_GATES:+memories as gate netlists }${FLASH:+flash: $FLASH }-> $OPENFRAME_GL_RUN  ($(date '+%F %T'))"
make -C "$SOCLABS_PROJECT_DIR/nanosoc_tech" run_xr TESTNAME="$TEST" SIM_TOP_DIR="$RUN" \
     TBENCH_VC="$FLIST" DESIGN_VC="$FLIST" TB_TOP=nanosoc_tb ${MKARGS[@]+"${MKARGS[@]}"} \
     EXTRA_DEFINES="$DEFS" XRUN_EXTRA_SRC="-exit $XIN ${XUP:-} ${MON:+-top of_boot_mon $MON} ${XDEAD:-} ${XOPTS:-${XRUN_OPTS:-}} +sar_macro_report ${GMON:-}" ${MAKE_ARGS:-} ${SWARGS[@]+"${SWARGS[@]}"} < /dev/null > "$LOG" 2>&1
echo "    make exit $? (log: $LOG)"
# A program that does not fit the chip's memories fails to link, and the software
# build then copies the test directory's previous image into the run and still
# exits 0: that would simulate an older program. Never run it.
SWLOGS=("$LOG"); [ -n "${FLASH:-}" ] && SWLOGS+=("$RUN/make_sw_$TEST.log")   # the logs of this run's builds
if grep -a -q -E "will not fit in region|region .* overflowed by" "${SWLOGS[@]}" 2>/dev/null; then
    grep -a -h -m2 -E "will not fit in region|overflowed by" "${SWLOGS[@]}" 2>/dev/null | sed 's/^/    /'
    echo "    ERROR: the program does not fit the chip's memories; the image built is an earlier one"
    exit 1
fi
RL="$OPENFRAME_GL_RUN/logs/run_$TEST.log"
[ -f "$RL" ] || { tail -20 "$LOG"; exit 1; }
grep -a -E "^\[OPENFRAME\]|^\[OF_BOOT_MON\]|^\[UART2\] \"|^flash: |^memory: |^reset: |TEST (PASSED|FAILED)|Test (Passed|Failed|FAILED)|_TEST: (PASS|FAIL)|Hello world|Simulation (stopped|complete)|\*[EF]," "$RL" | head -40
if [ "$MODE" = sdf ]; then
    echo "    SDF path delays $(grep -m1 -o 'Annotated = [0-9.]*%' "$RL"); instances not found: $(grep -c 'SDFINF' "$RL")"
    echo "    timing violations reported: $(grep -c 'Warning!  Timing violation' "$RL"), by class (timing_violation_judge.py):"
    grep -q 'SDFINF' "$RL" && { echo "    ERROR: part of the SDF was not applied"; exit 1; }
    # -nonotifier: a violated check corrupts nothing, so the run cannot fail on it by itself. The
    # judge allows a violation only at the first stage of a synchroniser fed by the netlist's input
    # ports alone (an asynchronous pad or reset); any other fails the run. It prints classes and
    # counts, never an instance name from inside a module that is not ours.
    python3 -I "$SD/timing_violation_judge.py" "$NET/$TOP.sim.v" "$RL" | sed 's/^/      /'
    [ "${PIPESTATUS[0]}" = 0 ] || { echo "    ERROR: a timing check failed outside an asynchronous input's first stage"; exit 1; }
fi
# the ADC macro's model ends the run when a supply of the macro is missing or
# tied wrongly; that is a failure in every scenario, the ones below that expect
# no program to run included
grep -a -q -E "sar_(afe|macro)_model: ERROR" "$RL" && { grep -a -m3 -E "sar_(afe|macro)_model: ERROR" "$RL" | cut -c1-200; echo "    ERROR: the ADC macro's model reports a supply fault"; exit 1; }
# every ADC sample word the firmware printed: lane i must be a code converter i
# converted (the models print their codes, +sar_macro_report; the frame model
# gives each converter its own input, so a dead or swapped converter fails)
python3 "$SD/adc_lane_check.py" "$RL" || { echo "    ERROR: an ADC lane holds a code its converter did not convert"; exit 1; }
# the macros' inputs against their comparator clock (no timing arc in the
# macro's library checks them): no runt clock pulse, no X/Z on an input once
# known, no input change while clk is high, no data glitch (adc_glitch_mon.sv)
if [ -z "${NO_GLITCH_MON:-}" ]; then
    grep -a -E "^GLITCH_MON: adc[0-9] (RUNT|X/Z ON|[a-z]+ CHANGED WHILE|DATA GLITCH|clk went)" "$RL" | head -4 | cut -c1-200 | sed 's/^/    /'
    python3 "$SD/adc_glitch_check.py" "$RL" || { echo "    ERROR: the ADC glitch monitor counted a runt, X/Z, a change while clk was high or a data glitch"; exit 1; }
fi
# pass lines: "TEST PASSED" (hello), "Test Passed!" (the project tests), "<NAME>_TEST: PASS" (fault_recovery_test, pslverr_test)
grep -a -q "^$EXPECT" "$RL" || { echo "    ERROR: the log has no line \"$EXPECT\""; exit 1; }
[ -n "${NOHOST:-}" ] && { grep -q "^\[OPENFRAME\] ERROR\|pad configuration check FAILED" "$RL" && exit 1; exit 0; }
if [ "${FLASH:-}" = glitch ]; then
    # one read went wrong: one complaint, or none when the wrong bit made the header unreadable
    N=$(grep -a -c "^flash: BAD SUM" "$RL"); W=1; [ "${FLASH_BAD_ADDR:-20}" -lt 16 ] && W=0
    [ "$N" = "$W" ] || { echo "    ERROR: \"flash: BAD SUM\" $N times, expected $W"; exit 1; }
fi
if [ "${FLASH:-}" = rescue ]; then
    grep -a -q "^flash: loaded" "$RL" && { echo "    ERROR: the ROM started the flash's program"; exit 1; }
fi
if [ "${FLASH:-}" = staleskip ]; then
    grep -a -q "^flash: skipped, host" "$RL" && { echo "    ERROR: the stale skip word was still there at the second reset"; exit 1; }
    [ "$(grep -a -c "^flash: loaded" "$RL")" -ge 2 ] || { echo "    ERROR: the ROM did not load from the flash twice"; exit 1; }
fi
STOPS=; case "${FLASH:-}" in badsum|swapped|memfault|none) STOPS=1;; esac
if [ -n "${DBGRESET:-}" ]; then
    grep -a -q "^\[OF_BOOT_MON\] reset request pulsed" "$RL" || { echo "    ERROR: no reset request was made"; exit 1; }
    grep -a -q "^flash: skipped, warm reset" "$RL" && { echo "    ERROR: after the reset request the ROM skipped the flash"; exit 1; }
fi
if [ -n "${PINRESET:-}" ]; then
    grep -a -q "^\[OF_BOOT_MON\] reset pin pulsed" "$RL" || { echo "    ERROR: the reset pin was not pulsed"; exit 1; }
    if [ "${FLASH:-}" = skip ]; then
        grep -a -q "^flash: loaded" "$RL" || { echo "    ERROR: the skip word still counted after the pin reset"; exit 1; }
    fi
fi
# A program run IN PLACE from the flash (FLASH=xip, or XIP_TEST with XIP_EXPECT): the ROM says
# "flash: in place" and starts it where it is; it never remaps to the instruction memory
# (sw/bootrom/of_boot.c: xip_run starts the program itself; "REMAP->IMEM0" is printed only on
# the way to a program in the instruction memory). So that line must NOT come, in any mode.
INPLACE=; [ "$EXPECT" = "flash: in place" ] && INPLACE=1
if [ -n "$INPLACE" ]; then
    grep -a -q -e '^REMAP->IMEM0' -e '^\[UART2\] "REMAP->IMEM0' "$RL" \
        && { echo "    ERROR: the ROM said REMAP->IMEM0 although the program was to run in place from the flash"; exit 1; }
fi
if [ -n "${BOARD:-}" ]; then
    # the ROM's lines on UART2, whole: its banner, the line of what it found, and its LAST line:
    # "REMAP->IMEM0" where it starts a program in the instruction memory; "flash: in place"
    # where it runs one from the flash (no remap line is owed then); its stop line where it stops
    LAST="REMAP->IMEM0\""; [ -n "$STOPS" ] && LAST="$EXPECT"; [ -n "$INPLACE" ] && LAST="$EXPECT"
    for L in "nanosoc OpenFrame boot\"" "$EXPECT" "$LAST"; do
        grep -a -q "^\[UART2\] \"$L" "$RL" || { echo "    ERROR: UART2 did not carry \"${L%\"}\""; exit 1; }
    done
fi
if [ "${FLASH:-}" = memfault ] && [ -n "${RTL:-}" ]; then
    grep -a -q "^\[OF_BOOT_MON\] after REMAP fell the memory holds 00000000 in word 0" "$RL" \
        || { echo "    ERROR: the memory's word 0 is not 0 after the stop"; exit 1; }
fi
if [ -n "$STOPS" ]; then
    # the ROM must have stopped: no pass line, nothing started, and the run ends on the timeout
    grep -q -E "TEST PASSED|Test Passed|_TEST: PASS" "$RL" && { echo "    ERROR: a program ran"; exit 1; }
    grep -a -q "^REMAP->IMEM0" "$RL" && { echo "    ERROR: the ROM started what the instruction memory held"; exit 1; }
    if [ "${DBGRESET:-}" = remap0 ]; then
        # reset by the debugger as it stopped: it must have gone to the flash a fourth time
        [ "$(grep -a -c "^flash: BAD SUM" "$RL")" -ge 4 ] || { echo "    ERROR: no fourth read of the flash after the reset request"; exit 1; }
    else
        [ "$(grep -a -c "^$EXPECT" "$RL")" -ge 2 ] || { echo "    ERROR: the ROM did not repeat \"$EXPECT\""; exit 1; }
    fi
    grep -v "no end of test" "$RL" | grep -q "^\[OPENFRAME\] ERROR\|pad configuration check FAILED" && exit 1
    exit 0
fi
grep -q "^\[OPENFRAME\] ERROR\|pad configuration check FAILED" "$RL" && exit 1
grep -q -E "TEST PASSED|Test Passed|_TEST: PASS" "$RL"
