#!/bin/bash
# =====================================================================
# run_pad_pullups.sh -- pads that have the pad's own pull-up while the chip
# does not drive them, with nothing else on the pad to hold it.
#
# Usage: ./run_pad_pullups.sh <run_dir> [<netlist_dir>]
#   <netlist_dir>  given: the gate netlist (as run_gl_sim.sh); left out: the
#                  wrapper's RTL
#
# The host link's data line (GPIO 8, P1[2]):
# 1. No host, the mode strap high (run_gl_sim.sh with FLASH=boot NOHOST=1; the
#    frame model puts no pull on the line). It must report "the data line
#    (GPIO 8) reads 1 with nothing attached" and no floating pad, and the
#    program must start from the flash.
# 2. The testbench's host attached, strap low (HOSTIO4): hello must pass. (The strap
#    is GPIO 11, or GPIO 33 on a chip with the second sensing peripheral.)
# 3. The same with the strap high (FT1248; of_strap_high.sv): hello must pass.
# Exit 0 only when all pass. Under two minutes.
# =====================================================================
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 1 ] || { sed -n '2,18p' "$0"; exit 2; }
mkdir -p "$1"; RUN="$(cd "$1" && pwd)"
if [ -n "${2:-}" ]; then NET="$2"; else NET=-; export RTL=1; fi
RC=0
show () { grep -a -E "$2" "$1" | cut -c1-200; }

echo "--- host link data line, no host, strap high"
FLASH=boot NOHOST=1 TIMEOUT_NS=40000000 "$SD/run_gl_sim.sh" "$NET" "$RUN/no_host" hello > "$RUN/no_host.out" 2>&1 || RC=1
RL="$RUN/no_host/hello/logs/run_hello.log"
show "$RL" "^\[OPENFRAME\] (ERROR|no host|pad configuration)"
grep -a -q "^\[OPENFRAME\] no host: the data line (GPIO 8) reads 1" "$RL" || RC=1

echo "--- host link, the testbench's host, strap low"
# (HOSTIO4=1: a design with the second sensing peripheral otherwise runs with the strap high)
HOSTIO4=1 "$SD/run_gl_sim.sh" "$NET" "$RUN/host_low" hello > "$RUN/host_low.out" 2>&1 || RC=1
show "$RUN/host_low/hello/logs/run_hello.log" "^\[OPENFRAME\] (ERROR|pad configuration)|TEST (PASSED|FAILED)"

echo "--- host link, the testbench's host, strap high"
TIMEOUT_NS=40000000 XRUN_OPTS="$SD/of_strap_high.sv -top of_strap_high" "$SD/run_gl_sim.sh" "$NET" "$RUN/host_high" hello > "$RUN/host_high.out" 2>&1 || RC=1
show "$RUN/host_high/hello/logs/run_hello.log" "^\[OPENFRAME\] (ERROR|pad configuration)|^\[STRAP\]|TEST (PASSED|FAILED)"
exit $RC
