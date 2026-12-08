#!/usr/bin/env bash
# =====================================================================
# chain_verdict.sh -- the verdict of a sign-off chain run (run_chain.sh's <out>): every
# step that must pass, by its exit status in <out>/status AND by the pass mark in its
# output (a tool that ends with status 0 without having judged cannot pass), and what
# has not run yet. (The marks are those of this tree's scripts: a run made by an older
# tree's chain lacks the newer ones and is told so.)
#
#   ./chain_verdict.sh <out> [--before-submission]
#
# Steps that must pass (the name is the one in <out>/status and of <out>/<name>.out):
#   config stream census lvs porttie lvsfull antenna macrogds antchip scan rom reset
#   adcscan lec sta sampleedges sigreff iranalog io drcclass fillclass
# config is the head of every run_chain.sh (the build's own records agree); census must
# have judged the memories against those records; antchip must have applied a memory
# limit factor of at most 2 (a run with MEMORY_LIMIT_FACTOR=none does not pass here).
# drc and fill themselves end with status 1 on every build (the standard-cell library's
# own two rules): their verdicts are drcclass and fillclass. io is required for its one
# judged line, the flash round trip within the board's period (on a chip without the flash
# read block the same two pins are port pins and the line is there all the same).
# lvs and lvsfull must also say LVS_STAMPING: PASS (lvs_stamping.py: the extraction joined
# no two nets through a well or the substrate; the comparison's MATCH does not show that).
# run_lvs.sh prints the line; for a chain whose own run_lvs.sh is older, the step lvsjudge
# of this tree's run_chain.sh reads the runs' summaries and adds it to their outputs.
# sampleedges is the end of sampling at the macros with the zero on the input side: PASS,
# or NONE on a build that has no such macro.
# ffscan (the flip-flop memories on or off the scan chains as the build's records say, run
# by the scan step of a tree that has ffscan_struct_check.py) COUNTS WHEN IT RAN, the same way.
# fillmacros (the fill inside the ADC macros' boxes, run by the fill step of a tree that has
# fill_in_macros.py) COUNTS WHEN IT RAN: its line must be FILL_IN_MACROS: PASS; a chain whose
# own scripts are older has no such step and is not incomplete for it.
# atpg and cfprj are reported and not required. --before-submission requires only the steps without which nothing
# may be sent (not: antchip's last stages if still running, fill/fillclass, lvsfull,
# atpg), and names the others as owed: see ../README.md, "The chain in lanes".
# Prints one line per step and CHAIN: PASS, FAIL or INCOMPLETE; exit 0 only on PASS.
# =====================================================================
set -uo pipefail
[ $# -ge 1 ] || { sed -n '2,27p' "$0"; exit 2; }
O="${1%/}"; MODE="${2:-}"
[ -f "$O/status" ] || { echo "no $O/status"; exit 2; }
# step : pass mark (extended regular expression) in <out>/<step>.out
MARKS='config:^BUILD_CONFIG: PASS
stream:^RESULT +PASS
census:^memories expected, from the build.s records&&^CENSUS: PASS
lvs:^Run Result +: MATCH&&^RESULT PASS&&^LVS_STAMPING: PASS
porttie:^RESULT PASS
lvsfull:^Run Result +: MATCH&&^LVS_STAMPING: PASS
antenna:^ANTENNA_ADC: PASS
macrogds:^ADC_MACRO_GDS: PASS
antchip:^memory blocks: the limit factor (2\.00|[01]\.[0-9]+) applied&&^ANTENNA_CHIP_JUDGE: PASS
scan:^SCAN_CHECK: PASS$
rom:^ROMCHECK words=[0-9]+ mismatches=0 x=0$
reset:^RESET_STRUCT PASS
adcscan:^ADC_SCAN: PASS$
lec:^lec1: PASS&&^lec2: PASS
sta:^gates +[0-9]+ comparator
sampleedges:^ADC_EDGES: (PASS|NONE)
sigreff:^SIGNAL_REFF: PASS
iranalog:^IR_ANALOG: PASS
io:^FLASH_ROUND_TRIP: PASS
drcclass:^DRC_CLASSES: PASS
fillclass:^DRC_CLASSES: PASS'
LATER=" lvsfull fillclass "
bad=0; missing=0; owed=""
while IFS=: read -r s mark; do
    line=$(grep -E "^(STEP )?$s rc=" "$O/status" | tail -1)
    later=0; [ "$MODE" = --before-submission ] && [[ "$LATER" == *" $s "* ]] && later=1
    if [ -z "$line" ]; then
        if grep -q "^STEP $s START" "$O/status"; then what="RUNNING"; else what="NOT RUN"; fi
        if [ $later = 1 ]; then owed="$owed $s"; echo "  $s: $what (may end after the submission)"; else missing=$((missing+1)); echo "  $s: $what"; fi
        continue
    fi
    rc=$(echo "$line" | sed -E 's/.*rc=([0-9]+).*/\1/')
    if [ "$rc" != 0 ]; then
        bad=$((bad+1)); echo "  $s: FAIL (rc=$rc)  $(tail -1 "$O/$s.out" 2>/dev/null | cut -c1-150)"
    else
        # every mark of the step (separated by &&) must be in its output
        nomark=""; rest="$mark"
        while [ -n "$rest" ]; do
            one="${rest%%&&*}"; [ "$one" = "$rest" ] && rest="" || rest="${rest#*&&}"
            grep -a -q -E "$one" "$O/$s.out" 2>/dev/null || nomark="$one"
        done
        if [ -n "$nomark" ]; then
            bad=$((bad+1)); echo "  $s: FAIL (rc=0 but no pass mark /$nomark/ in $s.out)"
        else
            echo "  $s: pass  $(grep -a -E "${mark##*&&}" "$O/$s.out" | tail -1 | cut -c1-150)"
        fi
    fi
done <<< "$MARKS"
# the scan step's second verdict
if grep -q "^STEP scan rc=0" "$O/status" && ! grep -q "^SCAN_MEMBERSHIP: PASS" "$O/scan.out" 2>/dev/null; then
    bad=$((bad+1)); echo "  scan: FAIL (no SCAN_MEMBERSHIP: PASS)"; fi
# two steps that count when they ran (a chain whose own scripts are older has neither):
# the fill inside the ADC macros' boxes, and the memories' scan switch
for sm in "fillmacros:^FILL_IN_MACROS: PASS:the fill step of this chain's scripts has no fill_in_macros.py, or fill has not ended" \
          "ffscan:^FFSCAN_STRUCT: PASS\$:the scan step of this chain's scripts has no ffscan_struct_check.py, or scan has not ended"; do
    s="${sm%%:*}"; rest="${sm#*:}"; mark="${rest%:*}"; why="${rest##*:}"
    line=$(grep -E "^(STEP )?$s rc=" "$O/status" | tail -1)
    if [ -n "$line" ]; then
        if [[ "$line " == *"rc=0 "* ]] && grep -a -q -E "$mark" "$O/$s.out" 2>/dev/null; then
            echo "  $s: pass  $(grep -a -E "$mark" "$O/$s.out" | tail -1 | cut -c1-150)"
        else
            bad=$((bad+1)); echo "  $s: FAIL  $(grep -a -E "FAIL" "$O/$s.out" 2>/dev/null | tail -1 | cut -c1-150)"
        fi
    else
        echo "  ($s: not run: $why)"
    fi
done
for s in drc fill holdwhatif atpg atpgfull atpgadc cfprj; do
    line=$(grep -E "^STEP $s rc=" "$O/status" | tail -1)
    echo "  ($s: ${line:-not run}; not part of the verdict$( [ $s = drc ] && echo ': see drcclass'; [ $s = fill ] && echo ': see fillclass'))"
done
if [ $bad -gt 0 ]; then echo "CHAIN: FAIL ($bad step(s) failed, $missing not ended)"; exit 1; fi
if [ $missing -gt 0 ]; then echo "CHAIN: INCOMPLETE ($missing required step(s) not ended)"; exit 3; fi
echo "CHAIN: PASS$( [ -n "$owed" ] && echo " for a submission; still owed:$owed (and atpg)")"
