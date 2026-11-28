#!/bin/bash
# =====================================================================
# run_por_mode.sh -- the chip's pin configuration after reset, for every
# power-up state of the flops that decide it (of_por_mon.sv has the cases).
#
# Usage: ./run_por_mode.sh <run_dir>
#
# Runs the wrapper's RTL in the frame model and the SoC Labs testbench
# (run_gl_sim.sh with RTL=1) with of_por_mon.sv as a second top module. The
# monitor ends the run after its last case, long before the test program
# prints anything, so run_gl_sim.sh's own verdict is not used: this script
# prints the monitor's lines and exits 0 only on "[POR] PASSED".
# A few seconds.
# =====================================================================
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 1 ] || { sed -n '2,14p' "$0"; exit 2; }
mkdir -p "$1"; RUN="$(cd "$1" && pwd)"
RTL=1 XRUN_OPTS="$SD/of_por_mon.sv -top of_por_mon" "$SD/run_gl_sim.sh" - "$RUN" hello > "$RUN/run_gl_sim.out" 2>&1
RL="$RUN/hello/logs/run_hello.log"
[ -f "$RL" ] || { echo "no simulation log:"; tail -5 "$RUN/run_gl_sim.out"; exit 2; }
grep -a "^\[POR\]" "$RL" || { echo "the monitor printed nothing (see $RL)"; exit 2; }
grep -a -q "^\[POR\] PASSED" "$RL"
