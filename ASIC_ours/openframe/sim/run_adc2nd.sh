#!/bin/bash
# =====================================================================
# run_adc2nd.sh -- the second sensing peripheral on the chip's RTL:
# ../sw/testcodes/of_adc2nd_test reads both peripherals (reset values, separate
# registers, six samples from each on its own trigger, both interrupt lines at
# the processor, each peripheral sampling on its own RTC's alarm).
#
# Usage: ./run_adc2nd.sh <run_dir>
# The chip is built with the second peripheral for this run (OF_ADC2ND=1 for
# run_gl_sim.sh, and the switch OF_HARDEN_ADC2ND as a define on the simulator's
# command line for a runner that does not know OF_ADC2ND: it reaches the
# wrapper, which then gives the subsystem the second peripheral and the four
# pads, and the frame model's pad check).
# BOARD=1: the host link in its FT1248 mode with UART2, the only mode a chip
# with the second peripheral has (its mode strap is tied high inside; the
# testbench's default, HOSTIO4, needs the strap low and pad 10, which is now an
# analog input: a run without BOARD=1 never gets its program started).
# The test bench must know such a chip: the frame model's pad check (pads 10,
# 11, 22 and 23 are analog) and the boot monitor's UART2 listener (the strap is
# no longer on pad 11); and the two new converters' models want input
# frequencies of their own for the lane check.
# NEG=1: the negative control, the chip without the second peripheral: its
# window then reads 0, the first checks fail and the program waits for a
# peripheral that is not there: the run must FAIL (exits 0 only if it does;
# it ends on the time-out, about three minutes).
# Exits as run_gl_sim.sh does (0 = TEST PASSED). The sample words in the log
# ("sample 0x...", "sample2 0x...") are for adc_lane_check.py.
# =====================================================================
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 1 ] || { sed -n '2,29p' "$0"; exit 2; }
export RTL=1 SMALL_SW=1 BOARD=1
export MAKE_ARGS="PROJ_SW_DIR=$(cd "$SD/../sw/testcodes" && pwd) ${MAKE_ARGS:-}"
export TIMEOUT_NS="${TIMEOUT_NS:-40000000}"
if [ -n "${NEG:-}" ]; then export OF_ADC2ND=0
else export OF_ADC2ND=1 XRUN_OPTS="${XRUN_OPTS:-} +define+OF_HARDEN_ADC2ND"; fi
"$SD/run_gl_sim.sh" - "$1" of_adc2nd_test
rc=$?
if [ -n "${NEG:-}" ]; then
    [ $rc -ne 0 ] && { echo "NEGATIVE CONTROL: failed, as it must"; exit 0; }
    echo "NEGATIVE CONTROL: passed on a chip without the second peripheral: the test cannot fail"; exit 1
fi
exit $rc
