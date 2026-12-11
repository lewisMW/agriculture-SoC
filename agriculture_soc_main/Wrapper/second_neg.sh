#!/bin/bash
# second_neg.sh <make> <work dir> <wrapper> <adc> <split>: negative controls of
# the two-peripheral bench (make second-neg). Each case copies the second
# peripheral's three new files, changes one line of one of them with sed (or
# sets one bench parameter), checks that the line did change, builds
# sens_2nd_tb on the copies and expects the bench to FAIL: its summary line
# with failures, or an assertion that stops the run. Writes only into <work dir>.
MAKE_CMD="$1"; W="$2"; WRAP="$3"; ADC="$4"; SPLIT="$5"
set -u
mkdir -p "$W"
np=0; nt=0
# one case: name, file (wrap, adc, split or none), sed expression, bench parameters, what it is
one() {
    local name="$1" file="$2" expr="$3" gen="$4" what="$5" d t o s nfail
    nt=$((nt+1))
    d="$W/$name"; mkdir -p "$d"
    cp "$WRAP" "$d/wrap.v"; cp "$ADC" "$d/adc.v"; cp "$SPLIT" "$d/split.v"
    case "$file" in
        wrap)  t="$d/wrap.v";  o="$WRAP" ;;
        adc)   t="$d/adc.v";   o="$ADC" ;;
        split) t="$d/split.v"; o="$SPLIT" ;;
        none)  t=""; o="" ;;
    esac
    if [ -n "$t" ]; then
        sed -i "$expr" "$t"
        if cmp -s "$t" "$o"; then echo "second-neg $name: the sed changed nothing (the line moved?)"; return; fi
    fi
    $MAKE_CMD --no-print-directory second SEC_WRAP="$d/wrap.v" SEC_ADC="$d/adc.v" SEC_SPLIT="$d/split.v" \
        SEC_TAG="wrap_2nd_neg_$name" SEC_G="$gen" > "$d/run.log" 2>&1
    s="$(grep -E '^=== SENS-2ND: ' "$d/run.log" | tail -1)"
    nfail="$(echo "$s" | sed -n 's/.* \([0-9][0-9]*\) FAILED.*/\1/p')"
    if [ -n "$nfail" ] && [ "$nfail" -gt 0 ]; then
        np=$((np+1)); echo "second-neg $name ($what): the bench FAILS as it must: $s"
        grep -m2 -E '^FAIL' "$d/run.log" | cut -c1-220 | sed 's/^/    /'
    elif [ -z "$s" ] && grep -q 'Assertion failed' "$d/run.log"; then
        np=$((np+1)); echo "second-neg $name ($what): the bench FAILS as it must: an assertion stops the run"
        grep -m1 'Assertion failed' "$d/run.log" | cut -c1-220 | sed 's/^/    /'
    else
        echo "second-neg $name ($what): NOT DETECTED: ${s:-no summary line, see $d/run.log}"
    fi
}
one pairs  adc   's/(vinp\[1\]),            \/\/ pair 1: a pair of its own/(vinp[0]),/;s/^                \.vn        (vinn\[1\]),$/                .vn        (vinn[0]),/' "" \
    "converter 1 of the second peripheral on converter 0's input pair"
one window split 's/wire sel_b = (PADDR\[ADDR_WIDTH-1:12\] == .*$/wire sel_b = PADDR[12];/' "" \
    "the second peripheral selected by one address bit: it answers in eight windows"
one mux    split 's/assign PRDATA  = sel_b ? PRDATA_B  : PRDATA_A;/assign PRDATA  = sel_b ? PRDATA_A  : PRDATA_B;/' "" \
    "read data taken from the wrong peripheral"
one ready  split 's/assign PREADY  = sel_b ? PREADY_B  : PREADY_A;/assign PREADY  = PREADY_A;/' "" \
    "the second peripheral's wait states not passed to the bridge"
one readya split 's/assign PREADY  = sel_b ? PREADY_B  : PREADY_A;/assign PREADY  = sel_b ? PREADY_B  : 1'"'"'b1;/' "" \
    "the first peripheral's wait states not passed to the bridge"
one enable split 's/assign PENABLE_B = PENABLE \& sel_b;/assign PENABLE_B = PENABLE;/' "" \
    "the second peripheral shown the enable of every access"
one enreset none "" "-GEN_RESET=3" \
    "the second peripheral's converters enabled at reset"
echo "=== SENS-2ND-NEG: $np of $nt changed designs FAILED the bench ==="
[ "$np" = "$nt" ]
