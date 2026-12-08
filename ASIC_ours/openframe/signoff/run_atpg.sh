#!/usr/bin/env bash
# =====================================================================
# run_atpg.sh -- stuck-at ATPG (Cadence Modus, FULLSCAN) of the routed OpenFrame
# wrapper, with every pattern set checked in Xcelium on the same netlist with the
# signoff SDF, at the slow corner (setup) and the fast-cold corner (hold: capture
# races show there): no miscompare allowed at either.
#
#   full  the whole chip: patterns for every fault, flat netlist, parallel scan
#         format (flops loaded and unloaded directly; the shifting itself is
#         run_scan_check.sh's)
#   adc   the ADC alone (sarlogic, its clock divider, the glue round the macros):
#         patterns for the faults in that block only, with each comparator's
#         decision mocked (a cut point, one pseudo-input per instance, so that
#         ATPG picks the decision of each pattern: on the net of the macro's
#         latch_out pin for sar_macro*, whose latch is inside; for the earlier
#         sar_afe on its outside latch's outputs, q true and qn complemented so
#         that never q = qn), serial scan format (every bit shifted in at
#         gpio_in[24] and out at gpio_out[0]), hierarchical netlist. Modus applies
#         a pseudo-input in the vectors by forcing the output pin of the cell that
#         drives the cut net; a net driven only by a black box (the macro's
#         latch_out) has none (write_vectors: TVE-999 "No force point defined"), so
#         in this part's copy of the netlist (<top>.hier_adc.v) each sar_macro*'s
#         latch_out drives the cut net through an added sky130 buffer,
#         atpg_comp_mock_<i>, whose output is the force point. A check of the
#         ADC's logic at gate level only: no tester can drive the pseudo-input, so
#         these patterns are not for production and are not committed. A second
#         pass takes the faults this one aborted (the clock divider's falling-edge
#         flops depend on rising-edge flops within one capture pulse) and allows up
#         to SEQDEPTH (4) more capture clocks per test, then sequential ATPG
#         (create_sequential_tests, up to SEQATPG_DEPTH (16) time frames) for what
#         is left: each must end tested or proven redundant, and the multi-capture
#         tests are simulated too
#
# Usage: ./run_atpg.sh <out_dir> [<routed_db_dir>]
#   <routed_db_dir> defaults to ../Cadence/scripts/openframe_project_wrapper_signoff
#   NET_DIR=   a write_sim_netlist.tcl output to use (e.g. run_scan_check.sh's
#              <out>/net, whose SDF is also used) instead of writing it again
#   HIER_NET=  the hierarchical netlist for the adc part, supply pins removed (an
#              earlier run's <out>/<top>.hier.v of the same database), instead of
#              writing it again from <routed_db_dir> in Innovus
#   PARTS=     "full adc" (default), or one of them
#   SDF_MTM=   the SDF triplet entries to simulate, in turn (default "MAXIMUM MINIMUM":
#              ss 1.60 V 100 C, then ff 1.95 V -40 C, as write_sim_netlist.tcl writes it)
#   SEQDEPTH=  capture clocks the ADC part's second pass may add per test (default 4)
#   SEQATPG_DEPTH= time frames for its sequential ATPG (default 16)
#   MODUS=     the Modus launcher (default ~/bin/modus if present, else modus). Modus
#              23.1 refuses a newer Linux kernel than it knows ("platform not
#              supported"); on such a machine the launcher must put a uname shim
#              that reports a supported version first in PATH
#   ATPG_LIB=  the Modus cell library to use instead of ../Cadence/outputs/atpg's
#   PINASSIGN= a Genus pin assignment (<top>.FULLSCAN.pinassign) to use instead of
#              writing it from the synthesis session (to recheck an earlier build
#              once Cadence/ holds a newer one)
#
# Inputs:
#   - ../Cadence/outputs/atpg/sky130_fd_sc_hd_atpg.v, the cell library for Modus
#     (run_flow.sh's inputs stage writes it: FUNCTIONAL models, UNIT_DELAY empty;
#     the default models reach the flops only through $setuphold's delayed nets,
#     which Modus sees as undriven)
#   - Genus' test data, written here from synthesis's saved session
#     (write_dft_atpg: the pin assignment) plus atpg/pinassign_extra
#   - atpg/scan_entry.seq, the scan-mode entry (mode initialisation)
#   - atpg/ignore_measures, scan flops whose capture ATPG does not measure (globs
#     over Modus' instance names, each of which must match): a known capture race
#   - the routed netlist (flat for full, hierarchical for adc) with its supply
#     pins removed; the SDF names the same instances (for adc, plus the buffers
#     above, which have no SDF entry)
# The DFFRAM blocks and the ADC macros (sar_macro*, or the earlier sar_afe) are black
# boxes to Modus; in the simulations they are dffram_pg_models.v (unpowered: X, as
# Modus has them) and the macros' behavioural model (sar_macro_model.v, or
# sar_afe_model.v), whichever the netlist instantiates.
# Test timing (write_vectors): 100 ns cycle as scan STA (constraints_scan.sdc), the
# capture clock high 45 ns; Modus' default 8 ns pulse is too short at the slow
# corner for the accelerator's falling-edge flops.
#
# Output (an existing <out_dir> is first moved aside to <out_dir>.prev-<time>):
# <out_dir>/atpg_summary.txt; <out_dir>/<part>/ (Modus work directory:
# testresults/logs, testresults/verilog; modus.out, patsim_<corner>.log). Exit 0 only if
# every part traces all four chains and its simulation has no miscompare.
# =====================================================================
set -uo pipefail
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 1 ] || { sed -n '2,60p' "$0"; exit 2; }
OUT="$1"; DB="${2:-$SD/../Cadence/scripts/openframe_project_wrapper_signoff}"
TOP=openframe_project_wrapper
# OF_FLOW_DIR (environment): the Cadence directory of the design to check, if not this one's (the open design's sign-off wrappers set it); OF_ATPG_ADC the ADC's instance in its netlist
ADC=${OF_ATPG_ADC:-u_nanosoc_chip_u_system.u_ss_expansion_u_region_exp_u_ss_accelerator_sensor_wrapper_u_adc}
S="$(cd "${OF_FLOW_DIR:-$SD/../Cadence}/scripts" && pwd)"; O="$(cd "${OF_FLOW_DIR:-$SD/../Cadence}/outputs" && pwd)"
LIB="${ATPG_LIB:-$O/atpg/sky130_fd_sc_hd_atpg.v}"
MTM="${SDF_MTM:-MAXIMUM MINIMUM}"; PARTS="${PARTS:-full adc}"
MODUS="${MODUS:-$([ -x "$HOME/bin/modus" ] && echo "$HOME/bin/modus" || echo modus)}"
# an earlier output directory is moved aside (<out>.prev-<time>), never removed
OUT="${OUT%/}"; [ -e "$OUT" ] && mv "$OUT" "$OUT.prev-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$OUT"; OUT="$(cd "$OUT" && pwd)"
DB="$(cd "$DB" && pwd)" || { echo "no database $DB"; exit 2; }
source "$S/setup_env.sh" > /dev/null || { echo "environment setup failed"; exit 2; }
[ -s "$LIB" ] || { echo "no $LIB (run_flow.sh's inputs stage writes it)"; exit 2; }
[ -n "${PINASSIGN:-}" ] || [ -f "$S/${TOP}_syn_session" ] || { echo "no synthesis session $S/${TOP}_syn_session"; exit 2; }
SC="${OPENFRAME_PDK:-/opt/pdk/sky130A}/libs.ref/sky130_fd_sc_hd/verilog"
SUM="$OUT/atpg_summary.txt"; : > "$SUM"
say () { echo "$*" | tee -a "$SUM"; }

# ---- shared inputs ------------------------------------------------------------
# Genus' pin assignment, from the synthesis session (or PINASSIGN=)
if [ -n "${PINASSIGN:-}" ]; then
    PA_GENUS="$PINASSIGN"
    [ -s "$PA_GENUS" ] || { echo "ATPG: no pin assignment $PA_GENUS"; exit 2; }
else
    mkdir -p "$OUT/genus"
    cat > "$OUT/genus/handoff.tcl" <<EOF
read_db $S/${TOP}_syn_session
write_dft_atpg -library {$LIB} -directory $OUT/genus/modus
exit
EOF
    ( cd "$OUT/genus" && genus -batch -files handoff.tcl -log handoff < /dev/null > handoff.out 2>&1 )
    PA_GENUS="$OUT/genus/modus/$TOP.FULLSCAN.pinassign"
    [ -s "$PA_GENUS" ] || { echo "ATPG: Genus wrote no pin assignment (see $OUT/genus/handoff.log)"; exit 2; }
fi

# the scan-entry sequence (@PULSES<n>@ expanded, comments dropped)
python3 - "$SD/atpg/scan_entry.seq" "$OUT/scan_entry.seq" <<'EOF'
import re, sys
pulse = ('  [Pattern;\n    Event Pulse ():\n      "gpio_in[38]" = +\n'
         '      "gpio_in[20]" = +\n      ;\n  ]Pattern;\n')
t = "".join(l for l in open(sys.argv[1]) if not l.startswith("#"))
t = re.sub(r"@PULSES(\d+)@\n", lambda m: pulse * int(m.group(1)), t)
open(sys.argv[2], "w").write(t)
EOF

# the routed netlists (flat, with the SDF; hierarchical) and their logic-only copies
if [ -z "${NET_DIR:-}" ]; then
    NET_DIR="$OUT/net"
    innovus -stylus -no_gui -batch -execute "set DB $DB; set OUT $NET_DIR" \
        -files "$SD/../sim/write_sim_netlist.tcl" < /dev/null > "$OUT/netlist.log" 2>&1
fi
[ -f "$NET_DIR/SIM_NETLIST_OK" ] || { echo "ATPG: no netlist in $NET_DIR (see $OUT/netlist.log)"; exit 2; }
SDF="$NET_DIR/$TOP.sim.sdf"
# the behavioural model of the ADC macros a netlist instantiates (sar_macro_model.v
# for sar_macro*, sar_afe_model.v for the earlier sar_afe)
adc_models () {
    local m=""
    grep -q -E '^\s*sar_macro[A-Za-z0-9_]*\s' "$1" && m="$m $ACCELERATOR_DIR/ADC/sim/sar_macro_model.v"
    grep -q -E '^\s*sar_afe[A-Za-z0-9_]*\s' "$1" && m="$m $ACCELERATOR_DIR/ADC/sim/sar_afe_model.v"
    echo "$m"
}
strip_pg () {  # <in> <out>: cell and macro supply connections removed
python3 - "$1" "$2" <<'EOF'
import re, sys
t = open(sys.argv[1]).read()
t = re.sub(r",?\s*\.(VPWR|VGND|VPB|VNB)\(\s*[^()]*?\s*\)", "", t)
t = re.sub(r"(?ms)^\s*(?:sar_afe|sar_macro)\w*\s+\S+\s*\(.*?\);",
           lambda m: re.sub(r",?\s*\.(vdd|vssa|vss|vdda|vref)\(\s*[^()]*?\s*\)", "", m.group(0)), t)
t = re.sub(r"\(\s*,", "(", t)
open(sys.argv[2], "w").write(t)
EOF
}

# ---- one part: Modus, then the patterns in Xcelium ----------------------------
# run_part <name> <netlist> <sdf> <pinassign additions> <create_logic_tests options> <write_vectors options> <commit: yes|no>
run_part () {
    local P=$1 NET=$2 PSDF=$3 PADD=$4 CLT=$5 WV=$6 COMMIT=$7 W="$OUT/$1" EXP=${TOP}_atpg CMT=""
    # patterns that need a pseudo-input (the mocked comparator) cannot be applied by a
    # tester; commit_tests rightly refuses them (TBD-049), so they are not committed
    [ "$COMMIT" = yes ] && CMT="commit_tests -inexperiment $EXP -testmode FULLSCAN"
    mkdir -p "$W"
    { cat "$PA_GENUS" "$SD/atpg/pinassign_extra"; printf '%s\n' "$PADD"; } > "$W/$TOP.FULLSCAN.pinassign"
    # the measures to ignore: atpg/ignore_measures' globs over the scan flops' names as
# (Modus refuses an empty -ignoremeasures file, TPU-861: the option is given only when
# the list has a line)
    # report_test_structures lists them (inst:<name>), into $W/ignoremeasures; one line
    # IGNORE_MEASURES: <count> <glob> per glob
    cat > "$W/ignore.tcl" <<'EOF'
set _pats {}
set _f [open $IM_LIST]
foreach _l [split [read $_f] "\n"] {
    set _l [string trim $_l]
    if {$_l ne "" && ![string match "#*" $_l]} { lappend _pats $_l }
}
close $_f
set _f [open $IM_REPORT]
set _insts {}
foreach _m [regexp -all -inline {inst:[^ \t\n]+} [read $_f]] { lappend _insts [string range $_m 5 end] }
close $_f
set _insts [lsort -unique $_insts]
set _o [open $IM_OUT w]
if {![llength $_pats]} { puts "IGNORE_MEASURES: none" }
foreach _p $_pats {
    set _n 0
    foreach _i $_insts { if {[string match $_p $_i]} { puts $_o $_i; incr _n } }
    puts "IGNORE_MEASURES: $_n $_p"
}
close $_o
EOF
    cat > "$W/body.tcl" <<EOF
set_db workdir $W
set_option stdout summary
set_db stop_on_severity error
build_model -cell $TOP -techlib $LIB -designsource $NET -allowmissingmodules yes -messagecounteach 100
build_testmode -testmode FULLSCAN -assignfile $W/$TOP.FULLSCAN.pinassign -modedef FULLSCAN -seqdef $OUT/scan_entry.seq
report_test_structures -testmode FULLSCAN -reportscanchain all
set IM_LIST {$SD/atpg/ignore_measures}; set IM_REPORT {$W/testresults/logs/log_report_test_structures_FULLSCAN}; set IM_OUT {$W/ignoremeasures}
source $W/ignore.tcl
verify_test_structures -testmode FULLSCAN -messagecount TSV-016=10,TSV-024=10,TSV-315=10,TSV-027=10
build_faultmodel -includedynamic no
create_logic_tests -experiment $EXP -testmode FULLSCAN {*}[expr {[file size $W/ignoremeasures] ? [list -ignoremeasures $W/ignoremeasures] : {}}] $CLT
write_vectors -inexperiment $EXP -testmode FULLSCAN -language verilog $WV \\
    -testtimeunits ns -testperiod 100 -testpulsewidth 45 -teststrobeoffset 92 \\
    -scantimeunits ns -scanperiod 100 -limittimeplates no
$CMT
EOF
    # a failing command leaves Modus at its prompt: catch it and exit
    printf 'if {[catch {source %s/body.tcl} e]} { puts "RUN_ERROR: $e"; exit 1 }\nexit 0\n' "$W" > "$W/run.tcl"
    ( cd "$W" && timeout 4h "$MODUS" -file "$W/run.tcl" < /dev/null > "$W/modus.out" 2>&1 )
    local L="$W/testresults/logs" f
    say "== $P: ATPG of $NET"
    # (Modus echoes the script, so only a line that starts with RUN_ERROR is one)
    if grep -q "^RUN_ERROR" "$W/modus.out"; then
        say "$P: Modus stopped on an error:"
        grep -h -E "^ +[0-9]+ ERROR \(|^RUN_ERROR" "$W/modus.out" | head -4 | tee -a "$SUM"
    fi
    grep -h -E "TSV-567|TSV-568" "$L/log_verify_test_structures_FULLSCAN" 2>/dev/null \
        | sed -E 's/^ *[0-9]+ +//; s/ *\[end.*//' | sort -u | tee -a "$SUM"
    say "chain lengths: $(grep -h "Length:" "$L/log_report_test_structures_FULLSCAN" 2>/dev/null | awk '{print $2}' | sort -n | uniq | tr '\n' ' ')"
    # atpg/ignore_measures: every glob must have matched a scan flop
    local imbad=0
    grep -h "^IGNORE_MEASURES:" "$W/modus.out" | sed -E 's/^IGNORE_MEASURES: none/measures ignored: none/; s/^IGNORE_MEASURES: ([0-9]+) /measures ignored: \1 scan flop(s) matching /' | tee -a "$SUM"
    grep -q "^IGNORE_MEASURES:" "$W/modus.out" || { say "$P: atpg/ignore_measures was not applied"; imbad=1; }
    grep -q "^IGNORE_MEASURES: 0 " "$W/modus.out" && { say "$P: a line of atpg/ignore_measures matches no scan flop"; imbad=1; }
    f="$L/log_create_logic_tests_FULLSCAN_$EXP"
    # the part must generate tests and reach its coverage floor (ATPG_MIN_COV_<PART>, static
    # test coverage in %: full 95, adc 99 by default), so that an empty run cannot pass
    local cov ntests covmin covok=0
    covmin=$(eval echo "\${ATPG_MIN_COV_$(echo $P | tr a-z A-Z):-}"); [ -n "$covmin" ] || covmin=$([ "$P" = full ] && echo 95 || echo 99)
    cov=$(grep -h -A3 "Testmode Statistics: FULLSCAN" "$f" 2>/dev/null | awk '/^ *Total Static/ {print $(NF-1)}' | tail -1)
    ntests=$(grep -h -A6 "Final Pattern Statistics" "$f" 2>/dev/null | awk '/^ *(Scan|Logic) / {n += $NF} END {print n+0}')
    awk -v c="${cov:-0}" -v m="$covmin" -v n="${ntests:-0}" 'BEGIN {exit !(c >= m && n > 0)}' && covok=1
    if [ -f "$f" ]; then
        grep -h -A3 "Testmode Statistics: FULLSCAN" "$f" | tail -2 | tee -a "$SUM"
        grep -h -A3 "^ *Global Statistics" "$f" | tail -1 | sed 's/^Total Static/Global      /' | tee -a "$SUM"
        grep -h -A6 "Final Pattern Statistics" "$f" | grep -E "Scan|Logic|Total" | tee -a "$SUM"
    fi
    local V="$W/testresults/verilog" M x
    M=$(ls "$V"/VER.FULLSCAN.$EXP.mainsim.v 2>/dev/null) || { say "$P: no vectors (see $W/modus.out)"; return 1; }
    # the test sections in order (…ts1.verilog, …ts2.verilog, …)
    simulate "$W" "$NET" "$PSDF" "$M" "$W/patsim.log" \
        $(ls "$V"/VER.FULLSCAN.$EXP.data.*.verilog | sed -E 's/.*\.ts([0-9]+)\.verilog$/\1 &/' | sort -n | cut -d' ' -f2)
    local simok=$?
    grep -q "There are 4 controllable scan chains" "$L/log_verify_test_structures_FULLSCAN" \
      && grep -q "There are 4 observable scan chains" "$L/log_verify_test_structures_FULLSCAN" \
      && [ $simok -eq 0 ] && [ $imbad -eq 0 ] && ! grep -q "^RUN_ERROR" "$W/modus.out" \
      && { [ $covok -eq 1 ] || { say "$P: static test coverage ${cov:-none} % with ${ntests:-0} test(s), floor $covmin %"; false; }; } \
      && { say "$P: PASS"; return 0; }
    say "$P: FAIL"; return 1
}

# simulate <work dir> <netlist> <sdf> <Modus testbench> <log> <test files, in order>:
# the vectors in Xcelium with the SDF; 0 only if every test passes with no miscompare
# (each entry of MTM in turn; <log> becomes <log>_<maximum|minimum|typical>.log)
simulate () {
    local W=$1 NET=$2 PSDF=$3 M=$4 LOG0=$5 TB TF="" n=1 x m LOG src=0; shift 5
    # (Modus names the testbench after the work directory: <dir>_FULLSCAN_<experiment>)
    TB=$(sed -n 's/^ *module \([A-Za-z0-9_]*\) *;.*/\1/p' "$M" | head -1)
    for x in "$@"; do TF="$TF +TESTFILE$n=$x"; n=$((n+1)); done
    for m in $MTM; do
    LOG="${LOG0%.log}_$(echo $m | tr A-Z a-z).log"
    cat > "$W/sdf_ann_$(basename "$LOG" .log).v" <<EOF
module sdf_ann;
  initial \$sdf_annotate("$PSDF", $TB.${TOP}_inst, , "$W/sdf_annotate_$(basename "$LOG" .log).log", "$m");
endmodule
EOF
    ( cd "$W" && xrun -64bit +access+r +xmstatus +HEARTBEAT +FAILSET -timescale 1ns/1ps -nonotifier $TF \
        -l "$LOG" "$SC/primitives.v" "$SC/sky130_fd_sc_hd.v" "$SD/../sim/dffram_pg_models.v" \
        $(adc_models "$NET") "$NET" "$M" "$W/sdf_ann_$(basename "$LOG" .log).v" \
        -top $TB -top sdf_ann < /dev/null > /dev/null 2>&1 )
    say "pattern simulation (SDF $m):"
    grep -E "Total Number of (Tests|Cycles|Compares)|Total (Passed|Failed) Tests|Total Miscompares|Annotated = " "$LOG" | tee -a "$SUM"
    say "SDF instances not found: $(grep -c SDFINF "$LOG")"
    grep -q "Total Miscompares: *0 *$" "$LOG" && grep -q "Total Failed Tests: *0 *$" "$LOG" \
      && [ "$(grep -c SDFINF "$LOG")" -eq 0 ] || src=1
    done
    return $src
}

# modus <work dir> <name>: run <work dir>/<name>_body.tcl in Modus, stopping on an error
modus () {
    local W=$1 N=$2
    # a failing command leaves Modus at its prompt: catch it and exit
    printf 'if {[catch {source %s/%s_body.tcl} e]} { puts "RUN_ERROR: $e"; exit 1 }\nexit 0\n' "$W" "$N" > "$W/$N.tcl"
    ( cd "$W" && timeout 4h "$MODUS" -file "$W/$N.tcl" < /dev/null > "$W/$N.out" 2>&1 )
    # (Modus echoes the script, so only a line that starts with RUN_ERROR is one)
    if grep -q "^RUN_ERROR" "$W/$N.out"; then
        say "Modus stopped on an error ($W/$N.out):"
        grep -h -E "^ +[0-9]+ ERROR \(|^RUN_ERROR" "$W/$N.out" | head -4 | tee -a "$SUM"
        return 1
    fi
}

# ---- the ADC part's second pass: faults the single-capture run gave up on (aborted:
# the divider's falling-edge flops take their inputs from rising-edge flops in the same
# capture pulse), again with up to SEQDEPTH capture clocks per test and more time per
# fault, then with sequential ATPG for any still open (on the 20261206f netlist two
# divider faults, nand B pins stuck-at-1, needed it: create_logic_tests' multi-capture
# tests, up to 8 clocks with high effort, left them aborted); each must end tested or
# proven redundant, and the new tests are simulated
run_adcseq () {
    local NET=$1 PSDF=$2 W="$OUT/adc" EXP=${TOP}_atpg L="$OUT/adc/testresults/logs" f ids
    say "== adc, second pass: aborted faults with up to ${SEQDEPTH:-4} capture clocks, then sequential ATPG"
    cat > "$W/aborted_body.tcl" <<EOF
set_db workdir $W
report_faults -testmode FULLSCAN -experiment $EXP -faultstatus untested -hierstart $ADC -reportdetails yes
EOF
    modus "$W" aborted || return 1
    f=$(ls -t "$L"/log_report_faults_FULLSCAN_${EXP}_* 2>/dev/null | head -1)
    ids=$(awk '$2 ~ /^A/ && $1 ~ /^[0-9]+$/ {print $1}' "$f" | sort -un)
    if [ -z "$ids" ]; then say "adc, second pass: no aborted fault"; return 0; fi
    echo "$ids" > "$W/aborted.list"
    say "adc, second pass: $(echo $ids | wc -w) aborted fault(s): $(echo $ids)"
    cat > "$W/seq_body.tcl" <<EOF
set_db workdir $W
set_option stdout summary
create_logic_tests -experiment $EXP -append yes -testmode FULLSCAN -hierblock $ADC -tgfaultlist $W/aborted.list {*}[expr {[file size $W/ignoremeasures] ? [list -ignoremeasures $W/ignoremeasures] : {}}] -sequentialdepth ${SEQDEPTH:-4} -maxfaultcputime 30 -resolveuntestables all
# (with nothing left to target it may stop with an error: the fault report below decides)
if {[catch {create_sequential_tests -experiment $EXP -append yes -testmode FULLSCAN -hierblock $ADC -tgfaultlist $W/aborted.list {*}[expr {[file size $W/ignoremeasures] ? [list -ignoremeasures $W/ignoremeasures] : {}}] -sequentialdepth ${SEQATPG_DEPTH:-16}} e]} { puts "SEQATPG_NOTE: \$e" }
report_faults -testmode FULLSCAN -experiment $EXP -faults $(echo $ids | tr ' ' ',') -reportdetails yes
write_vectors -inexperiment $EXP -testmode FULLSCAN -language verilog -scanformat serial -useppis yes \\
    -testtimeunits ns -testperiod 100 -testpulsewidth 45 -teststrobeoffset 92 \\
    -scantimeunits ns -scanperiod 100 -limittimeplates no -outputfilename adcseq
EOF
    modus "$W" seq || return 1
    f=$(ls -t "$L"/log_report_faults_FULLSCAN_${EXP}_* | head -1)
    # status letters: T tested, R redundant; anything else is still open
    local open; open=$(awk -v ids=" $(echo $ids) " '$1 ~ /^[0-9]+$/ && index(ids, " "$1" ") && $2 !~ /^(T|R)/' "$f" | sort -u)
    awk -v ids=" $(echo $ids) " '$1 ~ /^[0-9]+$/ && index(ids, " "$1" ") {print "  fault "$1": "$2" "$3" "$NF}' "$f" | sort -u | tee -a "$SUM"
    local V="$W/testresults/verilog"
    simulate "$W" "$NET" "$PSDF" "$V/adcseq.mainsim.v" "$W/patsim_seq.log" \
        $(ls "$V"/adcseq.[0-9]*.verilog | sed -E 's/.*\.([0-9]+)\.verilog$/\1 &/' | sort -n | cut -d' ' -f2) || { say "adc, second pass: FAIL (simulation)"; return 1; }
    [ -z "$open" ] && { say "adc, second pass: PASS, every aborted fault now tested or proven redundant"; return 0; }
    say "adc, second pass: FAIL, still open:"; echo "$open" | tee -a "$SUM"; return 1
}

rc=0
for P in $PARTS; do
    case $P in
    full)
        strip_pg "$NET_DIR/$TOP.sim.v" "$OUT/$TOP.flat.v"
        python3 "$SD/../sim/sdf_flat_names.py" "$SDF" "$OUT/$TOP.flat.sdf" > "$OUT/sdf_names.log" 2>&1
        run_part full "$OUT/$TOP.flat.v" "$OUT/$TOP.flat.sdf" "" "" "-scanformat parallel" yes || rc=1 ;;
    adc)
        [ -n "${HIER_NET:-}" ] && { [ -s "$HIER_NET" ] || { say "adc: no $HIER_NET"; rc=1; continue; }; cp "$HIER_NET" "$OUT/$TOP.hier.v"; }
        if [ ! -s "$OUT/$TOP.hier.v" ]; then
            ( cd "$OUT" && innovus -stylus -no_gui -batch -execute \
                "read_db {$DB}; write_netlist {$OUT/$TOP.routed.v}; exit" -log "$OUT/hier_netlist" < /dev/null > /dev/null 2>&1 )
            [ -s "$OUT/$TOP.routed.v" ] || { say "adc: no hierarchical netlist (see $OUT/hier_netlist.log)"; rc=1; continue; }
            strip_pg "$OUT/$TOP.routed.v" "$OUT/$TOP.hier.v"
        fi
        # the adc part is the sar_adc instance as a hierarchical block: synthesis must have
        # kept that level (.../sensor_wrapper_u_adc/...); one build of 8 Dec flattened it
        # (.../sensor_wrapper_u_adc_...), and then there is no block to test on its own
        if ! grep -q -E "^module sar_adc" "$OUT/$TOP.hier.v"; then
            say "adc: no sar_adc hierarchy in the netlist (synthesis flattened u_adc): the adc part needs it kept (ungroup_ok false on the sar_adc instance)"; rc=1; continue
        fi
        # the comparators' decisions, mocked: one pseudo-input per ADC instance, so that
        # ATPG picks each instance's decisions. sar_macro* (latch inside): a cut point on
        # the net of the macro's latch_out pin. sar_afe: on its outside latch's outputs
        # (instance 0 comp/comp_n; instance i g_adc[i].comp/comp_n). Escaped names are
        # written with their backslash and without the trailing space, as Modus has them.
        CUT="$(python3 - "$OUT/$TOP.hier.v" "$ADC" "$OUT/$TOP.hier_adc.v" 2>&1 <<'PY'
import re, sys
net, adc, edited = sys.argv[1], sys.argv[2], sys.argv[3]
t = open(net, errors="replace").read()
inst = list(re.finditer(r"^\s*((?:sar_afe|sar_macro)\w*)\s+(\\\S+|[A-Za-z_][\w\[\].]*)\s*\((.*?)\);", t, re.M | re.S))
if not inst:
    sys.exit("no ADC macro (sar_macro*, sar_afe*) in the netlist")
def idx(name):
    m = re.search(r"g_adc\[(\d+)\]", name)
    return int(m.group(1)) if m else 0
out = ["# the comparators' decisions, mocked: one pseudo-input per instance"]
edits = []      # (start, end, new text) in t; new cells per module end
added = {}      # offset of the module's endmodule -> lines to add there
for m in sorted(inst, key=lambda m: idx(m.group(2))):
    cell, name, body = m.groups()
    i = idx(name)
    suf = "" if i == 0 else "_%d" % i
    if cell.startswith("sar_macro"):
        lo = re.search(r"\.latch_out\s*\(\s*(\\\S+|[A-Za-z_][\w\[\]]*)\s*\)", body)
        if not lo:
            sys.exit("%s %s: latch_out not connected" % (cell, name))
        cn = lo.group(1)
        # the macro now drives a new net; an added buffer drives the cut net from it
        # (the buffer's output is the force point Modus needs)
        s = m.start(3) + lo.start(1)
        edits.append((s, s + len(cn), "atpg_latch_out_%d" % i))
        # (the new net declared before its first use, the instance)
        edits.append((m.start(), m.start(), "   wire atpg_latch_out_%d;\n" % i))
        em = t.find("endmodule", m.end())
        if em < 0:
            sys.exit("%s %s: no endmodule after it" % (cell, name))
        added.setdefault(em, []).append(
            "   sky130_fd_sc_hd__buf_1 atpg_comp_mock_%d (.A(atpg_latch_out_%d), .X(%s%s));\n"
            % (i, i, cn, " " if cn.startswith("\\") else ""))
        out.append('CUTPOINTS "%s.%s" = +comp_mock%s;' % (adc, cn, suf))
    else:
        if not re.search(r"sar_comp_latch\w* (?:\\g_adc\[%d\]\.)?u_latch" % i if i else r"sar_comp_latch\w* u_latch", t):
            sys.exit("no comparator latch (sar_comp_latch u_latch) for instance %d" % i)
        base = "comp" if i == 0 else "\\g_adc[%d].comp" % i
        out.append('CUTPOINTS "%s.%s" = +comp_mock%s, "%s.%s_n" = -comp_mock%s;' % (adc, base, suf, adc, base, suf))
for pos in sorted(added):
    edits.append((pos, pos, "".join(added[pos])))
for s, e, new in sorted(edits, reverse=True):
    t = t[:s] + new + t[e:]
open(edited, "w").write(t)
print("\n".join(out))
PY
)" || { say "adc: $CUT"; rc=1; continue; }
        say "adc: $(printf '%s\n' "$CUT" | grep -c '^CUTPOINTS') comparator(s) mocked; $(grep -c '^ *sky130_fd_sc_hd__buf_1 atpg_comp_mock_' "$OUT/$TOP.hier_adc.v") buffer(s) added as force points ($TOP.hier_adc.v)"
        run_part adc "$OUT/$TOP.hier_adc.v" "$SDF" "$CUT" \
            "-hierblock $ADC" "-scanformat serial -useppis yes" no || rc=1
        run_adcseq "$OUT/$TOP.hier_adc.v" "$SDF" || rc=1 ;;
    *) say "unknown part $P"; rc=1 ;;
    esac
done
[ $rc -eq 0 ] && say "ATPG: PASS" || say "ATPG: FAIL"
exit $rc
