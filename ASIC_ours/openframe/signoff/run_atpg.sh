#!/usr/bin/env bash
# =====================================================================
# run_atpg.sh -- stuck-at ATPG (Cadence Modus, FULLSCAN) of the routed OpenFrame
# wrapper, with every pattern set checked in Xcelium on the same netlist with the
# signoff SDF (slow corner by default): no miscompare allowed.
#
#   full  the whole chip: patterns for every fault, flat netlist, parallel scan
#         format (flops loaded and unloaded directly; the shifting itself is
#         run_scan_check.sh's)
#   adc   the ADC alone (sarlogic, its clock divider, the comparator latch's glue):
#         patterns for the faults in that block only, with the comparator's
#         decision mocked (cut points on the latch outputs, one pseudo-input,
#         q true and qn complemented, so that ATPG picks the decision of each
#         pattern and never q = qn), serial scan format (every bit shifted in at
#         gpio_in[24] and out at gpio_out[0]), hierarchical netlist. A check of the
#         ADC's logic at gate level only: no tester can drive the pseudo-input, so
#         these patterns are not for production and are not committed
#
# Usage: ./run_atpg.sh <out_dir> [<routed_db_dir>]
#   <routed_db_dir> defaults to ../Cadence/scripts/openframe_project_wrapper_signoff
#   NET_DIR=   a write_sim_netlist.tcl output to use (e.g. run_scan_check.sh's
#              <out>/net, whose SDF is also used) instead of writing it again
#   PARTS=     "full adc" (default), or one of them
#   SDF_MTM=   MAXIMUM (default, slow), TYPICAL or MINIMUM
#   MODUS=     the Modus launcher (default ~/bin/modus if present, else modus)
#
# Inputs:
#   - ../Cadence/outputs/atpg/sky130_fd_sc_hd_atpg.v, the cell library for Modus
#     (run_flow.sh's inputs stage writes it: FUNCTIONAL models, UNIT_DELAY empty;
#     the default models reach the flops only through $setuphold's delayed nets,
#     which Modus sees as undriven)
#   - Genus' test data, written here from synthesis's saved session
#     (write_dft_atpg: the pin assignment) plus atpg/pinassign_extra
#   - atpg/scan_entry.seq, the scan-mode entry (mode initialisation)
#   - the routed netlist (flat for full, hierarchical for adc) with its supply
#     pins removed; the SDF names the same instances
# The DFFRAM blocks and the ADC macro (sar_afe) are black boxes to Modus; in the
# simulations they are dffram_pg_models.v (unpowered: X, as Modus has them) and
# sar_afe_model.v.
# Test timing (write_vectors): 100 ns cycle as scan STA (constraints_scan.sdc), the
# capture clock high 45 ns; Modus' default 8 ns pulse is too short at the slow
# corner for the accelerator's falling-edge flops.
#
# Output: <out_dir>/atpg_summary.txt; <out_dir>/<part>/ (Modus work directory:
# testresults/logs, testresults/verilog; modus.out, patsim.log). Exit 0 only if
# every part traces all four chains and its simulation has no miscompare.
# =====================================================================
set -uo pipefail
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 1 ] || { sed -n '2,45p' "$0"; exit 2; }
OUT="$1"; DB="${2:-$SD/../Cadence/scripts/openframe_project_wrapper_signoff}"
TOP=openframe_project_wrapper
ADC=u_nanosoc_chip_u_system.u_ss_expansion_u_region_exp_u_ss_accelerator_sensor_wrapper_u_adc
S="$(cd "$SD/../Cadence/scripts" && pwd)"; O="$(cd "$SD/../Cadence/outputs" && pwd)"
LIB="$O/atpg/sky130_fd_sc_hd_atpg.v"
MTM="${SDF_MTM:-MAXIMUM}"; PARTS="${PARTS:-full adc}"
MODUS="${MODUS:-$([ -x "$HOME/bin/modus" ] && echo "$HOME/bin/modus" || echo modus)}"
rm -rf "$OUT"; mkdir -p "$OUT"; OUT="$(cd "$OUT" && pwd)"
DB="$(cd "$DB" && pwd)" || { echo "no database $DB"; exit 2; }
source "$S/setup_env.sh" > /dev/null || { echo "environment setup failed"; exit 2; }
[ -s "$LIB" ] || { echo "no $LIB (run_flow.sh's inputs stage writes it)"; exit 2; }
[ -f "$S/${TOP}_syn_session" ] || { echo "no synthesis session $S/${TOP}_syn_session"; exit 2; }
SC="${OPENFRAME_PDK:-/opt/pdk/sky130A}/libs.ref/sky130_fd_sc_hd/verilog"
SUM="$OUT/atpg_summary.txt"; : > "$SUM"
say () { echo "$*" | tee -a "$SUM"; }

# ---- shared inputs ------------------------------------------------------------
# Genus' pin assignment, from the synthesis session
mkdir -p "$OUT/genus"
cat > "$OUT/genus/handoff.tcl" <<EOF
read_db $S/${TOP}_syn_session
write_dft_atpg -library {$LIB} -directory $OUT/genus/modus
exit
EOF
( cd "$OUT/genus" && genus -batch -files handoff.tcl -log handoff < /dev/null > handoff.out 2>&1 )
PA_GENUS="$OUT/genus/modus/$TOP.FULLSCAN.pinassign"
[ -s "$PA_GENUS" ] || { echo "ATPG: Genus wrote no pin assignment (see $OUT/genus/handoff.log)"; exit 2; }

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
strip_pg () {  # <in> <out>: cell and macro supply connections removed
python3 - "$1" "$2" <<'EOF'
import re, sys
t = open(sys.argv[1]).read()
t = re.sub(r",?\s*\.(VPWR|VGND|VPB|VNB)\(\s*[^()]*?\s*\)", "", t)
t = re.sub(r"(?ms)^\s*sar_afe\s+\S+\s*\(.*?\);",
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
    cat > "$W/body.tcl" <<EOF
set_db workdir $W
set_option stdout summary
set_db stop_on_severity error
build_model -cell $TOP -techlib $LIB -designsource $NET -allowmissingmodules yes -messagecounteach 100
build_testmode -testmode FULLSCAN -assignfile $W/$TOP.FULLSCAN.pinassign -modedef FULLSCAN -seqdef $OUT/scan_entry.seq
report_test_structures -testmode FULLSCAN -reportscanchain all
verify_test_structures -testmode FULLSCAN -messagecount TSV-016=10,TSV-024=10,TSV-315=10,TSV-027=10
build_faultmodel -includedynamic no
create_logic_tests -experiment $EXP -testmode FULLSCAN $CLT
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
    f="$L/log_create_logic_tests_FULLSCAN_$EXP"
    if [ -f "$f" ]; then
        grep -h -A3 "Testmode Statistics: FULLSCAN" "$f" | tail -2 | tee -a "$SUM"
        grep -h -A3 "^ *Global Statistics" "$f" | tail -1 | sed 's/^Total Static/Global      /' | tee -a "$SUM"
        grep -h -A6 "Final Pattern Statistics" "$f" | grep -E "Scan|Logic|Total" | tee -a "$SUM"
    fi
    local V="$W/testresults/verilog" M TB TF="" n=1 x
    M=$(ls "$V"/VER.FULLSCAN.$EXP.mainsim.v 2>/dev/null) || { say "$P: no vectors (see $W/modus.out)"; return 1; }
    # (Modus names the testbench after the work directory: <dir>_FULLSCAN_<experiment>)
    TB=$(sed -n 's/^ *module \([A-Za-z0-9_]*\) *;.*/\1/p' "$M" | head -1)
    # the test sections in order (…ts1.verilog, …ts2.verilog, …)
    for x in $(ls "$V"/VER.FULLSCAN.$EXP.data.*.verilog | sed -E 's/.*\.ts([0-9]+)\.verilog$/\1 &/' | sort -n | cut -d' ' -f2); do
        TF="$TF +TESTFILE$n=$x"; n=$((n+1)); done
    cat > "$W/sdf_ann.v" <<EOF
module sdf_ann;
  initial \$sdf_annotate("$PSDF", $TB.${TOP}_inst, , "$W/sdf_annotate.log", "$MTM");
endmodule
EOF
    ( cd "$W" && xrun -64bit +access+r +xmstatus +HEARTBEAT +FAILSET -timescale 1ns/1ps -nonotifier $TF \
        -l "$W/patsim.log" "$SC/primitives.v" "$SC/sky130_fd_sc_hd.v" "$SD/../sim/dffram_pg_models.v" \
        "$ACCELERATOR_DIR/ADC/sim/sar_afe_model.v" "$NET" "$M" "$W/sdf_ann.v" \
        -top $TB -top sdf_ann < /dev/null > /dev/null 2>&1 )
    say "pattern simulation (SDF $MTM):"
    grep -E "Total Number of (Tests|Cycles|Compares)|Total (Passed|Failed) Tests|Total Miscompares|Annotated = " "$W/patsim.log" | tee -a "$SUM"
    say "SDF instances not found: $(grep -c SDFINF "$W/patsim.log")"
    grep -q "There are 4 controllable scan chains" "$L/log_verify_test_structures_FULLSCAN" \
      && grep -q "There are 4 observable scan chains" "$L/log_verify_test_structures_FULLSCAN" \
      && grep -q "Total Miscompares: *0 *$" "$W/patsim.log" && grep -q "Total Failed Tests: *0 *$" "$W/patsim.log" \
      && [ "$(grep -c SDFINF "$W/patsim.log")" -eq 0 ] && ! grep -q "^RUN_ERROR" "$W/modus.out" \
      && { say "$P: PASS"; return 0; }
    say "$P: FAIL"; return 1
}

rc=0
for P in $PARTS; do
    case $P in
    full)
        strip_pg "$NET_DIR/$TOP.sim.v" "$OUT/$TOP.flat.v"
        python3 "$SD/../sim/sdf_flat_names.py" "$SDF" "$OUT/$TOP.flat.sdf" > "$OUT/sdf_names.log" 2>&1
        run_part full "$OUT/$TOP.flat.v" "$OUT/$TOP.flat.sdf" "" "" "-scanformat parallel" yes || rc=1 ;;
    adc)
        if [ ! -s "$OUT/$TOP.hier.v" ]; then
            ( cd "$OUT" && innovus -stylus -no_gui -batch -execute \
                "read_db {$DB}; write_netlist {$OUT/$TOP.routed.v}; exit" -log "$OUT/hier_netlist" < /dev/null > /dev/null 2>&1 )
            [ -s "$OUT/$TOP.routed.v" ] || { say "adc: no hierarchical netlist (see $OUT/hier_netlist.log)"; rc=1; continue; }
            strip_pg "$OUT/$TOP.routed.v" "$OUT/$TOP.hier.v"
        fi
        grep -q "sar_comp_latch u_latch" "$OUT/$TOP.hier.v" || { say "adc: no comparator latch (sar_comp_latch u_latch) in the netlist"; rc=1; continue; }
        run_part adc "$OUT/$TOP.hier.v" "$SDF" \
            "# the comparator's decision, mocked: one pseudo-input on the latch outputs
CUTPOINTS \"$ADC.comp\" = +comp_mock, \"$ADC.comp_n\" = -comp_mock;" \
            "-hierblock $ADC" "-scanformat serial -useppis yes" no || rc=1 ;;
    *) say "unknown part $P"; rc=1 ;;
    esac
done
[ $rc -eq 0 ] && say "ATPG: PASS" || say "ATPG: FAIL"
exit $rc
