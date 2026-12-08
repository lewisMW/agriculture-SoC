#!/usr/bin/env bash
# =====================================================================
# run_adcedge_start.sh -- the START of a sampling at the ADC macros
# (adcedge_start.tcl): how late `sample` rises after the first control-word bit
# resets, at each macro's pins, in every functional view. sarlogic launches both on
# one edge of sar_clk; the lag at the pins is the difference of the two data paths,
# and no constraint of the flow sees it. While a word bit has moved and `sample` is
# still low the macro's capacitor plates float.
#
# Usage: ./run_adcedge_start.sh <out_dir> [<db_dir> [<limit_ns>]]
#   <db_dir> defaults to ../Cadence/scripts/openframe_project_wrapper_signoff; the
#   database after the clock tree (openframe_project_wrapper_cts) or after routing
#   serves as well, for an early answer. It is only read: the views are changed in
#   memory.
#   <limit_ns>, or ADC_START_LIMIT in the environment: the lateness allowed, in ns
#   (the macro builder's figure for the pins). It is held against the lateness
#   without the clock path the two flops share; the figure as the tool gives it
#   (an upper bound) is printed beside it. Without a limit nothing is judged.
#   ADC_START_VIEWS="v1 v2": only these views.
# Prints the lines (also <out_dir>/adcedge_start.txt; the lines ADCEDGE_ROW|... are
# one per macro and view, for a table). Exit 0: within the limit in every macro and
# view (or no limit given, or the build has no ADC macro); 1: a macro-and-view line
# is beyond the limit, or something could not be measured as meant (a pin without
# an arrival, sarlogic's flops not found by name); 2: the analysis did not finish.
# About three minutes on the sign-off database.
# =====================================================================
set -uo pipefail
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 1 ] || { sed -n '2,26p' "$0"; exit 2; }
OUT="$1"; DB="${2:-$SD/../Cadence/scripts/openframe_project_wrapper_signoff}"
LIM="${3:-${ADC_START_LIMIT:-}}"
[ -d "$DB" ] || { echo "no database $DB"; exit 2; }
if [ -n "$LIM" ] && ! [[ "$LIM" =~ ^-?[0-9]+([.][0-9]+)?$ ]]; then echo "the limit '$LIM' is not a number of ns"; exit 2; fi
DB="$(cd "$DB" && pwd)"; mkdir -p "$OUT/work"; OUT="$(cd "$OUT" && pwd)"
if ! command -v innovus > /dev/null 2>&1; then
    source "${OF_FLOW_DIR:-$SD/../Cadence}/scripts/setup_env.sh" > /dev/null || { echo "environment setup failed"; exit 2; }
fi
X=""
[ -n "$LIM" ] && X="set LIMIT {$LIM};"
[ -n "${ADC_START_VIEWS:-}" ] && X="$X set VIEWS {$ADC_START_VIEWS};"
cd "$OUT/work" || exit 2
innovus -stylus -no_gui -batch -execute "set DB {$DB}; set OUT {$OUT}; $X" -files "$SD/adcedge_start.tcl" < /dev/null > "$OUT/adcedge_start.log" 2>&1
grep -a -q "^ADCEDGE_DONE" "$OUT/adcedge_start.log" || { echo "the analysis did not finish: see $OUT/adcedge_start.log"; grep -a "^ADCEDGE" "$OUT/adcedge_start.log" | grep -a -v "^ADCEDGE_T\|^ADCEDGE_ROW"; exit 2; }
grep -a "^ADCEDGE" "$OUT/adcedge_start.log" | grep -a -v "^ADCEDGE_DONE\|^ADCEDGE_T" | tee "$OUT/adcedge_start.txt" | grep -a -v "^ADCEDGE_ROW"
grep -a -q "^ADCEDGE: FAIL\|^ADCEDGE_ERR" "$OUT/adcedge_start.txt" && exit 1
exit 0
