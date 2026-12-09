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
#      DEADMEM="<blocks>"   the pre-hardened memory blocks whose read data is
#                           held at 0 from time 0 (of_dead_mem.sv), any of dmem
#                           imem_lo imem_hi expram, and dlo dhi where the data
#                           memory is two blocks (dmem is then both). With
#                           ROMLESS the default is dmem ("" for none). Without
#                           ROMLESS it is the standing test of a chip whose
#                           memory block has failed, RTL or gate level: the boot
#                           from the flash must still END in the running program
#                           (PASS as above);
#      EXPECT_DEAD=dmem|imem  the negative control of that test, for a design
#                           without the flip-flop stand-ins or the run from the
#                           flash: exits 0 only on the failure such a chip
#                           shows. dmem: the ROM's banner on UART2 and then
#                           nothing (the ROM's stack is in the dead block; the
#                           run ends on TIMEOUT_NS, default here 30 ms of the
#                           board's time). imem: the banner, "memory: BAD SUM"
#                           three times, "memory: BAD SUM, stopped", no program
#                           (the run ends at the stop line; the flash holds a
#                           12-byte program, FLASH_TINY, so that the three
#                           reads are short). DEADMEM defaults
#                           to dmem or imem_lo. Any other outcome, a boot that
#                           works included, is exit 1;
#      EXPECT_ABSENT=1      with DEADMEM: the run passes only if NONE of the blocks
#                           named is in the design (that memory is flip-flops):
#                           the standing test of "this memory has no block left
#                           to die". The program must run as in any board run;
#      ROM_LINES="a|b|c"    the lines the boot ROM must put on UART2 before the
#                           program's (default "nanosoc OpenFrame boot|flash:
#                           loaded|REMAP->IMEM0");
#      XIP_TEST=<program>   a second program in the flash, linked to run straight
#                           from it (run_gl_sim.sh; XIP_LD=<script> for another
#                           linker script of ../sw). With DEADMEM naming imem_lo
#                           the boot ROM cannot start the first program and must
#                           run this one from the flash: ROM_LINES then defaults
#                           to "nanosoc OpenFrame boot|memory: BAD SUM|flash: in
#                           place", and "REMAP->IMEM0" must NOT appear. With a
#                           working memory the first program must start as ever;
#      XIP=1                TESTNAME itself is such a program and the only one
#                           in the flash (run_gl_sim.sh FLASH=xip): the ROM finds
#                           no ordinary image and runs it from the flash
#                           (ROM_LINES defaults to "nanosoc OpenFrame boot|flash:
#                           no image|flash: in place"). With ROMLESS=1 (RTL) the
#                           bench starts it as a debug probe would, without the
#                           ROM: the flash block's hand-over bit set, stack
#                           pointer and entry from the image (of_dead_mem.sv
#                           +OF_XIP_HANDOVER; DEADMEM then defaults to "dmem
#                           imem_hi": the bench's start reads the two words
#                           through the instruction memory's lower block);
#      XIP_IO3=low|nodrive  (of_xip_board.sv) the flash's IO3, its hold input on a
#                           part without quad-enable, reads 0 whenever the chip
#                           does not drive GPIO 37 (the board has no pull-up
#                           there): low. A run from the flash then passes only
#                           because the wrapper drives the pin high. nodrive
#                           (RTL) is the control: the wrapper's drive is taken
#                           away while the block has the pads; the flash is
#                           held and nothing can start from it;
#      XIP_BAD=1            with XIP_TEST or XIP (not ROMLESS): one bit of the
#                           program in the flash is wrong (run_gl_sim.sh). PASS
#                           is then that the ROM does NOT run it: "flash: BAD
#                           SUM at 0x2000" and its stop line on UART2, no
#                           "flash: in place", no program line. Give
#                           TIMEOUT_NS: the run ends there;
#      OF_LD=<script>       the program's linker script (run_gl_sim.sh); with
#                           ROMLESS the default is ../sw/openframe_expram.ld;
#      BOARD_ADCV=1         a known voltage on each converter's input, a
#                           different one for each, stepped after every sample
#                           (of_adc_value_mon.sv; BOARD_ADCV_ARGS adds its
#                           plusargs): the values the program prints are then
#                           checked against the ideal code of each converter's
#                           own input (below). Use of_logger_sim_all, which
#                           prints all four converters.
# The VALUES: every line of the logger's form ("t=<n> adc 1h=<code> ...") is
# checked by board_value_check.py: against the ideal codes of the inputs with
# BOARD_ADCV=1, otherwise against the codes the converters' model reports; one
# capture a line, in order (a repeated or stale sample fails), and the RTC
# seconds the lines print step by the program's period. A line that matches no
# capture, or a step that is not the period, is FAIL.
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
# character comes 50 to 70 ms after the ROM's last line (the ROM's own pause, then board_uart_init()'s delay loop,
# sized for the instruction memory's speed): more silence is allowed there.
[ -n "${XIP:-}${XIP_TEST:-}" ] && BOARD_SILENT_MS="${BOARD_SILENT_MS:-150}"
# the blocks of DEADMEM may be separated by commas
if [ -n "${DEADMEM+x}" ]; then DEADMEM="${DEADMEM//,/ }"; fi
INPLACE=        # the boot ROM must run the flash's second program where it stands
MON="$SD/of_board_mon.sv -top of_board_mon +define+OF_BOARD_LINES=$NEED"
MON="$MON +define+OF_BOARD_SILENT_MS=${BOARD_SILENT_MS:-30} +define+OF_BOARD_FLOAT=${BOARD_FLOAT:-1}"
case "${EXPECT_DEAD:-}" in
    "") ;;
    dmem) DEADMEM="${DEADMEM-dmem}"
          # (in the bench's time: the timeout scales with the clock as the board's time does)
          export TIMEOUT_NS="${EXPECT_DEAD_NS:-$(( 30000000 * CLK_HALF_NS / 50 ))}";;
    imem) DEADMEM="${DEADMEM-imem_lo}"
          # only the ROM's lines matter: a 12-byte program, so that its three reads are short
          export FLASH_TINY="${FLASH_TINY-1}";;
    *) echo "EXPECT_DEAD: dmem or imem"; exit 2;;
esac
[ -n "${EXPECT_DEAD:-}" ] && [ -n "${ROMLESS:-}" ] && { echo "EXPECT_DEAD is for a boot from the flash (no ROMLESS)"; exit 2; }
[ -n "${EXPECT_DEAD:-}" ] && MON="$MON +define+OF_BOARD_END_ON_STOP"
if [ -n "${ROMLESS:-}" ]; then
    [ -n "${RTL:-}" ] || { echo "ROMLESS=1 needs RTL=1"; exit 2; }
    if [ -n "${XIP:-}" ]; then
        export FLASH=xip                # the program in the flash only, run from there
        DEADMEM="${DEADMEM-dmem imem_hi}"
        MON="$MON +OF_XIP_HANDOVER +define+OF_DEADMEM_XIP"
    else
        export FLASH=skip               # the image preloaded into the instruction memory
        export OF_LD="${OF_LD:-$SD/../sw/openframe_expram.ld}"
    fi
    MON="$MON +define+OF_BOARD_ROMLESS +OF_ROMLESS"
    DEADMEM="${DEADMEM-dmem}"
elif [ -n "${XIP:-}" ]; then
    export FLASH=xip; INPLACE=1         # the flash holds only a program to run from it
    ROM_LINES="${ROM_LINES:-nanosoc OpenFrame boot|flash: no image|flash: in place}"
elif [ -n "${XIP_TEST:-}" ] && case " ${DEADMEM:-} " in *" imem_lo "*) true;; *) false;; esac; then
    export FLASH=boot; INPLACE=1        # both programs in the flash, the instruction memory's lower block dead
    ROM_LINES="${ROM_LINES:-nanosoc OpenFrame boot|memory: BAD SUM|flash: in place}"
else
    export FLASH="${BOARD_FLASH:-boot}"
    # BOARD_FLASH=skip: the program preloaded and the host's skip word in the data memory, so that the ROM skips
    # the flash: a shortened boot (the mixed-signal runs with the layout's delays, run_ams_chip.sh)
    [ "${BOARD_FLASH:-}" = skip ] && ROM_LINES="${ROM_LINES:-nanosoc OpenFrame boot|flash: skipped, host|REMAP->IMEM0}"
    # a program for a chip whose data blocks do not work keeps its data and stack out of them
    case " ${DEADMEM:-} " in *" dmem "*|*" dlo "*|*" dhi "*)
        [ -z "${EXPECT_DEAD:-}" ] && export OF_LD="${OF_LD:-$SD/../sw/openframe_expram.ld}";;
    esac
fi
# XIP_IO3=nodrive is a control that must end like a damaged flash program does not: the flash is held, so the
# ROM cannot even read the second program's header: no "flash: in place", its usual stop line, no program line
XIP_HELD=; [ "${XIP_IO3:-}" = nodrive ] && [ -n "$INPLACE" ] && XIP_HELD=1
if [ -n "$XIP_HELD" ]; then
    if [ -n "${XIP:-}" ]; then ROM_LINES="nanosoc OpenFrame boot|flash: no image|flash: no image, memory: no program, stopped"
    else                       ROM_LINES="nanosoc OpenFrame boot|memory: BAD SUM|memory: BAD SUM, stopped"; fi
fi
if [ -n "$INPLACE" ] && [ -n "${XIP_BAD:-}" ]; then
    # the flash program is damaged: the ROM must say so and stop as it does without one
    if [ -n "${XIP:-}" ]; then ROM_LINES="nanosoc OpenFrame boot|flash: no image|flash: BAD SUM at 0x2000|flash: no image, memory: no program, stopped"
    else                       ROM_LINES="nanosoc OpenFrame boot|memory: BAD SUM|flash: BAD SUM at 0x2000|memory: BAD SUM, stopped"; fi
fi
if [ -n "${ROMLESS:-}" ] || [ -n "${DEADMEM:-}" ]; then
    MON="$MON $SD/of_dead_mem.sv -top of_dead_mem"
    for b in ${DEADMEM:-}; do
        case "$b" in
            dmem|imem_lo|imem_hi|expram|dlo|dhi) MON="$MON +OF_KILL_$(echo "$b" | tr a-z A-Z)";;
            *) echo "DEADMEM: any of dmem, imem_lo, imem_hi, expram, dlo, dhi"; exit 2;;
        esac
    done
fi
case "${XIP_IO3:-}" in
    "") ;;
    low)     MON="$MON $SD/of_xip_board.sv -top of_xip_board +OF_IO3_LOW";;
    nodrive) [ -n "${RTL:-}" ] || { echo "XIP_IO3=nodrive needs RTL=1"; exit 2; }
             MON="$MON $SD/of_xip_board.sv -top of_xip_board +OF_IO3_NODRIVE";;
    *) echo "XIP_IO3: low or nodrive"; exit 2;;
esac
export -n DEADMEM 2> /dev/null      # (run_gl_sim.sh has the option too: the bench is named once, here)
[ -n "${BOARD_ADCV:-}" ] && MON="$MON $SD/of_adc_value_mon.sv -top of_adc_value_mon ${BOARD_ADCV_ARGS:-}"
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
grep -a -E "^\[BOARD\]|^\[DEADMEM\]|^\[XIPBOARD\]|^\[OPENFRAME\] (ERROR|pad configuration)" "$RL"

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
    fail "the program printed nothing on UART2: started without the boot ROM, with DEADMEM=\"${DEADMEM-dmem}\" (a program that needs a dead block stops before its first line)"
elif [ -n "$SILENT" ]; then
    fail "the program printed nothing on UART2. A program that prints through UartStdOutInit() and UartPutc(), as the test programs do, is a host-link program: with no host no character ever leaves the stream port and the program waits there for ever. On the board, print through sw/board_uart.h"
elif [ -n "$INPLACE" ] && [ -n "${XIP_BAD:-}${XIP_HELD:-}" ]; then
    [ "$NPL" = 0 ] || fail "$NPL lines came from a program, and the flash program is damaged or the flash held"
elif [ "$NPL" -lt "$NEED" ]; then
    fail "the program printed $NPL lines, $NEED wanted"
elif [ "$NOK" -lt "$NPL" ]; then
    fail "$((NPL - NOK)) of the program's $NPL lines do not match \"$EXPECT_RE\""
fi
# the blocks of_dead_mem.sv killed (one line a block), against what was asked for
KILLED="$(grep -a "^\[DEADMEM\] .* reads\? [0-9a-f]\{8\}$" "$RL" | wc -l)"
NASK="$(echo ${DEADMEM:-} | wc -w)"
# (a block the design does not have, because that memory is flip-flops, cannot be killed)
NABS="$(grep -a -c "^\[DEADMEM\] ABSENT: " "$RL")"
if [ $((KILLED + NABS)) -lt "$NASK" ]; then fail "of_dead_mem killed $KILLED block(s), DEADMEM=\"$DEADMEM\" asks for $NASK"; fi
DNOTE=""
[ "$NABS" != 0 ] && DNOTE="; NOTE: $NABS block(s) of DEADMEM=\"$DEADMEM\" are not in this design (flip-flops there), $KILLED killed"
[ -n "${DEADMEM:-}" ] && [ "$NABS" = 0 ] && DNOTE="; $KILLED block(s) dead: $DEADMEM"
# EXPECT_ABSENT=1: the run is to show that the memory named has no block left to die
if [ -n "${EXPECT_ABSENT:-}" ] && { [ "$KILLED" != 0 ] || [ "$NABS" = 0 ]; }; then
    fail "EXPECT_ABSENT: $KILLED block(s) of DEADMEM=\"${DEADMEM:-}\" were in the design and were killed, $NABS were not there (the run is to show that this memory has no block)"
fi
if [ -n "${EXPECT_DEAD:-}" ]; then
    # The negative control: only the failure a chip without the stand-ins shows is exit 0.
    grep -a -E "^\[BOARD\] UART2 (rom |prog)" "$RL" | sed 's/^/    /' | head -12
    # (the first "line" of every boot is a "~": the pad's level before UART2 drives it, then
    # the banner's own leading newline)
    ROMSEQ="$(grep -a "^\[BOARD\] UART2 rom : " "$RL" | sed 's/^\[BOARD\] UART2 rom : //' | sed '1{/^~$/d}' | tr '\n' '|')"
    nok=""
    case "$EXPECT_DEAD" in
        dmem) # the banner at most (its first say() returns through the dead stack: how much of
              # the line is out by then depends on what the dead block reads), then nothing:
              # no line about the flash or the memory, and the flash never read
              WANT="nanosoc OpenFrame boot| or nothing"
              case "$ROMSEQ" in ""|"nanosoc OpenFrame boot|") ;; *) nok="the boot ROM's lines on UART2 were \"$ROMSEQ\", not the banner alone or nothing";; esac
              grep -a -q "^\[BOARD\] the boot ROM did not get as far as starting the program" "$RL" || nok="${nok:+$nok; }the boot ROM started a program"
              grep -a -q "^\[DEADMEM\] at the end: the flash was read 0 times" "$RL" || nok="${nok:+$nok; }the boot ROM read the flash";;
        imem) WANT="nanosoc OpenFrame boot|memory: BAD SUM|memory: BAD SUM|memory: BAD SUM|memory: BAD SUM, stopped|"
              [ "$ROMSEQ" = "$WANT" ] || nok="the boot ROM's lines on UART2 were \"$ROMSEQ\", not \"$WANT\"";;
    esac
    [ "$NPL" = 0 ] || nok="${nok:+$nok; }a program printed $NPL lines"
    [ "$KILLED" -ge "$NASK" ] && [ "$KILLED" != 0 ] || nok="${nok:+$nok; }of_dead_mem killed $KILLED block(s) of the $NASK asked for ($NABS not in this design)"
    grep -a -q "pad configuration check PASSED" "$RL" || nok="${nok:+$nok; }the pad configuration check did not pass"
    grep -a -v "no end of test" "$RL" | grep -a -q "^\[OPENFRAME\] ERROR\|^\[BOARD\] ERROR" && nok="${nok:+$nok; }errors (above)"
    FR="$(sed -n 's/^\[DEADMEM\] at the end: the flash was read \([0-9]*\) times/\1/p' "$RL")"
    if [ -z "$nok" ]; then
        echo "RESULT: DEAD, as expected ($EXPECT_DEAD, DEADMEM=\"$DEADMEM\"): the boot ROM's lines were \"$ROMSEQ\", no program line, the flash was read ${FR:-?} times"
        exit 0
    fi
    echo "RESULT: NOT the expected failure ($EXPECT_DEAD, DEADMEM=\"$DEADMEM\"): $nok"
    exit 1
fi
if [ -n "${ROMLESS:-}" ]; then
    grep -a -q "^\[BOARD\] UART2 rom :" "$RL" && fail "a line came from the boot ROM: the start without it did not take"
    grep -a -q "^\[DEADMEM\] start without the boot ROM" "$RL" || fail "of_dead_mem did not hold REMAP"
else
    IFS='|' read -r -a RLS <<< "${ROM_LINES:-nanosoc OpenFrame boot|flash: loaded|REMAP->IMEM0}"
    for l in "${RLS[@]}"; do
        rom "$l" || fail "the boot ROM's line \"$l\" did not come out of UART2 whole"
    done
    if [ -n "$INPLACE" ]; then
        rom "REMAP->IMEM0" && fail "the boot ROM started the instruction memory's program"
        [ -n "${XIP_BAD:-}" ] && rom "flash: in place" && fail "the boot ROM started the damaged flash program"
        [ -n "$XIP_HELD" ] && rom "flash: in place" && fail "the boot ROM started a program from a flash that was held: the control did not hold it"
        [ -n "$XIP_HELD" ] && ! grep -a -q "^\[XIPBOARD\] at the end: the flash was clocked [1-9]" "$RL" && fail "the flash was never clocked while held: the control did not hold it"
    fi
fi
grep -a -q "pad configuration check PASSED" "$RL" || fail "the pad configuration check did not pass"
# (a run in which the ROM must stop ends on the time limit: that one line is not an error then)
ENDS=; [ -n "$INPLACE" ] && [ -n "${XIP_BAD:-}${XIP_HELD:-}" ] && ENDS="no end of test"
grep -a "^\[OPENFRAME\] ERROR\|^\[BOARD\] ERROR" "$RL" | grep -v -e "${ENDS:-^\$}" | grep -q . && fail "errors (above)"
# what the program printed: each logger line's codes against the converters (board_value_check.py)
# (not the RTC period for a program run from the flash: it may print a line slower than one period)
PERIOD_ARG=--period; [ -n "${XIP:-}${XIP_TEST:-}" ] && PERIOD_ARG=
python3 "$SD/board_value_check.py" "$RL" $PERIOD_ARG || fail "what the program printed is not what the converters converted from their inputs, or not at the RTC period (above)"
[ -n "${BOARD_ADCV:-}" ] && ! grep -a -q "^\[ADCV\] [0-9]" "$RL" && fail "BOARD_ADCV=1 and no converter input was reported"

if [ -n "${EXPECT_FAIL:-}" ]; then
    [ -z "$why" ] && { echo "RESULT: PASS, where a FAIL was expected"; exit 1; }
    [ -n "$SILENT" ] && { echo "RESULT: FAIL, as expected: $why"; exit 0; }
    echo "RESULT: FAIL, but not the expected way: $why"; exit 1
fi
[ -z "$why" ] && { echo "RESULT: PASS ($NPL program lines on UART2${EXPECT_RE:+, all matching \"$EXPECT_RE\"}$DNOTE)"; exit 0; }
echo "RESULT: FAIL: $why"
exit 1
