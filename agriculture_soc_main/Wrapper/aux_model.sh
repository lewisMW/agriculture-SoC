#!/bin/bash
# aux_model.sh <bench binary> <work dir>: the bench of the improved macros'
# control bits built on the macros' own models (make aux2nd-model).
#   1. as it is, with its calibration test (+aux_cal: AUX-8, a calibration in
#      place with the zero bit set): the bench must end with 0 failed, and the
#      model must not have printed "sar_macro_model: ERROR" (a sampling with
#      both enables or with neither; a lift moved inside its sampling window);
#   2. with the model's zero pin dead (+sar_macro_zero_dead): the bench must
#      FAIL (a zero conversion no longer reads mid-scale).
#   3. (third argument 1: the bench built with AUX_ZG, sar_macro_zg on both
#      converters) the run 1 has +aux_cm as well (AUX-10: a zero at ground needs
#      the lift); and with the model's lift pins dead (+sar_macro_lift_dead) the
#      bench must FAIL (the zero at ground misses its decisions without the lift).
# Writes model_run.log, model_dead.log (and model_liftdead.log) into <work dir>.
BIN="$1"; W="$2"; ZG="${3:-0}"
ok=1
CM=; [ "$ZG" = 1 ] && CM=+aux_cm
"$BIN" +aux_cal $CM > "$W/model_run.log" 2>&1
grep -E '^(---|INFO|FAIL|=== )|sar_macro_model: ERROR' "$W/model_run.log" | cut -c1-220
if ! grep -q '^=== SENS-2ND-AUX: [0-9]* PASSED, 0 FAILED ===' "$W/model_run.log"; then
    echo "aux2nd-model: the bench fails on the macros' own models"; ok=0
fi
if grep -q 'sar_macro_model: ERROR' "$W/model_run.log"; then
    echo "aux2nd-model: the model reports a sampling with both enables or with neither"; ok=0
fi
"$BIN" +aux_cal $CM +sar_macro_zero_dead > "$W/model_dead.log" 2>&1
s="$(grep '^=== SENS-2ND-AUX' "$W/model_dead.log" | tail -1)"
if grep -q '^=== SENS-2ND-AUX: [0-9]* PASSED, 0 FAILED ===' "$W/model_dead.log"; then
    echo "aux2nd-model: NOT DETECTED: with the model's zero pin dead the bench still passes"; ok=0
else
    echo "aux2nd-model: with the model's zero pin dead the bench FAILS as it must: ${s:-no summary line}"
    grep -m3 '^FAIL' "$W/model_dead.log" | cut -c1-200 | sed 's/^/    /'
fi
if [ "$ZG" = 1 ]; then
    "$BIN" +aux_cal $CM +sar_macro_lift_dead > "$W/model_liftdead.log" 2>&1
    s="$(grep '^=== SENS-2ND-AUX' "$W/model_liftdead.log" | tail -1)"
    if grep -q '^=== SENS-2ND-AUX: [0-9]* PASSED, 0 FAILED ===' "$W/model_liftdead.log"; then
        echo "aux2nd-model: NOT DETECTED: with the model's lift pins dead the bench still passes"; ok=0
    else
        echo "aux2nd-model: with the model's lift pins dead the bench FAILS as it must: ${s:-no summary line}"
        grep -m3 '^FAIL' "$W/model_liftdead.log" | cut -c1-200 | sed 's/^/    /'
    fi
fi
[ $ok = 1 ] || exit 1
if [ "$ZG" = 1 ]; then
    echo "aux2nd-model: on the macros' own models the bench passes, and fails with the zero pin dead and with the lift pins dead (the combined macro on both converters): all as they must"
else
    echo "aux2nd-model: on the macros' own models the bench passes, and fails with the zero pin dead: both as they must"
fi
