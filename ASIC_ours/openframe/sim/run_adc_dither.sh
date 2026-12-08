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
# the trim's range, and converters 0, 1 and 2 offsets of their own inside it
# (-12, +6, +19 mV), so that each calibrates to its own trims: the program then
# prints "cal trimb 0x1F18120A" (one byte a converter), and the run FAILS on any
# other value: a converter's trims, comparator or lane crossed with another's
# changes it (with equal offsets, as before, converters 0 to 2 all read 0x0E and
# such a crossing passed). DITHER_SAME=1: the earlier equal offsets, no such check.
# PASS needs the program's "TEST PASSED" (run_gl_sim.sh's verdict), that
# calibration word, AND the trim watch's "[TRIMMON] every trim bit of every
# converter seen at 0 and at 1: YES": the program's own checks miss most single trim bits held at 0 or 1 (18 of
# 20 on converter 1 of build 7's netlist), the watch sees every one.
# NEG=1: the negative control, a trim that moves nothing (+sar_macro_vtrim_unit=0):
# the dithered mean can then not resolve the quarter-LSB step, and the run must
# FAIL (exits 0 only if it does).
# Exits 0 on PASS, 1 on FAIL, 2 when nothing ran.
# =====================================================================
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 1 ] || { sed -n '2,28p' "$0"; exit 2; }
UNIT=2.1e-3; [ -n "${NEG:-}" ] && UNIT=0
NET="${2:--}"
if [ "$NET" = - ]; then export RTL=1; else unset RTL; fi
export SMALL_SW=1
export MAKE_ARGS="PROJ_SW_DIR=$(cd "$SD/../sw/testcodes" && pwd) ${MAKE_ARGS:-}"
export TIMEOUT_NS="${TIMEOUT_NS:-40000000}"
VOS="+of_adc_vos0=-0.012 +of_adc_vos1=0.006 +of_adc_vos2=0.019"; CAL_WANT=0x1F18120A
[ -n "${DITHER_SAME:-}" ] && { VOS=""; CAL_WANT=; }
export XRUN_OPTS="${XRUN_OPTS:-} $VOS $SD/of_adc_input_mon_gl.sv -top of_adc_input_mon_gl +sar_macro_mode=3 +sar_macro_trim_law=1 +sar_macro_vtrim_unit=$UNIT +sar_macro_cpar=0.0146 +of_adc_vos3=0.045"
"$SD/run_gl_sim.sh" "$NET" "$1" of_adc_dither
rc=$?
RL="$(cd "$1" && pwd)/of_adc_dither/logs/run_of_adc_dither.log"
[ -f "$RL" ] || { echo "    no run log: nothing ran"; exit 2; }
grep -a -E "^\[TRIMMON\] (adc[0-9] trim|every)" "$RL" | head -12 | sed 's/^/    /'
if ! grep -a -q "^\[TRIMMON\] every trim bit of every converter seen at 0 and at 1: YES" "$RL"; then
    echo "    ERROR: the trim watch did not see every trim pin bit of every converter at 0 and at 1"
    [ $rc -eq 0 ] && rc=1
fi
if [ -n "$CAL_WANT" ] && [ -z "${NEG:-}" ]; then
    CAL="$(grep -a -o -m1 '^cal trimb 0x[0-9A-Fa-f]*' "$RL" | sed 's/^cal trimb //')"
    echo "    calibration of the four converters, each to its own offset: cal trimb ${CAL:-(not printed)}, wanted $CAL_WANT"
    if [ "$CAL" != "$CAL_WANT" ]; then
        echo "    ERROR: the converters' calibration codes are not their own (a converter's trims, comparator or lane crossed with another's?)"
        [ $rc -eq 0 ] && rc=1
    fi
fi
if [ -n "${NEG:-}" ]; then
    [ $rc -ne 0 ] && { echo "NEGATIVE CONTROL: failed, as it must"; exit 0; }
    echo "NEGATIVE CONTROL: passed with a trim that moves nothing: the test cannot fail"; exit 1
fi
exit $rc
