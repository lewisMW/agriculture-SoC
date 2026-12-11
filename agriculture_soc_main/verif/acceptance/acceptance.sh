#!/bin/bash
# =============================================================================
# acceptance.sh - black-box acceptance regression of the sensing peripheral
#
#   acceptance.sh <worktree> [--config present|open|ref2026]
#                 [--fsm <file>] [--rtc <file>] [--wrap <file>]
#                 [--add <file>]... [--run <dir>] [--only <test,test,...>]
#                 [--list] [--label <text>] [--no-existing] [--jobs <n>] [--clean]
#                 [--nadc <n>]
#
# Builds the peripheral (module adc_apb_wrapper_rev2 and everything under it)
# from the RTL of <worktree>. --config picks the files (agriculture_soc_main/):
#   present  (default) the present chip: FSM/wrapper_control.v,
#            Wrapper/adc_apb_wrapper_rev1.v, RTC/rtc_control_2.v + the licensed
#            RTC block. Expected: everything passes.
#   open     the open SoC: as present, with RTC/rtc_control_v1core.v +
#            RTC/rtc_control.v (no licensed block). Expected: everything passes
#            except the known differences of that RTC control, listed below
#            (KNOWN_*), which are reported as KNOWN with their reason; any
#            other failing check, or a listed difference that no longer shows,
#            fails the run.
#   ref2026  the modules written in 2026: FSM/wrapper_control_2.v,
#            Wrapper/adc_apb_wrapper_rev2.v, RTC/rtc_control_2.v + the licensed
#            block. Expected: everything passes.
# --nadc <n> builds the peripheral with NUM_ADC_INSTANCES = <n> converters (default: the
# module's own default, one). The tests drive and read converter 0, lane 0 of each sample
# word; the other converters convert their model's default input into the other lanes.
# The options below put other files in place of the configuration's:
#   --fsm   the state machine (module wrapper_control_2)
#   --rtc   the RTC control (module rtc_control_2)
#   --wrap  the wrapper (module adc_apb_wrapper_rev2)
#   --fifo  agriculture_soc_main/FIFO/fifo_apb_adc.v (not a replacement target;
#           for showing that the FIFO tests can fail)
# --add names a further file to compile with the design (a module a
# replacement instantiates, e.g. an original file it wraps); repeat it for
# several. A relative file name is taken from the worktree if it exists there,
# otherwise from the current directory.
#
# Runs every test of acc_tb.sv (one simulation per test, each from a power-on
# reset) and the existing benches that see their block only from outside, and
# prints one line per test and a total:
#   PASS <test> (<n> checks)
#   FAIL <test>: <first failing check>: expected <e>, actual <a>
#   KNOWN <test>: <n> failing check(s), all as listed: <reason>      (--config open)
#   ACCEPTANCE <label>: <p> passed, [<k> known differences, ]<f> failed, <s> skipped of <n>
# Exit status 0 only if nothing failed and nothing was skipped.
#
# The licensed RTC block: today's rtc_control_2.v instantiates the PL031 (module
# Rtc), which is not in the repository. If the chosen files instantiate Rtc and
# none of them defines it, its sources are taken from ARM_IP_LIBRARY_PATH (the
# variable the project's own makefiles use) and only the simulator reads them;
# this script never prints them, and prints only the error lines of a failed
# build that do not come from them. Without ARM_IP_LIBRARY_PATH such a build is
# reported as skipped. A replacement that does not instantiate Rtc needs nothing
# outside the repository.
#
# The build directories (obj_*, about 1 GB for a whole run) stay in the run
# directory for reruns of single tests; --clean deletes them at the end.
#
# Environment: VERILATOR (default verilator), ARM_IP_LIBRARY_PATH,
#              ACC_RUN (default run directory, else ./acc_run).
# =============================================================================
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

usage() { sed -n 3,57p "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 2; }
[ $# -ge 1 ] || usage
case "$1" in -h|--help) usage ;; esac
WT="$(cd "$1" 2>/dev/null && pwd)" || { echo "acceptance.sh: no worktree $1"; exit 2; }
shift
AGRI="$WT/agriculture_soc_main"
[ -f "$AGRI/Wrapper/adc_apb_wrapper_rev2.v" ] || { echo "acceptance.sh: $WT is not a checkout of the project"; exit 2; }

FSM=""; RTC=""; WRAP=""; CONFIG=present
FIFO="$AGRI/FIFO/fifo_apb_adc.v"
RUN="${ACC_RUN:-$PWD/acc_run}"
ONLY=""; LIST=0; LABEL=""; EXISTING=1; CLEAN=0; NADC=""
ADD=()
JOBS="${JOBS:-2}"
VERILATOR="${VERILATOR:-verilator}"

pick() {   # resolve a replacement file name
    local f="$1"
    if [ "${f#/}" != "$f" ]; then echo "$f"
    elif [ -f "$WT/$f" ]; then echo "$WT/$f"
    else echo "$PWD/$f"; fi
}
while [ $# -gt 0 ]; do
    case "$1" in
        --config) CONFIG="$2"; shift ;;
        --fsm)  FSM="$(pick "$2")"; shift ;;
        --rtc)  RTC="$(pick "$2")"; shift ;;
        --wrap) WRAP="$(pick "$2")"; shift ;;
        --add)  ADD+=("$(pick "$2")"); shift ;;
        --fifo) FIFO="$(pick "$2")"; shift ;;
        --run)  RUN="$2"; shift ;;
        --only) ONLY="$2"; shift ;;
        --label) LABEL="$2"; shift ;;
        --jobs) JOBS="$2"; shift ;;
        --nadc) NADC="$2"; shift ;;
        --no-existing) EXISTING=0 ;;
        --clean) CLEAN=1 ;;
        --list) LIST=1 ;;
        -h|--help) usage ;;
        *) echo "acceptance.sh: unknown option $1"; usage ;;
    esac
    shift
done
# The configurations (see the header). Both files of a pair declare the same
# module: a build reads exactly one of them.
declare -A KNOWN_WHY=() KNOWN_PAT=()
CFG_DEFS=""    # set below for ref2026 only: a value exported by the caller must not reach the other configurations
case "$CONFIG" in
    present)
        CFG_FSM="$AGRI/FSM/wrapper_control.v"; CFG_WRAP="$AGRI/Wrapper/adc_apb_wrapper_rev1.v"
        CFG_RTC="$AGRI/RTC/rtc_control_2.v"; CFG_ADD=() ;;
    open)
        CFG_FSM="$AGRI/FSM/wrapper_control.v"; CFG_WRAP="$AGRI/Wrapper/adc_apb_wrapper_rev1.v"
        CFG_RTC="$AGRI/RTC/rtc_control_v1core.v"; CFG_ADD=("$AGRI/RTC/rtc_control.v")
        # The known differences of the first team's RTC control (RTC/rtc_control.v
        # under RTC/rtc_control_v1core.v) from today's firmware-visible behaviour:
        # test -> why, and the failing checks allowed (an extended regexp on the
        # text of the bench's FAIL lines). Nothing else may fail.
        KNOWN_WHY[acc:reset_sys]="an RTCLR load lands on the second tick after the write (the original's request/acknowledge handshake into the 1 Hz domain); today's RTC shows it within a second"
        KNOWN_PAT[acc:reset_sys]='RTCLR sets the time'
        KNOWN_WHY[acc:reset_por]="an RTCLR load written just after a power-on reset lands on the fourth tick (its RTC reset releases two ticks after power-on, then the load takes two); today's RTC shows it within three seconds"
        KNOWN_PAT[acc:reset_por]='time loaded before the power-on reset'
        KNOWN_WHY[acc:rtc_pl031]="the original raises its alarm flag one tick after counter == RTCMR, so RTCMR reads time + period - 1; its interrupt clear passes two 1 Hz flops, so RTCRIS and RTCMIS stay 1 for up to three ticks after a service or an RTCICR write"
        KNOWN_PAT[acc:rtc_pl031]='RTCMR reads the armed alarm|RTC[RM]IS reads 0 after the alarm was serviced|RTCICR = 1 clears RTCRIS'
        KNOWN_WHY[exist_rtc_rand]="its section R6 reads the licensed block's identification registers at 0xFE0-0xFFC of the RTC control's own port; the first team's RTC has none, and the wrapper's RTC window (0x200-0x21F) does not reach them, so firmware cannot see them"
        KNOWN_PAT[exist_rtc_rand]='[[:space:]]R6 '
        ;;
    ref2026)
        CFG_FSM="$AGRI/FSM/wrapper_control_2.v"; CFG_WRAP="$AGRI/Wrapper/adc_apb_wrapper_rev2.v"
        CFG_RTC="$AGRI/RTC/rtc_control_2.v"; CFG_ADD=()
        # the 2026 reference wrapper has neither status bits 8:7 nor the system reset of rtc_prescale
        # (they are in the present chip's wrapper only): the bench expects the reference behaviour there
        CFG_DEFS="-DACC_REF2026" ;;
    *) echo "acceptance.sh: --config must be present, open or ref2026"; exit 2 ;;
esac
[ -n "$FSM" ]  || FSM="$CFG_FSM"
[ -n "$WRAP" ] || WRAP="$CFG_WRAP"
[ -n "$RTC" ]  || { RTC="$CFG_RTC"; ADD=(${CFG_ADD[@]+"${CFG_ADD[@]}"} ${ADD[@]+"${ADD[@]}"}); }
for f in "$FSM" "$RTC" "$WRAP" "$FIFO" ${ADD[@]+"${ADD[@]}"}; do
    [ -f "$f" ] || { echo "acceptance.sh: no file $f"; exit 2; }
done
[ -n "$LABEL" ] || LABEL="$CONFIG${NADC:+, $NADC converters}"

# The tests of acc_tb.sv, in run order (names as in its case statement)
ACC_TESTS=(regmap_reset regmap_rw strobes addr_alias poll_sequence alarm_change
           poll_enable manual fifo irq clock_regs calibration reset_sys reset_por
           rtc_time rtc_pl031 rtc_stall bug_rtc_npor bug_rtc_npor2 bug_rtc_rstrel
           bug_fix4 bug_fix2 bug_fsm_stale bug_fsm_stale2 bug_fix1 bug_fix3 bug_tmo_div
           bug_clk_strb bug_f5 bug_f6 bug_f8 bug_rtclr_fwd bug_f18 soak reset_storm)
# Existing benches that see their block only from outside
EXIST_TESTS=(exist_fsm_unit exist_rtc_rand exist_wrap_dir exist_fifo_rand)
# The register tests again with a 12-bit PADDR (the open SoC's width)
AW12_TESTS=(regmap_reset regmap_rw strobes)

if [ "$LIST" = 1 ]; then
    printf '%s\n' "${ACC_TESTS[@]}" | sed 's/^/acc:/'
    printf '%s\n' "${AW12_TESTS[@]}" | sed 's/^/acc12:/'
    printf '%s\n' "${EXIST_TESTS[@]}"
    exit 0
fi
want() {   # want <name>: is this test selected?
    [ -z "$ONLY" ] && return 0
    case ",$ONLY," in *",$1,"*) return 0 ;; esac
    return 1
}

mkdir -p "$RUN" || exit 2
RUN="$(cd "$RUN" && pwd)"
RES="$RUN/results.txt"
: > "$RES"
echo "acceptance: worktree $WT" | tee -a "$RES"
echo "acceptance: config $CONFIG" | tee -a "$RES"
echo "acceptance: fsm  $FSM" | tee -a "$RES"
echo "acceptance: rtc  $RTC" | tee -a "$RES"
echo "acceptance: wrap $WRAP" | tee -a "$RES"
for f in ${ADD[@]+"${ADD[@]}"}; do echo "acceptance: add  $f" | tee -a "$RES"; done
[ "$FIFO" = "$AGRI/FIFO/fifo_apb_adc.v" ] || echo "acceptance: fifo $FIFO" | tee -a "$RES"
for f in "$FSM" "$RTC" "$WRAP" "$FIFO" ${ADD[@]+"${ADD[@]}"}; do
    echo "acceptance: md5  $(md5sum < "$f" | cut -c1-32)  $f" >> "$RES"
done

# ---------------------------------------------------------------- file lists
ADC_FILES=("$AGRI/ADC/sar_adc.v"
           "$WT/analog/cadence/sar_adc/sarlogic/functional/verilog.v"
           "$AGRI/ADC/sim/sar_macro_model.v")
SENS=("$WRAP" "$FSM" "$FIFO" "${ADC_FILES[@]}"
      "$AGRI/Dummy/dummy_amux.v" "$AGRI/Dummy/dummy_pll.v" "$RTC" ${ADD[@]+"${ADD[@]}"})

# Does a set of files need the licensed RTC block (instantiates Rtc, defines none)?
needs_rtc_ip() {
    local inst=0 def=0 f
    for f in "$@"; do
        sed 's://.*$::' "$f" | grep -E '^[[:space:]]*Rtc[[:space:]]+[A-Za-z_]' > /dev/null && inst=1
        grep -qE '^[[:space:]]*module[[:space:]]+Rtc\b' "$f" && def=1
    done
    [ $inst = 1 ] && [ $def = 0 ]
}
RTC_IP=""
RTC_IP_FILES=()
RTC_IP_STATE="not needed"
if needs_rtc_ip "${SENS[@]}"; then
    RTC_IP="${ARM_IP_LIBRARY_PATH:-}/PL031/PL031-r1p3-00rel0/PL031-BU-00000-r1p3-00rel0/PL031_VC/rtc_pl031/verilog/rtl_source"
    if [ -n "${ARM_IP_LIBRARY_PATH:-}" ] && [ -d "$RTC_IP" ]; then
        mapfile -t RTC_IP_FILES < <(find "$RTC_IP" -type f -name '*.v' | sort)
        RTC_IP_STATE="needed, read by the simulator from ARM_IP_LIBRARY_PATH (${#RTC_IP_FILES[@]} files)"
    else
        RTC_IP_STATE="needed but ARM_IP_LIBRARY_PATH does not hold it"
        RTC_IP=""
    fi
fi
echo "acceptance: licensed RTC block: $RTC_IP_STATE" | tee -a "$RES"

# ---------------------------------------------------------------- reporting
NP=0; NF=0; NS=0; NK=0
report() {   # report PASS|FAIL|SKIP|KNOWN <name> <detail>
    printf '%-4s %s%s\n' "$1" "$2" "${3:+$3}" | tee -a "$RES"
    case "$1" in PASS) NP=$((NP+1)) ;; FAIL) NF=$((NF+1)) ;; SKIP) NS=$((NS+1)) ;; KNOWN) NK=$((NK+1)) ;; esac
}
# verdict <name> <log> <failed-checks> <PASS detail> <FAIL detail>: PASS or FAIL,
# or for a known difference of the configuration KNOWN when every failing
# check of the log (its "FAIL ..." lines) is one of the listed ones
verdict() {
    local name="$1" log="$2" nf="$3" pdet="$4" fdet="$5"
    if [ -z "${KNOWN_WHY[$name]+x}" ]; then
        if [ "$nf" = 0 ]; then report PASS "$name" "$pdet"; else report FAIL "$name" "$fdet"; fi
        return
    fi
    if [ "$nf" = 0 ]; then
        report FAIL "$name" ": the known difference of this configuration no longer shows (all checks pass$pdet); update KNOWN_* in acceptance.sh"
        return
    fi
    local other
    other="$(grep -E '^FAIL ' "$log" | grep -vE "${KNOWN_PAT[$name]}" | head -1)"
    if [ -n "$other" ]; then
        report FAIL "$name" ": a check outside the known difference failed: $other"
    else
        report KNOWN "$name" ": $nf failing check(s), all as listed: ${KNOWN_WHY[$name]}"
    fi
}
# Error lines of a build log, without anything from the licensed block
safe_errors() {
    local log="$1"
    grep -E '^%Error' "$log" | head -20 | while IFS= read -r l; do
        if [ -n "$RTC_IP" ] && [[ "$l" == *"$RTC_IP"* ]]; then
            echo "%Error in a file of the licensed RTC block (not shown)"
        else
            echo "$l"
        fi
    done | sort -u | head -8
}

# build <name> <top> <verilator flags...> -- <files...>
build() {
    local name="$1" top="$2"; shift 2
    local flags=() files=()
    while [ $# -gt 0 ] && [ "$1" != "--" ]; do flags+=("$1"); shift; done
    shift
    files=("$@")
    local obj="$RUN/obj_$name" log="$RUN/build_$name.log"
    rm -rf "$obj"
    ( ulimit -v 4000000; nice -n 10 "$VERILATOR" --binary --timing -j "$JOBS" --output-groups 8 \
        -CFLAGS -O1 -Wno-fatal -Wno-lint -Wno-style -Wno-WIDTHEXPAND -DSIMULATION ${CFG_DEFS:-} \
        ${flags[@]+"${flags[@]}"} --Mdir "$obj" --top "$top" -o "V$name" "${files[@]}" ) > "$log" 2>&1
    if [ ! -x "$obj/V$name" ]; then
        echo "BUILD FAILED: $name" >> "$RES"
        safe_errors "$log" | tee -a "$RES"
        return 1
    fi
    return 0
}

# run_acc <binary> <prefix> <test>
run_acc() {
    local bin="$1" pre="$2" t="$3" log="$RUN/$2_$3.log"
    ( ulimit -v 4000000; timeout 1200 "$bin" "+test=$t" ) > "$log" 2>&1
    local sum; sum="$(grep -E "^=== ACC $t: [0-9]+ PASSED, [0-9]+ FAILED ===" "$log" | tail -1)"
    if [ -z "$sum" ]; then
        report FAIL "$pre:$t" ": no result line (crash or timeout), see $log"
        return
    fi
    local np nf
    np="$(echo "$sum" | sed -E 's/.*: ([0-9]+) PASSED.*/\1/')"
    nf="$(echo "$sum" | sed -E 's/.* ([0-9]+) FAILED.*/\1/')"
    [ "$np" -gt 0 ] || nf=$((nf + 1))   # a test with no passing check fails
    verdict "$pre:$t" "$log" "$nf" " ($np checks)" \
        ": $nf of $((np+nf)) checks failed; first: $(grep -m1 '^FAIL ' "$log" | sed -E "s/^FAIL \[[^]]*\] $t: //")"
}

# run_bench <name> <binary> <summary-regexp>: an existing bench's own summary line
run_bench() {
    local name="$1" bin="$2" re="$3" log="$RUN/$1.log"
    ( ulimit -v 4000000; timeout 1200 "$bin" ) > "$log" 2>&1
    local rc=$?
    local sum; sum="$(grep -E "$re" "$log" | tail -1)"
    if [ -z "$sum" ]; then
        report FAIL "$name" ": no summary line (exit $rc), see $log"
    else
        local nf; nf="$(echo "$sum" | sed -E 's/.* ([0-9]+) FAILED.*/\1/')"
        verdict "$name" "$log" "$nf" " ($(echo "$sum" | sed 's/=//g; s/^ *//; s/ *$//'))" \
            ": $(echo "$sum" | sed 's/=//g; s/^ *//'); first: $(grep -m1 -E 'FAIL|ERROR' "$log")"
    fi
}

skip_all() {   # skip_all <reason> <names...>
    local why="$1"; shift
    local t; for t in "$@"; do want "${t#*:}" && report SKIP "$t" ": $why"; done
}

PL_FLAGS=()
[ -n "$RTC_IP" ] && PL_FLAGS=("-I$RTC_IP")
NADC_FLAGS=()                      # for the builds of acc_tb only
[ -n "$NADC" ] && NADC_FLAGS=("-GNADC=$NADC")
PERIPH_OK=1
if [ "$RTC_IP_STATE" = "needed but ARM_IP_LIBRARY_PATH does not hold it" ]; then PERIPH_OK=0; fi

# ------------------------------------------------- the acceptance bench, PADDR 16
sel=(); for t in "${ACC_TESTS[@]}"; do want "$t" && sel+=("$t"); done
if [ ${#sel[@]} -gt 0 ]; then
    if [ $PERIPH_OK = 0 ]; then
        skip_all "needs the licensed RTC block" "${sel[@]/#/acc:}"
    elif build acc16 acc_tb -GAW=16 ${NADC_FLAGS[@]+"${NADC_FLAGS[@]}"} ${PL_FLAGS[@]+"${PL_FLAGS[@]}"} -- "$HERE/acc_tb.sv" "${SENS[@]}" ${RTC_IP_FILES[@]+"${RTC_IP_FILES[@]}"}; then
        for t in "${sel[@]}"; do run_acc "$RUN/obj_acc16/Vacc16" acc "$t"; done
    else
        for t in "${sel[@]}"; do report FAIL "acc:$t" ": build failed (above)"; done
    fi
fi
# ------------------------------------------------- the register tests, PADDR 12
sel=(); for t in "${AW12_TESTS[@]}"; do want "$t" && sel+=("$t"); done
if [ ${#sel[@]} -gt 0 ]; then
    if [ $PERIPH_OK = 0 ]; then
        skip_all "needs the licensed RTC block" "${sel[@]/#/acc12:}"
    elif build acc12 acc_tb -GAW=12 ${NADC_FLAGS[@]+"${NADC_FLAGS[@]}"} ${PL_FLAGS[@]+"${PL_FLAGS[@]}"} -- "$HERE/acc_tb.sv" "${SENS[@]}" ${RTC_IP_FILES[@]+"${RTC_IP_FILES[@]}"}; then
        for t in "${sel[@]}"; do run_acc "$RUN/obj_acc12/Vacc12" acc12 "$t"; done
    else
        for t in "${sel[@]}"; do report FAIL "acc12:$t" ": build failed (above)"; done
    fi
fi

# ------------------------------------------------- existing black-box benches
if [ "$EXISTING" = 1 ]; then
    # the state machine alone, at its own (fixed) interface
    if want exist_fsm_unit; then
        if build fsm_unit wrapper_control_2_tb -- "$AGRI/FSM/wrapper_control_2_tb.v" "$FSM" ${ADD[@]+"${ADD[@]}"}; then
            run_bench exist_fsm_unit "$RUN/obj_fsm_unit/Vfsm_unit" '=== FSM: [0-9]+ PASSED, [0-9]+ FAILED'
        else report FAIL exist_fsm_unit ": build failed (above)"; fi
    fi
    # the RTC control alone, constrained-random APB traffic at its interface
    if want exist_rtc_rand; then
        RTC_ONLY_IP=(); RTC_ONLY_FLAGS=()
        if needs_rtc_ip "$RTC" ${ADD[@]+"${ADD[@]}"}; then
            if [ -n "$RTC_IP" ]; then RTC_ONLY_IP=(${RTC_IP_FILES[@]+"${RTC_IP_FILES[@]}"}); RTC_ONLY_FLAGS=("-I$RTC_IP")
            else report SKIP exist_rtc_rand ": needs the licensed RTC block"; fi
        fi
        if ! needs_rtc_ip "$RTC" ${ADD[@]+"${ADD[@]}"} || [ -n "$RTC_IP" ]; then
            if build rtc_rand tb_rtc_control_rand ${RTC_ONLY_FLAGS[@]+"${RTC_ONLY_FLAGS[@]}"} -- "$AGRI/RTC/tb_rtc_control_rand.v" "$RTC" ${ADD[@]+"${ADD[@]}"} ${RTC_ONLY_IP[@]+"${RTC_ONLY_IP[@]}"}; then
                run_bench exist_rtc_rand "$RUN/obj_rtc_rand/Vrtc_rand" '=== RTC-RAND: [0-9]+ PASSED, [0-9]+ FAILED'
            else report FAIL exist_rtc_rand ": build failed (above)"; fi
        fi
    fi
    # the directed wrapper bench (it waits on the wrapper's fifo_empty net)
    if want exist_wrap_dir; then
        if [ $PERIPH_OK = 0 ]; then report SKIP exist_wrap_dir ": needs the licensed RTC block"
        elif build wrap_dir adc_apb_wrapper_rev2_tb ${PL_FLAGS[@]+"${PL_FLAGS[@]}"} -- "$AGRI/Wrapper/adc_apb_wrapper_rev2_tb.v" "${SENS[@]}" ${RTC_IP_FILES[@]+"${RTC_IP_FILES[@]}"}; then
            run_bench exist_wrap_dir "$RUN/obj_wrap_dir/Vwrap_dir" '=== WRAPPER: [0-9]+ PASSED, [0-9]+ FAILED'
        else report FAIL exist_wrap_dir ": build failed (above)"; fi
    fi
    # the FIFO (not replaced; its reference-model bench as a sanity check)
    if want exist_fifo_rand; then
        if build fifo_rand fifo_apb_adc_rand_tb -- "$AGRI/FIFO/fifo_apb_adc_rand_tb.v" "$FIFO"; then
            run_bench exist_fifo_rand "$RUN/obj_fifo_rand/Vfifo_rand" '=== FIFO: [0-9]+ PASSED, [0-9]+ FAILED'
        else report FAIL exist_fifo_rand ": build failed (above)"; fi
    fi
fi

[ "$CLEAN" = 1 ] && rm -rf "$RUN"/obj_*
TOT=$((NP + NF + NS + NK))
KTXT=""; [ "$CONFIG" = open ] && KTXT="$NK known differences, "
echo "ACCEPTANCE $LABEL: $NP passed, $KTXT$NF failed, $NS skipped of $TOT" | tee -a "$RES"
[ "$NF" = 0 ] && [ "$NS" = 0 ]
