#!/bin/bash
# aux_model_neg.sh <make> <work dir>: a control for the lift on the macros' own
# models (make aux2nd-model-neg). <work dir>/src/sar_adc_2nd.v is the second
# peripheral's ADC logic as "make aux2nd-src" writes it. One line is changed
# with sed: the lift pins wired to the register bits, not to the flops that
# take them while the converter waits. "make aux2nd-model" on that text must
# FAIL, and the model of sar_macro_g must have printed its ERROR for a lift
# moved inside its sampling window. Writes only into <work dir>/mneg.
MAKE_CMD="$1"; W="$2"
set -u
mkdir -p "$W/mneg"
sed 's/\.lift      (afe1_lift),/.lift      (aux[3:2]),/' "$W/src/sar_adc_2nd.v" > "$W/mneg/sar_adc_2nd.v"
if cmp -s "$W/mneg/sar_adc_2nd.v" "$W/src/sar_adc_2nd.v"; then
    echo "aux2nd-model-neg: the sed changed nothing (the line moved?)"; exit 1
fi
if $MAKE_CMD --no-print-directory aux2nd-model AUX_MODEL_ADC="$W/mneg/sar_adc_2nd.v" AUX_MODEL_TAG=wrap_aux2nd_model_neg \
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
