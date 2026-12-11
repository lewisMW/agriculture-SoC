#!/bin/bash
# The open design (Hazard3 RISC-V SoC, no Arm IP) in the ChipFoundry OpenFrame
# wrapper: file-list check -> synthesis -> place -> CTS -> route -> sign-off DRC.
# The present design's run_flow.sh (ASIC_ours/openframe/Cadence/scripts) with the
# same stages, stamps and pass/fail checks, and these differences:
#   - its own environment (setup_env.sh: no SoC Labs project set-up, no Arm path);
#   - no generated file list and no boot-ROM build: the RTL is what
#     ../../rtl/opensoc.f names (the boot ROM is a checked-in module), and the
#     first stage only checks that list (tclsh, no licence) and writes the cell
#     library for ATPG (../outputs/atpg, as the present flow's first stage);
#   - after synthesis the build fails if Genus read anything under /opt/arm or
#     under nanosoc/ other than the flow's stage scripts (check_read_paths below).
#
#   run_flow.sh [synth|pnr]
#     synth  stop after synthesis        pnr  skip the list check and synthesis
#
# Logs in ../logs (or $LOG_DIR), reports in ../reports, netlists and stamps in
# ../outputs, databases in this directory (openframe_project_wrapper_place, _cts,
# _route, _signoff); all git-ignored (../.gitignore).
#
# Environment (all optional): DFFRAM_ROOT (the OL-DFFRAM blocks, if not in
# ASIC_ours/openframe/ip/OL-DFFRAM), OF_CLK_PERIOD (system clock, ns; default 50),
# OS_TCK_PERIOD (JTAG clock, ns; default 100), OF_MEM_PID_SCALE (cts_setup.tcl),
# OF_QRC_TECH, OF_EXTRACT_EFFORT (timing_margins.tcl), OF_ALLOW_DIRTY=1 (a trial
# build of uncommitted inputs: every stamp says so, and the stream-out refuses it).
#
# The build is tied to a commit, as in the present flow:
#   - every stage log starts with "### run_flow.sh stage=... commit=... dirty=...";
#   - ../outputs/build_stamp.txt when the run starts, ../outputs/stamp_<stage>.txt
#     when a stage has finished (with the Hazard3 and libfpga commits);
#   - the run stops if HEAD moves while it is going;
#   - a run that ends in the sign-off stage (every run but `synth`) is refused if an
#     input of the build is modified or not yet committed (../../signoff/git_state.sh
#     says what counts), or, for `pnr`, if the synthesis it builds on has no stamp or
#     was made from other inputs. OF_ALLOW_DIRTY=1 lifts that for a trial build.
# Nothing of an earlier run survives a stage: its reports go to ../reports/previous
# and its databases and files are renamed to <name>.prev (one generation is kept).
# The sign-off stage passes only if route_drc.tcl says every check passed.

set -o pipefail
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SD/setup_env.sh" || { echo "environment setup failed"; exit 1; }

LOGS="${LOG_DIR:-$SD/../logs}"
REP="$SD/../reports"; OUT="$SD/../outputs"
mkdir -p "$LOGS" "$REP/previous" "$OUT"
F="$SOCLABS_ASIC_FLOW_DIR/Cadence"
BLOCK=openframe_project_wrapper
cd "$SD" || exit 1

fail () { echo "=== $1 FAILED - see $2 ==="; grep -a -E "^\*\*ERROR|^#ERROR|^Error|^route_drc.tcl: SIGNOFF FAIL|^check_read_paths:|opensoc_flist.tcl:|read_rtl.tcl: .*(no |two )" "$2" \
          | grep -vE "IMPLF-24|IMPMSMV-3501|IMPDB-1221" | tail -5; exit 1; }

# retire <path>...: rename what a stage is about to write to <path>.prev (the
# paths are this flow's own outputs, named below; never anything else)
retire () {
    local p
    for p in "$@"; do
        [ -e "$p" ] || continue
        case "$p" in "$SD"/${BLOCK}_*|"$OUT"/${BLOCK}_*) ;; *) echo "retire: refusing $p"; exit 1 ;; esac
        rm -rf -- "$p.prev"; mv -- "$p" "$p.prev"
    done
}
retire_reports () {
    local p
    for p in "$@"; do [ -f "$p" ] && mv -f "$p" "$REP/previous/"; done
    return 0
}

# ---- the commit this build is of ------------------------------------------
BUILD_COMMIT="$OF_GIT_COMMIT"; BUILD_DIRTY="$OF_GIT_DIRTY"
ALLOW_DIRTY=0; [ -n "${OF_ALLOW_DIRTY:-}" ] && [ "$OF_ALLOW_DIRTY" != 0 ] && ALLOW_DIRTY=1
export OF_ALLOW_DIRTY="$ALLOW_DIRTY"      # route_drc.tcl writes it into the database's stamp

write_stamp () {
    local f="$1" s="$2" kv; shift 2
    { echo "stage=$s"; echo "commit=$OF_GIT_COMMIT"; echo "dirty=$OF_GIT_DIRTY"; echo "branch=$OF_GIT_BRANCH"
      echo "allow_dirty=$ALLOW_DIRTY"; echo "time=$(date +%s)"; echo "date=$(date '+%F %T %z')"
      echo "design=opensoc"; echo "hazard3=$OS_HAZARD3_COMMIT"; echo "libfpga=$OS_LIBFPGA_COMMIT"
      echo "of_mem=dffram512x32"; echo "of_clk_period=${OF_CLK_PERIOD:-default}"; echo "tck_period=${OS_TCK_PERIOD:-default}"
      for kv in "$@"; do echo "$kv"; done; } > "$f"
}
stamp_get () { sed -n "s/^$2=//p" "$1" 2>/dev/null | head -1; }

refuse () {
    if [ "$ALLOW_DIRTY" = 1 ]; then
        echo "WARNING: $1. Continuing because OF_ALLOW_DIRTY=1: a trial build, not one to stream out."
        return 0
    fi
    echo "=== NOT STARTED: $1 ==="
    echo "    The sign-off stage (5_drc) runs only on a build whose every stage came from the"
    echo "    same committed inputs. Commit first (git status shows what; new files under"
    echo "    ASIC_ours/opensoc count), or set OF_ALLOW_DIRTY=1 for a trial build."
    exit 1
}

check_tree () {
    read -r OF_GIT_COMMIT OF_GIT_DIRTY OF_GIT_BRANCH <<< "$(of_git_state)"
    export OF_GIT_COMMIT OF_GIT_DIRTY OF_GIT_BRANCH
    if [ "$OF_GIT_COMMIT" != "$BUILD_COMMIT" ]; then
        echo "=== $1 NOT STARTED: HEAD moved during the build ($BUILD_COMMIT -> $OF_GIT_COMMIT) ==="; exit 1
    fi
    [ "$OF_GIT_DIRTY" = 0 ] || BUILD_DIRTY=1
    if [ "$1" = 5_drc ] && [ "$BUILD_DIRTY" != 0 ]; then
        refuse "inputs are modified or not committed (now, or when an earlier stage of this run started)"
    fi
}
begin_stage () {
    local s="$1" l; shift
    for l in "$@"; do
        echo "### run_flow.sh stage=$s commit=$OF_GIT_COMMIT dirty=$OF_GIT_DIRTY branch=$OF_GIT_BRANCH allow_dirty=$ALLOW_DIRTY hazard3=$OS_HAZARD3_COMMIT started=$(date '+%F %T %z')" > "$l"
    done
    set -- "$s"
    echo "=== $1 starting $(date +%H:%M:%S) (commit ${OF_GIT_COMMIT:0:10}$([ "$OF_GIT_DIRTY" = 0 ] || echo ', inputs MODIFIED or not committed')) ==="
}

# check_read_paths <synthesis log>: Genus must have read nothing under /opt/arm or
# under the repository's nanosoc/ but the stage scripts. Two looks: the files and
# include directories Genus says the design was elaborated from
# (../reports/syn_hdl_files.rep, written by ../inputs/custom_hdl_file_list.tcl right
# after elaborate), and every path-like word in the log.
check_read_paths () {
    local log="$1" rep="$REP/syn_hdl_files.rep" bad nfiles
    if [ ! -s "$rep" ]; then echo "check_read_paths: no $rep: the list of files Genus elaborated from was not written" >> "$log"; return 1; fi
    nfiles=$(grep -c '^file ' "$rep")
    [ "$nfiles" -gt 0 ] || { echo "check_read_paths: $rep names no file" >> "$log"; return 1; }
    bad="$(grep -E "^(file|incdir) " "$rep" | grep -E "(^| )/opt/arm(/| |$)|$REPO_ROOT/nanosoc(/| |$)")"
    if [ -n "$bad" ]; then
        { echo "check_read_paths: Genus elaborated from files under /opt/arm or nanosoc/:"; echo "$bad" | head -10 | sed 's/^/check_read_paths:   /'; } >> "$log"; return 1
    fi
    # path-like words of the log naming those places; the stage scripts are allowed
    bad="$(grep -a -o -E "[^][ \"'{}(),;:=<>]*(/opt/arm|(^|/)nanosoc/)[^][ \"'{}(),;:=<>]*" "$log" \
           | grep -v -E "(^|/)nanosoc/asic_flow/Cadence/(1_synthesis|2_pnr_setup|3_pnr_clock|4_pnr_route|procs)\.tcl$" \
           | grep -v -E "^(\\\$SOCLABS_ASIC_FLOW_DIR|\\\$env\(SOCLABS_ASIC_FLOW_DIR\))" | sort -u)"
    if [ -n "$bad" ]; then
        { echo "check_read_paths: the synthesis log names places under /opt/arm or nanosoc/ other than the stage scripts:"; echo "$bad" | head -10 | sed 's/^/check_read_paths:   /'; } >> "$log"; return 1
    fi
    echo "check_read_paths: PASS: $nfiles files elaborated (reports/syn_hdl_files.rep), none and no log path under /opt/arm or nanosoc/ but the stage scripts" >> "$log"
    return 0
}

if [ -n "${OF_QRC_TECH:-}" ] && [ "$OF_QRC_TECH" != none ] && [ ! -f "$OF_QRC_TECH" ]; then
    echo "=== NOT STARTED: OF_QRC_TECH names no file: $OF_QRC_TECH ==="; exit 1
fi
if [ "${1:-}" != synth ]; then
    [ "$BUILD_COMMIT" != unknown ] || refuse "the commit of this checkout cannot be read, so the build cannot be tied to a commit"
    [ "$BUILD_DIRTY" = 0 ] || refuse "inputs of the build are modified or not committed"
fi
if [ "${1:-}" = pnr ]; then
    S="$OUT/stamp_1_synth.txt"
    if [ ! -f "$S" ]; then
        refuse "the synthesis this would build on has no stamp ($S)"
    elif ! of_same_inputs "$(stamp_get "$S" commit)" "$BUILD_COMMIT"; then
        refuse "the synthesis in ../outputs was made from commit $(stamp_get "$S" commit), whose inputs are not those of HEAD ($BUILD_COMMIT)"
    elif [ "$(stamp_get "$S" dirty)" != 0 ] || [ "$(stamp_get "$S" allow_dirty)" != 0 ]; then
        refuse "the synthesis in ../outputs was run with inputs modified, or as a trial build"
    elif [ "$(stamp_get "$S" hazard3)" != "$OS_HAZARD3_COMMIT" ] || [ "$(stamp_get "$S" libfpga)" != "$OS_LIBFPGA_COMMIT" ]; then
        refuse "the synthesis in ../outputs was made from another Hazard3/libfpga tree"
    fi
fi
rm -f "$OUT"/stamp_[2-5]_*.txt
[ "${1:-}" = pnr ] || rm -f "$OUT/stamp_1_synth.txt"
write_stamp "$OUT/build_stamp.txt" start "args=${1:-all}"

if [ "${1:-}" = pnr ]; then echo "=== skipping the file-list check and synthesis (arg: pnr) ==="; else
# ---- the file list ------------------------------------------------------
# The same parser Genus uses (opensoc_flist.tcl), with no tool: every entry exists,
# the format is kept, nothing is under /opt/arm or nanosoc/.
check_tree 0_flist
begin_stage 0_flist "$LOGS/00_flist.log"
tclsh <<EOF >> "$LOGS/00_flist.log" 2>&1 || fail 0_flist "$LOGS/00_flist.log"
source {$SD/opensoc_flist.tcl}
set p [opensoc_flist_parse {$REPO_ROOT/ASIC_ours/opensoc/rtl/opensoc.f} {$REPO_ROOT/ASIC_ours/opensoc} {$HAZARD3} {$REPO_ROOT}]
foreach f [dict get \$p files] { puts "file \$f" }
foreach f [dict get \$p incdirs] { puts "incdir \$f" }
puts "defines [dict get \$p defines]"
puts "opensoc_flist: [llength [dict get \$p files]] files, [expr {[opensoc_flist_define \$p OPENSOC_RAM_2BLK NONE] eq {NONE} ? 4 : 2}] RAM blocks"
EOF
# The cell library for Modus (the present design's ../../../openframe/signoff/
# run_atpg.sh, which signoff/run_atpg.sh calls): the PDK's models with FUNCTIONAL
# defined and UNIT_DELAY empty, written as the present flow writes it (its
# run_flow.sh gives the reasons).
{ SCV="${OPENFRAME_PDK:-/opt/pdk/sky130A}/libs.ref/sky130_fd_sc_hd/verilog"
  mkdir -p "$OUT/atpg" &&
  { printf '`define FUNCTIONAL\n`define UNIT_DELAY\n'; cat "$SCV/primitives.v" "$SCV/sky130_fd_sc_hd.v"; } \
      > "$OUT/atpg/sky130_fd_sc_hd_atpg.v"
}                                     > "$LOGS/00_atpg_lib.log" 2>&1 || fail 0_flist "$LOGS/00_atpg_lib.log"
echo "=== 0_flist done $(date +%H:%M:%S): $(grep -a '^opensoc_flist:' "$LOGS/00_flist.log") ==="

# ---- synthesis ----------------------------------------------------------
# 1_synthesis.tcl aborts if any reference is unresolved (Genus would black-box an
# undefined module at zero area and still report success).
check_tree 1_synth
retire "$OUT/${BLOCK}_gate.v" "$OUT/${BLOCK}_gate_power.v" "$OUT/${BLOCK}_gate.sdf" "$OUT/${BLOCK}_gate.upf" \
       "$OUT/${BLOCK}_gate1.cpf" "$OUT/${BLOCK}_syn.sdc" "$SD/${BLOCK}_syn_session"
retire_reports "$REP"/syn_*.rep
begin_stage 1_synth "$LOGS/01_synth.log"
genus -f "$F/1_synthesis.tcl" < /dev/null >> "$LOGS/01_synth.log" 2>&1
grep -q "Normal exit" "$LOGS/01_synth.log" || fail 1_synth "$LOGS/01_synth.log"
[ -s "$OUT/${BLOCK}_gate_power.v" ] || { echo "1_synth wrote no netlist"; fail 1_synth "$LOGS/01_synth.log"; }
check_read_paths "$LOGS/01_synth.log" || fail 1_synth "$LOGS/01_synth.log"
grep -a "^check_read_paths:" "$LOGS/01_synth.log" | tail -1
write_stamp "$OUT/stamp_1_synth.txt" 1_synth
echo "=== 1_synth done $(date +%H:%M:%S) ==="
[ "${1:-}" = synth ] && { echo "=== stopping after synthesis (arg: synth) ==="; exit 0; }
fi

# ---- place and route ----------------------------------------------------
# -stylus is required (the P&R scripts use common-UI commands). 5_drc is the
# sign-off stage (route_drc.tcl, the present design's, sourced unchanged).
stage_dbs () {
    case "$1" in
        2_place) echo "${BLOCK}_prefloorplan ${BLOCK}_preplace ${BLOCK}_place" ;;
        3_cts)   echo "${BLOCK}_cts" ;;
        4_route) echo "${BLOCK}_route" ;;
        5_drc)   echo "${BLOCK}_signoff ${BLOCK}_signoff.stamp" ;;
    esac
}
stage_result () {
    case "$1" in
        2_place) echo "${BLOCK}_place" ;;
        *)       stage_dbs "$1" ;;
    esac
}
stage_steps () {
    case "$1" in
        2_place) echo "00_pre_place 01_place power_plan" ;;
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
    innovus -stylus -no_gui -files "$tcl" < /dev/null >> "$LOGS/$name.log" 2>&1 \
        || fail "$name" "$LOGS/$name.log"
    grep -q "Fail to find any .* license" "$LOGS/$name.log" && fail "$name" "$LOGS/$name.log"
    # a Tcl error stops the script (IMPSYT-6692) but Innovus still exits 0
    grep -q "IMPSYT-6692" "$LOGS/$name.log" && fail "$name" "$LOGS/$name.log"
    for d in $(stage_result "$name"); do
        [ -e "$SD/$d" ] || { echo "$name did not write $d"; fail "$name" "$LOGS/$name.log"; }
    done
    if [ "$name" = 5_drc ]; then
        grep -a -q "^route_drc.tcl: SIGNOFF PASS" "$LOGS/$name.log" || fail "$name" "$LOGS/$name.log"
    fi
    # TA-1018: a generated clock (sar_clk, sar_clkc, clk1hz) timed without its source
    # latency in some view: the hold numbers of that clock are wrong (present flow)
    case "$name" in 4_route|5_drc)
        if grep -a -q '^\*\*WARN: (TA-1018)' "$LOGS/$name.log"; then
            echo "$name: TA-1018, a generated clock was timed without its source latency:"
            grep -a '^\*\*WARN: (TA-1018)' "$LOGS/$name.log" | cut -c1-240 | sort | uniq -c | head -6
            fail "$name" "$LOGS/$name.log"
        fi ;;
    esac
    grep -a -o "extraction engine '[a-z_]*' at effort level '[a-z]*'" "$LOGS/$name.log" | sort | uniq -c \
        | sed "s/^ *\([0-9]*\) /    $name: \1 x /"
    write_stamp "$OUT/stamp_$name.txt" "$name"
    echo "=== $name done $(date +%H:%M:%S) ==="
done

echo "=== FLOW COMPLETE $(date +%H:%M:%S) (commit $BUILD_COMMIT) ==="
echo "Reports in $SD/../reports ; the sign-off result is signoff_summary_06_signoff.txt"
echo "(DRC, antenna, worst setup and hold slack). Timing: timing_summary_06_signoff.rep."
