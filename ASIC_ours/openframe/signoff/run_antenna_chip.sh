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
#   THREADS=      KLayout threads (default 4)
#   TIMEOUT_MIN=  per run (default 90)
#   MEMORY_LIMIT_FACTOR=  a memory block's item over that many times its limit fails (the
#                 judge's --memory-limit-factor). Default: 2 when config.tcl has of_dffram512
#                 release (the hardened chip's criterion), else not judged; "none" = not judged.
#                 The judge prints each block's worst factor either way.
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
[ -e "$OUT" ] && mv "$OUT" "$OUT.prev-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$OUT"; OUT="$(cd "$OUT" && pwd)"
TOPOPT=(); [ -n "$TOP" ] && TOPOPT=(-rd "top=$TOP")

# the cells of the layout (a known block that is not in it is skipped)
cat > "$OUT/cells.py" <<'EOF'
import pya
ly = pya.Layout(); ly.read(gds)
open(out, "w").write("\n".join(sorted(c.name for c in ly.each_cell())) + "\n")
EOF
"$KLAYOUT" -b -r "$OUT/cells.py" -rd gds="$GDS" -rd out="$OUT/cells.txt" > "$OUT/cells.log" 2>&1 \
    || { echo "cell list failed ($OUT/cells.log)"; exit 2; }

REPORTS=(); LOGS=(); rc=0
for st in ${STAGES:-li1:met5}; do
    f="${st%%:*}"; u="${st##*:}"
    echo "== antenna_chip.drc, stages $f to $u ($(date +%T))"
    timeout "$(( ${TIMEOUT_MIN:-90} * 60 ))" "$KLAYOUT" -b -r "$SD/antenna_chip.drc" -rd gds="$GDS" ${TOPOPT[@]+"${TOPOPT[@]}"} \
        -rd report="$OUT/antenna_${f}_${u}.lyrdb" -rd threads="${THREADS:-4}" -rd from="$f" -rd upto="$u" \
        > "$OUT/antenna_${f}_${u}.log" 2>&1 || { echo "  klayout exit $? (see $OUT/antenna_${f}_${u}.log)"; rc=1; }
    grep -h -E "^ANTENNA_CHECK|^ANTENNA_CHIP" "$OUT/antenna_${f}_${u}.log"
    REPORTS+=("$OUT/antenna_${f}_${u}.lyrdb"); LOGS+=(--log "$OUT/antenna_${f}_${u}.log")
done
# The memory blocks against twice their limit (the judge's --memory-limit-factor): the
# criterion of the hardened chip, for which the instruction memory went onto the released
# 512-word block. So it is ON, at 2, whenever this tree's config.tcl has of_dffram512
# release, and reported only with the repository's block (build 7's arrangement, which
# does not meet it). MEMORY_LIMIT_FACTOR=<f> sets another factor, MEMORY_LIMIT_FACTOR=none
# reports only.
MLF="${MEMORY_LIMIT_FACTOR:-}"
if [ -z "$MLF" ] && [ "$("$SD/dffram512.sh" which 2>/dev/null)" = release ]; then MLF=2; fi
[ "$MLF" = none ] && MLF=""
echo "run_antenna_chip.sh: memory blocks' limit factor: ${MLF:-not judged (reported only)}"
python3 "$SD/antenna_chip_judge.py" ${ANTENNA_JUDGE_ARGS:-} --cells "$OUT/cells.txt" "${REPORTS[@]}" "${LOGS[@]}" \
    ${MLF:+--memory-limit-factor "$MLF"} | tee "$OUT/antenna_chip.txt"
[ "${PIPESTATUS[0]}" -eq 0 ] && [ $rc -eq 0 ]
