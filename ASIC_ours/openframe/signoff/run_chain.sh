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
#     <out>   a new directory (an existing one is moved aside to <out>.prev-<time>)
#     steps   default: all, in this order. Time and peak memory on the 8 Dec builds; pass:
#   stream   run_stream_out.sh, the shuttle's PDK copy             2 min / 4 GB    exit 0; check_gds: every macro pin reached
#   lvs      run_lvs.sh, macros as black boxes; port ties          3 min / 10 GB   MATCH, macro supplies PASS, port ties PASS
#   lvsfull  run_lvs.sh --bb-default --full adc                    3 min / 2 GB    MATCH, every macro at transistor level
#   antenna  antenna_adc.py, adc_macro_gds_check.py               6 min / 3 GB    ANTENNA_ADC: PASS (KNOWN COUNT PASS); ADC_MACRO_GDS: PASS
#   antchip  run_antenna_chip.sh, the whole chip                  25 min / 3.3 GB ANTENNA_CHIP_JUDGE: PASS (nothing in our routing; the blocks' known items exactly)
#   scan     run_scan_check.sh                                     4 min / 3 GB    SCAN_MEMBERSHIP PASS, SCAN_CHECK PASS
#   rom      run_romcheck.sh: the synthesised boot ROM, word by word  1 min / 1 GB  ROMCHECK words=512 mismatches=0 x=0 (Icarus on PATH)
#   reset    reset_struct_check.py on scan's netlist               1 min / 1 GB    RESET_STRUCT PASS (the reset and test-mode capture path's structure)
#   adcscan  run_adc_scan_test.sh on scan's netlist                3 min / 2 GB    ADC_SCAN: PASS
#   lec      run_lec.sh both                                       10 min / 6 GB   lec1 and lec2 PASS (read the unmapped counts)
#   sta      run_sta.sh                                            8 min / 5 GB    every view, the comparator gates, slow-cold set-up at the board's 100 ns
#   reff     run_signal_reff.sh, run_ir_drop_analog.sh (1 CPU)     17 min / 5 GB   inputs reported per converter; rails within 3.5 mV (7 with the pad), every supply within 10 ohm of each macro
#   drc      run_chip_drc.sh on the stream GDS                     2 min / 8 GB    REAL rules only in the known classes (exit 1 is normal: read the classes)
#   fill     run_fill.sh, the drc run as --before                  10 min / 9 GB   windowed density rules after fill
#   atpg     run_atpg.sh on scan's netlist                         ~1 h / 6 GB     ATPG: PASS
#   cf       make_cf_project.sh (then the shuttle's precheck by hand, in its container)
#
# Environment (nothing machine-specific is written here):
#   DFFRAM_ROOT   the memory blocks' views (required by stream, lvs, lec)
#   CF_PDK_ROOT   the shuttle's PDK copy for the stream-out (required by stream)
#   CHAIN_LOCKS   a directory of <tool>.lock files to take with flock (innovus, pegasus,
#                 xcelium, conformal); none if unset
#   CHAIN_GUARD   a command to run every step under (a memory or time guard); none if unset
#   BENCH         the ADC scan bench, if not ../sim/tb_adc_scan.v
# The Cadence tools must be on PATH (the shell's own set-up).
# =====================================================================
set -uo pipefail
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 2 ] || { sed -n '2,40p' "$0"; exit 2; }
T="$(cd "$1" && pwd)" || exit 2; O="${2%/}"; shift 2
STEPS="${*:-stream lvs lvsfull antenna antchip scan rom reset adcscan lec sta reff drc fill atpg cf}"
OF=$T/ASIC_ours/openframe; DB=$OF/Cadence/scripts/openframe_project_wrapper_signoff
[ -d "$DB" ] || { echo "no sign-off database $DB"; exit 2; }
[ -e "$O" ] && mv "$O" "$O.prev-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$O"; O="$(cd "$O" && pwd)"
export TMPDIR=$O/tmp; mkdir -p "$TMPDIR"
GDS=$O/stream/openframe_project_wrapper.gds
lk () { [ -n "${CHAIN_LOCKS:-}" ] && echo "flock $CHAIN_LOCKS/$1.lock"; }
st () { echo "STEP $1 $2 $(date +%H:%M:%S)" | tee -a "$O/status"; }
run () { local n=$1; shift; st $n START; ( ${CHAIN_GUARD:-} "$@" ) > "$O/$n.out" 2>&1; local rc=$?; st $n "rc=$rc"; tail -4 "$O/$n.out"; return $rc; }
cd "$OF"
for s in $STEPS; do case $s in
  stream)  run stream $(lk innovus) signoff/run_stream_out.sh $O/stream PDK_ROOT=${CF_PDK_ROOT:?set CF_PDK_ROOT} ;;
  lvs)     run lvs $(lk pegasus) signoff/run_lvs.sh $O/stream $O/lvs/run1
           python3 signoff/lvs_port_ties.py $O/stream/openframe_project_wrapper.pg.v $O/lvs/run1/openframe_project_wrapper.lvsrpt.shorts > $O/porttie.out 2>&1
           echo "porttie rc=$?" | tee -a $O/status ;;
  lvsfull) run lvsfull $(lk pegasus) signoff/run_lvs.sh $O/stream $O/lvs/full --bb-default --full adc --mem-gb 12 ;;
  antenna) run antenna klayout -b -r signoff/antenna_adc.py -rd gds=$GDS -rd out=$O/antenna_adc.txt
           run macrogds klayout -b -r signoff/adc_macro_gds_check.py -rd gds=$GDS -rd out=$O/adc_macro_gds.txt ;;
  antchip) run antchip signoff/run_antenna_chip.sh $GDS $O/antenna_chip ;;
  scan)    run scan $(lk xcelium) signoff/run_scan_check.sh $O/scan $DB ;;
  rom)     run rom signoff/run_romcheck.sh $OF/Cadence/outputs/openframe_project_wrapper_gate.v $OF/Cadence/outputs/bootrom/of_bootrom.bin $O/rom ;;
  reset)   run reset python3 signoff/reset_struct_check.py $O/scan/net/openframe_project_wrapper.sim.v ;;
  adcscan) NET_DIR=$O/scan/net run adcscan $(lk xcelium) signoff/run_adc_scan_test.sh $O/adcscan $DB ;;
  lec)     run lec $(lk conformal) signoff/run_lec.sh $O/lec both $DB ;;
  sta)     run sta $(lk innovus) signoff/run_sta.sh $O/sta $DB ;;
  reff)    run sigreff $(lk innovus) signoff/run_signal_reff.sh $O/signal_reff $DB
           run iranalog $(lk innovus) signoff/run_ir_drop_analog.sh $O/ir_analog $DB ;;
  drc)     run drc $(lk pegasus) ../Cadence/signoff/run_chip_drc.sh $GDS openframe_project_wrapper $O/drc ;;
  fill)    run fill $(lk pegasus) ../Cadence/signoff/run_fill.sh $GDS openframe_project_wrapper $O/fill --before $O/drc ;;
  atpg)    NET_DIR=$O/scan/net run atpg signoff/run_atpg.sh $O/atpg $DB ;;
  cf)      run cfprj signoff/make_cf_project.sh $O/stream $O/cf_project
           echo "then, by hand: the shuttle's precheck on $O/cf_project, in its container" ;;
  *) echo "unknown step $s" | tee -a "$O/status" ;;
esac; done
