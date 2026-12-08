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
#   antchip  run_antenna_chip.sh, the whole chip                  17-25 min / 3 GB ANTENNA_CHIP_JUDGE: PASS (nothing in our routing; the blocks' recorded items exactly; no memory block's item over MEMORY_LIMIT_FACTOR, default 2, times its limit). ANTENNA_JOBS=4: its four stage groups side by side, about 3 GB each
#   scan     run_scan_check.sh                                     4 min / 3 GB    SCAN_MEMBERSHIP PASS, SCAN_CHECK PASS
#   ffscan   ffscan_struct_check.py on scan's netlist (run by scan, in a tree that has the script)   seconds   FFSCAN_STRUCT: PASS (the flip-flop memories on or off the scan chains as the build's records say: off: no memory clock gate has a test enable, no storage flop is on a chain; on: every gate's test enable comes from the chip's one scan enable, every storage flop is on a chain behind its gate)
#   rom      run_romcheck.sh: the synthesised boot ROM, word by word  1 min / 1 GB  ROMCHECK words=<n> mismatches=0 x=0 (Icarus on PATH)
#   reset    strap_pad_check.py, reset_struct_check.py on scan's netlist  1 min / 1 GB  STRAP_PAD: PASS (the strap and pad 14 as the build's records say), RESET_STRUCT PASS (the reset and test-mode capture path's structure, the build's strap the one strap)
#   adcscan  run_adc_scan_test.sh on scan's netlist                3 min / 2 GB    ADC_SCAN: PASS (one run of the bench per sensing peripheral)
#   lec      run_lec.sh both                                       10 min / 6 GB   lec1 and lec2 PASS (read the unmapped counts)
#   sta      run_sta.sh                                            8 min / 5 GB    every view, the comparator gates (one per converter), the ADC clock dividers (one per sensing peripheral), slow-cold set-up at the board's 100 ns
#   sampleedges  run_adc_sample_edges.sh: at each ADC macro with the zero on the input side (a sar_macro_z kind) the three falling edges that end the sampling, within 5 ns in every view   5 min / 5 GB   ADC_EDGES: PASS (or NONE on a build without such a macro: then no Innovus run is made)
#   reff     run_signal_reff.sh, run_ir_drop_analog.sh (1 CPU)     17 min / 5 GB   SIGNAL_REFF: PASS (every converter on its pads); IR_ANALOG: PASS (rails within 3.5 mV, 7 with the pad; every supply within 10 ohm of each macro)
#   io       run_io_timing.sh: every pin against the clock pin        2 min / 4 GB    a table, not a verdict; with the flash read block: FLASH_ROUND_TRIP: PASS (clock out, 7 ns, data back, within the board's period)
#   drc      run_chip_drc.sh on the stream GDS; drc_classes.py     3 min / 8 GB    DRC_CLASSES: PASS (run_chip_drc.sh's own exit 1 is normal: the verdict is drcclass)
#   fill     run_fill.sh, the drc run as --before; drc_classes.py  22 min / 9 GB   DRC_CLASSES: PASS for the filled layout (every windowed density rule after the fill)
#   fillmacros  fill_in_macros.py on the FILLED layout (run by fill; KLayout)   1 min / 1 GB    FILL_IN_MACROS: PASS (in every ADC macro's box no fill under a fill block of its layer, and no new device: no fill poly over drawn diffusion, no drawn poly over fill diffusion)
#   holdwhatif  run_hold_whatif.sh: the database re-timed with the sign-off margins   19 min / 5 GB   exit 0 (no step of the re-timing failed; the ADC macros' control pins counted per macro)
#   atpg     run_atpg.sh on scan's netlist                         see its header  ATPG: PASS (the whole chip, then each sensing peripheral's ADC block: coverage floors, every test simulated at both SDF corners with no miscompare)
#   atpgfull, atpgadc   the same in two halves with outputs of their own (<out>/atpg_full, <out>/atpg_adc), for two lanes side by side; both must say ATPG: PASS
#   cf       make_cf_project.sh (then the shuttle's precheck in its container: run_precheck_cf.sh)
#   lvsjudge  lvs_stamping.py on the two LVS runs already there (<out>/lvs/run1, <out>/lvs/full): did the
#            extraction join two nets through a well or the substrate (LVS_STAMPING: PASS: no stamping
#            conflict). run_lvs.sh ends with it; this step is for a chain whose own run_lvs.sh is older: it
#            adds the judge's lines to lvs.out and lvsfull.out, where the verdict requires them
#   census, antjudge, iojudge, drcclass, fillclass   the short verdicts on their own (to
#            judge an earlier run's outputs again with this tree's judges: CHAIN_JOIN=1 and
#            that run's <out>; antjudge is antchip's verdict on the reports already there,
#            iojudge the pin timing table and the flash round trip from the paths already
#            written)
#   config   not a step to ask for: every run_chain.sh begins with it. build_config.py
#            reads what the build under check is made of from the build's OWN records (the
#            512-word block's hardening from the database's LEF, cross-checked with the
#            build's synthesis log and this tree's config.tcl; the macro list; the memory
#            arrangement) into <out>/config.out, and the lane stops (BUILD_CONFIG: FAIL)
#            if they contradict each other. The steps then take the block's views
#            (OF_DFFRAM512), the macro list and the census's memory expectation
#            (OF_BUILD_OUTPUTS) from those records, whatever this tree's config.tcl says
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
# LOCKS: no step holds one tool's lock while it waits for another's. A step with one tool
# runs under that tool's lock. The two steps with two tools (scan: Innovus for the netlist,
# then the simulator; lec: Conformal, Innovus for the routed netlist, Conformal again) get
# each lock as a command prefix (TOOL_LOCK_INNOVUS, TOOL_LOCK_XCELIUM, TOOL_LOCK_CONFORMAL)
# and start each tool run under its own, for that run only: the Innovus slot is free again
# before the simulator's or Conformal's is waited for. run_atpg.sh takes its locks the same
# way, itself (CHAIN_LOCKS). A step's time limit (CHAIN_GUARD) counts its waits as well.
#
# Environment (nothing machine-specific is written here):
#   DFFRAM_ROOT   the memory blocks' views (required by stream, lvs, lec)
#   DFFRAM512_ROOT  the released 512-word block's directory, for a build made with it
#                 (default: DFFRAM512x32-v1.0.1 beside DFFRAM_ROOT; the chain stops at its
#                 head with a message naming this variable if the block is not there)
#   MEMORY_LIMIT_FACTOR  antchip: a memory block's antenna item over that many times its
#                 limit fails. Default 2 (the hardened chip's criterion); "none" judges by
#                 the blocks' records alone, and chain_verdict.sh then does not pass antchip
#   ANTENNA_JOBS  antchip: stage groups side by side (run_antenna_chip.sh; default 1)
#   DRC_MIN_FREE_GB  the memory run_chip_drc.sh waits for (default 20), also for the DRC
#                 inside the fill step, which CHAIN_DRC_ARGS does not reach
#   CF_PDK_ROOT   the shuttle's PDK copy for the stream-out (required by stream)
#   CHAIN_LOCKS   a directory of <tool>.lock files to take with flock (innovus, pegasus,
#                 xcelium, conformal); none if unset
#   CHAIN_LOCK_INNOVUS, CHAIN_LOCK_XCELIUM, ...  the lock a lane takes for that tool, if not
#                 <tool> (e.g. CHAIN_LOCK_INNOVUS=innovus2 for a second lane)
#   CHAIN_GUARD   a command to run every step under (a memory or time guard); none if unset
#   CHAIN_JOIN    1: join an <out> that exists (lanes)
#   CHAIN_DB      the sign-off database to check, if not the tree's own (another
#                 build's, with this tree's scripts; the stream-out still refuses a
#                 database whose build inputs are not this checkout's)
#   CHAIN_OUTPUTS that build's synthesis outputs directory (scan report, scan DEF, gate
#                 netlist, ROM image, and its records: of_mem_config.vh, of_adc_macros.txt),
#                 if not the tree's Cadence/outputs. Default with CHAIN_DB: the outputs
#                 directory beside the database's scripts directory
#                 With CHAIN_DB the build's own flow directory (its Cadence directory) is
#                 the design to check: OF_FLOW_DIR is set to it unless given, so that the
#                 steps that read flow files (lec's dofile, the ATPG library, the timing
#                 set-up) read that build's. The stream step stays with the build's own
#                 tree: run it from there (run_stream_out.sh refuses other inputs)
#   ADC_MACROS    the macro of each converter, only for a database of another build that
#                 recorded none (no of_adc_macros.txt: the builds before 8 Dec 15:00)
#   ANTENNA_ADC_ARGS  options for antenna_adc.py (e.g. "-rd margin=300": its region is the
#                 macros' boxes grown by 800 um, which with macros in two rows is most of
#                 the chip: more memory and time than the 5.3 GB and 5 to 12 min of one row)
#   CHAIN_LVS_ARGS, CHAIN_FILL_ARGS  options for run_lvs.sh (both runs) and run_fill.sh,
#                 e.g. "--dp 16" (Pegasus threads; 8 by default in all three runners)
#   CHAIN_DRC_ARGS  options for run_chip_drc.sh (e.g. "--min-free-gb 12": it waits until
#                 20 GB of memory are available by default, which lanes beside it may
#                 not leave for a long time)
#   CENSUS_EXPECT more to require of the netlist, "<cell>=<n> ..."; the ADC macros and
#                 the memories are always judged against the build's records (config)
#   BENCH         the ADC scan bench, if not ../sim/tb_adc_scan.v
# The Cadence tools must be on PATH (the shell's own set-up).
# =====================================================================
set -uo pipefail
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 2 ] || { sed -n '2,107p' "$0"; exit 2; }
T="$(cd "$1" && pwd)" || exit 2; O="${2%/}"; shift 2
STEPS="${*:-stream lvs lvsfull antenna antchip scan rom reset adcscan lec sta sampleedges reff io drc fill atpg cf}"
OF=$T/ASIC_ours/openframe; DB=${CHAIN_DB:-$OF/Cadence/scripts/openframe_project_wrapper_signoff}
[ -d "$DB" ] || { echo "no sign-off database $DB"; exit 2; }
DB="$(cd "$DB" && pwd)"
# the synthesis outputs of the build (scan report, scan DEF, gate netlist, ROM image, and
# its records): CHAIN_OUTPUTS; else, for another build's database, the outputs directory
# beside its scripts directory; else the tree's
if [ -n "${CHAIN_OUTPUTS:-}" ]; then OUTS=$CHAIN_OUTPUTS
elif [ -n "${CHAIN_DB:-}" ] && [ -d "$(dirname "$DB")/../outputs" ]; then OUTS="$(cd "$(dirname "$DB")/../outputs" && pwd)"
else OUTS=$OF/Cadence/outputs; fi
# another build's database: its flow directory is the design to check
if [ -n "${CHAIN_DB:-}" ] && [ -z "${OF_FLOW_DIR:-}" ] && [ -f "$(dirname "$DB")/setup_env.sh" ]; then
    export OF_FLOW_DIR="$(cd "$(dirname "$DB")/.." && pwd)"
fi
if [ "$OUTS" != "$OF/Cadence/outputs" ]; then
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
# ---- the build under check, from its own records (see "config" above) ----------------
python3 signoff/build_config.py chain --db "$DB" --outputs "$OUTS" ${CHAIN_DB:+--other-build} --env "$O/config.env.$$" > "$O/config.out.$$" 2>&1; crc=$?
if [ $crc -eq 0 ]; then
    . "$O/config.env.$$"
    # the 512-word block's views must be where the steps will look for them
    [ -z "${OF_DFFRAM512:-}" ] || signoff/dffram512.sh dir > /dev/null 2>> "$O/config.out.$$" || { crc=2; echo "BUILD_CONFIG: FAIL (the 512-word block's views: the line above)" >> "$O/config.out.$$"; }
fi
mv "$O/config.env.$$" "$O/config.env" 2> /dev/null; mv "$O/config.out.$$" "$O/config.out"
st config "rc=$crc"; grep -E "^DFFRAM512x32:|^ADC macros:|^  in all:|^FAIL|^dffram512.sh:|^BUILD_CONFIG" "$O/config.out"
[ $crc -eq 0 ] || { echo "run_chain.sh: the build's records do not agree ($O/config.out): no step run"; exit 2; }
for s in $STEPS; do case $s in
  config)  : ;;
  wait:*)  waitfor "${s#wait:}" || exit 1 ;;
  stream)  run stream $(lk innovus) signoff/run_stream_out.sh $O/stream $DB PDK_ROOT=${CF_PDK_ROOT:?set CF_PDK_ROOT}
           judge census python3 signoff/block_census.py $O/stream/openframe_project_wrapper.pg.flat.v ${CENSUS_EXPECT:-} ;;
  census)  judge census python3 signoff/block_census.py $O/stream/openframe_project_wrapper.pg.flat.v ${CENSUS_EXPECT:-} ;;
  lvs)     run lvs $(lk pegasus) signoff/run_lvs.sh $O/stream $O/lvs/run1 ${CHAIN_LVS_ARGS:-}
           python3 signoff/lvs_port_ties.py $O/stream/openframe_project_wrapper.pg.v $O/lvs/run1/openframe_project_wrapper.lvsrpt.shorts > $O/porttie.out 2>&1
           echo "porttie rc=$?" | tee -a $O/status ;;
  lvsfull) run lvsfull $(lk pegasus) signoff/run_lvs.sh $O/stream $O/lvs/full --bb-default --full adc --mem-gb 12 ${CHAIN_LVS_ARGS:-} ;;
  antenna) run antenna klayout -b -r signoff/antenna_adc.py -rd gds=$GDS -rd out=$O/antenna_adc.txt ${ANTENNA_ADC_ARGS:-}
           run macrogds klayout -b -r signoff/adc_macro_gds_check.py -rd gds=$GDS -rd out=$O/adc_macro_gds.txt ;;
  antchip) run antchip signoff/run_antenna_chip.sh $GDS $O/antenna_chip ;;
  lvsjudge) for p in lvs:run1 lvsfull:full; do n=${p%%:*}; dd=$O/lvs/${p##*:}
               [ -f "$O/$n.out" ] || { echo "lvsjudge: no $O/$n.out (the step $n has not run here)" | tee -a "$O/status"; continue; }
               sed -i '/^=== lvsjudge: /,$d' "$O/$n.out"
               { echo "=== lvsjudge: the stamping conflicts of the extraction, read from $dd (lvs_stamping.py)"; python3 signoff/lvs_stamping.py "$dd"; } >> "$O/$n.out" 2>&1
           done
           judge lvsjudge python3 signoff/lvs_stamping.py $O/lvs/run1 $O/lvs/full ;;
  antjudge) [ -f "$O/antchip.out" ] && mv "$O/antchip.out" "$O/antchip.out.first-$(date +%H%M%S)"
           ANTENNA_JUDGE_ONLY=1 run antchip signoff/run_antenna_chip.sh $GDS $O/antenna_chip ;;
  scan)    TOOL_LOCK_INNOVUS="$(lk innovus)" TOOL_LOCK_XCELIUM="$(lk xcelium)" run scan signoff/run_scan_check.sh $O/scan $DB
           [ -f signoff/ffscan_struct_check.py ] && judge ffscan python3 signoff/ffscan_struct_check.py $O/scan/net/openframe_project_wrapper.sim.v --expect "$(python3 signoff/build_config.py ffscan)" --off-chain u_nanosoc_chip_cfg/ ;;
  ffscan)  if [ -f signoff/ffscan_struct_check.py ]; then
               judge ffscan python3 signoff/ffscan_struct_check.py $O/scan/net/openframe_project_wrapper.sim.v --expect "$(python3 signoff/build_config.py ffscan)" --off-chain u_nanosoc_chip_cfg/
           else
               echo "ffscan: this tree has no signoff/ffscan_struct_check.py (it comes with the switch OF_HARDEN_FF_SCAN): nothing run" | tee -a "$O/status"
           fi ;;
  rom)     run rom signoff/run_romcheck.sh $OUTS/openframe_project_wrapper_gate.v $OUTS/bootrom/of_bootrom.bin $O/rom ;;
  # (the strap FLASH_PROG and the second reference's pad against the build's records, strap_pad_check.py, and the
  # reset path's structure with the build's strap as the one strap: both on scan's netlist; the step fails if either does)
  reset)   run reset bash -c 'python3 signoff/strap_pad_check.py "$1" --outputs "$2"; a=$?
               python3 signoff/reset_struct_check.py "$1" --strap "$(python3 signoff/strap_pad_check.py --print-strap --outputs "$2")"; b=$?
               [ $a -eq 0 ] && [ $b -eq 0 ]' _ $O/scan/net/openframe_project_wrapper.sim.v "$OUTS" ;;
  adcscan) NET_DIR=$O/scan/net run adcscan $(lk xcelium) signoff/run_adc_scan_test.sh $O/adcscan $DB ;;
  lec)     TOOL_LOCK_INNOVUS="$(lk innovus)" TOOL_LOCK_CONFORMAL="$(lk conformal)" run lec signoff/run_lec.sh $O/lec both $DB ;;
  sta)     run sta $(lk innovus) signoff/run_sta.sh $O/sta $DB ;;
  sampleedges) if python3 signoff/adc_macros.py kinds | grep -q "^sar_macro_z"; then
               run sampleedges $(lk innovus) signoff/run_adc_sample_edges.sh $O/sample_edges $DB
           else
               judge sampleedges echo "ADC_EDGES: NONE: no converter of this build is of a sar_macro_z kind ($(python3 signoff/adc_macros.py expect)): nothing to measure, no run made"
           fi ;;
  reff)    run sigreff $(lk innovus) signoff/run_signal_reff.sh $O/signal_reff $DB
           run iranalog $(lk innovus) signoff/run_ir_drop_analog.sh $O/ir_analog $DB ;;
  io)      run io $(lk innovus) signoff/run_io_timing.sh $O/io_timing $DB ;;
  iojudge) [ -f "$O/io.out" ] && mv "$O/io.out" "$O/io.out.first-$(date +%H%M%S)"
           judge io python3 signoff/io_timing_summary.py $O/io_timing ;;
  drc)     run drc $(lk pegasus) ../Cadence/signoff/run_chip_drc.sh $GDS openframe_project_wrapper $O/drc ${CHAIN_DRC_ARGS:-}
           judge drcclass python3 signoff/drc_classes.py $O/drc/violations.txt ;;
  drcclass) judge drcclass python3 signoff/drc_classes.py $O/drc/violations.txt ;;
  fill)    run fill $(lk pegasus) ../Cadence/signoff/run_fill.sh $GDS openframe_project_wrapper $O/fill --before $O/drc ${CHAIN_FILL_ARGS:-}
           judge fillclass python3 signoff/drc_classes.py $O/fill/drc_filled/violations.txt --filled --density $O/fill/density_before_after.txt
           run fillmacros $(lk layout) klayout -b -r signoff/fill_in_macros.py -rd gds=$O/fill/openframe_project_wrapper.filled.gds -rd out=$O/fill_in_macros.txt ;;
  fillclass) judge fillclass python3 signoff/drc_classes.py $O/fill/drc_filled/violations.txt --filled --density $O/fill/density_before_after.txt ;;
  fillmacros) run fillmacros $(lk layout) klayout -b -r signoff/fill_in_macros.py -rd gds=$O/fill/openframe_project_wrapper.filled.gds -rd out=$O/fill_in_macros.txt ;;
  holdwhatif) run holdwhatif $(lk innovus) signoff/run_hold_whatif.sh $O/hold_whatif $DB ;;
  atpg)    NET_DIR=$O/scan/net run atpg signoff/run_atpg.sh $O/atpg $DB ;;
  atpgfull) NET_DIR=$O/scan/net PARTS=full run atpgfull signoff/run_atpg.sh $O/atpg_full $DB ;;
  atpgadc) NET_DIR=$O/scan/net PARTS=adc run atpgadc signoff/run_atpg.sh $O/atpg_adc $DB ;;
  cf)      run cfprj signoff/make_cf_project.sh $O/stream $O/cf_project
           echo "then: the shuttle's precheck on a project directory of its own, in its container (signoff/run_precheck_cf.sh)" ;;
  *) echo "unknown step $s" | tee -a "$O/status" ;;
esac; done
