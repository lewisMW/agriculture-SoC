#!/bin/bash
# =============================================================================
# chip_level.sh - the open SoC's own tests with replacement files
#
#   chip_level.sh <worktree> --run <dir> [--fsm <file>] [--wrap <file>]
#                 [--rtc <file>] [--rtc-open <file>] [--add <file>]...
#                 [--hazard3 <dir> | --hazard3-from <clone>] [test ...]
#
# Copies the RTL, simulations and test programs of the open SoC
# (ASIC_ours/opensoc) and the team files it reads from <worktree> into
# <dir>/tree, puts the named files in place of
#   --fsm       the state machine: agriculture_soc_main/FSM/wrapper_control.v
#               and FSM/wrapper_control_2.v (both: the list reads one of them)
#   --wrap      the wrapper: agriculture_soc_main/Wrapper/adc_apb_wrapper_rev1.v
#               and Wrapper/adc_apb_wrapper_rev2.v (both, likewise)
#   --rtc-open  the open SoC's own RTC control (no licensed block): the file of
#               module rtc_control_2 its list reads, ASIC_ours/opensoc/rtl/
#               rtc_control_2.v or agriculture_soc_main/RTC/rtc_control_v1core.v
#   --rtc       a replacement of agriculture_soc_main/RTC/rtc_control_2.v: used
#               in the open SoC as well if it does not instantiate the licensed
#               RTC block (Rtc); otherwise the open SoC keeps its own RTC
# (--add: a further file for the build, put in the copy of rtl/opensoc.f with
# the team's files; repeat for several) and runs the open SoC's runner, sim/run_rtl_sim.sh, in the copy (default:
# every test, "all"). The worktree is not written to.
#
# Hazard3 (the open SoC's processor, not in the repository): --hazard3 names an
# already fetched tree (or set HAZARD3); --hazard3-from a local clone to fetch
# it from into <dir>/hazard3 with the open SoC's fetch_hazard3.sh.
# Needs iverilog/vvp in PATH and the RISC-V clang/lld (TOOLCHAIN) for the test
# programs, as sim/run_rtl_sim.sh does.
#
# Prints the runner's "TEST <name> PASS|FAIL" lines and
#   CHIP-LEVEL <label>: <p> passed, <f> failed of <n>
# =============================================================================
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
usage() { sed -n 2,30p "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 2; }
[ $# -ge 1 ] || usage
case "$1" in -h|--help) usage ;; esac
WT="$(cd "$1" 2>/dev/null && pwd)" || { echo "chip_level.sh: no worktree $1"; exit 2; }
shift
RUN=""; FSM=""; WRAP=""; RTC=""; RTCO=""; HZ="${HAZARD3:-}"; HZFROM=""; TESTS=(); ADD=()
pick() { local f="$1"; if [ "${f#/}" != "$f" ]; then echo "$f"; elif [ -f "$WT/$f" ]; then echo "$WT/$f"; else echo "$PWD/$f"; fi; }
while [ $# -gt 0 ]; do
    case "$1" in
        --run) RUN="$2"; shift ;;
        --fsm) FSM="$(pick "$2")"; shift ;;
        --wrap) WRAP="$(pick "$2")"; shift ;;
        --rtc) RTC="$(pick "$2")"; shift ;;
        --rtc-open) RTCO="$(pick "$2")"; shift ;;
        --add) ADD+=("$(pick "$2")"); shift ;;
        --hazard3) HZ="$(cd "$2" && pwd)"; shift ;;
        --hazard3-from) HZFROM="$2"; shift ;;
        --label) LABEL="$2"; shift ;;
        -h|--help) usage ;;
        -*) echo "chip_level.sh: unknown option $1"; usage ;;
        *) TESTS+=("$1") ;;
    esac
    shift
done
[ -n "$RUN" ] || { echo "chip_level.sh: --run <dir> is required"; exit 2; }
[ ${#TESTS[@]} -gt 0 ] || TESTS=(all)
LABEL="${LABEL:-$(basename "$WT")}"
for f in "$FSM" "$WRAP" "$RTC" "$RTCO"; do [ -z "$f" ] || [ -f "$f" ] || { echo "chip_level.sh: no file $f"; exit 2; }; done

mkdir -p "$RUN" && RUN="$(cd "$RUN" && pwd)"
T="$RUN/tree"
rm -rf "$T"
mkdir -p "$T/agriculture_soc_main" "$T/analog/cadence/sar_adc/sarlogic" "$T/ASIC_ours/opensoc" "$T/ASIC_ours/openframe/rtl"
for d in ADC Dummy FIFO FSM RTC Wrapper; do cp -r "$WT/agriculture_soc_main/$d" "$T/agriculture_soc_main/"; done
cp -r "$WT/analog/cadence/sar_adc/sarlogic/functional" "$T/analog/cadence/sar_adc/sarlogic/"
for d in rtl sim sw; do cp -r "$WT/ASIC_ours/opensoc/$d" "$T/ASIC_ours/opensoc/"; done
rm -rf "$T/ASIC_ours/opensoc/sim/run"
cp "$WT/ASIC_ours/opensoc/fetch_hazard3.sh" "$T/ASIC_ours/opensoc/"
cp "$WT/ASIC_ours/openframe/rtl/CF_gpio_config.v" "$T/ASIC_ours/openframe/rtl/"

note() { echo "chip-level: $*" | tee -a "$RUN/results.txt"; }
: > "$RUN/results.txt"
note "worktree $WT"
# both files of a pair declare the same module and a list reads only one of
# them, so a replacement goes over both
[ -n "$FSM" ]  && { for g in wrapper_control.v wrapper_control_2.v; do cp "$FSM" "$T/agriculture_soc_main/FSM/$g"; done
                    note "fsm  $FSM"; }
[ -n "$WRAP" ] && { for g in adc_apb_wrapper_rev1.v adc_apb_wrapper_rev2.v; do cp "$WRAP" "$T/agriculture_soc_main/Wrapper/$g"; done
                    note "wrap $WRAP"; }
if [ -n "$RTC" ]; then
    if sed 's://.*$::' "$RTC" | grep -E '^[[:space:]]*Rtc[[:space:]]+[A-Za-z_]' > /dev/null; then
        note "rtc  $RTC instantiates the licensed RTC block: the open SoC keeps its own RTC control"
    else
        [ -n "$RTCO" ] && note "both --rtc and --rtc-open given: --rtc-open wins"
        [ -n "$RTCO" ] || RTCO="$RTC"
    fi
fi
if [ -n "$RTCO" ]; then
    if grep -qE '^[^#]*rtl/rtc_control_2\.v' "$T/ASIC_ours/opensoc/rtl/opensoc.f"; then
        cp "$RTCO" "$T/ASIC_ours/opensoc/rtl/rtc_control_2.v"
    else
        cp "$RTCO" "$T/agriculture_soc_main/RTC/rtc_control_v1core.v"
    fi
    note "open SoC RTC control $RTCO"
fi
if [ ${#ADD[@]} -gt 0 ]; then
    mkdir -p "$T/added"
    ins=""
    for f in "${ADD[@]}"; do
        [ -f "$f" ] || { echo "chip_level.sh: no file $f"; exit 2; }
        cp "$f" "$T/added/"; ins="$ins$T/added/$(basename "$f")\n"; note "add  $f"
    done
    # with the team's files, before the first of them
    awk -v ins="$ins" '!done && /^\.\.\/\.\.\/agriculture_soc_main\// { printf "%s", ins; done=1 } { print }' \
        "$T/ASIC_ours/opensoc/rtl/opensoc.f" > "$T/opensoc.f.tmp" && mv "$T/opensoc.f.tmp" "$T/ASIC_ours/opensoc/rtl/opensoc.f"
fi

if [ -z "$HZ" ]; then
    if [ -n "$HZFROM" ]; then
        "$T/ASIC_ours/opensoc/fetch_hazard3.sh" --from "$HZFROM" "$RUN/hazard3" > "$RUN/fetch_hazard3.log" 2>&1 \
            || { note "Hazard3 fetch failed, see $RUN/fetch_hazard3.log"; exit 2; }
        HZ="$RUN/hazard3"
    elif [ -f "$WT/ASIC_ours/opensoc/ip/hazard3/hdl/hazard3_cpu_1port.v" ]; then
        HZ="$WT/ASIC_ours/opensoc/ip/hazard3"
    else
        note "no Hazard3 tree: give --hazard3 <dir> or --hazard3-from <clone>"; exit 2
    fi
fi
export HAZARD3="$HZ"
note "Hazard3 $HAZARD3"

# "all": the runner's own list of tests (its "for t in ..." line), one by one,
# so that each test's own result line is read
if [ "${TESTS[*]}" = all ]; then
    read -ra TESTS <<< "$(grep -m1 -E '^[[:space:]]*for t in .*; do' "$T/ASIC_ours/opensoc/sim/run_rtl_sim.sh" \
                          | sed -E 's/^[[:space:]]*for t in (.*); do.*/\1/')"
fi
NP=0; NF=0
for t in "${TESTS[@]}"; do
    RUN_DIR="$RUN/sim/$t" "$T/ASIC_ours/opensoc/sim/run_rtl_sim.sh" "$t" > "$RUN/console_$t.txt" 2>&1
    rc=$?
    line="$(grep -E "^TEST $t (PASS|FAIL)" "$RUN/sim/$t/sim.log" 2>/dev/null | tail -1)"
    if [ $rc = 0 ] && [ -n "$line" ] && [ "${line#TEST $t PASS}" != "$line" ]; then
        echo "TEST $t PASS" | tee -a "$RUN/results.txt"; NP=$((NP + 1))
    else
        echo "TEST $t FAIL: ${line:-no result line} (exit $rc; $RUN/sim/$t/sim.log)" | tee -a "$RUN/results.txt"; NF=$((NF + 1))
    fi
done
echo "CHIP-LEVEL $LABEL: $NP passed, $NF failed of $((NP + NF))" | tee -a "$RUN/results.txt"
[ "$NF" = 0 ]
