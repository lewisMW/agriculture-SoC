#!/bin/bash
# =====================================================================
# run_adc_dither.sh -- the firmware accuracy helpers (../sw/sensing_adc.h) on the
# four-converter chip's RTL: ../sw/testcodes/of_adc_dither, with the macros'
# behavioural model in its external-input mode driven by of_adc_input_mon.sv.
#
# Usage: ./run_adc_dither.sh <run_dir>
# The model is set as the extracted macros measured: the core's trim law at
# 2.1 mV a unit (+sar_macro_trim_law=1 +sar_macro_vtrim_unit=2.1e-3, explicit, so
# the run does not depend on the model's default) and a gain of +1.46 %
# (+sar_macro_cpar=0.0146); converter 3 gets a +45 mV comparator offset, beyond
# the trim's range.
# NEG=1: the negative control, a trim that moves nothing (+sar_macro_vtrim_unit=0):
# the dithered mean can then not resolve the quarter-LSB step, and the run must
# FAIL (exits 0 only if it does).
# Exits as run_gl_sim.sh does (0 = TEST PASSED).
# =====================================================================
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 1 ] || { sed -n '2,19p' "$0"; exit 2; }
UNIT=2.1e-3; [ -n "${NEG:-}" ] && UNIT=0
export RTL=1 SMALL_SW=1
export MAKE_ARGS="PROJ_SW_DIR=$(cd "$SD/../sw/testcodes" && pwd) ${MAKE_ARGS:-}"
export TIMEOUT_NS="${TIMEOUT_NS:-40000000}"
export XRUN_OPTS="${XRUN_OPTS:-} $SD/of_adc_input_mon.sv -top of_adc_input_mon +sar_macro_mode=3 +sar_macro_trim_law=1 +sar_macro_vtrim_unit=$UNIT +sar_macro_cpar=0.0146 +of_adc_vos3=0.045"
"$SD/run_gl_sim.sh" - "$1" of_adc_dither
rc=$?
if [ -n "${NEG:-}" ]; then
    [ $rc -ne 0 ] && { echo "NEGATIVE CONTROL: failed, as it must"; exit 0; }
    echo "NEGATIVE CONTROL: passed with a trim that moves nothing: the test cannot fail"; exit 1
fi
exit $rc
