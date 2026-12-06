#!/usr/bin/env bash
# =====================================================================
# run_sta.sh -- sign-off timing of the routed open design: the present design's
# ASIC_ours/openframe/signoff/run_sta.sh (with its sta_signoff.tcl), called
# unchanged with this design's flow directory (OF_FLOW_DIR: its environment, and
# the scripts directory a saved database re-reads its constraints from; they need
# $ACCELERATOR_DIR). Worst slack and failing endpoints in every active view
# (functional and scan shift, at the same corners), and the pins over their
# max_transition limit in every setup view (<out_dir>/max_transition.rep).
#
# Usage: ./run_sta.sh <out_dir> [<routed_db_dir>]
#   <routed_db_dir> defaults to ../Cadence/scripts/openframe_project_wrapper_signoff
# Prints <out_dir>/sta_summary.txt. Exit 0 only if no view has a failing endpoint
# and no setup view a pin over its max_transition limit.
# =====================================================================
set -uo pipefail
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 1 ] || { sed -n '2,12p' "$0"; exit 2; }
export OF_FLOW_DIR="$(cd "$SD/../Cadence" && pwd)"
exec "$SD/../../openframe/signoff/run_sta.sh" "$1" "${2:-$OF_FLOW_DIR/scripts/openframe_project_wrapper_signoff}"
