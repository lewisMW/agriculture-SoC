#!/bin/bash
# =====================================================================
# run_uart2_rx.sh -- UART2 receives from its pad, with the chip as it sits on
# the development board: mode strap high, no host, program from the flash.
#
# Usage: ./run_uart2_rx.sh <run_dir> [<netlist_dir>]
#   <netlist_dir>  given: the gate netlist (as run_gl_sim.sh); left out: the
#                  wrapper's RTL
#
# run_gl_sim.sh with FLASH=boot and the test program
# ../sw/testcodes/of_uart2_rx_test, with of_uart2_rx_mon.sv as a second top
# module: it is the board (strap, no host), prints what the chip sends on
# UART2's transmit pad (GPIO 6) and drives four serial frames on its receive
# pad (GPIO 5). Passes when the boot ROM prints "flash: loaded" and the
# program prints "received: 55 AA 31 C3" and "** TEST PASSED **", all on UART2.
# About a minute (18 ms of simulated time, most of it the boot ROM giving up
# the stream port and reading the flash).
# =====================================================================
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 1 ] || { sed -n '2,18p' "$0"; exit 2; }
if [ -n "${2:-}" ]; then NET="$2"; else NET=-; export RTL=1; fi
FLASH=boot SMALL_SW=1 MAKE_ARGS="PROJ_SW_DIR=$SD/../sw/testcodes" TIMEOUT_NS="${TIMEOUT_NS:-60000000}" \
XRUN_OPTS="$SD/of_uart2_rx_mon.sv -top of_uart2_rx_mon" "$SD/run_gl_sim.sh" "$NET" "$1" of_uart2_rx_test
RC=$?
RL="$(cd "$1" && pwd)/of_uart2_rx_test/logs/run_of_uart2_rx_test.log"
[ -f "$RL" ] && grep -a -E "^\[BOARD\]|^received:" "$RL"
[ $RC -eq 0 ] && grep -a -q "^received: 55 AA 31 C3" "$RL"
