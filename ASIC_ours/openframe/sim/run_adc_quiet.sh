#!/bin/bash
# =====================================================================
# run_adc_quiet.sh -- ../sw/testcodes/of_adc_quiet on the chip's RTL: after a
# calibration trigger the trims read must be the calibration's result, which
# needs sensing_adc_convert() to wait until the SECOND calibration (the one the
# held enable starts, which status[3:2] does not show) has ended.
#
# Usage: ./run_adc_quiet.sh <run_dir>
# The models: equal inputs (+sar_macro_mode=2 +sar_macro_vdc=0) and a comparator
# offset (+sar_macro_vos=0.012), so a calibration ends away from the reset code.
# OF_ADC2ND=0|1 as run_gl_sim.sh takes it (unset: config.tcl's adc_2nd, 1 in this
# tree): with the second sensing peripheral its two converters are calibrated and
# read the same way; OF_ADC2ND=0 is the four-converter chip.
# OLD=1: the control, the program built with -DOF_ADC_QUIET_OLD (the trigger
# waited for by status idle only, as before): the run must FAIL on the program's
# own check (exits 0 only if it did).
# Exits as run_gl_sim.sh does (0 = TEST PASSED), or for OLD=1 as said.
# =====================================================================
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 1 ] || { sed -n '2,20p' "$0"; exit 2; }
export RTL=1 SMALL_SW=1
export MAKE_ARGS="PROJ_SW_DIR=$(cd "$SD/../sw/testcodes" && pwd) ${MAKE_ARGS:-}"
XO="+sar_macro_mode=2 +sar_macro_vdc=0 +sar_macro_vos=0.012"
[ -n "${OLD:-}" ] && export SW_DEFS="${SW_DEFS:-} OF_ADC_QUIET_OLD"
export XRUN_OPTS="${XRUN_OPTS:-} $XO"
"$SD/run_gl_sim.sh" - "$1" of_adc_quiet
rc=$?
RL="$(cd "$1" 2>/dev/null && pwd)/of_adc_quiet/logs/run_of_adc_quiet.log"
[ -f "$RL" ] && grep -a -E "^(1st|2nd) trimb|^  (first read|reads not)" "$RL" | sed 's/^/    fw: /'
if [ -n "${OLD:-}" ]; then
    if [ $rc -ne 0 ] && grep -a -q "TEST FAILED" "$RL" 2>/dev/null; then
        echo "NEGATIVE CONTROL (status idle only): failed, as it must"; exit 0
    fi
    echo "NEGATIVE CONTROL (status idle only): did not fail: the test cannot tell"; exit 1
fi
exit $rc
