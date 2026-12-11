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
#         that never q = qn), hierarchical netlist; simulated with parallel scan
#         load for every test and serially (every bit shifted in at gpio_in[24] and
#         out at gpio_out[0]) for a sample of them (ATPG_SERIAL, below). Modus applies
#         a pseudo-input in the vectors by forcing the output pin of the cell that
#         drives the cut net; a net driven only by a black box (the macro's
#         latch_out) has none (write_vectors: TVE-999 "No force point defined"), so
#         in this part's copy of the netlist (<top>.hier_adc.v) each sar_macro*'s
#         latch_out drives the cut net through an added sky130 buffer,
#         atpg_comp_mock_<i>, whose output is the force point. A check of the
#         ADC's logic at gate level only: no tester can drive the pseudo-input, so
#         these patterns are not for production and are not committed. A chip with
#         more than one sensing peripheral has one such block per peripheral (each a
#         sar_adc instance; atpg_cutpoints.py finds them and their paths): the adc
#         part is run for each, the first as "adc", the others as "adc_b<k>", every
#         comparator of the chip mocked in each run; the stand-ins must be as many as
#         the converters configured (adc_macros.py count). A second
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
#   ATPG_SERIAL=  how an ADC block's tests are simulated (the whole-chip part is always
#              parallel scan load, its shifting being run_scan_check.sh's):
#                sample (default)  EVERY test with parallel scan load (the flops loaded and
#                           unloaded directly: a test costs its capture cycles, not a shift
#                           of the longest chain), and the first ATPG_SERIAL_TESTS tests
#                           (default 3: the scan-chain test, which shifts both transitions
#                           through every flop of every chain, and the first two logic
#                           tests, which add the load-capture-unload hand-overs) serially,
#                           every bit through the scan pins; both sets with the SDF at
#                           every corner of SDF_MTM. The parallel set must hold as many
#                           tests as Modus generated, the serial one ATPG_SERIAL_TESTS
#                all        every test serially and nothing else (as until 8 Dec: about
#                           14 min a corner for one block's 54 tests, against under a
#                           minute)
#   ATPG_SIM_JOBS=  pattern simulations started side by side (default: one per corner of
#              SDF_MTM, i.e. 2; 1 = one after the other). With CHAIN_LOCKS set (a
#              directory of lock files) each simulation runs under a simulator lock: the
#              lane's one lock (CHAIN_LOCK_XCELIUM, else xcelium), so that two corners then
#              follow each other, or the first it gets of those ATPG_XCELIUM_LOCKS names
#              (e.g. "xcelium2 xcelium3": two corners side by side)
#   ATPG_NUMPROC=  Modus' own parallel processing for test generation (create_logic_tests
#              -numprocesses, 2 to 63; default: none. Test generation is a minute on this
#              chip; the option is here for a larger one)
#   SEQDEPTH=  capture clocks the ADC part's second pass may add per test (default 4)
#   ATPG_TIMEOUT_H= hours a Modus run may take before it is stopped (default 4; the
#              full part grows with the scan flops: allow more for a chip with the
#              flip-flop memories)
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
# A memory built from flip-flops is off the scan chains. Its storage flops, their clock
# gates and its read multiplexer are set apart from the fault model, counted and checked
# (atpg_ffmem.py, which explains it): the fault rule it writes goes to build_faultmodel,
# the tool builds its model from a copy of the netlist in which the storage flops are
# black boxes (the tests are simulated on the netlist as it is), and this script then
# requires the tool to have taken out exactly one instance per line of the rule and
# exactly the faults the rule predicts (2 a connected pin, within 1 %). The write paths
# into the array, the address register with its decode and the pins that take the read
# data stay in the fault model; their coverage is printed apart (FFMEM_KEPT lines). The
# floor stays on the tool's own test-mode figure, as for a chip with memory blocks (the
# tool holds the write paths' faults inactive, as it does a block's write-side logic); the
# figure with the write paths counted in is printed as a second line with no floor
# (FFMEM_COVERAGE). Because the tool worked on a copy, the first tests (2) are also
# simulated serially on the netlist as it is, at every corner.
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
# (with CHAIN_LOCKS, a directory of lock files, each Innovus run takes innovus.lock, or the
# one CHAIN_LOCK_INNOVUS names, and each simulation an Xcelium lock: with_slot, below. Every
# tool run, Modus' too, has the time limit ATPG_TIMEOUT_H to itself, counted from when it
# has its lock: waiting for a licence slot is not held against it)
ilock () { [ -n "${CHAIN_LOCKS:-}" ] && echo "flock $CHAIN_LOCKS/${CHAIN_LOCK_INNOVUS:-innovus}.lock"; }
if [ -z "${NET_DIR:-}" ]; then
    NET_DIR="$OUT/net"
    $(ilock) timeout "${ATPG_TIMEOUT_H:-4}h" innovus -stylus -no_gui -batch -execute "set DB $DB; set OUT $NET_DIR" \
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
    # a part whose vectors are asked for serially (an ADC block): unless ATPG_SERIAL=all, every
    # test is written with parallel scan load and the first NSER tests serially as well
    local WVS="" NSER=0
    case "$WV" in *"-scanformat serial"*)
        if [ "${ATPG_SERIAL:-sample}" != all ]; then
            NSER=${ATPG_SERIAL_TESTS:-3}
            WVS="write_vectors -inexperiment $EXP -testmode FULLSCAN -language verilog $WV -testrange 1:$NSER -outputfilename serial_sample -testtimeunits ns -testperiod 100 -testpulsewidth 45 -teststrobeoffset 92 -scantimeunits ns -scanperiod 100 -limittimeplates no"
            WV="${WV/-scanformat serial/-scanformat parallel}"
        fi ;;
    esac
    { cat "$PA_GENUS" "$SD/atpg/pinassign_extra"; printf '%s\n' "$PADD"; } > "$W/$TOP.FULLSCAN.pinassign"
    # the flip-flop memories (atpg_ffmem.py): the fault rule, and the tool's copy of the netlist
    local MNET="$NET" FFBAD=0 FF1="" FFRULE="" FFREP=""
    # (the build's records: where the chain says, OF_BUILD_OUTPUTS, else the flow directory's outputs)
    python3 "$SD/atpg_ffmem.py" rules "$NET" "$W/ffmem.rules" "$W/ffmem.groups" --bbox-out "$W/$TOP.ffmem_bbox.v" \
        $([ -z "${OF_BUILD_OUTPUTS:-}" ] && [ -n "$O" ] && echo "--records $O") > "$W/ffmem.txt" 2>&1 || FFBAD=1
    if [ -s "$W/ffmem.rules" ]; then
        MNET="$W/$TOP.ffmem_bbox.v"
        FF1="build_faultmodel -includedynamic no
exec cp -L $W/testresults/logs/log_build_faultmodel $W/faultmodel_without_rule.log"
        FFRULE="-faultrulefile $W/ffmem.rules -overwrite yes"
        # (the listing of every fault, for the kept groups' coverage: not for a part that tests one
        # block: its experiment is a fault subset, which the tool does not list whole, TFM-086, and
        # the kept groups are not of the block)
        case "$CLT" in *-hierblock*) ;; *) FFREP="report_faults -testmode FULLSCAN -experiment $EXP -faultstatus all -faultlocation cellpin" ;; esac
        # the tool works on a copy: besides every test with parallel scan load, the first tests are
        # simulated serially on the netlist as it is (ATPG_FFMEM_SERIAL_TESTS, default 2: the scan
        # chain test and one logic test), the proof that the copy and the netlist agree
        if [ "$NSER" -eq 0 ]; then
            NSER=${ATPG_FFMEM_SERIAL_TESTS:-2}
            WVS="write_vectors -inexperiment $EXP -testmode FULLSCAN -language verilog ${WV/-scanformat parallel/-scanformat serial} -testrange 1:$NSER -outputfilename serial_sample -testtimeunits ns -testperiod 100 -testpulsewidth 45 -teststrobeoffset 92 -scantimeunits ns -scanperiod 100 -limittimeplates no"
        fi
    fi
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
build_model -cell $TOP -techlib $LIB -designsource $MNET -allowmissingmodules yes -messagecounteach 100
build_testmode -testmode FULLSCAN -assignfile $W/$TOP.FULLSCAN.pinassign -modedef FULLSCAN -seqdef $OUT/scan_entry.seq
report_test_structures -testmode FULLSCAN -reportscanchain all
set IM_LIST {$SD/atpg/ignore_measures}; set IM_REPORT {$W/testresults/logs/log_report_test_structures_FULLSCAN}; set IM_OUT {$W/ignoremeasures}
source $W/ignore.tcl
verify_test_structures -testmode FULLSCAN -messagecount TSV-016=10,TSV-024=10,TSV-315=10,TSV-027=10
$FF1
build_faultmodel -includedynamic no $FFRULE
create_logic_tests -experiment $EXP -testmode FULLSCAN {*}[expr {[file size $W/ignoremeasures] ? [list -ignoremeasures $W/ignoremeasures] : {}}] $CLT ${ATPG_NUMPROC:+-numprocesses $ATPG_NUMPROC}
write_vectors -inexperiment $EXP -testmode FULLSCAN -language verilog $WV \\
    -testtimeunits ns -testperiod 100 -testpulsewidth 45 -teststrobeoffset 92 \\
    -scantimeunits ns -scanperiod 100 -limittimeplates no
$WVS
$FFREP
$CMT
EOF
    # a failing command leaves Modus at its prompt: catch it and exit
    printf 'if {[catch {source %s/body.tcl} e]} { puts "RUN_ERROR: $e"; exit 1 }\nexit 0\n' "$W" > "$W/run.tcl"
    ( cd "$W" && timeout "${ATPG_TIMEOUT_H:-4}h" "$MODUS" -file "$W/run.tcl" < /dev/null > "$W/modus.out" 2>&1 )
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
    local cov ntests covmin covok=0 x
    covmin=$(eval echo "\${ATPG_MIN_COV_$(echo $P | tr a-z A-Z):-}"); [ -n "$covmin" ] || covmin=$([ "$P" = full ] && echo 95 || echo 99)
    cov=$(grep -h -A3 "Testmode Statistics: FULLSCAN" "$f" 2>/dev/null | awk '/^ *Total Static/ {print $(NF-1)}' | tail -1)
    ntests=$(grep -h -A6 "Final Pattern Statistics" "$f" 2>/dev/null | awk '/^ *(Scan|Logic) / {n += $NF} END {print n+0}')
    awk -v c="${cov:-0}" -v m="$covmin" -v n="${ntests:-0}" 'BEGIN {exit !(c >= m && n > 0)}' && covok=1
    if [ -f "$f" ]; then
        grep -h -A3 "Testmode Statistics: FULLSCAN" "$f" | tail -2 | tee -a "$SUM"
        grep -h -A3 "^ *Global Statistics" "$f" | tail -1 | sed 's/^Total Static/Global      /' | tee -a "$SUM"
        grep -h -A6 "Final Pattern Statistics" "$f" | grep -E "Scan|Logic|Total" | tee -a "$SUM"
    fi
    # the flip-flop memories: what was set apart, by the helper's count and by the tool's
    if [ -s "$W/ffmem.rules" ] || [ $FFBAD -ne 0 ]; then
        grep -h -E "^  .*(records give|SET APART|black boxes)|^FFMEM|^FAIL" "$W/ffmem.txt" | tee -a "$SUM"
        [ $FFBAD -eq 0 ] || say "$P: the flip-flop memories of the netlist are not what the rule may set apart (above; $W/ffmem.txt)"
    fi
    if [ -s "$W/ffmem.rules" ]; then
        local nr nt n1 n2 pred tf tt
        nr=$(grep -c "" "$W/ffmem.rules")
        nt=$(grep -h "TFM-119" "$L/log_build_faultmodel" 2>/dev/null | sed -E 's/.*within block //; s/, specified in a Nofault.*//' | sort -u | grep -c "")
        n1=$(grep -h -A3 "Maximum Global Test Coverage" "$W/faultmodel_without_rule.log" 2>/dev/null | awk '/Total Static/ {print $4}' | tail -1)
        n2=$(grep -h -A3 "Maximum Global Test Coverage" "$L/log_build_faultmodel" 2>/dev/null | awk '/Total Static/ {print $4}' | tail -1)
        pred=$(sed -n 's/.*predicted: about \([0-9]*\) faults.*/\1/p' "$W/ffmem.txt" | tail -1)
        say "$P: flip-flop memories: the tool took $nt instance(s) out for $nr line(s) of the rule; static faults ${n1:-?} without the rule, ${n2:-?} with it: $(( ${n1:-0} - ${n2:-0} )) set apart, ${pred:-?} predicted"
        [ "$nt" = "$nr" ] || { say "$P: FAIL, the tool did not take out exactly the rule's instances"; FFBAD=1; }
        awk -v a="$(( ${n1:-0} - ${n2:-0} ))" -v b="${pred:-0}" 'BEGIN {exit !(b > 0 && a >= 0.99 * b && a <= 1.01 * b)}' \
            || { say "$P: FAIL, the faults set apart are not the predicted number within 1 %"; FFBAD=1; }
        if [ -n "$FFREP" ]; then
            # what was kept, reported apart
            tf=$(grep -h -A3 "Testmode Statistics: FULLSCAN" "$f" 2>/dev/null | awk '/^ *Total Static/ {print $3}' | tail -1)
            tt=$(grep -h -A3 "Testmode Statistics: FULLSCAN" "$f" 2>/dev/null | awk '/^ *Total Static/ {print $4}' | tail -1)
            python3 "$SD/atpg_ffmem.py" report "$W/ffmem.groups" "$L/log_report_faults_FULLSCAN_$EXP" "${tf:-0}" "${tt:-0}" 2>&1 | tee "$W/ffmem_report.txt" | tee -a "$SUM"
            # (the floor stays on the tool's own test-mode figure, as for a chip with memory blocks; the
            # figure with the write paths counted in is the report's last line and has no floor)
            grep -q "^FFMEM_COVERAGE: " "$W/ffmem_report.txt" && grep -q "^FFMEM_KEPT: write paths: *[1-9]" "$W/ffmem_report.txt" \
                || { say "$P: FAIL, the kept faults could not be reported (see $W/ffmem_report.txt)"; FFBAD=1; }
        else
            say "$P: (one block's faults: the memory's kept groups are reported by the whole-chip part)"
        fi
    fi
    local V="$W/testresults/verilog" M how="serial scan"
    M=$(ls "$V"/VER.FULLSCAN.$EXP.mainsim.v 2>/dev/null) || { say "$P: no vectors (see $W/modus.out)"; return 1; }
    case "$WV" in *"-scanformat parallel"*) how="parallel scan load" ;; esac
    # the test sections in order (…ts1.verilog, …ts2.verilog, …); every test Modus generated must be simulated
    say "$P: every test ($ntests), $how"
    SIM_EXPECT_TESTS=$ntests simulate "$W" "$NET" "$PSDF" "$M" "$W/patsim.log" \
        $(ls "$V"/VER.FULLSCAN.$EXP.data.*.verilog | sed -E 's/.*\.ts([0-9]+)\.verilog$/\1 &/' | sort -n | cut -d' ' -f2)
    local simok=$?
    if [ "$NSER" -gt 0 ]; then
        # the serial sample: the first NSER tests, every bit through the scan pins
        say "$P: the first $NSER test(s), serial scan"
        if [ -s "$V/serial_sample.mainsim.v" ]; then
            SIM_EXPECT_TESTS=$NSER simulate "$W" "$NET" "$PSDF" "$V/serial_sample.mainsim.v" "$W/patsim_serial.log" \
                $(ls "$V"/serial_sample.[0-9]*.verilog | sed -E 's/.*\.([0-9]+)\.verilog$/\1 &/' | sort -n | cut -d' ' -f2) || simok=1
        else
            say "$P: no serial sample was written (see $W/modus.out)"; simok=1
        fi
    fi
    grep -q "There are 4 controllable scan chains" "$L/log_verify_test_structures_FULLSCAN" \
      && grep -q "There are 4 observable scan chains" "$L/log_verify_test_structures_FULLSCAN" \
      && [ $simok -eq 0 ] && [ $imbad -eq 0 ] && [ $FFBAD -eq 0 ] && ! grep -q "^RUN_ERROR" "$W/modus.out" \
      && { [ $covok -eq 1 ] || { say "$P: static test coverage ${cov:-none} % with ${ntests:-0} test(s), floor $covmin %"; false; }; } \
      && { say "$P: PASS"; return 0; }
    say "$P: FAIL"; return 1
}

# simulate <work dir> <netlist> <sdf> <Modus testbench> <log> <test files, in order>:
# the vectors in Xcelium with the SDF; 0 only if every test passes with no miscompare
# (each entry of MTM; <log> becomes <log>_<maximum|minimum|typical>.log). The corners run
# side by side, ATPG_SIM_JOBS at a time (default: all of them), each in a directory of its
# own (<work dir>/xr_<log name>: two compilations cannot share one). With SIM_EXPECT_TESTS
# set, each must have simulated exactly that many tests.
# with_slot <marker> <command...>: the command under a simulator lock, if CHAIN_LOCKS names a
# directory of them. The locks are those ATPG_XCELIUM_LOCKS names; by default the ONE lock
# the lane has for the simulator (CHAIN_LOCK_XCELIUM, else xcelium), as every other step
# of the chain takes it: the slots are shared out among the users of the machine, and a
# step must not help itself to another's. With several named it queues on every one at
# once and runs under the first it gets: the waiter that gets a lock first makes the
# directory <marker> and runs the command; a waiter that gets its lock later finds the
# marker and lets the lock go at once. (8 Dec, a loaded machine: waiting
# for ONE named lock stood 20 min while another came free, and trying them in turn every
# few seconds never won against the waiters queued on each.)
with_slot () {
    local m=$1 l pids="" p rc; shift
    if [ -z "${CHAIN_LOCKS:-}" ]; then "$@"; return; fi
    for l in ${ATPG_XCELIUM_LOCKS:-${CHAIN_LOCK_XCELIUM:-xcelium}}; do
        flock "$CHAIN_LOCKS/$l.lock" bash -c 'm=$1; shift; if mkdir "$m" 2> /dev/null; then "$@"; echo $? > "$m/rc"; fi' _ "$m" "$@" &
        pids="$pids $!"
    done
    until [ -s "$m/rc" ]; do sleep 2; done
    rc=$(cat "$m/rc")
    for p in $pids; do kill $p 2> /dev/null; done       # (the waiters still queued: they hold nothing)
    wait $pids 2> /dev/null
    return $rc
}
simulate () {
    local W=$1 NET=$2 PSDF=$3 M=$4 LOG0=$5 TB TF="" n=1 x m LOG src=0 tag k=0 running=0 jobs; shift 5
    jobs=${ATPG_SIM_JOBS:-$(echo $MTM | wc -w)}
    if [ "${ATPG_NOSIM:-0}" = 1 ]; then say "MEASUREMENT (ATPG_NOSIM=1): nothing is simulated: this run cannot pass"; return 1; fi
    # (no corner, no simulation: that is not a pass)
    [ "$(echo $MTM | wc -w)" -gt 0 ] && [ "$jobs" -gt 0 ] || { say "no SDF corner to simulate (SDF_MTM is '$MTM', ATPG_SIM_JOBS '$jobs'): FAIL"; return 1; }
    if [ -n "${ATPG_SIM_NET:-}" ]; then
        [ -s "$ATPG_SIM_NET" ] || { say "ATPG_SIM_NET: no $ATPG_SIM_NET"; return 1; }
        say "CONTROL (ATPG_SIM_NET): the tests are simulated on $ATPG_SIM_NET, not on the netlist they were generated for"
        NET="$ATPG_SIM_NET"
    fi
    # (Modus names the testbench after the work directory: <dir>_FULLSCAN_<experiment>)
    TB=$(sed -n 's/^ *module \([A-Za-z0-9_]*\) *;.*/\1/p' "$M" | head -1)
    for x in "$@"; do TF="$TF +TESTFILE$n=$x"; n=$((n+1)); done
    for m in $MTM; do
        LOG="${LOG0%.log}_$(echo $m | tr A-Z a-z).log"; tag=$(basename "$LOG" .log)
        cat > "$W/sdf_ann_$tag.v" <<EOF
module sdf_ann;
  initial \$sdf_annotate("$PSDF", $TB.${TOP}_inst, , "$W/sdf_annotate_$tag.log", "$m");
endmodule
EOF
        mkdir -p "$W/xr_$tag"
        ( cd "$W/xr_$tag" && with_slot "$W/xr_$tag/slot_taken" timeout "${ATPG_TIMEOUT_H:-4}h" xrun -64bit +access+r +xmstatus +HEARTBEAT +FAILSET -timescale 1ns/1ps -nonotifier $TF \
            -l "$LOG" "$SC/primitives.v" "$SC/sky130_fd_sc_hd.v" "$SD/../sim/dffram_pg_models.v" \
            $(adc_models "$NET") "$NET" "$M" "$W/sdf_ann_$tag.v" \
            -top $TB -top sdf_ann < /dev/null > /dev/null 2>&1 ) &
        k=$((k+1)); running=$((running+1))
        if [ "$running" -ge "$jobs" ]; then wait; running=0; fi
    done
    wait
    for m in $MTM; do
        LOG="${LOG0%.log}_$(echo $m | tr A-Z a-z).log"
        say "pattern simulation (SDF $m):"
        grep -E "Total Number of (Tests|Cycles|Compares)|Total (Passed|Failed) Tests|Total Miscompares|Annotated = " "$LOG" | tee -a "$SUM"
        say "SDF instances not found: $(grep -c SDFINF "$LOG")"
        grep -q "Total Miscompares: *0 *$" "$LOG" && grep -q "Total Failed Tests: *0 *$" "$LOG" \
          && [ "$(grep -c SDFINF "$LOG")" -eq 0 ] || src=1
        if [ -n "${SIM_EXPECT_TESTS:-}" ]; then
            x=$(sed -n 's/.*Total Number of Tests: *\([0-9]*\).*/\1/p' "$LOG" | tail -1)
            [ "${x:-0}" = "$SIM_EXPECT_TESTS" ] || { say "tests simulated: ${x:-none}, expected $SIM_EXPECT_TESTS: FAIL"; src=1; }
        fi
    done
    return $src
}

# modus <work dir> <name>: run <work dir>/<name>_body.tcl in Modus, stopping on an error
modus () {
    local W=$1 N=$2
    # a failing command leaves Modus at its prompt: catch it and exit
    printf 'if {[catch {source %s/%s_body.tcl} e]} { puts "RUN_ERROR: $e"; exit 1 }\nexit 0\n' "$W" "$N" > "$W/$N.tcl"
    ( cd "$W" && timeout "${ATPG_TIMEOUT_H:-4}h" "$MODUS" -file "$W/$N.tcl" < /dev/null > "$W/$N.out" 2>&1 )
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
run_adcseq () {   # <part> <the block's instance path> <netlist> <sdf>
    local PN=$1 ADC=$2 NET=$3 PSDF=$4 W="$OUT/$1" EXP=${TOP}_atpg L="$OUT/$1/testresults/logs" f ids
    say "== $PN, second pass: aborted faults with up to ${SEQDEPTH:-4} capture clocks, then sequential ATPG"
    cat > "$W/aborted_body.tcl" <<EOF
set_db workdir $W
report_faults -testmode FULLSCAN -experiment $EXP -faultstatus untested -hierstart $ADC -reportdetails yes
EOF
    modus "$W" aborted || return 1
    f=$(ls -t "$L"/log_report_faults_FULLSCAN_${EXP}_* 2>/dev/null | head -1)
    ids=$(awk '$2 ~ /^A/ && $1 ~ /^[0-9]+$/ {print $1}' "$f" | sort -un)
    if [ -z "$ids" ]; then say "$PN, second pass: no aborted fault"; return 0; fi
    echo "$ids" > "$W/aborted.list"
    say "$PN, second pass: $(echo $ids | wc -w) aborted fault(s): $(echo $ids)"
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
    # status letters: T tested, R redundant; anything else is still open. A leading "c" marks a
    # collapsed fault: one the tool found logically equivalent to another, its representative,
    # whose status follows the "c" and is by definition the collapsed fault's own (Modus user
    # guide, faults, "Fault Attributes": "cT", "cR", "cP", "cu", ...). So cT and cR are closed;
    # cA, cP, cu stay open. (Build 17m: an o211ai's two OR inputs stuck-at-1, both aborted by
    # the single-capture run; the second pass tested one and reported the other as cT.)
    local open; open=$(awk -v ids=" $(echo $ids) " '$1 ~ /^[0-9]+$/ && index(ids, " "$1" ") && $2 !~ /^c?(T|R)/' "$f" | sort -u)
    awk -v ids=" $(echo $ids) " '$1 ~ /^[0-9]+$/ && index(ids, " "$1" ") {print "  fault "$1": "$2" "$3" "$NF}' "$f" | sort -u | tee -a "$SUM"
    local V="$W/testresults/verilog"
    simulate "$W" "$NET" "$PSDF" "$V/adcseq.mainsim.v" "$W/patsim_seq.log" \
        $(ls "$V"/adcseq.[0-9]*.verilog | sed -E 's/.*\.([0-9]+)\.verilog$/\1 &/' | sort -n | cut -d' ' -f2) || { say "$PN, second pass: FAIL (simulation)"; return 1; }
    [ -z "$open" ] && { say "$PN, second pass: PASS, every aborted fault now tested or proven redundant"; return 0; }
    say "$PN, second pass: FAIL, still open:"; echo "$open" | tee -a "$SUM"; return 1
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
            ( cd "$OUT" && $(ilock) timeout "${ATPG_TIMEOUT_H:-4}h" innovus -stylus -no_gui -batch -execute \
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
        # the comparators' decisions, mocked: one pseudo-input per converter, so that ATPG
        # picks each one's decisions; one block per sensing peripheral (atpg_cutpoints.py)
        CUT="$(python3 "$SD/atpg_cutpoints.py" "$OUT/$TOP.hier.v" "$OUT/$TOP.hier_adc.v" "$TOP" ${OF_ATPG_ADC:+"$OF_ATPG_ADC"} 2>&1)" \
            || { say "adc: $CUT"; rc=1; continue; }
        NCUT=$(printf '%s\n' "$CUT" | grep -c '^CUT '); NBLK=$(printf '%s\n' "$CUT" | grep -c '^BLOCK ')
        NWANT=$(python3 "$SD/adc_macros.py" count) || { say "adc: adc_macros.py failed"; rc=1; continue; }
        say "adc: $NCUT comparator(s) mocked in $NBLK block(s), $NWANT converter(s) configured (adc_macros.py count); $(grep -c '^ *sky130_fd_sc_hd__buf_1 atpg_comp_mock_' "$OUT/$TOP.hier_adc.v") buffer(s) added as force points ($TOP.hier_adc.v)"
        # a converter without its stand-in would leave its decision an X to ATPG: its logic untested, unseen
        if [ "$NCUT" != "$NWANT" ]; then say "adc: FAIL, $NCUT stand-in(s) for $NWANT converter(s)"; rc=1; continue; fi
        # every comparator of the chip is mocked in every block's run (the cut points of all blocks)
        ALLCUT="$(printf '%s\n' "$CUT" | sed -n 's/^CUT [0-9]* //p')"
        while read -r _ k bpath bmod bn; do
            PN=adc; [ "$k" -gt 0 ] && PN="adc_b$k"
            say "== $PN: block $k, $bpath ($bmod, $bn converter(s))"
            run_part $PN "$OUT/$TOP.hier_adc.v" "$SDF" "$ALLCUT" \
                "-hierblock $bpath" "-scanformat serial -useppis yes" no || rc=1
            run_adcseq $PN "$bpath" "$OUT/$TOP.hier_adc.v" "$SDF" || rc=1
        done <<< "$(printf '%s\n' "$CUT" | grep '^BLOCK ')" ;;
    *) say "unknown part $P"; rc=1 ;;
    esac
done
[ $rc -eq 0 ] && say "ATPG: PASS" || say "ATPG: FAIL"
exit $rc
