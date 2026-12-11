#!/bin/bash
# nanosoc in the ChipFoundry OpenFrame wrapper: inputs -> synthesis -> place ->
# CTS -> route -> DRC check. The chip flow's script (../../../Cadence/scripts),
# with two arguments added:  run_flow.sh [synth|pnr]
#   synth  stop after synthesis        pnr  skip inputs and synthesis
#
# Reference result (10 Nov 2026): setup WNS +0.239 ns, hold WNS +0.112 ns,
# 26,088 logic instances, check_drc clean apart from the 6 frame-pin markers
# (see ../../README.md). About 10 min of synthesis and 20 min of place and route.
# That result predates the sign-off margins: from the clock tree on, the design is
# now optimised and signed off with on-chip-variation derates, 0.1 ns of clock
# uncertainty (0.5 ns for hold at the memory blocks), every clock propagated, and
# hold in five views, cold and slow corners included
# (../../signoff/timing_margins.tcl, openframe_project_wrapper.mmmc and
# ../inputs/constraints.sdc say what and why, and what is still not covered: the
# wires are extracted from the LEF's capacitance table, as before). Expect a
# longer run, and smaller slack numbers that mean more.
#
# Every stage runs an EDA tool that needs a licence; a VPN drop shows up as an
# immediate licence failure, and the script stops rather than running the next
# stage on a stale database.
#
# The build is tied to a commit:
#   - every stage log starts with a line "### run_flow.sh stage=... commit=... dirty=...";
#   - ../outputs/build_stamp.txt is written when the run starts, and
#     ../outputs/stamp_<stage>.txt when a stage has finished (same fields);
#   - the run stops if HEAD moves while it is going;
#   - a run that ends in the sign-off stage (5_drc: every run but `synth`) is
#     refused if a tracked input of the build is modified, or, for `pnr`, if the
#     synthesis it would build on has no stamp or was made from other inputs.
#     OF_ALLOW_DIRTY=1 lifts that for a trial build; every stamp then says so,
#     the sign-off database's included, and ../../signoff/run_stream_out.sh
#     refuses the database.
# ../../signoff/git_state.sh says what counts as an input of the build and which
# git is used (set OF_GIT if the one on PATH is older than 2.5).
# Nothing of an earlier run survives a stage. Before a stage starts, the reports
# it writes are moved to ../reports/previous and the databases and files it
# writes are renamed to <name>.prev (one generation is kept), so a stage that
# stops early cannot leave old results looking like new ones. The sign-off stage
# passes only if route_drc.tcl says every check passed.

set -o pipefail
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SD/setup_env.sh" || { echo "environment setup failed"; exit 1; }

LOGS="${LOG_DIR:-$SD/../logs}"
REP="$SD/../reports"; OUT="$SD/../outputs"
# The stages also write ../reports and ../outputs (config.tcl), which are not in git.
mkdir -p "$LOGS" "$REP/previous" "$OUT"
F="$SOCLABS_ASIC_FLOW_DIR/Cadence"
BLOCK=openframe_project_wrapper
cd "$SD" || exit 1

fail () { echo "=== $1 FAILED - see $2 ==="; grep -a -E "^\*\*ERROR|^#ERROR|^Error|^route_drc.tcl: SIGNOFF FAIL" "$2" \
          | grep -vE "IMPLF-24|IMPMSMV-3501|IMPDB-1221" | tail -5; exit 1; }

# retire <path>...: rename what a stage is about to write to <path>.prev
retire () {
    local p
    for p in "$@"; do
        [ -e "$p" ] || continue
        rm -rf "$p.prev"; mv "$p" "$p.prev"
    done
}
# retire_reports <path>...: move a stage's reports of an earlier run out of the way
retire_reports () {
    local p
    for p in "$@"; do [ -f "$p" ] && mv -f "$p" "$REP/previous/"; done
    return 0
}

# ---- the commit this build is of ------------------------------------------
# setup_env.sh has just recorded it (OF_GIT_COMMIT, OF_GIT_DIRTY, OF_GIT_BRANCH)
# and provides of_git_state to ask again.
BUILD_COMMIT="$OF_GIT_COMMIT"; BUILD_DIRTY="$OF_GIT_DIRTY"
ALLOW_DIRTY=0; [ -n "${OF_ALLOW_DIRTY:-}" ] && [ "$OF_ALLOW_DIRTY" != 0 ] && ALLOW_DIRTY=1
export OF_ALLOW_DIRTY="$ALLOW_DIRTY"      # route_drc.tcl writes it into the database's stamp

# write_stamp <file> <stage> [key=value ...]
write_stamp () {
    local f="$1" s="$2" kv; shift 2
    { echo "stage=$s"; echo "commit=$OF_GIT_COMMIT"; echo "dirty=$OF_GIT_DIRTY"; echo "branch=$OF_GIT_BRANCH"
      echo "allow_dirty=$ALLOW_DIRTY"; echo "time=$(date +%s)"; echo "date=$(date '+%F %T %z')"
      echo "of_mem=${OF_MEM:-prebuilt}"; echo "of_clk_period=${OF_CLK_PERIOD:-default}"
      for kv in "$@"; do echo "$kv"; done; } > "$f"
}
stamp_get () { sed -n "s/^$2=//p" "$1" 2>/dev/null | head -1; }

# refuse <reason>: a build that ends in the sign-off stage has to be reproducible
refuse () {
    if [ "$ALLOW_DIRTY" = 1 ]; then
        echo "WARNING: $1. Continuing because OF_ALLOW_DIRTY=1: a trial build, not one to stream out."
        return 0
    fi
    echo "=== NOT STARTED: $1 ==="
    echo "    The sign-off stage (5_drc) runs only on a build whose every stage came from the"
    echo "    same committed inputs. Commit first (git status shows what), or set"
    echo "    OF_ALLOW_DIRTY=1 for a trial build."
    exit 1
}

# check_tree <name>: the git state now. Stops if HEAD has moved since the run
# began, and, before the sign-off stage, if an input was modified at any time
# during the run. Called before anything of an earlier run is put aside, so that
# a refusal leaves the previous result as it was.
check_tree () {
    read -r OF_GIT_COMMIT OF_GIT_DIRTY OF_GIT_BRANCH <<< "$(of_git_state)"
    export OF_GIT_COMMIT OF_GIT_DIRTY OF_GIT_BRANCH
    if [ "$OF_GIT_COMMIT" != "$BUILD_COMMIT" ]; then
        echo "=== $1 NOT STARTED: HEAD moved during the build ($BUILD_COMMIT -> $OF_GIT_COMMIT) ==="; exit 1
    fi
    [ "$OF_GIT_DIRTY" = 0 ] || BUILD_DIRTY=1
    if [ "$1" = 5_drc ] && [ "$BUILD_DIRTY" != 0 ]; then
        refuse "tracked inputs are modified (now, or when an earlier stage of this run started)"
    fi
}
# begin_stage <name> <log>...: the first line of each log
begin_stage () {
    local s="$1" l; shift
    for l in "$@"; do
        echo "### run_flow.sh stage=$s commit=$OF_GIT_COMMIT dirty=$OF_GIT_DIRTY branch=$OF_GIT_BRANCH allow_dirty=$ALLOW_DIRTY started=$(date '+%F %T %z')" > "$l"
    done
    set -- "$s"
    echo "=== $1 starting $(date +%H:%M:%S) (commit ${OF_GIT_COMMIT:0:10}$([ "$OF_GIT_DIRTY" = 0 ] || echo ', tracked files MODIFIED')) ==="
}

# Wires are extracted from the LEF's capacitance table unless OF_QRC_TECH names an
# extraction technology file (timing_margins.tcl, of_qrc_tech: the PDK's own
# cannot be used with this LEF). A file that is named has to be there: better
# to find it missing now than after synthesis.
if [ -n "${OF_QRC_TECH:-}" ] && [ "$OF_QRC_TECH" != none ] && [ ! -f "$OF_QRC_TECH" ]; then
    echo "=== NOT STARTED: OF_QRC_TECH names no file: $OF_QRC_TECH ==="
    exit 1
fi
if [ "${1:-}" != synth ]; then
    [ "$BUILD_COMMIT" != unknown ] || refuse "the commit of this checkout cannot be read (no repository, or no git newer than 2.5: see the message above), so the build cannot be tied to a commit"
    [ "$BUILD_DIRTY" = 0 ] || refuse "tracked inputs of the build are modified"
fi
if [ "${1:-}" = pnr ]; then
    S="$OUT/stamp_1_synth.txt"
    if [ ! -f "$S" ]; then
        refuse "the synthesis this would build on has no stamp ($S)"
    elif ! of_same_inputs "$(stamp_get "$S" commit)" "$BUILD_COMMIT"; then
        refuse "the synthesis in ../outputs was made from commit $(stamp_get "$S" commit), whose inputs are not those of HEAD ($BUILD_COMMIT)"
    elif [ "$(stamp_get "$S" dirty)" != 0 ] || [ "$(stamp_get "$S" allow_dirty)" != 0 ]; then
        refuse "the synthesis in ../outputs was run with tracked inputs modified, or as a trial build"
    fi
fi
# The stamps of an earlier run go now, not when their stages are reached: a run
# that stops early must not leave later stages looking finished.
rm -f "$OUT"/stamp_[2-5]_*.txt
[ "${1:-}" = pnr ] || rm -f "$OUT/stamp_1_synth.txt"
write_stamp "$OUT/build_stamp.txt" start "args=${1:-all}"

# ---- inputs -------------------------------------------------------------
# NODE=SKY130 selects asic_lib_ip_SKY130.flist (SKY130 sl_sram + SV bootrom).
# Without it the generic list is used; without ASIC=yes you silently get an
# FPGA/testbench filelist and synthesise the wrong design with no error.
if [ "${1:-}" = pnr ]; then echo "=== skipping inputs and synthesis (arg: pnr) ==="; else
check_tree inputs
begin_stage inputs "$LOGS/00_mk2nd.log" "$LOGS/00_bootrom.log" "$LOGS/00_bootrom_openframe.log" "$LOGS/00_flist.log"
# The second sensing peripheral's sources (ADC/sar_adc_2nd.v, Wrapper/adc_apb_wrapper_2nd.v
# and RTC/rtc_control_2nd.v under agriculture_soc_main) are copies that
# agriculture_soc_main/Wrapper/mk_2nd.py writes from the first peripheral's sources, and
# synthesis reads the copies. "--check" writes nothing and fails if a copy is not what the
# script writes (edited by hand, or its source changed and the copy was not written
# again): the flow stops here and names the stale copies. (The sources hold UTF-8 text:
# setup_env.sh's locale is needed.)
python3 "$SD/../../../../agriculture_soc_main/Wrapper/mk_2nd.py" --check >> "$LOGS/00_mk2nd.log" 2>&1 ||
    { { grep "STALE" "$LOGS/00_mk2nd.log" | sed 's/^/Error: /'
        echo "Error: the second sensing peripheral's copies are not what agriculture_soc_main/Wrapper/mk_2nd.py writes: run it, read the diff, commit the copies"
      } >> "$LOGS/00_mk2nd.log"; fail inputs "$LOGS/00_mk2nd.log"; }
make -C "$SOCLABS_PROJECT_DIR/nanosoc_tech" ASIC=yes NODE=SKY130 TOOL_CHAIN=GCC \
     BOOTROM_ADDRW=9 bootrom          >> "$LOGS/00_bootrom.log" 2>&1 || fail inputs "$LOGS/00_bootrom.log"
# The OpenFrame boot ROM (../../sw/bootrom: it can load the program from the
# board's flash), built beside the flow's outputs and read by
# custom_hdl_file_list.tcl in place of the SoC Labs boot loader made above. The
# project's own system/src/bootrom is left as the other flows expect it.
# "check": the build must be the reviewed and simulated image, byte for byte
# (../../sw/bootrom/of_bootrom.ref holds its sha256 and the compiler it was
# built with); the ROM is mask ROM, and it is compiled here by whichever
# arm-none-eabi-gcc is on PATH. A difference stops the flow before synthesis.
{ make -C "$SD/../../sw/bootrom" OUT="$SD/../outputs/bootrom" check &&
  make -C "$SOCLABS_PROJECT_DIR/nanosoc_tech" ASIC=yes NODE=SKY130 BOOTROM_ADDRW=9 \
       BOOTROM_HEX="$SD/../outputs/bootrom/of_bootrom.hex" BOOTROM_BUILD_DIR="$SD/../outputs/bootrom" bootrom
}                                     >> "$LOGS/00_bootrom_openframe.log" 2>&1 || fail inputs "$LOGS/00_bootrom_openframe.log"
make -C "$SOCLABS_PROJECT_DIR/nanosoc_tech" ASIC=yes NODE=SKY130 \
     flist_genus_nanosoc              >> "$LOGS/00_flist.log"   2>&1 || fail inputs "$LOGS/00_flist.log"
# The cell library for Modus (../../signoff/run_atpg.sh): the PDK's models with
# FUNCTIONAL defined and UNIT_DELAY empty. The default models reach the flops'
# D/SCD/SCE/CLK only through $setuphold's delayed nets, which Modus takes as
# undriven; the functional flops need UNIT_DELAY defined to parse.
{ SCV="${OPENFRAME_PDK:-/opt/pdk/sky130A}/libs.ref/sky130_fd_sc_hd/verilog"
  mkdir -p "$SD/../outputs/atpg" &&
  { printf '`define FUNCTIONAL\n`define UNIT_DELAY\n'; cat "$SCV/primitives.v" "$SCV/sky130_fd_sc_hd.v"; } \
      > "$SD/../outputs/atpg/sky130_fd_sc_hd_atpg.v"
}                                     > "$LOGS/00_atpg_lib.log" 2>&1 || fail inputs "$LOGS/00_atpg_lib.log"
echo "=== inputs done $(date +%H:%M:%S) ==="

# ---- synthesis ----------------------------------------------------------
# 1_synthesis.tcl aborts if any reference is unresolved: Genus black-boxes
# undefined modules at zero area, so a bad read_hdl path otherwise yields a
# netlist missing whole blocks while still reporting success.
check_tree 1_synth
# (and the DFT outputs: the scan DEF that P&R reorders the chains by, the chain
# reports, the ATPG files and the equivalence dofiles; until 8 Dec they were left in
# place, so a synthesis that failed after writing the netlist left the previous run's
# scan DEF beside the new netlist)
retire "$OUT/${BLOCK}_gate.v" "$OUT/${BLOCK}_gate_power.v" "$OUT/${BLOCK}_gate.sdf" "$OUT/${BLOCK}_gate.upf" \
       "$OUT/${BLOCK}_gate1.cpf" "$OUT/${BLOCK}_syn.sdc" "$SD/${BLOCK}_syn_session" \
       "$OUT/${BLOCK}.def" "$OUT/${BLOCK}_scan_chains_44pin.rep" "$OUT/${BLOCK}_scan_setup_44pin.rep" \
       "$OUT/${BLOCK}_scan_registers_44pin.rep" "$OUT/${BLOCK}_dft_abstract_model_44pin" \
       "$OUT/${BLOCK}_atpg_44pin" "$SD/lec.dofile" "$SD/${BLOCK}.dofile"
retire_reports "$REP"/syn_*.rep
begin_stage 1_synth "$LOGS/01_synth.log"
genus -f "$F/1_synthesis.tcl" >> "$LOGS/01_synth.log" 2>&1
grep -q "Normal exit" "$LOGS/01_synth.log" || fail 1_synth "$LOGS/01_synth.log"
[ -s "$OUT/${BLOCK}_gate_power.v" ] || { echo "1_synth wrote no netlist"; fail 1_synth "$LOGS/01_synth.log"; }
# The strap FLASH_PROG and the second reference's pad in the netlist just written, against
# the build's records (of_mem_config.vh, of_adc_vref.txt): the strap's pad an input with its
# pull-down, reaching the wrapper's strap logic only; with OF_HARDEN_ADC2ND pad 14 analog
# with no load on its input (config.tcl put the reference there from the wrapper's RTL;
# this is what synthesis built). The sign-off chain's reset step runs it again on the
# routed netlist.
python3 "$SD/../../signoff/strap_pad_check.py" "$OUT/${BLOCK}_gate.v" --outputs "$OUT" >> "$LOGS/01_synth.log" 2>&1 \
    || { grep -a "^STRAP_PAD" "$LOGS/01_synth.log" | tail -8; fail 1_synth "$LOGS/01_synth.log"; }
write_stamp "$OUT/stamp_1_synth.txt" 1_synth
echo "=== 1_synth done $(date +%H:%M:%S) ==="
[ "${1:-}" = synth ] && { echo "=== stopping after synthesis (arg: synth) ==="; exit 0; }
fi

# ---- place and route ----------------------------------------------------
# -stylus is required: the P&R scripts use common-UI commands and native mode
# fails immediately with `invalid command name "set_multi_cpu_usage"`.
# 5_drc (route_drc.tcl): the sign-off stage. check_drc on the routed and filled
# design, ECO reroute of any violations, the final checks, and the final database,
# openframe_project_wrapper_signoff, with its stamp beside it.
#
# What each stage writes, to be retired before it starts: its databases (in this
# directory) and the reports, which carry the step's number in their names.
stage_dbs () {
    case "$1" in
        2_place) echo "${BLOCK}_prefloorplan ${BLOCK}_preplace ${BLOCK}_place" ;;
        3_cts)   echo "${BLOCK}_cts" ;;
        4_route) echo "${BLOCK}_route" ;;
        5_drc)   echo "${BLOCK}_signoff ${BLOCK}_signoff.stamp" ;;
    esac
}
# ... and what the next stage (or the stream-out) needs it to have written
stage_result () {
    case "$1" in
        2_place) echo "${BLOCK}_place" ;;
        *)       stage_dbs "$1" ;;
    esac
}
stage_steps () {
    case "$1" in
        2_place) echo "00_pre_place 01_place" ;;
        3_cts)   echo "02_cts 03_cts_opt" ;;
        4_route) echo "04_route 05_route_opt" ;;
        5_drc)   echo "06_" ;;
    esac
}
for stage in "2_place:$F/2_pnr_setup.tcl" "3_cts:$F/3_pnr_clock.tcl" \
             "4_route:$F/4_pnr_route.tcl" "5_drc:$SD/route_drc.tcl"; do
    name="${stage%%:*}"; tcl="${stage#*:}"
    check_tree "$name"
    for d in $(stage_dbs "$name"); do retire "$SD/$d"; done
    for s in $(stage_steps "$name"); do retire_reports "$REP"/*_"$s"*; done
    begin_stage "$name" "$LOGS/$name.log"
    innovus -stylus -no_gui -files "$tcl" >> "$LOGS/$name.log" 2>&1 \
        || fail "$name" "$LOGS/$name.log"
    grep -q "Fail to find any .* license" "$LOGS/$name.log" && fail "$name" "$LOGS/$name.log"
    # A Tcl error stops the script (IMPSYT-6692) but Innovus still exits 0, and the next
    # stage would then read a database this one never wrote.
    grep -q "IMPSYT-6692" "$LOGS/$name.log" && fail "$name" "$LOGS/$name.log"
    # ... and so it would after a stage that ended some other way without writing it
    for d in $(stage_result "$name"); do
        [ -e "$SD/$d" ] || { echo "$name did not write $d"; fail "$name" "$LOGS/$name.log"; }
    done
    if [ "$name" = 5_drc ]; then
        # route_drc.tcl's last line says whether every check passed
        grep -a -q "^route_drc.tcl: SIGNOFF PASS" "$LOGS/$name.log" || fail "$name" "$LOGS/$name.log"
    fi
    # TA-1018: the timer could not trace a generated clock (sar_clk, sar_clkc, clk1hz)
    # to its source in some view and timed it with no source latency. It happened
    # during post-CTS hold repair on 19 Nov; on a routed design it means the hold
    # numbers of those clocks in that view are wrong, so the stage fails. Only the
    # warning itself is matched, at the start of a line: the tool echoes every
    # script line it reads into the log, comments included.
    case "$name" in 4_route|5_drc)
        if grep -a -q '^\*\*WARN: (TA-1018)' "$LOGS/$name.log"; then
            echo "$name: TA-1018, a generated clock was timed without its source latency:"
            grep -a '^\*\*WARN: (TA-1018)' "$LOGS/$name.log" | cut -c1-240 | sort | uniq -c | head -6
            fail "$name" "$LOGS/$name.log"
        fi ;;
    esac
    # The extraction that timed this stage: effort low, from the LEF's capacitance
    # table, unless OF_QRC_TECH named a technology file (medium or high then).
    grep -a -o "extraction engine '[a-z_]*' at effort level '[a-z]*'" "$LOGS/$name.log" | sort | uniq -c \
        | sed "s/^ *\([0-9]*\) /    $name: \1 x /"
    write_stamp "$OUT/stamp_$name.txt" "$name"
    echo "=== $name done $(date +%H:%M:%S) ==="
    # Each stage writes its own database in this directory: openframe_project_wrapper_place,
    # _cts, _route (routed and filled) and _signoff. Route can be re-run from _cts.
done

echo "=== FLOW COMPLETE $(date +%H:%M:%S) (commit $BUILD_COMMIT) ==="
echo "Reports in $SD/../reports ; the sign-off result is signoff_summary_06_signoff.txt"
echo "(DRC, antenna, worst setup and hold slack). Timing: timing_summary_06_signoff.rep."
