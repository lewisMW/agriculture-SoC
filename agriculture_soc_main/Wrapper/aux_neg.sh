#!/bin/bash
# aux_neg.sh <make> <work dir> <adc>: negative controls of the bench of the
# improved macros' control bits (make aux2nd-neg). <adc> is the second
# peripheral's ADC logic as "make aux2nd" builds it. Each case copies it,
# changes one thing with sed, checks that the text did change, builds
# sens_2nd_aux_tb on the copy and expects the bench to FAIL. Writes only into
# <work dir>.
# A fourth argument 1: the ADC logic written with sar_macro_zg on both converters
# (three control bits each: converter 1's lift is aux[5:4]); the six cases are
# made on it, and five more on the third bit of each converter.
MAKE_CMD="$1"; W="$2"; ADC="$3"; ZG="${4:-0}"
set -u
mkdir -p "$W"
np=0; nt=0
one() {
    local name="$1" expr="$2" what="$3" d s nfail
    nt=$((nt+1))
    d="$W/$name"; mkdir -p "$d"
    sed "$expr" "$ADC" > "$d/adc.v"
    if cmp -s "$d/adc.v" "$ADC"; then echo "aux2nd-neg $name: the sed changed nothing (the line moved?)"; return; fi
    $MAKE_CMD --no-print-directory aux2nd-run AUX_ZG="$ZG" AUX_ADC="$d/adc.v" AUX_TAG="wrap_aux2nd_neg${ZG}_$name" > "$d/run.log" 2>&1
    s="$(grep -E '^=== SENS-2ND-AUX: ' "$d/run.log" | tail -1)"
    nfail="$(echo "$s" | sed -n 's/.* \([0-9][0-9]*\) FAILED.*/\1/p')"
    if [ -n "$nfail" ] && [ "$nfail" -gt 0 ]; then
        np=$((np+1)); echo "aux2nd-neg $name ($what): the bench FAILS as it must: $s"
        grep -m2 -E '^FAIL' "$d/run.log" | cut -c1-220 | sed 's/^/    /'
    else
        echo "aux2nd-neg $name ($what): NOT DETECTED: ${s:-no summary line, see $d/run.log}"
    fi
}
one nohold   's/{NADC{en & ~aux_hold}}/{NADC{en}}/' \
    "a start is not held back while a changed bit has not been taken"
one anytime  's/end else if (inst_wait\[0\]) begin/end else begin/' \
    "converter 0 takes its zero bit on any ADC clock edge, not only while it waits"
one wires    's/inst_sample\[0\] & afe0_selp;/inst_sample[0] \& ~afe0_zero;/;s/inst_sample\[0\] & afe0_selz;/inst_sample[0] \& afe0_zero;/' \
    "samplep and samplez made by gates from sample and the register bit itself"
one noact    's/assign aux_pend\[0\] = inst_act\[0\] & ((afe0_selz/assign aux_pend[0] = ((afe0_selz/' \
    "a converter that is not active still holds the others up"
if [ "$ZG" = 1 ]; then L1='aux\[5:4\]'; L1R='aux[5:4]'; else L1='aux\[3:2\]'; L1R='aux[3:2]'; fi
one liftwire "s/\\.lift      (afe1_lift),/.lift      ($L1R),/" \
    "the lift pins wired to the register bits"
one liftany  "s/else if (inst_wait\\[1\\])  afe1_lift <= $L1;/else afe1_lift <= $L1R;/" \
    "converter 1 takes its lift bits on any ADC clock edge"
if [ "$ZG" = 1 ]; then
one liftwire0 's/\.lift      (afe0_lift),/.lift      (aux[2:1]),/' \
    "converter 0's lift pins wired to the register bits"
one liftany0 's/else if (inst_wait\[0\])  afe0_lift <= aux\[2:1\];/else afe0_lift <= aux[2:1];/' \
    "converter 0 takes its lift bits on any ADC clock edge"
one nolifthold0 's/                                         | (afe0_lift != aux\[2:1\]));/                                         );/' \
    "converter 0 does not hold the start while its lift bits are not taken (only its zero does)"
one anytime1 's/end else if (inst_wait\[1\]) begin/end else begin/' \
    "converter 1 takes its zero bit on any ADC clock edge"
one zero1bit 's/wire afe1_zero = aux\[3\];/wire afe1_zero = aux[4];/' \
    "converter 1's zero taken from one of its lift bits, not from bit 10"
fi
echo "=== SENS-2ND-AUX-NEG: $np of $nt changed designs FAILED the bench ==="
[ "$np" = "$nt" ]
