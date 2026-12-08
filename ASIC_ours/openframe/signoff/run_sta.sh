#!/usr/bin/env bash
# =====================================================================
# run_sta.sh -- signoff timing of the routed OpenFrame wrapper (sta_signoff.tcl):
# worst slack and failing endpoints in every active view, functional and scan shift.
#
# Usage: ./run_sta.sh <out_dir> [<routed_db_dir>]
#   <routed_db_dir> defaults to ../Cadence/scripts/openframe_project_wrapper_signoff
#   BOARD_NS=  the board's clock period for the slow-cold set-up judgement (default 100)
# Prints <out_dir>/sta_summary.txt. Exit 0 only if every view has a path and no failing
# endpoint, no setup view has a pin over its max_transition limit
# (<out_dir>/max_transition.rep), every comparator clock gate's check is within its
# floor (hold +0.3 ns in the functional views, 0 elsewhere) and the slow-cold corner
# has no failing set-up endpoint at the board's clock. A summary or STA_DONE left by an
# earlier run in <out_dir> is removed first, so that it cannot pass for this one.
# =====================================================================
set -uo pipefail
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 1 ] || { sed -n '2,8p' "$0"; exit 2; }
OUT="$1"; DB="${2:-$SD/../Cadence/scripts/openframe_project_wrapper_signoff}"
[ -d "$DB" ] || { echo "no routed database $DB"; exit 2; }
DB="$(cd "$DB" && pwd)"; mkdir -p "$OUT"; OUT="$(cd "$OUT" && pwd)"
rm -f "$OUT/STA_DONE" "$OUT/sta_summary.txt"
# OF_FLOW_DIR (environment): the Cadence directory of the design to check, if not this one's (the open design's sign-off wrappers set it)
source "${OF_FLOW_DIR:-$SD/../Cadence}/scripts/setup_env.sh" > /dev/null || { echo "environment setup failed"; exit 2; }
# the database's constraints are read relative to the scripts directory
cd "${OF_FLOW_DIR:-$SD/../Cadence}/scripts" || exit 2
innovus -stylus -no_gui -batch -execute "set DB {$DB}; set OUT {$OUT}; set BOARD_NS ${BOARD_NS:-100}" -files "$SD/sta_signoff.tcl" \
    -log "$OUT/sta" < /dev/null > /dev/null 2>&1
[ -f "$OUT/STA_DONE" ] || { echo "the analysis did not finish: see $OUT/sta.log"; exit 2; }
cat "$OUT/sta_summary.txt"
sed -n '/^# DRV/,+10p' "$OUT/timing_summary.rep"
grep -q "pins over max_transition" "$OUT/sta_summary.txt" || { echo "no max_transition lines in the summary"; exit 2; }
grep -qE "^gates +[1-9]" "$OUT/sta_summary.txt" || { echo "no comparator clock gate found"; exit 1; }
grep -qE "^setup +slowcold.* at the board's" "$OUT/sta_summary.txt" || { echo "no slow-cold set-up line in the summary"; exit 1; }
# the stored views at the design's own period, every gate check, and slow-cold at the board's clock
! grep -E "^(setup|hold) " "$OUT/sta_summary.txt" | grep -v " one latency: " | grep -qE "failing endpoints [1-9]|WNS none" \
  && ! grep -qE "pins over max_transition ([1-9]|unchecked)|^gate .*(FAIL|NO CHECK)|^setup100 |^slowcold: |failing [1-9][0-9]*$" "$OUT/sta_summary.txt"
