#!/bin/bash
# =====================================================================
# run_adc_clkdiv.sh -- the ADC clock divider at run-time settings other than the reset
# values: ../sw/testcodes/of_adc_clkdiv on the chip (RTL, or a gate netlist at unit
# delay or with its delays).
#
# Usage: ./run_adc_clkdiv.sh <netlist_dir | -> <run_dir> [sdf]
#   -             the wrapper's RTL;  <netlist_dir>: write_sim_netlist.tcl's output, as
#   run_gl_sim.sh takes it; sdf: with the netlist's delays at SDF_CORNER (slow, fast),
#   the testbench's clock then 50 ns, and the program built without the slowest
#   setting (255, 255), which does not fit a run with delays.
# The program writes adc_clkdiv / adc_samplediv = (4, 8) (16, 0) (32, 32) (5, 9) (2, 2)
# (255, 255) in turn and converts once at each; the models get one DC input for every
# converter (+sar_macro_mode=2 +sar_macro_vdc=$VDC, default 0.25 V), so every setting must
# give the reset pair's word (the program checks it), and every lane is held against
# its converter's own code (adc_lane_check.py, by run_gl_sim.sh). The glitch monitor
# (adc_glitch_mon.sv) logs every conversion (+glitch_conv_log): adc_clkdiv_check.py then
# requires each setting's comparator clock high for exactly adc_clkdiv clock periods and
# its sampling 2 x adc_samplediv periods, in the order written, on every converter, and
# prints what it measured. run_gl_sim.sh fails the run on any runt (< 5 ns), X/Z or
# control change while the comparator clock is high.
# A chip with the second sensing peripheral (OF_ADC2ND=1, RTL; the runner then sets
# BOARD=1 and the define, as run_adc2nd.sh): its divider is set to OTHER values than
# the first's, (5, 9) against (16, 8), and each peripheral's clock must follow its own.
# With delays (sdf): the program's short list, of_adc_clkdiv_short (the same program
# with OF_ADC_CLKDIV_SHORT: build 7's run_gl_sim.sh passes no defines), (4, 8) (16, 0) (5, 9) (2, 2) (the two
# longest, (32, 32) and (255, 255), are left to the runs without delays: a run with
# delays simulates about 1 us of chip time a second), and the pulse widths judged
# within TOL_NS = 2 ns (a routed clock's rise and fall delays differ); the checker
# also reports per setting the shortest comparator-clock pulse and the least distance
# of the control words, sample and the trims to the clock's edges (the monitor's
# per-conversion fields).
# CLKDIV_TEST=<program>: of_adc_clkdiv or of_adc_clkdiv_short in place of the default.
# RUNT_NS=<ns>: the glitch monitor's runt limit (the control: above the fastest
# setting's half period the run must FAIL on runts).
# Exits 0 when the program passed, the lanes and the glitch monitor passed and the
# divider check passed.
# =====================================================================
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 2 ] || { sed -n '2,30p' "$0"; exit 2; }
NET="$1"; RD="$2"; shift 2
if [ "$NET" = - ]; then export RTL=1; else unset RTL; fi
export SMALL_SW=1
export MAKE_ARGS="PROJ_SW_DIR=$(cd "$SD/../sw/testcodes" && pwd) ${MAKE_ARGS:-}"
T=${CLKDIV_TEST:-of_adc_clkdiv}; case " $* " in *" sdf "*) T=${CLKDIV_TEST:-of_adc_clkdiv_short}; export TOL_NS="${TOL_NS:-2}";; esac
XO="+sar_macro_mode=2 +sar_macro_vdc=${VDC:-0.25} +glitch_conv_log"
[ -n "${RUNT_NS:-}" ] && XO="$XO +glitch_runt_ns=$RUNT_NS"
if [ "${OF_ADC2ND:-0}" = 1 ]; then export BOARD=1; XO="$XO +define+OF_HARDEN_ADC2ND"; fi
case " $* " in *" sdf "*) export XRUN_OPTS="${XRUN_OPTS:--nonotifier} $XO";; *) export XRUN_OPTS="${XRUN_OPTS:-} $XO";; esac
"$SD/run_gl_sim.sh" "$NET" "$RD" $T "$@"
rc=$?
RL="$(cd "$RD" 2>/dev/null && pwd)/$T/logs/run_$T.log"
[ -f "$RL" ] || { echo "    no run log: nothing ran"; exit 2; }
PER=20; case " $* " in *" sdf "*) PER=$(( 2 * ${CLK_HALF_NS:-25} ));; *) [ -n "${CLK_HALF_NS:-}" ] && PER=$(( 2 * CLK_HALF_NS ));; esac
grep -a -E "^(clkdiv |sample2? 0x)" "$RL" | sed 's/^/    fw: /'
python3 "$SD/adc_clkdiv_check.py" "$RL" "$PER" | sed 's/^/    /'
[ "${PIPESTATUS[0]}" -eq 0 ] || { [ $rc -eq 0 ] && rc=1; }
exit $rc
