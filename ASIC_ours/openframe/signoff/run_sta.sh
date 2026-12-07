#!/usr/bin/env bash
# =====================================================================
# run_sta.sh -- signoff timing of the routed OpenFrame wrapper (sta_signoff.tcl):
# worst slack and failing endpoints in every active view, functional and scan shift.
#
# Usage: ./run_sta.sh <out_dir> [<routed_db_dir>]
#   <routed_db_dir> defaults to ../Cadence/scripts/openframe_project_wrapper_signoff
# Prints <out_dir>/sta_summary.txt. Exit 0 only if no view has a failing endpoint
# and no setup view a pin over its max_transition limit (<out_dir>/max_transition.rep).
# =====================================================================
set -uo pipefail
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 1 ] || { sed -n '2,8p' "$0"; exit 2; }
OUT="$1"; DB="${2:-$SD/../Cadence/scripts/openframe_project_wrapper_signoff}"
[ -d "$DB" ] || { echo "no routed database $DB"; exit 2; }
DB="$(cd "$DB" && pwd)"; mkdir -p "$OUT"; OUT="$(cd "$OUT" && pwd)"
# OF_FLOW_DIR (environment): the Cadence directory of the design to check, if not this one's (the open design's sign-off wrappers set it)
source "${OF_FLOW_DIR:-$SD/../Cadence}/scripts/setup_env.sh" > /dev/null || { echo "environment setup failed"; exit 2; }
# the database's constraints are read relative to the scripts directory
cd "${OF_FLOW_DIR:-$SD/../Cadence}/scripts" || exit 2
innovus -stylus -no_gui -batch -execute "set DB {$DB}; set OUT {$OUT}" -files "$SD/sta_signoff.tcl" \
    -log "$OUT/sta" < /dev/null > /dev/null 2>&1
[ -f "$OUT/STA_DONE" ] || { echo "the analysis did not finish: see $OUT/sta.log"; exit 2; }
cat "$OUT/sta_summary.txt"
sed -n '/^# DRV/,+10p' "$OUT/timing_summary.rep"
grep -q "pins over max_transition" "$OUT/sta_summary.txt" || { echo "no max_transition lines in the summary"; exit 2; }
! grep -qE "failing endpoints [1-9]|pins over max_transition ([1-9]|unchecked)" "$OUT/sta_summary.txt"
