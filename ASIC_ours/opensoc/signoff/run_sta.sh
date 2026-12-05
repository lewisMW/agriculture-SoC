#!/usr/bin/env bash
# =====================================================================
# run_sta.sh -- sign-off timing of the routed open design: the present design's
# ASIC_ours/openframe/signoff/sta_signoff.tcl, unchanged (worst slack and failing
# endpoints in every active view), run in this design's environment and scripts
# directory (a saved database re-reads its constraints from there, and they need
# $ACCELERATOR_DIR). There are no scan-shift views in this design.
#
# Usage: ./run_sta.sh <out_dir> [<routed_db_dir>]
#   <routed_db_dir> defaults to ../Cadence/scripts/openframe_project_wrapper_signoff
# Prints <out_dir>/sta_summary.txt. Exit 0 only if no view has a failing endpoint.
# =====================================================================
set -uo pipefail
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 1 ] || { sed -n '2,11p' "$0"; exit 2; }
OUT="$1"; DB="${2:-$SD/../Cadence/scripts/openframe_project_wrapper_signoff}"
[ -d "$DB" ] || { echo "no routed database $DB"; exit 2; }
DB="$(cd "$DB" && pwd)"; mkdir -p "$OUT"; OUT="$(cd "$OUT" && pwd)"
source "$SD/../Cadence/scripts/setup_env.sh" > /dev/null || { echo "environment setup failed"; exit 2; }
cd "$SD/../Cadence/scripts" || exit 2
innovus -stylus -no_gui -batch -execute "set DB {$DB}; set OUT {$OUT}" -files "$SD/../../openframe/signoff/sta_signoff.tcl" \
    -log "$OUT/sta" < /dev/null > /dev/null 2>&1
[ -f "$OUT/STA_DONE" ] || { echo "the analysis did not finish: see $OUT/sta.log"; exit 2; }
cat "$OUT/sta_summary.txt"
sed -n '/^# DRV/,+10p' "$OUT/timing_summary.rep"
! grep -qE "failing endpoints [1-9]" "$OUT/sta_summary.txt"
