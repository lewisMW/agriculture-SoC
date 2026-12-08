#!/bin/bash
# equiv2nd_run.sh <build dir> <tag> <ops> <seed>...: runs the four equivalence
# benches "make equiv2nd" has built (the first peripheral's wrapper as uut, the
# second's as uut_x) and prints one line per run and a verdict.
# A run passes when the bench's own checks pass and it ends with
# "EQUIV: <n> comparisons, 0 mismatches".
D="$1"; TAG="$2"; OPS="$3"; shift 3
np=0; nf=0
RUNS="${TAG}_dir ${TAG}_rand"
for s in "$@"; do RUNS="$RUNS ${TAG}_long:$s ${TAG}_long16n2:$s"; done
for r in $RUNS; do
    b="${r%%:*}"; s="${r#*:}"; a=""
    [ "$s" = "$r" ] || a="+seed=$s +ops=$OPS"
    log="run_wrap_${b}_${s}.log"
    "$D/obj_$b/V$b" $a > "$log" 2>&1
    e="$(grep -E '^EQUIV: ' "$log" | tail -1)"; o="$(grep -E '^=== ' "$log" | tail -1)"
    echo "$r: $o $e"
    if echo "$e" | grep -q ' 0 mismatches' && ! echo "$o" | grep -qE ' [1-9][0-9]* FAILED' &&
       ! grep -qE '^(EQUIV MISMATCH|FAIL)' "$log"; then
        np=$((np+1))
    else
        nf=$((nf+1)); grep -m3 -E '^(EQUIV MISMATCH|FAIL)' "$log" | cut -c1-200
    fi
done
echo "=== WRAP-EQUIV2ND: $np PASSED, $nf FAILED ==="
[ "$nf" = 0 ]
