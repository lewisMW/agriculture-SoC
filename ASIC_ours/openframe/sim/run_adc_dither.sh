#!/bin/bash
# =====================================================================
# run_adc_dither.sh -- the firmware accuracy helpers (../sw/sensing_adc.h) on the
# four-converter chip: ../sw/testcodes/of_adc_dither, with the macros' behavioural
# model in its external-input mode driven by of_adc_input_mon_gl.sv (the inputs
# from the peripheral's amux register, and a watch on every converter's trim pins).
#
# Usage: ./run_adc_dither.sh <run_dir> [<netlist_dir>]
#   Without <netlist_dir>: the wrapper's RTL. With it: that gate netlist
#   (write_sim_netlist.tcl's output; unit delay), as run_gl_sim.sh runs one.
# The model is set as the extracted macros measured: the core's trim law at
# 2.1 mV a unit (+sar_macro_trim_law=1 +sar_macro_vtrim_unit=2.1e-3, explicit, so
# the run does not depend on the model's default) and a gain of +1.46 %
# (+sar_macro_cpar=0.0146); converter 3 gets a +45 mV comparator offset, beyond
# the trim's range.
# PASS needs BOTH the program's "TEST PASSED" (run_gl_sim.sh's verdict) AND the
# trim watch's "[TRIMMON] every trim bit of every converter seen at 0 and at 1:
# YES": the program's own checks miss most single trim bits held at 0 or 1 (18 of
# 20 on converter 1 of build 7's netlist), the watch sees every one.
# NEG=1: the negative control, a trim that moves nothing (+sar_macro_vtrim_unit=0):
# the dithered mean can then not resolve the quarter-LSB step, and the run must
# FAIL (exits 0 only if it does).
# Exits 0 on PASS, 1 on FAIL, 2 when nothing ran.
# =====================================================================
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 1 ] || { sed -n '2,24p' "$0"; exit 2; }
UNIT=2.1e-3; [ -n "${NEG:-}" ] && UNIT=0
NET="${2:--}"
if [ "$NET" = - ]; then export RTL=1; else unset RTL; fi
export SMALL_SW=1
export MAKE_ARGS="PROJ_SW_DIR=$(cd "$SD/../sw/testcodes" && pwd) ${MAKE_ARGS:-}"
export TIMEOUT_NS="${TIMEOUT_NS:-40000000}"
export XRUN_OPTS="${XRUN_OPTS:-} $SD/of_adc_input_mon_gl.sv -top of_adc_input_mon_gl +sar_macro_mode=3 +sar_macro_trim_law=1 +sar_macro_vtrim_unit=$UNIT +sar_macro_cpar=0.0146 +of_adc_vos3=0.045"
"$SD/run_gl_sim.sh" "$NET" "$1" of_adc_dither
rc=$?
RL="$(cd "$1" && pwd)/of_adc_dither/logs/run_of_adc_dither.log"
[ -f "$RL" ] || { echo "    no run log: nothing ran"; exit 2; }
grep -a -E "^\[TRIMMON\] (adc[0-9] trim|every)" "$RL" | head -12 | sed 's/^/    /'
if ! grep -a -q "^\[TRIMMON\] every trim bit of every converter seen at 0 and at 1: YES" "$RL"; then
    echo "    ERROR: the trim watch did not see every trim pin bit of every converter at 0 and at 1"
    [ $rc -eq 0 ] && rc=1
fi
if [ -n "${NEG:-}" ]; then
    [ $rc -ne 0 ] && { echo "NEGATIVE CONTROL: failed, as it must"; exit 0; }
    echo "NEGATIVE CONTROL: passed with a trim that moves nothing: the test cannot fail"; exit 1
fi
exit $rc
