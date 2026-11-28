#!/bin/bash
# =====================================================================
# run_board_sim.sh -- a program run the way the development board runs it.
#
# Usage: ./run_board_sim.sh <netlist_dir> <run_dir> [TESTNAME] [sdf]
#   The arguments and the environment of run_gl_sim.sh, which does the work:
#   RTL=1 with "-" for <netlist_dir> simulates the wrapper's RTL; without RTL=1
#   it is the netlist in <netlist_dir>, and sdf, SDF_CORNER, MEM_GATES,
#   SMALL_SW and MAKE_ARGS mean what they mean there.
#   TESTNAME defaults to of_logger_sim.
#
# Every other simulation here runs under the SoC Labs testbench as a host:
# mode strap low, the program's characters taken from the stream port. This
# one is the board (of_board_mon.sv has the board's facts):
#   - the mode strap high (FT1248 + UART2), by the pad's own pull-up;
#   - no host: nothing on the host link's pins;
#   - the program in the flash only, copied by the boot ROM (FLASH=boot);
#   - the clock at the board's 10 MHz (CLK_HALF_NS=50; another value scales
#     time, the receiver's bit time included);
#   - UART2's transmit pad (GPIO 6) decoded at 38,400 baud, which is what the
#     board's USB serial port shows: <run_dir>/<TESTNAME>/logs/board_uart2.log.
# A program in ../sw/testcodes is found there and built for the real memories
# (SMALL_SW=1: ../sw/openframe.ld) without being asked.
#
# PASS: the boot ROM's three lines came out of UART2 ("nanosoc OpenFrame boot",
# "flash: loaded", "REMAP->IMEM0"), then at least BOARD_LINES lines from the
# program, each matching EXPECT_RE if that is given; no framing error; no error
# from the frame model or the monitor. Anything else is FAIL, with the reason.
# A program that prints through UartStdOutInit() and UartPutc(), as the test
# programs do, FAILS here: it is a host-link program and prints nothing on the
# board (and cuts the ROM's last line short). ../sw/board_uart.h is how a
# program for the board prints.
#
# Env: BOARD_LINES=<n>      program lines to wait for (default 5);
#      EXPECT_RE=<regex>    an extended regular expression that every line of
#                           the program must match (default: anything);
#      BOARD_SILENT_MS=<n>  the run ends when UART2 has been silent this long
#                           after the program started, in ms of the board's
#                           time (default 30);
#      BOARD_FLOAT=<0|1>    what a floating header pin reads (default 1). The
#                           board has no pulls on its header pins: a program
#                           must pass with either. 0 also stands for a
#                           pull-down on GPIO 8;
#      EXPECT_FAIL=1        a negative test: exits 0 only if the result is FAIL
#                           because the program, loaded and started, printed
#                           not one line on UART2;
#      TIMEOUT_NS           as run_gl_sim.sh (default here 400000000).
# Exits 0 on PASS (with EXPECT_FAIL=1: on the expected FAIL), 1 otherwise, 2
# when nothing was simulated.
# =====================================================================
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 2 ] || { sed -n '2,50p' "$0"; exit 2; }
NETDIR="$1"; TEST="${3:-of_logger_sim}"; MODE="${4:-}"
mkdir -p "$2"; RUN="$(cd "$2" && pwd)"
NEED="${BOARD_LINES:-5}"

if [ -d "$SD/../sw/testcodes/$TEST" ]; then
    export MAKE_ARGS="PROJ_SW_DIR=$(cd "$SD/../sw/testcodes" && pwd) ${MAKE_ARGS:-}"
    export SMALL_SW="${SMALL_SW-1}"
fi
export FLASH=boot
export CLK_HALF_NS="${CLK_HALF_NS:-50}"
export TIMEOUT_NS="${TIMEOUT_NS:-400000000}"
unset NOHOST            # run_gl_sim.sh's own no-host run stops when the program starts
MON="$SD/of_board_mon.sv -top of_board_mon +define+OF_BOARD_LINES=$NEED"
MON="$MON +define+OF_BOARD_SILENT_MS=${BOARD_SILENT_MS:-30} +define+OF_BOARD_FLOAT=${BOARD_FLOAT:-1}"
if [ "$MODE" = sdf ]; then export XRUN_OPTS="${XRUN_OPTS--nonotifier} $MON"
else                       export XRUN_OPTS="${XRUN_OPTS:-} $MON"; fi

OUT="$RUN/board_$TEST.out"; STAMP="$RUN/board_$TEST.started"
RL="$RUN/$TEST/logs/run_$TEST.log"
: > "$STAMP"
# run_gl_sim.sh's own verdict looks for the host's copy of the output, which
# is not there: only whether it simulated matters here
"$SD/run_gl_sim.sh" "$NETDIR" "$RUN" "$TEST" $MODE > "$OUT" 2>&1
if [ ! -f "$RL" ] || [ ! "$RL" -nt "$STAMP" ] || ! grep -a -q "^\[BOARD\] UART2: " "$RL"; then
    cat "$OUT"
    echo "RESULT: nothing was simulated (above: run_gl_sim.sh's output)"
    exit 2
fi

KIND="gate level${MODE:+, $MODE}"; [ -n "${RTL:-}" ] && KIND=RTL
echo "=== board mode: $TEST ($KIND), $(sed -n 's/^mkflashimg: //p' "$OUT")"
grep -a -E "^\[BOARD\]|^\[OPENFRAME\] (ERROR|pad configuration)" "$RL"

why=""
fail () { why="${why:+$why; }$1"; }
rom  () { grep -a -q -x -F "[BOARD] UART2 rom : $1" "$RL"; }
prog () { grep -a "^\[BOARD\] UART2 prog: " "$RL" | sed 's/^\[BOARD\] UART2 prog: //'; }
NPL="$(prog | wc -l)"
NOK="$(prog | grep -a -c -E -e "${EXPECT_RE:-^}")"
# the program was loaded and started, and not one line came out of UART2
SILENT=; rom "flash: loaded" && [ "$NPL" = 0 ] && SILENT=1
if [ -n "$SILENT" ]; then
    fail "the program printed nothing on UART2. A program that prints through UartStdOutInit() and UartPutc(), as the test programs do, is a host-link program: with no host no character ever leaves the stream port and the program waits there for ever. On the board, print through sw/board_uart.h"
elif [ "$NPL" -lt "$NEED" ]; then
    fail "the program printed $NPL lines, $NEED wanted"
elif [ "$NOK" -lt "$NPL" ]; then
    fail "$((NPL - NOK)) of the program's $NPL lines do not match \"$EXPECT_RE\""
fi
for l in "nanosoc OpenFrame boot" "flash: loaded" "REMAP->IMEM0"; do
    rom "$l" || fail "the boot ROM's line \"$l\" did not come out of UART2 whole"
done
grep -a -q "pad configuration check PASSED" "$RL" || fail "the pad configuration check did not pass"
grep -a -q "^\[OPENFRAME\] ERROR\|^\[BOARD\] ERROR" "$RL" && fail "errors (above)"

if [ -n "${EXPECT_FAIL:-}" ]; then
    [ -z "$why" ] && { echo "RESULT: PASS, where a FAIL was expected"; exit 1; }
    [ -n "$SILENT" ] && { echo "RESULT: FAIL, as expected: $why"; exit 0; }
    echo "RESULT: FAIL, but not the expected way: $why"; exit 1
fi
[ -z "$why" ] && { echo "RESULT: PASS ($NPL program lines on UART2${EXPECT_RE:+, all matching \"$EXPECT_RE\"})"; exit 0; }
echo "RESULT: FAIL: $why"
exit 1
