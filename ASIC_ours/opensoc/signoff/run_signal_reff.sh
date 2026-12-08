#!/usr/bin/env bash
# =====================================================================
# run_signal_reff.sh -- effective resistance of the ADC's analog inputs in the
# routed open design, from the wrapper's pins (analog_io[16], analog_io[17]) to the
# sar_afe macro's vinp and vinn: the present design's
# ASIC_ours/openframe/signoff/run_signal_reff.sh (with its signal_reff.tcl), called
# unchanged with this design's environment (OF_FLOW_DIR). The macro, the pads and
# the input routes (adc_inputs.tcl, through power_plan.tcl) are the same.
# <out_dir> must be new: that script would replace it.
#
# Usage: ./run_signal_reff.sh <out_dir> [<routed_db_dir>]
#   <routed_db_dir> defaults to ../Cadence/scripts/openframe_project_wrapper_signoff
# Prints and writes <out_dir>/signal_reff_summary.txt (per input: resistance pin to
# pin, capacitance, wire length per layer, vias; not the frame's pad and its 150 ohm).
# Exit 0 when both inputs were solved; it judges nothing.
# =====================================================================
set -uo pipefail
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 1 ] || { sed -n '2,15p' "$0"; exit 2; }
[ ! -e "$1" ] || { echo "$1 exists; give a new <out_dir>"; exit 2; }
export OF_FLOW_DIR="$(cd "$SD/../Cadence" && pwd)"
exec "$SD/../../openframe/signoff/run_signal_reff.sh" "$1" "${2:-$OF_FLOW_DIR/scripts/openframe_project_wrapper_signoff}"
