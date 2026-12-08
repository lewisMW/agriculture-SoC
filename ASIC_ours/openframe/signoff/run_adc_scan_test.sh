#!/usr/bin/env bash
# =====================================================================
# run_adc_scan_test.sh -- the ADC converting and calibrating through scan, on the
# routed gate netlist (../sim/tb_adc_scan.v explains the bench): scan entry as on
# silicon, a trigger loaded into the sensing wrapper per conversion, the control path
# and the FIFO doing the rest in capture clocks, the comparator mocked at the net of
# its decision (sar_macro*: latch_out; sar_afe: the outputs of its latch cells).
# Passes if the FIFO, read from chain_ACCEL's scan-out, holds the sixteen codes
# 00 FF "Hello world!" 00 FF in order, and every calibration ends with trim_val at its
# target (also read from the scan-out).
# A chip with more than one sensing peripheral (each a sar_adc with its own converters,
# FIFO and control: the second one's two converters are the chip's converters 4 and 5)
# gets one run of the bench per peripheral, each with its own map (adc_scan_map.py
# <peripheral>; outputs of peripheral k > 0 in <out_dir>/p<k>), its lines printed as
# "ADC_SCAN[k]: ..."; the last line is ADC_SCAN: PASS only if every peripheral passed.
# The chip's macros must be the configuration's, converter by converter (adc_macros.py):
# a peripheral or a converter the bench did not find stops it.
# Every run drives the references the build records for its converters (the map's
# ADC_VREF_PADS: pad 15, and pad 14 for a second peripheral on a reference of its own)
# and prints which; any "sar_macro_model: ERROR" in a run's log (a macro clocked without
# its supplies, a sampling with neither or both enables, a lift moved near a sampling) is
# a FAIL of that run, whatever the bench's own verdict.
#
# Usage: ./run_adc_scan_test.sh <out_dir> [<routed_db_dir>]
#   <routed_db_dir> defaults to ../Cadence/scripts/openframe_project_wrapper_signoff
#   NET_DIR=  a write_sim_netlist.tcl output to use (e.g. run_scan_check.sh's <out>/net)
#   SCAN_REPORT= the synthesis scan-chain report (default ../Cadence/outputs/...44pin.rep)
#   SCAN_DEF= the synthesis scan DEF (default ../Cadence/outputs/openframe_project_wrapper.def)
#   PLUSARGS= extra plusargs for the bench (+NCAL=<n>, +CAPMAX=<n>, ...)
#   BENCH=    the bench to use instead of ../sim/tb_adc_scan.v (e.g. another tree's)
# Output: <out_dir>/chain_order.txt, adc_scan_map.vh, xrun.log, adc_scan.txt.
# Exit 0 only on ADC_SCAN: PASS.
# =====================================================================
set -uo pipefail
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 1 ] || { sed -n '2,19p' "$0"; exit 2; }
OUT="$1"; DB="${2:-$SD/../Cadence/scripts/openframe_project_wrapper_signoff}"
REP="${SCAN_REPORT:-$SD/../Cadence/outputs/openframe_project_wrapper_scan_chains_44pin.rep}"
mkdir -p "$OUT"; OUT="$(cd "$OUT" && pwd)"
[ -f "$REP" ] || { echo "no scan-chain report $REP"; exit 2; }
source "${OF_FLOW_DIR:-$SD/../Cadence}/scripts/setup_env.sh" > /dev/null || { echo "environment setup failed"; exit 2; }
SC="${OPENFRAME_PDK:-/opt/pdk/sky130A}/libs.ref/sky130_fd_sc_hd/verilog"

if [ -z "${NET_DIR:-}" ]; then
    NET_DIR="$OUT/net"
    if [ ! -f "$NET_DIR/SIM_NETLIST_OK" ]; then
        DB="$(cd "$DB" && pwd)" || { echo "no database $DB"; exit 2; }
        innovus -stylus -no_gui -batch -execute "set DB $DB; set OUT $NET_DIR" \
            -files "$SD/../sim/write_sim_netlist.tcl" < /dev/null > "$OUT/netlist.log" 2>&1
    fi
fi
NET="$NET_DIR/openframe_project_wrapper.sim.v"
[ -f "$NET_DIR/SIM_NETLIST_OK" ] || { echo "no netlist in $NET_DIR (see $OUT/netlist.log)"; exit 2; }

# the routed chains in shift order, and the bench's map of them
python3 "$SD/scan_membership.py" "$NET" "$REP" --order "$OUT/chain_order.txt" \
    --def "${SCAN_DEF:-$SD/../Cadence/outputs/openframe_project_wrapper.def}" > "$OUT/membership.txt" \
    || { cat "$OUT/membership.txt"; echo "scan_membership.py failed"; exit 2; }
NPER="$(python3 "$SD/adc_scan_map.py" --peripherals "$NET")" || exit 2
[ "$NPER" -ge 1 ] 2>/dev/null || { echo "no sensing peripheral with ADC macros in $NET"; exit 2; }

# the behavioural model of the ADC macros the netlist instantiates: sar_macro_model.v
# for sar_macro* (sar_macro, sar_macro_hv and their _r variants), sar_afe_model.v for
# the earlier sar_afe
adc_models () {
    local m=""
    grep -q -E '^\s*sar_macro[A-Za-z0-9_]*\s' "$1" && m="$m $ACCELERATOR_DIR/ADC/sim/sar_macro_model.v"
    grep -q -E '^\s*sar_afe[A-Za-z0-9_]*\s' "$1" && m="$m $ACCELERATOR_DIR/ADC/sim/sar_afe_model.v"
    [ -n "$m" ] || { echo "no ADC macro (sar_macro*, sar_afe*) in $1" >&2; return 1; }
    echo "$m"
}
MODELS="$(adc_models "$NET")" || exit 2
: > "$OUT/adc_scan.txt"
rc=0
for (( k = 0; k < NPER; k++ )); do
    D="$OUT"; [ "$k" -gt 0 ] && D="$OUT/p$k"
    mkdir -p "$D"
    # the bench's map of this peripheral (it also checks the chip's macros against the configuration)
    python3 "$SD/adc_scan_map.py" "$OUT/chain_order.txt" "$REP" "$NET" "$D/adc_scan_map.vh" "$k" > "$D/adc_scan_map.out" 2>&1 \
        || { cat "$D/adc_scan_map.out" | tee -a "$OUT/adc_scan.txt"; echo "ADC_SCAN: FAIL (no map for peripheral $k)" | tee -a "$OUT/adc_scan.txt"; exit 1; }
    cat "$D/adc_scan_map.out"
    ( cd "$D" && xrun -64bit -q -timescale 1ns/1ps -define USE_POWER_PINS -define FUNCTIONAL -define UNIT_DELAY=#1 \
         -incdir "$D" -top tb_adc_scan "${BENCH:-$SD/../sim/tb_adc_scan.v}" "$NET" \
         "$SC/primitives.v" "$SC/sky130_fd_sc_hd.v" "$SD/../sim/dffram_pg_models.v" \
         $MODELS ${PLUSARGS:-} -l "$D/xrun.log" > /dev/null 2>&1 )
    if [ "$NPER" -eq 1 ]; then
        grep "^ADC_SCAN" "$D/xrun.log" | grep -v "^ADC_SCAN: PASS$" | tee -a "$OUT/adc_scan.txt"
    else
        grep "^ADC_SCAN" "$D/xrun.log" | sed "s/^ADC_SCAN:/ADC_SCAN[$k]:/" | tee -a "$OUT/adc_scan.txt"
    fi
    grep -q "^ADC_SCAN: PASS$" "$D/xrun.log" || { rc=1; echo "ADC_SCAN[$k]: FAIL or not finished (see $D/xrun.log)" | tee -a "$OUT/adc_scan.txt"; }
    if grep -a -q "^sar_macro_model: ERROR" "$D/xrun.log"; then
        rc=1
        grep -a "^sar_macro_model: ERROR" "$D/xrun.log" | head -4 | cut -c1-300 | sed "s/^/ADC_SCAN[$k]: /" | tee -a "$OUT/adc_scan.txt"
        echo "ADC_SCAN[$k]: FAIL: the ADC macros' model reported an error (above)" | tee -a "$OUT/adc_scan.txt"
    fi
done
[ "$NPER" -gt 1 ] && echo "ADC_SCAN: $NPER sensing peripherals, each run on its own (above)" | tee -a "$OUT/adc_scan.txt"
if [ $rc -eq 0 ]; then echo "ADC_SCAN: PASS" | tee -a "$OUT/adc_scan.txt"; else echo "ADC_SCAN: FAIL" | tee -a "$OUT/adc_scan.txt"; fi
exit $rc
