#!/usr/bin/env bash
# =====================================================================
# run_sta.sh -- signoff timing of the routed OpenFrame wrapper (sta_signoff.tcl):
# worst slack and failing endpoints in every active view, functional and scan shift.
#
# Usage: ./run_sta.sh <out_dir> [<routed_db_dir>]
#   <routed_db_dir> defaults to ../Cadence/scripts/openframe_project_wrapper_signoff
#   BOARD_NS=  the board's clock period for the slow-cold set-up judgement (default 100)
#   STA_GATES= the number of comparator clock gates expected (default: one per converter,
#              the number of macros ../Cadence/scripts/config.tcl's adc_macros names:
#              adc_macros.py count; 4 on the four-converter chip, 6 with six)
#   STA_DIVIDERS= the number of ADC clock dividers expected (default: one per sensing
#              peripheral of the configuration, adc_macros.py groups: 1 with four
#              converters, 2 with six)
#   STA_JUDGE_ONLY=1  judge the summary an earlier run left in <out_dir> again, without
#              running the tool (to re-read a result, or to try the verdict on a copy)
#   STA_SETUP_VIEWS=, STA_HOLD_VIEWS=  the views the summary must have (defaults: this
#              design's five set-up and fifteen hold views, the three capture-hold views
#              sta_signoff.tcl adds among them); a missing one fails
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
G=${STA_GATES:-$(python3 "$SD/adc_macros.py" count)} || exit 2
[[ "$G" =~ ^[0-9]+$ ]] || { echo "the number of comparator gates expected is '$G' (STA_GATES, or adc_macros.py count)"; exit 2; }
NP=${STA_DIVIDERS:-$(python3 "$SD/adc_macros.py" groups | wc -w)} || exit 2
if [ "${STA_JUDGE_ONLY:-0}" != 1 ]; then
rm -f "$OUT/STA_DONE" "$OUT/sta_summary.txt"
# OF_FLOW_DIR (environment): the Cadence directory of the design to check, if not this one's (the open design's sign-off wrappers set it)
source "${OF_FLOW_DIR:-$SD/../Cadence}/scripts/setup_env.sh" > /dev/null || { echo "environment setup failed"; exit 2; }
# the database's constraints are read relative to the scripts directory
cd "${OF_FLOW_DIR:-$SD/../Cadence}/scripts" || exit 2
innovus -stylus -no_gui -batch -execute "set DB {$DB}; set OUT {$OUT}; set BOARD_NS ${BOARD_NS:-100}" -files "$SD/sta_signoff.tcl" \
    -log "$OUT/sta" < /dev/null > /dev/null 2>&1
fi
[ -f "$OUT/STA_DONE" ] || { echo "the analysis did not finish: see $OUT/sta.log"; exit 2; }
cat "$OUT/sta_summary.txt"
sed -n '/^# DRV/,+10p' "$OUT/timing_summary.rep"
grep -q "pins over max_transition" "$OUT/sta_summary.txt" || { echo "no max_transition lines in the summary"; exit 2; }
GSRC="$(python3 "$SD/adc_macros.py" source)"; [ -n "${STA_GATES:-}" ] && GSRC="STA_GATES"
echo "expected: $G comparator clock gate(s), one per converter ($GSRC), each with a check line in every view"
grep -qE "^gates +$G comparator" "$OUT/sta_summary.txt" || { echo "STA: FAIL, not $G comparator clock gates: $(grep -E '^gates' "$OUT/sta_summary.txt")"; exit 1; }
# and each of them named in the gate lines (a gate without a line was not checked)
NG=$(grep -E "^gate +" "$OUT/sta_summary.txt" | awk '{print $4}' | sort -u | wc -l)
[ "$NG" -eq "$G" ] || { echo "STA: FAIL, gate lines name $NG distinct gate(s), $G expected"; exit 1; }
# the ADC clock dividers: one per sensing peripheral of the configuration
echo "expected: $NP ADC clock divider(s), one per sensing peripheral (adc_macros.py groups: $(python3 "$SD/adc_macros.py" groups))"
grep -qE "^dividers +$NP ADC clock divider\(s\) for $NP sensing peripheral\(s\) with macros$" "$OUT/sta_summary.txt" \
    || { echo "STA: FAIL, not $NP divider(s) for $NP peripheral(s): $(grep -E '^dividers' "$OUT/sta_summary.txt" || echo 'no dividers line in the summary')"; exit 1; }
# every expected view present, and the two one-latency set-up views
missing=""
for v in ${STA_SETUP_VIEWS:-typical_analysis_view default_analysis_view_setup scan_capture_setup scan_shift_setup scan_shift_setup_typical}; do
    grep -qE "^setup +$v +WNS " "$OUT/sta_summary.txt" || missing="$missing setup:$v"
done
for v in ${STA_HOLD_VIEWS:-typical_analysis_view default_analysis_view_hold slow_analysis_view_hold cold_analysis_view_hold slowcold_analysis_view_hold scan_shift_hold scan_shift_hold_cold scan_shift_hold_typical scan_shift_hold_slow scan_shift_hold_slowcold scan_capture_hold scan_capture_hold_cold signoff_capture_hold_slow signoff_capture_hold_slowcold signoff_capture_hold_typical}; do
    grep -qE "^hold +$v +WNS " "$OUT/sta_summary.txt" || missing="$missing hold:$v"
done
for v in default_analysis_view_setup slowcold_analysis_view_hold; do
    grep -qE "^setup +$v +one latency: .* at the board's" "$OUT/sta_summary.txt" || missing="$missing one-latency:$v"
done
[ -z "$missing" ] || { echo "views missing from the summary:$missing"; exit 1; }
# the stored views at the design's own period, every gate check, and slow-cold at the board's clock
! grep -E "^(setup|hold) " "$OUT/sta_summary.txt" | grep -v " one latency: " | grep -qE "failing endpoints [1-9]|WNS none" \
  && ! grep -qE "pins over max_transition ([1-9]|unchecked)|^gate .*(FAIL|NO CHECK)|^setup100 |^slowcold: |one latency: WNS none|failing [1-9][0-9]*$" "$OUT/sta_summary.txt"
