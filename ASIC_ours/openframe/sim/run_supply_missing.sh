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
# Two more cases for a chip whose second sensing peripheral has its own reference
# (pad 14; OF_HARDEN_ADC2ND from 9 Dec), each with the short program of
# of_adc2nd_test (both peripherals convert once) and the second peripheral on:
#   3. OF_NO_ADC_VREF2       nothing on pad 14: the second peripheral's two
#                            macros must report it, the first's four must not;
#   4. OF_NO_ADC_VREF_SPLIT  nothing on pad 15: the first's four must report it,
#                            the second's two must not.
# They prove the split of the two references: at gate level by the models' own
# supply check on the netlist's connections (the model's ERROR line names the
# macro), in an RTL run by the frame model's stand-in for the power plan
# ("[OPENFRAME] ERROR: ADC macro k ... reference pad n"), which shows only that
# the bench drives and checks both pads.
# Env: SUPPLY_CASES  the runs to make (default "OF_NO_VCCD2 OF_NO_ADC_VREF";
#                    the two above by name)
# Exit 0 only when every run made passes.
# =====================================================================
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 1 ] || { sed -n '2,36p' "$0"; exit 2; }
mkdir -p "$1"; RUN="$(cd "$1" && pwd)"
if [ -n "${2:-}" ]; then NET="$2"; else NET=-; export RTL=1; fi
RC=0
for case_ in ${SUPPLY_CASES:-OF_NO_VCCD2 OF_NO_ADC_VREF}; do
    case "$case_" in
        OF_NO_VCCD2|OF_NO_ADC_VREF) ;;
        OF_NO_ADC_VREF2|OF_NO_ADC_VREF_SPLIT)
            # which reference is left out, and the second peripheral's short program
            def=OF_NO_ADC_VREF2; [ "$case_" = OF_NO_ADC_VREF_SPLIT ] && def=OF_NO_ADC_VREF
            echo "--- $case_"
            [ "$NET" = - ] && export OF_ADC2ND=1
            SMALL_SW=1 SW_DEFS=OF_ADC2ND_QUICK TIMEOUT_NS=${TIMEOUT_NS:-40000000} \
                MAKE_ARGS="PROJ_SW_DIR=$(cd "$SD/../sw/testcodes" && pwd) ${MAKE_ARGS:-}" \
                XRUN_OPTS="${XRUN_OPTS:-} +define+$def +sar_macro_supply_nofatal" \
                "$SD/run_gl_sim.sh" "$NET" "$RUN/$case_" of_adc2nd_test > "$RUN/$case_.out" 2>&1
            rc=$?
            RL="$RUN/$case_/of_adc2nd_test/logs/run_of_adc2nd_test.log"
            if [ "$NET" = - ]; then     # RTL: the frame model's stand-in names the macro by number
                g1=$(grep -a -c -E '^\[OPENFRAME\] ERROR: ADC macro [0-3] .*reference pad 15' "$RL" 2>/dev/null)
                g2=$(grep -a -c -E '^\[OPENFRAME\] ERROR: ADC macro [45] .*reference pad 14' "$RL" 2>/dev/null)
            else                        # a netlist: the models' own supply check names the instance
                g2=$(grep -a "sar_macro_model: ERROR" "$RL" 2>/dev/null | grep -c "sensor2_wrapper")
                g1=$(grep -a "sar_macro_model: ERROR" "$RL" 2>/dev/null | grep -v "sensor2_wrapper" | grep -c "sensor_wrapper")
            fi
            echo "    reports: first peripheral's macros ${g1:-0}, second peripheral's ${g2:-0}"
            # the reported group must have reports, the other none
            if [ "$case_" = OF_NO_ADC_VREF2 ]; then hit=${g2:-0}; miss=${g1:-0}; else hit=${g1:-0}; miss=${g2:-0}; fi
            if [ $rc != 0 ] && [ "$hit" -ge 1 ] && [ "$miss" -eq 0 ] && ! grep -a -q "no end of test" "$RL" 2>/dev/null; then
                echo "    pass: the missing reference is reported for its own peripheral's macros only, and the test ends"
            else
                echo "    FAIL: exit $rc; the fault must be reported for the one peripheral and the run must end"; RC=1
            fi
            continue;;
        *) echo "SUPPLY_CASES: OF_NO_VCCD2, OF_NO_ADC_VREF, OF_NO_ADC_VREF2, OF_NO_ADC_VREF_SPLIT"; exit 2;;
    esac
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
