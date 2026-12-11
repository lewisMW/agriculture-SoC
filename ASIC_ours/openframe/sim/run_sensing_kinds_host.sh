#!/bin/bash
# run_sensing_kinds_host.sh <build dir>: sensing_kinds_host.c (sw/sensing_adc.h's constants by the second
# peripheral's macro kind, per converter) built for this host and run: on the header as committed, on the
# kinds 2/2, 4/4, 2/4 and 4/2, and three controls that must FAIL by name (the checks expecting sar_macro_zg4's
# figures on a header that says sar_macro_zg2, and the reverse; the first peripheral's floors of before 10 Dec
# expected). Last line "run_sensing_kinds_host: PASS" or FAIL.
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
B="${1:?build dir}"; mkdir -p "$B" || exit 2
CC="${CC:-gcc}"
v=PASS
one() {  # <tag> <want: pass|fail> [<the check a control must fail: K2 (default) or K3>] <cc flags...>
    local tag=$1 want=$2 chk=K2; shift 2
    case "${1:-}" in K[0-9]) chk=$1; shift;; esac
    "$CC" -O1 -Wall -Wno-unused-function -I"$SD/../sw" "$@" -o "$B/kinds_$tag" "$SD/sensing_kinds_host.c" || { echo "$tag: does not build"; v=FAIL; return; }
    "$B/kinds_$tag" > "$B/kinds_$tag.out" 2>&1; rc=$?
    if [ $want = pass ] && [ $rc = 0 ]; then echo "$tag: $(tail -1 "$B/kinds_$tag.out")"
    elif [ $want = fail ] && [ $rc = 1 ] && grep -q "^FAIL $chk " "$B/kinds_$tag.out"; then echo "$tag (control): FAILS as it must: $(grep -c '^FAIL' "$B/kinds_$tag.out") checks, the first: $(grep -m1 '^FAIL' "$B/kinds_$tag.out")"
    else echo "$tag: NOT AS IT MUST BE (exit $rc, want $want): $(tail -1 "$B/kinds_$tag.out")"; v=FAIL; fi
}
one committed pass
one zg2_zg2 pass -DSENSING_ADC_2ND_KIND0=2u -DSENSING_ADC_2ND_KIND1=2u
one zg4_zg4 pass -DSENSING_ADC_2ND_KIND0=4u -DSENSING_ADC_2ND_KIND1=4u
one zg2_zg4 pass -DSENSING_ADC_2ND_KIND0=2u -DSENSING_ADC_2ND_KIND1=4u
one zg4_zg2 pass -DSENSING_ADC_2ND_KIND0=4u -DSENSING_ADC_2ND_KIND1=2u
one neg_hdr2_expect4 fail -DSENSING_ADC_2ND_KIND0=2u -DSENSING_ADC_2ND_KIND1=2u -DEXPECT_KIND0=4 -DEXPECT_KIND1=4
one neg_hdr4_expect2 fail -DSENSING_ADC_2ND_KIND0=4u -DSENSING_ADC_2ND_KIND1=4u -DEXPECT_KIND0=2 -DEXPECT_KIND1=2
one neg_first_old fail K3 -DEXPECT_FIRST_OLD
echo "run_sensing_kinds_host: $v"
[ $v = PASS ]
