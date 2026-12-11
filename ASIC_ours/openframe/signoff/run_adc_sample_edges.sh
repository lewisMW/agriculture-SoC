#!/usr/bin/env bash
# =====================================================================
# run_adc_sample_edges.sh -- the end of sampling at the ADC macros with the zero on
# the input side (adc_sample_edges.tcl): the falling edges of sample, samplep and
# samplez at each such macro must be within 5 ns of each other in every view; the
# order they come in is reported with what it costs.
#
# Usage: ./run_adc_sample_edges.sh <out_dir> [<db_dir>]
#   <db_dir> defaults to ../Cadence/scripts/openframe_project_wrapper_signoff; the
#   database after the clock tree (openframe_project_wrapper_cts) or after routing
#   serves as well, for an early answer.
#   ADC_EDGE_PINS="ref a b": three other pins of every macro, to try the measurement
#   on a build that has no such macro.
# Prints the lines (also <out_dir>/adc_sample_edges.txt). Exit 0: within 5 ns, or no
# macro of the build has the pins; 1: a view has them further apart, or an edge could
# not be measured, or the macros measured are fewer or more than the configuration's
# converters of a kind with the zero on the input side (adc_macros.py list: sar_macro_z*,
# which takes in sar_macro_zg and sar_macro_zg2: on the next build BOTH of the second peripheral's macros;
# OF_BUILD_OUTPUTS names the build's record as for the other checks); 2: the analysis
# did not finish. About five minutes.
# =====================================================================
set -uo pipefail
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 1 ] || { sed -n '2,16p' "$0"; exit 2; }
OUT="$1"; DB="${2:-$SD/../Cadence/scripts/openframe_project_wrapper_signoff}"
[ -d "$DB" ] || { echo "no database $DB"; exit 2; }
DB="$(cd "$DB" && pwd)"; mkdir -p "$OUT/work"; OUT="$(cd "$OUT" && pwd)"
if ! command -v innovus > /dev/null 2>&1; then
    source "${OF_FLOW_DIR:-$SD/../Cadence}/scripts/setup_env.sh" > /dev/null || { echo "environment setup failed"; exit 2; }
fi
X=""; [ -n "${ADC_EDGE_PINS:-}" ] && X="set PINS {$ADC_EDGE_PINS};"
cd "$OUT/work" || exit 2
innovus -stylus -no_gui -batch -execute "set DB {$DB}; set OUT {$OUT}; $X" -files "$SD/adc_sample_edges.tcl" < /dev/null > "$OUT/adc_sample_edges.log" 2>&1
grep -a -q "^ADC_EDGES_DONE" "$OUT/adc_sample_edges.log" || { echo "the analysis did not finish: see $OUT/adc_sample_edges.log"; grep -a "^ADC_EDGES" "$OUT/adc_sample_edges.log"; exit 2; }
grep -a "^ADC_EDGES" "$OUT/adc_sample_edges.log" | grep -v "^ADC_EDGES_DONE" > "$OUT/adc_sample_edges.txt"
# as many macros measured as the configuration has with the zero (not with ADC_EDGE_PINS, a trial)
if [ -z "${ADC_EDGE_PINS:-}" ]; then
    NZ="$(python3 "$SD/adc_macros.py" list | awk '$2 ~ /^sar_macro_z/' | wc -l)" || NZ=x
    NF="$(grep -a -m1 "^ADC_EDGES: [0-9]* ADC macro(s) with the pins" "$OUT/adc_sample_edges.txt" | awk '{print $2}')"
    if [ "$NZ" != "${NF:-none}" ]; then
        echo "ADC_EDGES: FAIL: ${NF:-no} ADC macro(s) measured; the configuration has $NZ converter(s) of a kind with the zero on the input side ($(python3 "$SD/adc_macros.py" expect))" >> "$OUT/adc_sample_edges.txt"
    else
        echo "ADC_EDGES: $NF macro(s) measured = the configuration's $NZ converter(s) with the zero on the input side ($(python3 "$SD/adc_macros.py" expect))" >> "$OUT/adc_sample_edges.txt"
    fi
fi
cat "$OUT/adc_sample_edges.txt"
grep -a -q "^ADC_EDGES: FAIL\|^ADC_EDGES_ERR" "$OUT/adc_sample_edges.txt" && exit 1
exit 0
