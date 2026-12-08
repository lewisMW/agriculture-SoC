#!/usr/bin/env bash
# =====================================================================
# run_chain.sh -- the sign-off chain on a routed build of the OpenFrame chip: every check
# of signoff/ and ../Cadence/signoff/ in order, each step's output in <out>/<step>.out
# and its exit status in <out>/status. It writes nothing into the tree (the checks that
# write a netlist write it under <out>).
#
#   ./run_chain.sh <tree> <out> [step ...]
#     <tree>  the build tree: its sign-off database is
#             <tree>/ASIC_ours/openframe/Cadence/scripts/openframe_project_wrapper_signoff,
#             its synthesis outputs (scan report, scan DEF) in .../Cadence/outputs
#     <out>   a new directory (an existing one is moved aside to <out>.prev-<time>, unless
#             CHAIN_JOIN=1: see "Lanes" below)
#     steps   default: all, in this order. Time and peak memory on the 8 Dec builds; pass:
#   stream   run_stream_out.sh, the shuttle's PDK copy; census     2 min / 4 GB    exit 0; check_gds: every macro pin reached; CENSUS: PASS (the blocks of the layout's netlist are the configuration's)
#   lvs      run_lvs.sh, macros as black boxes; port ties          3 min / 10 GB   MATCH, macro supplies PASS, port ties PASS
#   lvsfull  run_lvs.sh --bb-default --full adc                    3 min / 2 GB    MATCH, every macro at transistor level
#   antenna  antenna_adc.py, adc_macro_gds_check.py               5-9 min / 5.3 GB  ANTENNA_ADC: PASS (KNOWN COUNT PASS, MACROS as expected); ADC_MACRO_GDS: PASS
#   antchip  run_antenna_chip.sh, the whole chip                  25 min / 3.3 GB ANTENNA_CHIP_JUDGE: PASS (nothing in our routing; the blocks' recorded items exactly)
#   scan     run_scan_check.sh                                     4 min / 3 GB    SCAN_MEMBERSHIP PASS, SCAN_CHECK PASS
#   rom      run_romcheck.sh: the synthesised boot ROM, word by word  1 min / 1 GB  ROMCHECK words=<n> mismatches=0 x=0 (Icarus on PATH)
#   reset    reset_struct_check.py on scan's netlist               1 min / 1 GB    RESET_STRUCT PASS (the reset and test-mode capture path's structure)
#   adcscan  run_adc_scan_test.sh on scan's netlist                3 min / 2 GB    ADC_SCAN: PASS (one run of the bench per sensing peripheral)
#   lec      run_lec.sh both                                       10 min / 6 GB   lec1 and lec2 PASS (read the unmapped counts)
#   sta      run_sta.sh                                            8 min / 5 GB    every view, the comparator gates (one per converter), the ADC clock dividers (one per sensing peripheral), slow-cold set-up at the board's 100 ns
#   reff     run_signal_reff.sh, run_ir_drop_analog.sh (1 CPU)     17 min / 5 GB   SIGNAL_REFF: PASS (every converter on its pads); IR_ANALOG: PASS (rails within 3.5 mV, 7 with the pad; every supply within 10 ohm of each macro)
#   io       run_io_timing.sh: every pin against the clock pin        2 min / 4 GB    a table, not a verdict; with the flash read block: FLASH_ROUND_TRIP: PASS (clock out, 7 ns, data back, within the board's period)
#   drc      run_chip_drc.sh on the stream GDS; drc_classes.py     3 min / 8 GB    DRC_CLASSES: PASS (run_chip_drc.sh's own exit 1 is normal: the verdict is drcclass)
#   fill     run_fill.sh, the drc run as --before; drc_classes.py  22 min / 9 GB   DRC_CLASSES: PASS for the filled layout (every windowed density rule after the fill)
#   atpg     run_atpg.sh on scan's netlist                         ~1 h / 6 GB     ATPG: PASS (the whole chip, then each sensing peripheral's ADC block; ATPG_TIMEOUT_H for a larger chip)
#   cf       make_cf_project.sh (then the shuttle's precheck in its container: run_precheck_cf.sh)
#   census, drcclass, fillclass   the three short verdicts on their own (to judge an
#            earlier run's outputs again: CHAIN_JOIN=1 and that run's <out>)
#   wait:<step>   not a check: wait (up to CHAIN_WAIT_MIN, default 240 min) until <step> of
#            another lane has ended in <out>/status, and stop this lane if it did not end
#            with rc=0 (e.g. wait:stream before the steps that read the GDS)
# Every step writes "STEP <name> rc=<n>" to <out>/status; the chain's verdict is
# chain_verdict.sh <out> (every step that must pass, and what is still missing).
#
# Lanes: the steps need not run one after another. With CHAIN_JOIN=1 several run_chain.sh
# on the same <out> share it (nothing is moved aside; status lines are appended), each
# with its own steps. What a step needs: stream needs the database; lvs, lvsfull, antenna,
# antchip, drc, fill and cf need stream's GDS (start their lane with wait:stream); fill
# needs drc; reset, adcscan and atpg need scan's netlist (wait:scan in another lane);
# scan, rom, lec, sta and reff need only the database and the tree. Three lanes that fit
# 32 GB beside the container precheck are in ../README.md ("The chain in lanes").
# The lec step writes a netlist with Innovus first: it takes the Innovus lock as well.
#
# Environment (nothing machine-specific is written here):
#   DFFRAM_ROOT   the memory blocks' views (required by stream, lvs, lec)
#   CF_PDK_ROOT   the shuttle's PDK copy for the stream-out (required by stream)
#   CHAIN_LOCKS   a directory of <tool>.lock files to take with flock (innovus, pegasus,
#                 xcelium, conformal); none if unset
#   CHAIN_LOCK_INNOVUS, CHAIN_LOCK_XCELIUM, ...  the lock a lane takes for that tool, if not
#                 <tool> (e.g. CHAIN_LOCK_INNOVUS=innovus2 for a second lane)
#   CHAIN_GUARD   a command to run every step under (a memory or time guard); none if unset
#   CHAIN_JOIN    1: join an <out> that exists (lanes)
#   CHAIN_DB      the sign-off database to check, if not the tree's own (an earlier
#                 build's, with this tree's scripts; the stream-out still refuses a
#                 database whose build inputs are not this checkout's)
#   CHAIN_OUTPUTS that build's synthesis outputs directory (scan report, scan DEF, gate
#                 netlist, ROM image), if not the tree's Cadence/outputs
#   ANTENNA_ADC_ARGS  options for antenna_adc.py (e.g. "-rd margin=300": its region is the
#                 macros' boxes grown by 800 um, which with macros in two rows is most of
#                 the chip: more memory and time than the 5.3 GB and 5 to 12 min of one row)
#   CHAIN_DRC_ARGS  options for run_chip_drc.sh (e.g. "--min-free-gb 12": it waits until
#                 20 GB of memory are available by default, which lanes beside it may
#                 not leave for a long time)
#   CENSUS_EXPECT the blocks expected in the netlist, "<cell>=<n> ..." (e.g. the memory
#                 blocks of a build with the two-block data memory); the ADC macros are
#                 always compared with config.tcl's adc_macros
#   BENCH         the ADC scan bench, if not ../sim/tb_adc_scan.v
# The Cadence tools must be on PATH (the shell's own set-up).
# =====================================================================
set -uo pipefail
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 2 ] || { sed -n '2,74p' "$0"; exit 2; }
T="$(cd "$1" && pwd)" || exit 2; O="${2%/}"; shift 2
STEPS="${*:-stream lvs lvsfull antenna antchip scan rom reset adcscan lec sta reff io drc fill atpg cf}"
OF=$T/ASIC_ours/openframe; DB=${CHAIN_DB:-$OF/Cadence/scripts/openframe_project_wrapper_signoff}
[ -d "$DB" ] || { echo "no sign-off database $DB"; exit 2; }
DB="$(cd "$DB" && pwd)"
# the synthesis outputs of the build (scan report, scan DEF, gate netlist, ROM image)
OUTS=${CHAIN_OUTPUTS:-$OF/Cadence/outputs}
if [ -n "${CHAIN_OUTPUTS:-}" ]; then
    export SCAN_REPORT="${SCAN_REPORT:-$OUTS/openframe_project_wrapper_scan_chains_44pin.rep}" SCAN_DEF="${SCAN_DEF:-$OUTS/openframe_project_wrapper.def}"
fi
[ -e "$O" ] && [ "${CHAIN_JOIN:-0}" != 1 ] && mv "$O" "$O.prev-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$O"; O="$(cd "$O" && pwd)"
export TMPDIR=$O/tmp; mkdir -p "$TMPDIR"
GDS=$O/stream/openframe_project_wrapper.gds
# the lock of a tool: <CHAIN_LOCKS>/<name>.lock, <name> from CHAIN_LOCK_<TOOL> if set
lk () { local v="CHAIN_LOCK_$(echo "$1" | tr a-z A-Z)"; [ -n "${CHAIN_LOCKS:-}" ] && echo "flock $CHAIN_LOCKS/${!v:-$1}.lock"; }
st () { echo "STEP $1 $2 $(date +%H:%M:%S)" | tee -a "$O/status"; }
run () { local n=$1; shift; st $n START; ( ${CHAIN_GUARD:-} "$@" ) > "$O/$n.out" 2>&1; local rc=$?; st $n "rc=$rc"; tail -4 "$O/$n.out"; return $rc; }
# a short check of a step's result, its verdict in <out>/<name>.out and in the status file
judge () { local n=$1; shift; "$@" > "$O/$n.out" 2>&1; local rc=$?; st $n "rc=$rc"; tail -2 "$O/$n.out"; return $rc; }
waitfor () { local s=$1 n=0
    until grep -q "^STEP $s rc=" "$O/status" 2>/dev/null; do
        sleep 20; n=$((n+1)); [ $n -gt $(( ${CHAIN_WAIT_MIN:-240} * 3 )) ] && { echo "wait:$s: not ended after ${CHAIN_WAIT_MIN:-240} min" | tee -a "$O/status"; return 1; }
    done
    grep "^STEP $s rc=" "$O/status" | tail -1 | grep -q "rc=0 " || { echo "wait:$s: it did not pass; this lane stops" | tee -a "$O/status"; return 1; }; }
cd "$OF"
for s in $STEPS; do case $s in
  wait:*)  waitfor "${s#wait:}" || exit 1 ;;
  stream)  run stream $(lk innovus) signoff/run_stream_out.sh $O/stream $DB PDK_ROOT=${CF_PDK_ROOT:?set CF_PDK_ROOT}
           judge census python3 signoff/block_census.py $O/stream/openframe_project_wrapper.pg.flat.v ${CENSUS_EXPECT:-} ;;
  census)  judge census python3 signoff/block_census.py $O/stream/openframe_project_wrapper.pg.flat.v ${CENSUS_EXPECT:-} ;;
  lvs)     run lvs $(lk pegasus) signoff/run_lvs.sh $O/stream $O/lvs/run1
           python3 signoff/lvs_port_ties.py $O/stream/openframe_project_wrapper.pg.v $O/lvs/run1/openframe_project_wrapper.lvsrpt.shorts > $O/porttie.out 2>&1
           echo "porttie rc=$?" | tee -a $O/status ;;
  lvsfull) run lvsfull $(lk pegasus) signoff/run_lvs.sh $O/stream $O/lvs/full --bb-default --full adc --mem-gb 12 ;;
  antenna) run antenna klayout -b -r signoff/antenna_adc.py -rd gds=$GDS -rd out=$O/antenna_adc.txt ${ANTENNA_ADC_ARGS:-}
           run macrogds klayout -b -r signoff/adc_macro_gds_check.py -rd gds=$GDS -rd out=$O/adc_macro_gds.txt ;;
  antchip) run antchip signoff/run_antenna_chip.sh $GDS $O/antenna_chip ;;
  scan)    run scan $(lk innovus) $(lk xcelium) signoff/run_scan_check.sh $O/scan $DB ;;
  rom)     run rom signoff/run_romcheck.sh $OUTS/openframe_project_wrapper_gate.v $OUTS/bootrom/of_bootrom.bin $O/rom ;;
  reset)   run reset python3 signoff/reset_struct_check.py $O/scan/net/openframe_project_wrapper.sim.v ;;
  adcscan) NET_DIR=$O/scan/net run adcscan $(lk xcelium) signoff/run_adc_scan_test.sh $O/adcscan $DB ;;
  lec)     run lec $(lk innovus) $(lk conformal) signoff/run_lec.sh $O/lec both $DB ;;
  sta)     run sta $(lk innovus) signoff/run_sta.sh $O/sta $DB ;;
  reff)    run sigreff $(lk innovus) signoff/run_signal_reff.sh $O/signal_reff $DB
           run iranalog $(lk innovus) signoff/run_ir_drop_analog.sh $O/ir_analog $DB ;;
  io)      run io $(lk innovus) signoff/run_io_timing.sh $O/io_timing $DB ;;
  drc)     run drc $(lk pegasus) ../Cadence/signoff/run_chip_drc.sh $GDS openframe_project_wrapper $O/drc ${CHAIN_DRC_ARGS:-}
           judge drcclass python3 signoff/drc_classes.py $O/drc/violations.txt ;;
  drcclass) judge drcclass python3 signoff/drc_classes.py $O/drc/violations.txt ;;
  fill)    run fill $(lk pegasus) ../Cadence/signoff/run_fill.sh $GDS openframe_project_wrapper $O/fill --before $O/drc
           judge fillclass python3 signoff/drc_classes.py $O/fill/drc_filled/violations.txt --filled --density $O/fill/density_before_after.txt ;;
  fillclass) judge fillclass python3 signoff/drc_classes.py $O/fill/drc_filled/violations.txt --filled --density $O/fill/density_before_after.txt ;;
  atpg)    NET_DIR=$O/scan/net run atpg signoff/run_atpg.sh $O/atpg $DB ;;
  cf)      run cfprj signoff/make_cf_project.sh $O/stream $O/cf_project
           echo "then: the shuttle's precheck on a project directory of its own, in its container (signoff/run_precheck_cf.sh)" ;;
  *) echo "unknown step $s" | tee -a "$O/status" ;;
esac; done
