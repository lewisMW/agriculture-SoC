#!/bin/bash
# =====================================================================
# run_uart2_rx.sh -- UART2's receiver in both settings of the mode strap,
# with the test program ../sw/testcodes/of_uart2_rx_test.
#
# Usage: ./run_uart2_rx.sh <run_dir> [<netlist_dir>]
#   <netlist_dir>  given: the gate netlist (as run_gl_sim.sh); left out: the
#                  wrapper's RTL
#
# 1. Strap high, the chip as it sits on the development board: no host, the
#    program from the flash (run_gl_sim.sh with FLASH=boot). of_uart2_rx_mon.sv,
#    a second top module, is the board: it prints what the chip sends on
#    UART2's transmit pad (GPIO 6) and drives four serial frames on its
#    receive pad (GPIO 5). Passes when the boot ROM prints "flash: loaded" and
#    the program prints "received: 55 AA 31 C3" and "** TEST PASSED **", all
#    on UART2. About a minute (18 ms of simulated time, most of it the boot
#    ROM giving up the stream port and reading the flash).
# 2. Strap low, the testbench as it is (HOSTIO4): the receiver must have what
#    it had before it was given the pad. The program sends on UART2 with the
#    receiver on and must receive nothing, then drives port 1's output bit 4
#    low, which the receiver must take for a character. On the RTL
#    of_uart2_idle_mon.sv also checks that the receiver's input equals that
#    old source at every change, from time zero to the end of the run. Seconds.
# Exit 0 only when both pass.
# =====================================================================
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 1 ] || { sed -n '2,25p' "$0"; exit 2; }
mkdir -p "$1"; RUN="$(cd "$1" && pwd)"
if [ -n "${2:-}" ]; then NET="$2"; MON=; else NET=-; export RTL=1; MON="$SD/of_uart2_idle_mon.sv -top of_uart2_idle_mon"; fi
export SMALL_SW=1 MAKE_ARGS="PROJ_SW_DIR=$SD/../sw/testcodes"
T=of_uart2_rx_test

echo "--- strap high: the board"
FLASH=boot TIMEOUT_NS="${TIMEOUT_NS:-60000000}" XRUN_OPTS="$SD/of_uart2_rx_mon.sv -top of_uart2_rx_mon" \
    "$SD/run_gl_sim.sh" "$NET" "$RUN/strap_high" $T
R1=$?
RL="$RUN/strap_high/$T/logs/run_$T.log"
[ -f "$RL" ] && grep -a -E "^\[BOARD\]|^received:" "$RL"
[ $R1 -eq 0 ] && grep -a -q "^received: 55 AA 31 C3" "$RL" || R1=1

echo "--- strap low: HOSTIO4"
XRUN_OPTS="$MON" "$SD/run_gl_sim.sh" "$NET" "$RUN/strap_low" $T
R2=$?
RL="$RUN/strap_low/$T/logs/run_$T.log"
[ -f "$RL" ] && grep -a -E "^\[U2\]|^of_uart2_rx_test|^UART2 sent|^port 1|^FAIL" "$RL"
if [ -n "$MON" ]; then
    grep -a -q "^\[U2\] end of run .*differed from the old source 0 times" "$RL" || R2=1
fi
[ $R1 -eq 0 ] && [ $R2 -eq 0 ]
