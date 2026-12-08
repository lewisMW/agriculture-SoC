#!/bin/bash
# aux_model.sh <bench binary> <work dir>: the bench of the improved macros'
# control bits built on the macros' own models (make aux2nd-model).
#   1. as it is, with its calibration test (+aux_cal: AUX-8, a calibration in
#      place with the zero bit set): the bench must end with 0 failed, and the
#      model must not have printed "sar_macro_model: ERROR" (a sampling with
#      both enables or with neither; a lift moved inside its sampling window);
#   2. with the model's zero pin dead (+sar_macro_zero_dead): the bench must
#      FAIL (a zero conversion no longer reads mid-scale).
# Writes model_run.log and model_dead.log into <work dir>.
BIN="$1"; W="$2"
ok=1
"$BIN" +aux_cal > "$W/model_run.log" 2>&1
grep -E '^(---|INFO|FAIL|=== )|sar_macro_model: ERROR' "$W/model_run.log" | cut -c1-220
if ! grep -q '^=== SENS-2ND-AUX: [0-9]* PASSED, 0 FAILED ===' "$W/model_run.log"; then
    echo "aux2nd-model: the bench fails on the macros' own models"; ok=0
fi
if grep -q 'sar_macro_model: ERROR' "$W/model_run.log"; then
    echo "aux2nd-model: the model reports a sampling with both enables or with neither"; ok=0
fi
"$BIN" +aux_cal +sar_macro_zero_dead > "$W/model_dead.log" 2>&1
s="$(grep '^=== SENS-2ND-AUX' "$W/model_dead.log" | tail -1)"
if grep -q '^=== SENS-2ND-AUX: [0-9]* PASSED, 0 FAILED ===' "$W/model_dead.log"; then
    echo "aux2nd-model: NOT DETECTED: with the model's zero pin dead the bench still passes"; ok=0
else
    echo "aux2nd-model: with the model's zero pin dead the bench FAILS as it must: ${s:-no summary line}"
    grep -m3 '^FAIL' "$W/model_dead.log" | cut -c1-200 | sed 's/^/    /'
fi
[ $ok = 1 ] || exit 1
echo "aux2nd-model: on the macros' own models the bench passes, and fails with the zero pin dead: both as they must"
