#!/bin/bash
# aux_model_neg.sh <make> <work dir>: a control for the lift on the macros' own
# models (make aux2nd-model-neg). <work dir>/src/sar_adc_2nd.v is the second
# peripheral's ADC logic as "make aux2nd-src" writes it. One line is changed
# with sed: the lift pins wired to the register bits, not to the flops that
# take them while the converter waits. "make aux2nd-model" on that text must
# FAIL, and the model of sar_macro_g must have printed its ERROR for a lift
# moved inside its sampling window. Writes only into <work dir>/mneg.
# Third argument 1 (sar_macro_zg on both converters, three bits each): converter
# 1's lift bits are aux[5:4], and converter 0's lift pins are wired as well.
MAKE_CMD="$1"; W="$2"; ZG="${3:-0}"
set -u
mkdir -p "$W/mneg"
if [ "$ZG" = 1 ]; then
    sed 's/\.lift      (afe1_lift),/.lift      (aux[5:4]),/;s/\.lift      (afe0_lift),/.lift      (aux[2:1]),/' \
        "$W/src/sar_adc_2nd.v" > "$W/mneg/sar_adc_2nd.v"
else
    sed 's/\.lift      (afe1_lift),/.lift      (aux[3:2]),/' "$W/src/sar_adc_2nd.v" > "$W/mneg/sar_adc_2nd.v"
fi
if cmp -s "$W/mneg/sar_adc_2nd.v" "$W/src/sar_adc_2nd.v"; then
    echo "aux2nd-model-neg: the sed changed nothing (the line moved?)"; exit 1
fi
if $MAKE_CMD --no-print-directory aux2nd-model AUX_ZG="$ZG" AUX_MODEL_ADC="$W/mneg/sar_adc_2nd.v" AUX_MODEL_TAG=wrap_aux2nd_model_neg$ZG \
       > "$W/mneg/run.log" 2>&1; then
    echo "aux2nd-model-neg: NOT DETECTED: with the lift pins wired to the register bits aux2nd-model still passes"; exit 1
fi
e="$(grep -m1 'sar_macro_model: ERROR.*lift' "$W/mneg/run.log" | cut -c1-200)"
if [ -z "$e" ]; then
    echo "aux2nd-model-neg: aux2nd-model fails, but the model printed no ERROR for the lift (see $W/mneg/run.log)"; exit 1
fi
echo "aux2nd-model-neg: with the lift pins wired to the register bits aux2nd-model FAILS as it must; the model says:"
echo "    $e"
grep -E '^=== SENS-2ND-AUX' "$W/mneg/run.log" | head -1 | sed 's/^/    /'
