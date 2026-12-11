#!/usr/bin/env bash
# =====================================================================
# run_antenna_chip.sh -- the whole-chip process-antenna check (antenna_chip.drc, KLayout) of a
# chip GDS, judged against the known items (antenna_chip_judge.py). The independent check of
# the router's antenna repair, in place of Magic's whole-chip run (which does not finish on this
# chip, misses violations when hierarchical and counts a diode as a gate).
#
#   ./run_antenna_chip.sh <chip.gds> <out_dir> [<top cell>]
#   STAGES=       the deck's stages, as from:upto pairs, each one KLayout run (default
#                 "li1:met5", one run of everything); e.g. "li1:met1 met2:met2 met3:met5" to
#                 keep each run shorter (the connectivity below <from> is rebuilt each time)
#   ANTENNA_JOBS= stage groups run side by side (default 1). With more than one and no STAGES
#                 given, the deck is run in four groups, li1:met1 met2:met2 met3:met3 met4:met5,
#                 each a KLayout run of its own that reads the whole layout (one run of every
#                 stage on the 8 Dec chip: 17.5 min, 2.9 GB; so about 3 GB per group at once)
#   THREADS=      KLayout threads (default 4)
#   TIMEOUT_MIN=  per run (default 90)
#   MEMORY_LIMIT_FACTOR=  a memory block's item over that many times its limit fails (the
#                 judge's --memory-limit-factor). Default 2: the criterion of the hardened
#                 chip, "every block within twice the limit" (the chip of 8 Dec with the
#                 repository's 512-word block has an item at 4.5 times and does not meet it).
#                 "none": reported only (to judge such a layout by its recorded items alone).
#                 The judge prints each block's worst factor either way
#   ANTENNA_JUDGE_ONLY=1  no KLayout run: judge the reports an earlier run left in <out_dir>
#                 (every antenna_<from>_<upto>.lyrdb and .log there) again with this tree's
#                 judge and records; <out_dir> is kept, antenna_chip.txt is written again
#   ANTENNA_JUDGE_ARGS=  more options for antenna_chip_judge.py, e.g. "--dffram512 release" to
#                 judge a layout of another build than this tree's, or "--print-record <cell>"
#
# Pass (ANTENNA_CHIP_JUDGE: PASS, exit 0): no item in our own routing or in any cell other than
# the hard blocks; in each block of this layout exactly its recorded items (the pre-built
# memories' own wiring and the ADC macros' XI9: antenna_chip_known.json and
# antenna_chip_known_adc.json; a block without a record must have none); every check of the
# deck run. The judgement names the blocks it found and what it expects of each.
# Time and memory (build 6, 8 Dec): about 25 min stage by stage in all (3 to 7 min a stage),
# 3.3 GB at most.
# Output: <out_dir>/antenna_<from>_<upto>.{lyrdb,log}, cells.txt, antenna_chip.txt (the
# judgement). An existing <out_dir> is moved aside to <out_dir>.prev-<time>.
# =====================================================================
set -uo pipefail
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 2 ] || { sed -n '2,25p' "$0"; exit 2; }
GDS="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"; OUT="${2%/}"; TOP="${3:-}"
[ -s "$GDS" ] || { echo "no GDS $GDS"; exit 2; }
KLAYOUT="${KLAYOUT:-klayout}"
JUDGE_ONLY="${ANTENNA_JUDGE_ONLY:-0}"
if [ "$JUDGE_ONLY" = 1 ]; then
    [ -s "$OUT/cells.txt" ] || { echo "ANTENNA_JUDGE_ONLY=1: no $OUT/cells.txt (an earlier run's directory is expected)"; exit 2; }
else
    [ -e "$OUT" ] && mv "$OUT" "$OUT.prev-$(date +%Y%m%d-%H%M%S)"
fi
mkdir -p "$OUT"; OUT="$(cd "$OUT" && pwd)"
TOPOPT=(); [ -n "$TOP" ] && TOPOPT=(-rd "top=$TOP")
REPORTS=(); LOGS=(); rc=0
if [ "$JUDGE_ONLY" != 1 ]; then

# the cells of the layout (a known block that is not in it is skipped)
cat > "$OUT/cells.py" <<'EOF'
import pya
ly = pya.Layout(); ly.read(gds)
open(out, "w").write("\n".join(sorted(c.name for c in ly.each_cell())) + "\n")
EOF
"$KLAYOUT" -b -r "$OUT/cells.py" -rd gds="$GDS" -rd out="$OUT/cells.txt" > "$OUT/cells.log" 2>&1 \
    || { echo "cell list failed ($OUT/cells.log)"; exit 2; }

JOBS="${ANTENNA_JOBS:-1}"
if [ "$JOBS" -gt 1 ] && [ -z "${STAGES:-}" ]; then STAGES="li1:met1 met2:met2 met3:met3 met4:met5"; fi
running=0
for st in ${STAGES:-li1:met5}; do
    f="${st%%:*}"; u="${st##*:}"
    echo "== antenna_chip.drc, stages $f to $u ($(date +%T))"
    # (each group's exit status in a file of its own: the groups may run side by side)
    ( timeout "$(( ${TIMEOUT_MIN:-90} * 60 ))" "$KLAYOUT" -b -r "$SD/antenna_chip.drc" -rd gds="$GDS" ${TOPOPT[@]+"${TOPOPT[@]}"} \
        -rd report="$OUT/antenna_${f}_${u}.lyrdb" -rd threads="${THREADS:-4}" -rd from="$f" -rd upto="$u" \
        > "$OUT/antenna_${f}_${u}.log" 2>&1; echo $? > "$OUT/antenna_${f}_${u}.rc" ) &
    running=$((running+1))
    if [ "$running" -ge "$JOBS" ]; then wait; running=0; fi
done
wait
for st in ${STAGES:-li1:met5}; do
    f="${st%%:*}"; u="${st##*:}"
    r="$(cat "$OUT/antenna_${f}_${u}.rc" 2>/dev/null || echo none)"
    [ "$r" = 0 ] || { echo "  stages $f to $u: klayout exit $r (see $OUT/antenna_${f}_${u}.log)"; rc=1; }
    grep -h -E "^ANTENNA_CHECK|^ANTENNA_CHIP" "$OUT/antenna_${f}_${u}.log"
    REPORTS+=("$OUT/antenna_${f}_${u}.lyrdb"); LOGS+=(--log "$OUT/antenna_${f}_${u}.log")
done
echo "== all stage groups ended ($(date +%T); $JOBS at a time)"
else
    # the earlier run's reports, whatever its stage groups were (the judge requires every
    # check of the deck in the logs, so a group that is missing or was cut short fails)
    for r in "$OUT"/antenna_*_*.lyrdb; do
        [ -s "$r" ] || { echo "ANTENNA_JUDGE_ONLY=1: no report antenna_<from>_<upto>.lyrdb in $OUT"; exit 2; }
        REPORTS+=("$r"); LOGS+=(--log "${r%.lyrdb}.log")
        if [ -f "${r%.lyrdb}.rc" ] && [ "$(cat "${r%.lyrdb}.rc")" != 0 ]; then echo "  $(basename "$r"): its KLayout run ended with $(cat "${r%.lyrdb}.rc")"; rc=1; fi
    done
    echo "== judged again, no KLayout run: ${#REPORTS[@]} report(s) of an earlier run in $OUT ($(date +%T))"
fi
# The memory blocks against a factor of their limit (the judge's --memory-limit-factor): the
# criterion of the hardened chip is 2, "every block within twice the limit", for which the
# instruction memory went onto the released 512-word block. It is ON, at 2, for every layout
# (one rule, whatever this tree's config.tcl or the database says of the block: a layout
# with the repository's block, build 7's arrangement, does not meet it and fails here).
# MEMORY_LIMIT_FACTOR=<f> sets another factor; MEMORY_LIMIT_FACTOR=none reports only, and
# chain_verdict.sh then does not pass the step.
MLF="${MEMORY_LIMIT_FACTOR:-2}"
[ "$MLF" = none ] && MLF=""
echo "run_antenna_chip.sh: memory blocks' limit factor: ${MLF:-not judged (reported only: MEMORY_LIMIT_FACTOR=none)}"
python3 "$SD/antenna_chip_judge.py" ${ANTENNA_JUDGE_ARGS:-} --cells "$OUT/cells.txt" "${REPORTS[@]}" "${LOGS[@]}" \
    ${MLF:+--memory-limit-factor "$MLF"} | tee "$OUT/antenna_chip.txt"
[ "${PIPESTATUS[0]}" -eq 0 ] && [ $rc -eq 0 ]
