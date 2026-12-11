#!/bin/bash
# =====================================================================
# run_frame_sim.sh -- the chip inside ChipFoundry's own frame (tb_frame.v).
#
# Usage: ./run_frame_sim.sh <netlist_dir> <run_dir> [A] [C] [B] [D]
#   <netlist_dir>  output of write_sim_netlist.tcl (openframe_project_wrapper.sim.v)
#   <run_dir>      simulation output, one directory per run (outside the repo)
#   runs (default: A C):
#     A  power-up, no button: the boot ROM's banner, "flash: loaded",
#        "REMAP->IMEM0" and the logger's lines (of_logger_sim from the flash), in
#        all three UART decoders (38,400 baud and -3 % / +3 %), 0 framing errors,
#        no pad unknown at any sample (frame_pad_judge.py none) nor at the end, the
#        flash pins' minima above 100 ns
#     C  the 1.8 V rails 2 us after the 3.3 V, after the frame's power-on reset:
#        UART2 silent (no character) until RESET is pressed at 5 ms, then the
#        ROM's banner. The pads (frame_pad_judge.py late1v8): with the 1.8 V up
#        and before the press EXACTLY the pads whose controls come from logic are
#        unknown (no reset has reached their flops: a board must hold RESET until
#        the 1.8 V is good) and none of the pads with fixed controls; after the
#        press none
#     B  RESET pressed 20 us at 150 ms, mid-program (prints, and no pad unknown at
#        any sample)
#     D  as A with every floating pin at a weak 0 (prints, and no pad unknown at
#        any sample)
# Env:
#   FRAME_XRUN_OPTS  more simulator options for every run (a control: -define FRAME_W0=32'h50494B53 deposits the
#                 boot ROM's skip word as a flip-flop data memory's word 0, which must change the ROM's path)
#   OF_FRAME_RTL  ChipFoundry's frame RTL: the directory holding defines.v,
#                 pads.v, caravel_openframe.v, chip_io_openframe.v, simple_por.v,
#                 xres_buf.v, constant_block.v, user_id_programming.v. It is not
#                 in this repository; take it from their precheck image, e.g.
#                   docker run --rm chipfoundry/mpw_precheck:latest \
#                       tar -C /opt/caravel -cf - verilog/rtl | tar -xf - -C <dir>
#                 (then OF_FRAME_RTL=<dir>/verilog/rtl)
#   OPENFRAME_PDK the open PDK (default /opt/pdk/sky130A): its libs.ref cell
#                 and pad models (sky130_fd_sc_hd, sky130_fd_sc_hvl, sky130_fd_io)
#   KEEP=1        keep each run's xcelium.d
# Exit 0 only when every run given passes (B and D: if they ran and no pad was
# unknown at a sample).
# What the bench covers and does not: tb_frame.v's header.
# =====================================================================
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 2 ] || { sed -n '2,38p' "$0"; exit 2; }
TOP=openframe_project_wrapper
NET="$(cd "$1" && pwd)" || exit 2
[ -f "$NET/$TOP.sim.v" ] || { echo "no $TOP.sim.v in $NET"; exit 2; }
mkdir -p "$2"; RUN="$(cd "$2" && pwd)"; shift 2
RUNS=("$@"); [ ${#RUNS[@]} -gt 0 ] || RUNS=(A C)
F="${OF_FRAME_RTL:?set OF_FRAME_RTL to ChipFoundry\'s frame RTL (see the header)}"
for f in defines.v pads.v caravel_openframe.v chip_io_openframe.v simple_por.v xres_buf.v constant_block.v user_id_programming.v; do
    [ -f "$F/$f" ] || { echo "no $F/$f (OF_FRAME_RTL)"; exit 2; }
done
P="${OPENFRAME_PDK:-/opt/pdk/sky130A}/libs.ref"
[ -f "$P/sky130_fd_io/verilog/sky130_fd_io.v" ] || { echo "no PDK pad models under $P"; exit 2; }

source "$SD/../Cadence/scripts/setup_env.sh" > /dev/null || { echo "environment setup failed"; exit 2; }
command -v xrun > /dev/null || { echo "xrun not on PATH"; exit 2; }
AGRI="$SD/../../../agriculture_soc_main"

# the logger program (of_logger_sim) built for the chip's memories, and its flash image
SWARGS=(TOOL_CHAIN=gcc "GNU_CC_FLAGS=-g -mthumb -mcpu=cortex-m0 -Os --specs=nano.specs -ffunction-sections -fdata-sections -Wl,--gc-sections $SD/../sw/small_puts.c" "LINKER_SCRIPT=$SD/../sw/openframe.ld")
mkdir -p "$RUN/sw/of_logger_sim"
make -C "$SOCLABS_PROJECT_DIR/nanosoc_tech" testcode TESTNAME=of_logger_sim SIM_TOP_DIR="$RUN/sw" \
     PROJ_SW_DIR="$(cd "$SD/../sw/testcodes" && pwd)" "${SWARGS[@]}" < /dev/null > "$RUN/make_sw.log" 2>&1
if grep -a -q -E "will not fit in region|region .* overflowed by" "$RUN/make_sw.log"; then
    echo "ERROR: the logger does not fit the chip's memories"; exit 1; fi
python3 "$SD/../sw/mkflashimg.py" "$RUN/sw/of_logger_sim/image.hex" --hex "$RUN/flash_logger.hex" \
    || { echo "no flash image (see $RUN/make_sw.log)"; exit 2; }

# the block of the data memory that holds its first word, in this netlist (the word is
# set at time 0): the one 256-word block, or the lower of two 128-word blocks
DMEM="$(grep -o -E '^ *DFFRAM256x32 +\\[^ ]*region_dmem_0[^ ]* ' "$NET/$TOP.sim.v" | head -1 | awk '{print $2}')"
[ -n "$DMEM" ] || DMEM="$(grep -o -E '^ *DFFRAM128x32 +\\[^ ]*region_dmem_0[^ ]*ram_lo[^ ]* ' "$NET/$TOP.sim.v" | head -1 | awk '{print $2}')"
# A data memory of flip-flops (the memory wrapper's sl_sram_ff: OF_HARDEN_DMEM_FF) has no block: its word 0
# goes in through the flops' back door (ffram_gl_preload.py, as run_gl_sim.sh does), once their clock has run
# (tb_frame.v, FRAME_DMEM_FF). Without it the boot ROM reads word 0 as unknown in simulation and the run is lost.
DMEMFF=
if [ -z "$DMEM" ] && grep -q -E "^ *sky130_fd_sc_hd__[a-z0-9_]+ +\\\\[^ ]*region_dmem_0[^ ]*g_1k\.u_ff[^ ]*RAM_reg\[0\]\[0\] " "$NET/$TOP.sim.v"; then
    python3 "$SD/ffram_gl_preload.py" "$RUN/frame_ff_preload.vh" "$NET/$TOP.sim.v" \
        'FRAME_DMEM_FF=u_frame.user_project:region_dmem_0[^ ]*g_1k\.u_ff:256' > "$RUN/frame_ff_preload.out" 2>&1 \
        || { echo "ERROR: not every flop of the data memory found (see $RUN/frame_ff_preload.out)"; exit 2; }
    DMEMFF=1
    echo "    data memory of flip-flops: word 0 set through the flops' back door (frame_ff_preload.vh)"
fi
[ -n "$DMEM$DMEMFF" ] || echo "    note: no data-memory block with word 0 in this netlist, and no flip-flops: the word is not set at time 0"
{ echo "\`default_nettype wire"
  [ -n "$DMEM" ] && printf '`define FRAME_DMEM u_frame.user_project.%s \n' "$DMEM"
  [ -n "$DMEMFF" ] && printf '`define FRAME_DMEM_FF\n'; } > "$RUN/frame_defs.v"
# which DFFRAM512x32 the netlist has, for dffram_pg_models.v (the released block's read data
# is 0 after an edge with EN0 low, the repository's holds): the database SIM_NETLIST_OK names
# (its own LEF), else DFFRAM512_KIND / OF_DFFRAM512; none of them with such a block: stop
K512=""; DB512="$(awk 'NR == 1 {print $NF}' "$NET/SIM_NETLIST_OK" 2> /dev/null)"
[ -n "$DB512" ] && [ -d "$DB512" ] && K512="$(OF_DFFRAM512= python3 "$SD/../signoff/build_config.py" dffram512 --db "$DB512" --other-build 2> /dev/null | tail -1)"
case "$K512" in repository|release) ;; *) K512="${DFFRAM512_KIND:-${OF_DFFRAM512:-}}";; esac
case "$K512" in
    repository) IDLE512=0;; release) IDLE512=1;;
    *) if grep -q -E "^ *DFFRAM512x32 " "$NET/$TOP.sim.v"; then
           echo "which DFFRAM512x32 the netlist has is not known: give DFFRAM512_KIND=repository|release, or a SIM_NETLIST_OK naming its database"; exit 2
       fi; IDLE512=0;;
esac
# spiflash_model.v includes the paths file of run_gl_sim.sh (for a monitor not used here)
echo "// written by run_frame_sim.sh: empty (spiflash_model.v includes it)" > "$RUN/openframe_gl_paths.vh"

one () {   # tag, xrun defines
    local tag=$1; shift
    local R="$RUN/$tag"; mkdir -p "$R"; cp -f "$RUN/flash_logger.hex" "$R/"
    ( cd "$R" && xrun -64bit -q -timescale 1ns/1ps -define USE_POWER_PINS -define FUNCTIONAL -define UNIT_DELAY=#1 -define OF_DFFRAM512_IDLE0=$IDLE512 \
        -define 'FLASH_FILE="flash_logger.hex"' -incdir "$F" -incdir "$RUN" \
        "$F/defines.v" "$F/pads.v" \
        "$P/sky130_fd_sc_hd/verilog/primitives.v" "$P/sky130_fd_sc_hd/verilog/sky130_fd_sc_hd.v" \
        "$P/sky130_fd_sc_hvl/verilog/primitives.v" "$P/sky130_fd_sc_hvl/verilog/sky130_fd_sc_hvl.v" \
        "$P/sky130_fd_io/verilog/sky130_fd_io.v" "$P/sky130_fd_io/verilog/sky130_ef_io.v" \
        "$F/user_id_programming.v" "$F/chip_io_openframe.v" "$F/constant_block.v" "$F/xres_buf.v" \
        "$F/caravel_openframe.v" "$F/simple_por.v" \
        "$RUN/frame_defs.v" "$NET/$TOP.sim.v" "$SD/dffram_pg_models.v" "$AGRI/ADC/sim/sar_macro_model.v" \
        "$SD/spiflash_model.v" "$SD/tb_frame.v" -top tb_frame "$@" ${FRAME_XRUN_OPTS:-} -l "$R/xrun.log" < /dev/null > /dev/null 2>&1 )
    local rc=$?
    [ -n "${KEEP:-}" ] || find "$R" -maxdepth 1 -name xcelium.d -type d -exec rm -rf {} + 2>/dev/null
    grep -a -E "^\[TB\]|\*E,|\*F,|sar_macro_model: ERROR" "$R/xrun.log" > "$R/tb.txt"
    echo "--- run $tag (xrun exit $rc)"; sed 's/^/    /' "$R/tb.txt" | cut -c1-200 | head -40
    return $rc
}
has () { grep -a -q -E "$2" "$1"; }
RC=0
for r in "${RUNS[@]}"; do
    case "$r" in
    A)  one A -define LINES=9 -define TIMEOUT_NS=230000000; T="$RUN/A/tb.txt"; ok=1
        for l in "nanosoc OpenFrame boot" "flash: loaded" "REMAP->IMEM0"; do
            for d in UART2 "U2-3%" "U2\+3%"; do has "$T" "^\[TB\] $d at [0-9]+: $l" || { echo "    A: no \"$l\" from $d"; ok=0; }; done
        done
        for d in UART2 "U2-3%" "U2\+3%"; do
            n=$(grep -a -c -E "^\[TB\] $d at [0-9]+: (t=|of_logger|converters)" "$T")
            [ "$n" -ge 5 ] || { echo "    A: $d has $n of the logger's lines (5 needed)"; ok=0; }
        done
        has "$T" "framing error at" && { echo "    A: framing errors"; ok=0; }
        has "$T" "^\[TB\] end at .* 0 framing errors; -3%: [0-9]+ chars [0-9]+ lines 0 framing; \+3%: [0-9]+ chars [0-9]+ lines 0 framing$" \
            || { echo "    A: framing errors (or no summary)"; ok=0; }
        has "$T" "pads that went X after the POR: 0;" || { echo "    A: a pad went X after the power-on reset"; ok=0; }
        has "$T" "pads X at the end: 0$" || { echo "    A: a pad is X at the end"; ok=0; }
        python3 -I "$SD/frame_pad_judge.py" "$T" "$NET/$TOP.sim.v" none || { echo "    A: a pad unknown at a sample"; ok=0; }
        python3 - "$T" <<'PYEOF' || ok=0
import re, sys
s = open(sys.argv[1]).read()
m = re.search(r'flash pins: (\d+) SCK rising edges.*?min SCK high ([\d.e+]+) ns, low ([\d.e+]+) ns; CS# setup ([\d.e+]+) ns, hold ([\d.e+]+) ns, high between commands ([\d.e+]+) ns; IO0 setup ([\d.e+]+) ns, hold ([\d.e+]+) ns', s)
if not m or int(m.group(1)) == 0:
    print("    A: no flash-pin timing"); sys.exit(1)
v = [float(x) for x in m.groups()[1:]]
if min(v) < 100.0:
    print("    A: a flash-pin minimum under 100 ns: %s" % v); sys.exit(1)
PYEOF
        has "$T" "\*E,|\*F,|TIMEOUT" && { echo "    A: an error or the timeout"; ok=0; }
        [ $ok = 1 ] && echo "    A: PASS" || { echo "    A: FAIL"; RC=1; };;
    C)  one C -define LINES=2 -define TIMEOUT_NS=60000000 -define VCCD_LATE_NS=2000 -define RESET_PRESS_NS=5000000
        T="$RUN/C/tb.txt"; ok=1
        tp=$(sed -n -E 's/^\[TB\] RESET pressed at ([0-9]+).*/\1/p' "$T" | head -1)
        t1=$(sed -n -E 's/^\[TB\] UART2 at ([0-9]+): .*/\1/p' "$T" | head -1)
        [ -n "$tp" ] || { echo "    C: RESET was not pressed"; ok=0; }
        has "$T" "UART2 characters before it: 0$" || { echo "    C: UART2 sent characters before the press"; ok=0; }
        [ -n "$t1" ] && [ -n "$tp" ] && [ "$t1" -gt "$tp" ] || { echo "    C: UART2 printed a line before the press ($t1, press $tp)"; ok=0; }
        has "$T" "^\[TB\] UART2 at [0-9]+: nanosoc OpenFrame boot" || { echo "    C: no banner after the press"; ok=0; }
        has "$T" "pads that went X after the POR: 0;" || { echo "    C: a pad went X"; ok=0; }
        has "$T" "pads X at the end: 0$" || { echo "    C: a pad is X at the end"; ok=0; }
        python3 -I "$SD/frame_pad_judge.py" "$T" "$NET/$TOP.sim.v" late1v8 \
            || { echo "    C: the pads unknown before the press are not exactly those with controls from logic, or one is unknown after it"; ok=0; }
        has "$T" "\*E,|\*F," && { echo "    C: an error"; ok=0; }
        has "$T" "framing error at" && { echo "    C: framing errors"; ok=0; }
        [ $ok = 1 ] && echo "    C: PASS" || { echo "    C: FAIL"; RC=1; };;
    B)  one B -define LINES=12 -define TIMEOUT_NS=260000000 -define RESET_PRESS_NS=150000000 || RC=1
        python3 -I "$SD/frame_pad_judge.py" "$RUN/B/tb.txt" "$NET/$TOP.sim.v" none || { echo "    B: FAIL (a pad unknown at a sample)"; RC=1; };;
    D)  one D -define FLOAT=0 -define LINES=9 -define TIMEOUT_NS=230000000 || RC=1
        python3 -I "$SD/frame_pad_judge.py" "$RUN/D/tb.txt" "$NET/$TOP.sim.v" none || { echo "    D: FAIL (a pad unknown at a sample)"; RC=1; };;
    *)  echo "unknown run $r (A, B, C or D)"; RC=2;;
    esac
done
[ $RC = 0 ] && echo "FRAME: PASSED (${RUNS[*]})" || echo "FRAME: FAILED"
exit $RC
