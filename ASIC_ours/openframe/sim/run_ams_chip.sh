#!/bin/bash
# =====================================================================
# run_ams_chip.sh -- a program from the board's flash, on the chip with its converters at transistor level:
# the board run of run_board_sim.sh (the boot ROM copies the program from the SPI flash, the program prints
# on UART2) in Xcelium's mixed-signal mode, the four converters' macros bound to their Spectre netlists
# (schematic or extracted), and the board's analog side and its sensors as electrical models at the pads
# (of_ams_chip_board.vams, in the frame model under OF_AMS_CHIP). ams_chip_check.py then compares every code
# the program printed with the voltages its conversion sampled: at the pads, and the sensor's own.
#
# Usage: ./run_ams_chip.sh <netlist_dir> <run_dir> [TESTNAME] [sdf]
#   <netlist_dir>, RTL=1 with "-", sdf, SDF_CORNER: as run_board_sim.sh / run_gl_sim.sh.
#   TESTNAME defaults to of_ams_chip_logger (its source and its variants: ams_chip_sw/).
# Env: AMS_MACROS   sch (default), pex, or four of them comma-separated (converters 0..3)
#      AMS_CHIP_PEX_DIR  the extracted netlists' directory (<dir>/sar_macro/joined.scs, .../sar_macro_hv/...)
#      AMS_CORNER   tt (default), ss, ff, sf, fs: the macros' models; AMS_TEMP (default 27)
#      AMS_SCN      the board and its sensors (ams_chip_prep.py --list; default plumb)
#      AMS_VREF     the reference source's voltage (default 1.8); AMS_VREF_ABSENT=1: no source on the pin
#      AMS_ZSTUCK=1 the zero switches never close (a bench fault); AMS_SWAP=1 the board's two pairs
#                   wired to each other's pads (a bench fault)
#      AMS_STOP     the analog transient's length in s (default 1.0: longer than the run)
#      AMS_ERRPRESET, AMS_RELTOL  Spectre's error control (default conservative, its own reltol)
#      AMS_TOL      the check's tolerance in LSB (default 1.0); AMS_GAIN the converters' gain error taken
#                   out (default 0 for sch, 0.0146 for pex: BOARD.md U2)
#      BOARD_LINES, TIMEOUT_NS, BOARD_SILENT_MS: as run_board_sim.sh (BOARD_LINES default: the program's
#      sample lines + its other lines, given by AMS_LINES; default 5)
# Exit: 0 when run_board_sim.sh passed and ams_chip_check.py passed; 1 otherwise; 2 nothing simulated.
# Logs: <run_dir>/<TESTNAME>/logs/run_<TESTNAME>.log (the simulator's: read it only through a filter,
# it echoes file names of licensed sources); <run_dir>/ams_chip_<TESTNAME>.txt (the monitor's and the
# program's lines only) and <run_dir>/ams_chip_<TESTNAME>.verdict (the check).
# =====================================================================
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 2 ] || { sed -n '2,30p' "$0"; exit 2; }
NETDIR="$1"; TEST="${3:-of_ams_chip_logger}"; MODE="${4:-}"
mkdir -p "$2"; RUN="$(cd "$2" && pwd)"
OUT="$RUN/$TEST"; mkdir -p "$OUT"
set +u; source ~/.bashrc > /dev/null 2>&1; set -u
: "${SKY130:?set SKY130 (the sky130 model directory)}"
: "${AMSHOME:?AMSHOME (Xcelium) not set}"

M=gl; [ -n "${RTL:-}" ] && M=rtl
PREP=(python3 "$SD/ams_chip_prep.py" --out "$OUT" --mode $M --macros "${AMS_MACROS:-sch}" --corner "${AMS_CORNER:-tt}"
      --temp "${AMS_TEMP:-27}" --stop "${AMS_STOP:-1.0}" --scn "${AMS_SCN:-plumb}" --vref "${AMS_VREF:-1.8}" --zstuck "${AMS_ZSTUCK:-0}"
      --errpreset "${AMS_ERRPRESET:-conservative}" --reltol "${AMS_RELTOL:-}")
[ "$M" = gl ] && PREP+=(--net "$NETDIR")
[ -n "${AMS_VREF_ABSENT:-}" ] && PREP+=(--vref-absent)
"${PREP[@]}" || exit 2

CL="$AMSHOME/tools.lnx86/affirma_ams/etc/connect_lib"
A="-analogcontrol $OUT/ams_chip_acf.scs -amsconnrules ConnRules_18V_full_fast -discipline logic $CL/ConnRules18.vams"
A="$A $SD/of_ams_chip_board.vams $OUT/ams_chip_amsd.scs +define+OF_AMS_CHIP"
# the connect modules the elaborator put in, and where (read by ams_chip_ie.sh)
A="$A -ieinfo -ieinfo_log $OUT/ams_chip_ieinfo.log"
[ -n "${AMS_SWAP:-}" ] && A="$A +define+OF_AMS_CHIP_SWAP"
[ "$MODE" = sdf ] && A="-nonotifier $A"
export XRUN_OPTS="$A ${AMS_XRUN_EXTRA:-}"
export NO_GLITCH_MON=1
export BOARD_LINES="${BOARD_LINES:-${AMS_LINES:-5}}"
# the program waits for its inputs to settle after the zero switches open (OFAC_SETTLE) without printing
export BOARD_SILENT_MS="${BOARD_SILENT_MS:-150}"
export AMS_CHIP_PEX_DIR="${AMS_CHIP_PEX_DIR:-}"
# the programs of these runs are in ams_chip_sw/ (sim/ is no build input): built for the real memories
if [ -d "$SD/ams_chip_sw/$TEST" ]; then
    export MAKE_ARGS="PROJ_SW_DIR=$SD/ams_chip_sw ${MAKE_ARGS:-}"
    export SMALL_SW="${SMALL_SW-1}"
fi

echo "=== run_ams_chip: $TEST ($M${MODE:+, $MODE ${SDF_CORNER:-slow}}), macros ${AMS_MACROS:-sch} ${AMS_CORNER:-tt} ${AMS_TEMP:-27} C, scenario ${AMS_SCN:-plumb} ($(date '+%F %T'))"
"$SD/run_board_sim.sh" "$NETDIR" "$RUN" "$TEST" $MODE > "$RUN/board_$TEST.ams.out" 2>&1
BRC=$?
# run_board_sim.sh's own lines that are ours (its verdict, the ROM's and the program's lines)
grep -a -E "^RESULT|^=== board mode|^\[BOARD\] (UART2|end|ERROR)|^\[OPENFRAME\] (ERROR|pad configuration)|BOARD VALUES|^    (make exit|ERROR)" "$RUN/board_$TEST.ams.out" | head -60
RL="$OUT/logs/run_$TEST.log"
[ -f "$RL" ] || { echo "run_ams_chip: no run log"; exit 2; }
# our own lines only: the monitor, the board's serial port, the simulator's analog summary
# (an AMS run's progress dots can come first on a line: taken off before matching)
sed -E 's/^[. 0-9]*(AMSC |\[BOARD\] )/\1/' "$RL" | grep -a -E "^AMSC |^\[BOARD\] UART2|^\[BOARD\] end|spectre completes with|Simulation (stopped|complete)" > "$RUN/ams_chip_$TEST.txt"
grep -a -A6 "Circuit inventory" "$RL" | grep -a -o -E "(bsim4|capacitor|resistor|vsource|diode) +[0-9]+" | tr -s ' ' | paste -sd, - | sed 's/^/inventory: /' >> "$RUN/ams_chip_$TEST.txt"
G="${AMS_GAIN:-}"; [ -z "$G" ] && { case "${AMS_MACROS:-sch}" in *pex*) G=0.0146;; *) G=0;; esac; }
python3 "$SD/ams_chip_check.py" "$RUN/ams_chip_$TEST.txt" --tol "${AMS_TOL:-1.0}" --gain "$G" ${AMS_CHECK_ARGS:-} | tee "$RUN/ams_chip_$TEST.verdict"
CRC=${PIPESTATUS[0]}
echo "run_ams_chip: run_board_sim.sh exit $BRC, ams_chip_check.py exit $CRC"
[ $BRC = 2 ] && exit 2
[ $BRC = 0 ] && [ $CRC = 0 ] && exit 0
exit 1
