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
#                           time (default 30; 150 with XIP or XIP_TEST);
#      BOARD_FLOAT=<0|1>    what a floating header pin reads (default 1). The
#                           board has no pulls on its header pins: a program
#                           must pass with either. 0 also stands for a
#                           pull-down on GPIO 8;
#      EXPECT_FAIL=1        a negative test: exits 0 only if the result is FAIL
#                           because the program, loaded and started, printed
#                           not one line on UART2;
#      TIMEOUT_NS           as run_gl_sim.sh (default here 400000000);
#      ROMLESS=1            (RTL only) a start without the boot ROM, as a debug
#                           probe does it on a chip whose data memory does not
#                           work (../BOARD.md, "A chip whose memories do not
#                           work"): of_dead_mem.sv holds REMAP at 0 from time 0,
#                           so the processor takes the image's own vectors from
#                           the instruction memory (preloaded; the flash is not
#                           read) and the ROM never runs. The SWD path itself is
#                           not simulated. PASS as above, except that not one
#                           line may come from the ROM;
#      DEADMEM="<blocks>"   the blocks whose read data is held at 0 from time
#                           0, any of dmem imem_lo imem_hi expram, separated by
#                           spaces or commas (with ROMLESS
#                           the default is dmem; "" for none). Also on a
#                           netlist (the blocks as models, not MEM_GATES);
#      XIP_TEST=<program>   (RTL or a netlist) a second program in the flash, linked to
#                           run straight from it (run_gl_sim.sh). With
#                           DEADMEM naming imem_lo the boot ROM cannot start
#                           the first program and must run this one from the
#                           flash: PASS then needs the ROM's lines "nanosoc
#                           OpenFrame boot", "memory: BAD SUM" and "flash: in
#                           place" and the program's lines, and no
#                           "REMAP->IMEM0". With a working memory the first
#                           program must start as ever;
#      XIP=1                (RTL or a netlist; with ROMLESS RTL only) TESTNAME itself is such a program and
#                           the only one in the flash (run_gl_sim.sh FLASH=xip):
#                           the ROM finds no ordinary image ("flash: no
#                           image") and runs it from the flash ("flash: in
#                           place"). With ROMLESS=1 the bench starts it as a
#                           debug probe would, without the ROM: the flash
#                           block's hand-over bit set, stack pointer and entry
#                           from the image (of_dead_mem.sv +OF_XIP_HANDOVER;
#                           DEADMEM then defaults to "dmem imem_hi": the
#                           bench's start reads the two words through the
#                           instruction memory's lower block);
#      XIP_BAD=1            with XIP_TEST or XIP (not ROMLESS): one bit of the
#                           program in the flash is wrong (run_gl_sim.sh). PASS
#                           is then that the ROM does NOT run it: "flash: BAD
#                           SUM at 0x2000" and its stop line on UART2, no
#                           "flash: in place", no program line.
#                           Give TIMEOUT_NS: the run ends there;
#      OF_LD=<script>       the program's linker script (run_gl_sim.sh); with
#                           ROMLESS the default is ../sw/openframe_expram.ld.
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
export CLK_HALF_NS="${CLK_HALF_NS:-50}"
export TIMEOUT_NS="${TIMEOUT_NS:-400000000}"
unset NOHOST            # run_gl_sim.sh's own no-host run stops when the program starts
# A program run from the flash is some fifty times slower than one in the instruction memory, and its first
# character comes about 30 ms after the ROM's last line (board_uart_init() first lets the ROM's characters out,
# with a delay loop sized for the instruction memory's speed): more silence is allowed there.
[ -n "${XIP:-}${XIP_TEST:-}" ] && BOARD_SILENT_MS="${BOARD_SILENT_MS:-150}"
MON="$SD/of_board_mon.sv -top of_board_mon +define+OF_BOARD_LINES=$NEED"
MON="$MON +define+OF_BOARD_SILENT_MS=${BOARD_SILENT_MS:-30} +define+OF_BOARD_FLOAT=${BOARD_FLOAT:-1}"
NDEAD=0; INPLACE=
DEADMEM_SET="${DEADMEM+x}"; DEADMEM="${DEADMEM//,/ }"; [ -n "$DEADMEM_SET" ] || unset DEADMEM
if [ -n "${ROMLESS:-}${DEADMEM:-}${XIP:-}${XIP_TEST:-}" ]; then
    [ -n "${MEM_GATES:-}" ] && [ -n "${DEADMEM:-}" ] && { echo "DEADMEM needs the memory blocks as models (no MEM_GATES)"; exit 2; }
    MON="$MON $SD/of_dead_mem.sv -top of_dead_mem"
fi
if [ -n "${ROMLESS:-}" ]; then
    [ -n "${RTL:-}" ] || { echo "ROMLESS=1 needs RTL=1"; exit 2; }
    if [ -n "${XIP:-}" ]; then
        export FLASH=xip                # the program in the flash only, run from there
        DEADMEM="${DEADMEM-dmem imem_hi}"
        MON="$MON +OF_XIP_HANDOVER"
    else
        export FLASH=skip               # the image preloaded into the instruction memory
        export OF_LD="${OF_LD:-$SD/../sw/openframe_expram.ld}"
    fi
    MON="$MON +define+OF_BOARD_ROMLESS +OF_ROMLESS"
    DEADMEM="${DEADMEM-dmem}"
elif [ -n "${XIP:-}" ]; then
    export FLASH=xip; INPLACE=1
else
    export FLASH=boot
    [ -n "${XIP_TEST:-}" ] && case " ${DEADMEM:-} " in *" imem_lo "*) INPLACE=1;; esac
fi
for b in ${DEADMEM:-}; do
    case "$b" in
        dmem|imem_lo|imem_hi|expram) MON="$MON +OF_KILL_$(echo "$b" | tr a-z A-Z)"; NDEAD=$((NDEAD + 1));;
        *) echo "DEADMEM: any of dmem, imem_lo, imem_hi, expram"; exit 2;;
    esac
done
export -n DEADMEM 2> /dev/null      # (run_gl_sim.sh has the option too: the bench is named once, here)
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
grep -a -E "^\[BOARD\]|^\[DEADMEM\]|^\[OPENFRAME\] (ERROR|pad configuration)" "$RL"

why=""
fail () { why="${why:+$why; }$1"; }
rom  () { grep -a -q -x -F "[BOARD] UART2 rom : $1" "$RL"; }
prog () { grep -a "^\[BOARD\] UART2 prog: " "$RL" | sed 's/^\[BOARD\] UART2 prog: //'; }
NPL="$(prog | wc -l)"
NOK="$(prog | grep -a -c -E -e "${EXPECT_RE:-^}")"
# the program was loaded and started, and not one line came out of UART2
SILENT=; rom "flash: loaded" && [ "$NPL" = 0 ] && SILENT=1
[ -n "${ROMLESS:-}" ] && [ "$NPL" = 0 ] && SILENT=1
if [ -n "$SILENT" ] && [ -n "${ROMLESS:-}" ]; then
    fail "the program printed nothing on UART2: started without the boot ROM, with DEADMEM=\"${DEADMEM:-}\" (a program that needs a dead block stops before its first line)"
elif [ -n "$SILENT" ]; then
    fail "the program printed nothing on UART2. A program that prints through UartStdOutInit() and UartPutc(), as the test programs do, is a host-link program: with no host no character ever leaves the stream port and the program waits there for ever. On the board, print through sw/board_uart.h"
elif [ "$NPL" -lt "$NEED" ]; then
    fail "the program printed $NPL lines, $NEED wanted"
elif [ "$NOK" -lt "$NPL" ]; then
    fail "$((NPL - NOK)) of the program's $NPL lines do not match \"$EXPECT_RE\""
fi
if [ -n "${ROMLESS:-}" ]; then
    grep -a -q "^\[BOARD\] UART2 rom :" "$RL" && fail "a line came from the boot ROM: the start without it did not take"
    grep -a -q "^\[DEADMEM\] start without the boot ROM" "$RL" || fail "of_dead_mem did not hold REMAP"
    [ -z "${XIP:-}" ] || grep -a -q "^\[DEADMEM\] the flash's pads handed" "$RL" || fail "of_dead_mem did not set the flash block's hand-over bit"
elif [ -n "$INPLACE" ] && [ -n "${XIP_BAD:-}" ]; then
    # the program in the flash is damaged: the ROM must stop as it does without one
    why=""
    FIRST="memory: BAD SUM"; LAST="memory: BAD SUM, stopped"
    [ -n "${XIP:-}" ] && { FIRST="flash: no image"; LAST="flash: no image, memory: no program, stopped"; }
    for l in "nanosoc OpenFrame boot" "$FIRST" "flash: BAD SUM at 0x2000" "$LAST"; do
        rom "$l" || fail "the boot ROM's line \"$l\" did not come out of UART2 whole"
    done
    rom "flash: in place" && fail "the boot ROM started the damaged program"
    rom "REMAP->IMEM0" && fail "the boot ROM started the instruction memory's program"
    [ "$NPL" = 0 ] || fail "$NPL lines came from a program"
elif [ -n "$INPLACE" ]; then
    # the ROM could not start a program from the instruction memory and ran the one in the flash
    FIRST="memory: BAD SUM"; [ -n "${XIP:-}" ] && FIRST="flash: no image"
    for l in "nanosoc OpenFrame boot" "$FIRST" "flash: in place"; do
        rom "$l" || fail "the boot ROM's line \"$l\" did not come out of UART2 whole"
    done
    rom "REMAP->IMEM0" && fail "the boot ROM started the instruction memory's program"
else
    for l in "nanosoc OpenFrame boot" "flash: loaded" "REMAP->IMEM0"; do
        rom "$l" || fail "the boot ROM's line \"$l\" did not come out of UART2 whole"
    done
fi
[ "$(grep -a -c -E "^\[DEADMEM\] .* reads? [0-9a-f]{8}$" "$RL")" = "$NDEAD" ] || fail "of_dead_mem did not kill the $NDEAD block(s) asked for"
grep -a -q "pad configuration check PASSED" "$RL" || fail "the pad configuration check did not pass"
# (a run in which the ROM must stop ends on the time limit: that one line is not an error then)
ENDS=; [ -n "$INPLACE" ] && [ -n "${XIP_BAD:-}" ] && ENDS="no end of test"
grep -a "^\[OPENFRAME\] ERROR\|^\[BOARD\] ERROR" "$RL" | grep -v -e "${ENDS:-^\$}" | grep -q . && fail "errors (above)"

if [ -n "${EXPECT_FAIL:-}" ]; then
    [ -z "$why" ] && { echo "RESULT: PASS, where a FAIL was expected"; exit 1; }
    [ -n "$SILENT" ] && { echo "RESULT: FAIL, as expected: $why"; exit 0; }
    echo "RESULT: FAIL, but not the expected way: $why"; exit 1
fi
[ -z "$why" ] && { echo "RESULT: PASS ($NPL program lines on UART2${EXPECT_RE:+, all matching \"$EXPECT_RE\"})"; exit 0; }
echo "RESULT: FAIL: $why"
exit 1
