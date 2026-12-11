#!/bin/bash
# =====================================================================
# run_gl_sim.sh -- gate-level simulation of the open SoC with Xcelium, with the
# same bench and tests as the RTL simulation (sim/tb_opensoc.v with GL defined:
# no references into the design, supply ports driven).
#
# Usage: sim/run_gl_sim.sh <netlist.v> <test> [<netlist.sdf> [max|typ|min]]
#   netlist  the flat netlist with supply pins from the routed design
#            (signoff/write_sim_netlist.sh: openframe_project_wrapper.sim.v), or,
#            with KIND=synth, Genus's netlist with supply pins
#            (Cadence/outputs/openframe_project_wrapper_gate_power.v), whose
#            DFFRAM blocks have no supply pins yet and whose ADC_VREF net is
#            not yet on pad 15's reference pin
#   test     boot, flash_none, flash_bad, flash_long, flash_busy, flash_ok, memtest, io, irq, flashprog, jtag,
#            sensing (see sim/tb_opensoc.v)
#   sdf      annotate with this SDF file (default: unit-delay cells, no timing);
#            the corner of the triplets: max (default), typ or min. An SDF from
#            Innovus names instances with "/": it is rewritten for the flat
#            netlist by ../openframe/sim/sdf_flat_names.py.
# Environment:
#   PDK_ROOT  the sky130A directory (libs.ref/sky130_fd_sc_hd/verilog)
#   KIND      pnr (default) or synth, as above
#   RUN_DIR   default sim/run/gl_<test>
#   DEFINES   e.g. "+define+OPENSOC_RAM_2BLK" for a two-block netlist
#   SEED      seed of the design's random initial state (default 1; below)
#   MEM_GATES=1  (KIND=pnr) the four DFFRAM blocks as ChipFoundry's gate netlists
#             (OL-DFFRAM hdl/gl/DFFRAM512x32.v, with supply pins as the routed
#             netlist connects them) in place of the behavioural model, and with
#             an SDF each block annotated with the block's own SDF of the corner
#             (timing/sdf/max_ss_100C_1v60, nom_tt_025C_1v80, min_ff_n40C_1v95).
#             The behavioural model changes Do0 at its CLK pin with no delay,
#             while the layout clocks the blocks about 3 ns early (they have
#             their own clock tree and a CLK-to-Do0 delay of several ns): with
#             SDF that makes the read data race the processor's clock, so runs
#             with SDF should use MEM_GATES=1. The random initial state below
#             covers the blocks' storage latches too.
#   DFFRAM_ROOT  the OL-DFFRAM tree (default ../openframe/ip/OL-DFFRAM, where
#             ../openframe/fetch_dffram.sh --sim puts it)
#   XRUN_OPTS default "-nonotifier" with SDF (inputs the bench drives
#             asynchronously, such as the JTAG pins, make the synchronisers'
#             first flops report violations; they are counted in the summary)
# The models: sky130_fd_sc_hd cells with supply pins; the DFFRAM block with
# supply pins (../openframe/sim/dffram_pg_models.v; KIND=synth: the RTL model
# sim/dffram512x32_model.v); the team's sar_afe model with supply pins (its vref
# is pad 15's analog_io[15] or analog_noesd_io[15], config.tcl's adc_vref_pin; the
# bench drives both; KIND=synth: the bench forces the netlist's ADC_VREF net).
# Initial state: every flop and latch of the design (not of the bench) starts
# with a random 0 or 1 (xrun -xminit_file "tb_opensoc.dut rand_2state:SEED"), as
# in silicon. Without it the cells without reset (Hazard3's register file,
# RESET_REGFILE 0, and the FIFOs' data) start as X, and the X-pessimism of the
# gate models stops the processor in its first instructions (it does not stop
# the RTL, nor the chip). Every flop that matters has a reset; run several
# seeds to see that nothing depends on the initial state.
# The last line is "TEST <name> PASS" or "TEST <name> FAIL ...".
# =====================================================================
set -uo pipefail
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(dirname "$SD")"
NET="${1:?usage: run_gl_sim.sh <netlist.v> <test> [<sdf> [max|typ|min]]}"
TEST="${2:?usage: run_gl_sim.sh <netlist.v> <test> [<sdf> [max|typ|min]]}"
SDF="${3:-}"
CORNER="${4:-max}"
KIND="${KIND:-pnr}"
: "${PDK_ROOT:?set PDK_ROOT to the sky130A directory}"
CELLS="$PDK_ROOT/libs.ref/sky130_fd_sc_hd/verilog"
[ -f "$CELLS/sky130_fd_sc_hd.v" ] || { echo "no $CELLS/sky130_fd_sc_hd.v"; exit 2; }
NET="$(cd "$(dirname "$NET")" && pwd)/$(basename "$NET")"
[ -f "$NET" ] || { echo "no netlist $NET"; exit 2; }
command -v xrun > /dev/null || { echo "xrun not on PATH"; exit 2; }
RUN="${RUN_DIR:-$SD/run/gl_$TEST}"
mkdir -p "$RUN"
AGRI="$ROOT/../../agriculture_soc_main"

PLUS=()
EXTRA_DEF=""
SWT="$ROOT/sw/tests"
case "$TEST" in
    flash_ok)   make -s -C "$SWT" BUILD="$RUN/sw" hello >/dev/null || exit 1
                PLUS+=("+flash=$RUN/sw/hello.flash.hex") ;;
    flash_bad)  make -s -C "$SWT" BUILD="$RUN/sw" hello >/dev/null || exit 1
                PLUS+=("+flash=$RUN/sw/hello.badsum.hex") ;;
    memtest)    RAMEND=0x20002000u; case "${DEFINES:-}" in *OPENSOC_RAM_2BLK*) RAMEND=0x20001000u ;; esac
                make -s -C "$SWT" BUILD="$RUN/sw" EXTRA_CFLAGS="-DRAM_END=$RAMEND" memtest >/dev/null || exit 1
                PLUS+=("+flash=$RUN/sw/memtest.flash.hex") ;;
    flash_long) make -s -C "$SWT" BUILD="$RUN/sw" hello >/dev/null || exit 1
                LONG=8196; case "${DEFINES:-}" in *OPENSOC_RAM_2BLK*) LONG=4100 ;; esac
                python3 -I "$ROOT/sw/bootrom/mkflashimg.py" "$RUN/sw/hello.bin" "$RUN/sw/long.hex" --claim-length=$LONG >/dev/null || exit 1
                PLUS+=("+flash=$RUN/sw/long.hex") ;;
    flash_busy) make -s -C "$SWT" BUILD="$RUN/sw" hello >/dev/null || exit 1
                PLUS+=("+flash=$RUN/sw/hello.flash.hex")
                EXTRA_DEF="+define+OF_FLASH_BUSY_NS=3000000" ;;
    irq)        make -s -C "$SWT" BUILD="$RUN/sw" irq >/dev/null || exit 1
                PLUS+=("+flash=$RUN/sw/irq.flash.hex") ;;
    io)         make -s -C "$SWT" BUILD="$RUN/sw" io >/dev/null || exit 1
                PLUS+=("+flash=$RUN/sw/io.flash.hex") ;;
    sensing)    make -s -C "$SWT" BUILD="$RUN/sw" sensing >/dev/null || exit 1
                PLUS+=("+flash=$RUN/sw/sensing.flash.hex") ;;
    flash_none) PLUS+=("+noflash") ;;
    boot|jtag|flashprog) ;;
    ramirq) echo "ramirq forces an internal net: RTL only"; exit 2 ;;
    *) echo "unknown test $TEST"; exit 2 ;;
esac

MEMNET=""; SDF512=""
if [ -n "${MEM_GATES:-}" ]; then
    [ "$KIND" = pnr ] || { echo "MEM_GATES=1 needs KIND=pnr (the blocks' supply pins)"; exit 2; }
    DFFRAM_DIR="${DFFRAM_ROOT:-$ROOT/../openframe/ip/OL-DFFRAM}"
    MEMNET="$DFFRAM_DIR/hdl/gl/DFFRAM512x32.v"
    [ -f "$MEMNET" ] || { echo "MEM_GATES=1: no $MEMNET (../openframe/fetch_dffram.sh --sim)"; exit 2; }
    if [ -n "$SDF" ]; then
        case "$CORNER" in max) C512=max_ss_100C_1v60 ;; typ) C512=nom_tt_025C_1v80 ;; min) C512=min_ff_n40C_1v95 ;; esac
        SDF512="$DFFRAM_DIR/timing/sdf/$C512/DFFRAM512x32__$C512.sdf"
        [ -f "$SDF512" ] || { echo "MEM_GATES=1: no $SDF512 (../openframe/fetch_dffram.sh --sim)"; exit 2; }
    fi
fi

XOPTS=""
{
    echo "+define+GL"
    echo "+define+USE_POWER_PINS"
    for d in ${DEFINES:-} ${EXTRA_DEF:-}; do echo "$d"; done
    if [ -n "$SDF" ]; then
        case "$CORNER" in max) MTM=MAXIMUM ;; typ) MTM=TYPICAL ;; min) MTM=MINIMUM ;; *) echo "corner max|typ|min"; exit 2 ;; esac
        if [ "$KIND" = pnr ]; then
            # (its report goes to stderr: stdout of this block is the argument file)
            # (with MEM_GATES the blocks' CELL entries are left out: their
            # delays come from their own SDF; the wires to their pins stay)
            python3 -I "$ROOT/../openframe/sim/sdf_flat_names.py" "$SDF" "$RUN/netlist.flat.sdf" \
                ${MEM_GATES:+'^DFFRAM512x32$'} >&2 || exit 2
            SDFUSE="$RUN/netlist.flat.sdf"
        else
            SDFUSE="$SDF"
        fi
        # (the quotes escaped: xrun's argument files strip plain ones)
        echo "+define+SDF_FILE=\\\"$SDFUSE\\\""
        echo "+define+SDF_MTM=\\\"$MTM\\\""
        [ -n "$SDF512" ] && echo "+define+SDF_MEM_512=\\\"$SDF512\\\""
        XOPTS="${XRUN_OPTS--nonotifier}"
    else
        echo "+define+FUNCTIONAL"
        echo "+define+UNIT_DELAY=#1"
        XOPTS="${XRUN_OPTS-}"
    fi
    echo "$NET"
    echo "$CELLS/primitives.v"
    echo "$CELLS/sky130_fd_sc_hd.v"
    echo "$SD/spiflash_model.v"
    echo "$SD/tb_opensoc.v"
    if [ "$KIND" = pnr ] && [ -n "$MEMNET" ]; then
        echo "+define+MEM_GATES"
        echo "$MEMNET"
        echo "$AGRI/ADC/sim/sar_afe_model.v"
    elif [ "$KIND" = pnr ]; then
        echo "$ROOT/../openframe/sim/dffram_pg_models.v"
        echo "$AGRI/ADC/sim/sar_afe_model.v"
    else
        # the synthesis netlist connects no supply pins of the DFFRAM blocks, and
        # leaves ADC_VREF unconnected (the bench forces it, GL_SYNTH)
        echo "+define+GL_SYNTH"
        echo "$SD/dffram512x32_model.v"
        echo "$AGRI/ADC/sim/sar_afe_model.v"
    fi
} > "$RUN/files.f"

echo "tb_opensoc.dut rand_2state:${SEED:-1}" > "$RUN/xminit.txt"

cd "$RUN" || exit 1
# shellcheck disable=SC2086
xrun -64bit -q -access +rw -timescale 1ns/1ps -top tb_opensoc -f files.f \
     -xminit_file xminit.txt -delay_udp_xminitialize $XOPTS -exit \
     +test="$TEST" ${PLUS[@]+"${PLUS[@]}"} > sim.log 2>&1
grep -E "^\[|^TEST|\*\*\*" sim.log | tail -40 > summary.log
cat summary.log
if [ -n "$SDF" ]; then
    echo "SDF: $(grep -c 'SDFINF\|SDFNEP' sim.log) instance/path warnings; timing violations: $(grep -c 'Timing violation\|violation' sim.log)"
fi
grep -q "^TEST $TEST PASS" sim.log
