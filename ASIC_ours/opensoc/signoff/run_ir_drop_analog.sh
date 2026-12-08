#!/usr/bin/env bash
# =====================================================================
# run_ir_drop_analog.sh -- static IR drop and effective resistance of the ADC's
# supplies (vccd2, vssd2 and the reference net, pad 15's analog_io[15] or
# analog_noesd_io[15] as config.tcl's adc_vref_pin says) in the routed open design:
# the present design's ASIC_ours/openframe/signoff/run_ir_drop_analog.sh (with its
# ../Cadence/scripts/ir_drop_analog.tcl; the macro, its place and its supply hookup
# are the same), called unchanged with this design's environment (OF_FLOW_DIR).
# <out_dir> must be new: that script would replace it.
#
# Usage: ./run_ir_drop_analog.sh <out_dir> [<routed_db_dir>] [VAR=value ...]
#   <routed_db_dir> defaults to ../Cadence/scripts/openframe_project_wrapper_signoff
#   IVDDA_MA=  the ADC's largest current from its vdda supply, mA (default 1.0, a placeholder)
#   IVREF_MA=  its largest current from the reference, mA (default 1.0, a placeholder)
#   VDDA= VREF= LIMIT_MV= TEMP= QRC=   as in ir_drop_analog.tcl
# Prints <out_dir>/ir_analog_summary.txt. Exit 0 if every drop is within LIMIT_MV,
# 1 if not, 2 if the analysis did not finish or the tool reported a failure.
# =====================================================================
set -uo pipefail
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 1 ] || { sed -n '2,18p' "$0"; exit 2; }
OUT="$1"; shift
[ ! -e "$OUT" ] || { echo "$OUT exists; give a new <out_dir>"; exit 2; }
export OF_FLOW_DIR="$(cd "$SD/../Cadence" && pwd)"
DB="$OF_FLOW_DIR/scripts/openframe_project_wrapper_signoff"
if [ $# -ge 1 ] && [[ "$1" != *=* ]]; then DB="$1"; shift; fi
exec "$SD/../../openframe/signoff/run_ir_drop_analog.sh" "$OUT" "$DB" "$@"
