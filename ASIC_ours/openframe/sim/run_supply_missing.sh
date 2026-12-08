#!/bin/bash
# =====================================================================
# run_supply_missing.sh -- the bench sees a missing ADC supply.
#
# Usage: ./run_supply_missing.sh <run_dir> [<netlist_dir>]
#   <netlist_dir>  given: the gate netlist (as run_gl_sim.sh); left out: the
#                  wrapper's RTL
#
# Two runs of adc_trigger_test (SMALL_SW=1), each with one of the ADC macros'
# supplies left out by the frame model (nanosoc_chip_pads_openframe.v):
#   1. OF_NO_VCCD2     vccd2 (the macros' vdda) not fitted: the board's jumper
#   2. OF_NO_ADC_VREF  nothing on pad 15, the reference
# with the macros' model told to carry on (+sar_macro_supply_nofatal: it
# reports the fault and drives X on latch_out instead of ending the run).
# Each run passes when the macros' model reports the supply fault
# ("sar_macro_model: ERROR ...", which run_gl_sim.sh turns into exit 1) and the
# test still ends without the simulation timing out: the chip does not hang
# on a converter without a supply. (Its codes are not checked: the model gives
# X where silicon gives 0 or 1.)
# Env: SUPPLY_CASES  the runs to make (default "OF_NO_VCCD2 OF_NO_ADC_VREF")
# Exit 0 only when every run made passes.
# =====================================================================
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 1 ] || { sed -n '2,21p' "$0"; exit 2; }
mkdir -p "$1"; RUN="$(cd "$1" && pwd)"
if [ -n "${2:-}" ]; then NET="$2"; else NET=-; export RTL=1; fi
RC=0
for case_ in ${SUPPLY_CASES:-OF_NO_VCCD2 OF_NO_ADC_VREF}; do
    case "$case_" in OF_NO_VCCD2|OF_NO_ADC_VREF) ;; *) echo "SUPPLY_CASES: OF_NO_VCCD2, OF_NO_ADC_VREF"; exit 2;; esac
    echo "--- $case_"
    SMALL_SW=1 XRUN_OPTS="${XRUN_OPTS:-} +define+$case_ +sar_macro_supply_nofatal" \
        "$SD/run_gl_sim.sh" "$NET" "$RUN/$case_" adc_trigger_test > "$RUN/$case_.out" 2>&1
    rc=$?
    RL="$RUN/$case_/adc_trigger_test/logs/run_adc_trigger_test.log"
    grep -a -m2 -E "sar_macro_model: ERROR|no end of test|Test (Passed|FAILED)" "$RL" 2>/dev/null | cut -c1-160 | sed 's/^/    /'
    if [ $rc != 0 ] && grep -a -q "sar_macro_model: ERROR" "$RL" 2>/dev/null && ! grep -a -q "no end of test" "$RL"; then
        echo "    pass: the missing supply is reported and the test ends"
    else
        echo "    FAIL: exit $rc; the fault must be reported and the run must end"; RC=1
    fi
done
[ $RC = 0 ] && echo "SUPPLY-MISSING: PASSED" || echo "SUPPLY-MISSING: FAILED"
exit $RC
