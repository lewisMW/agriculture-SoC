#!/bin/bash
# =====================================================================
# run_rtl_sim.sh -- RTL simulation of the open SoC with Icarus Verilog.
#
# Usage: sim/run_rtl_sim.sh <test> [plusargs...]
#   tests: boot jtag flash_none flash_ok flash_bad flash_long flash_busy memtest io irq ramirq flashprog
#          sensing (sim/tb_opensoc.v; ramirq needs the 4-block build),
#          rtc (unit test of the RTC, agriculture_soc_main/RTC/rtc_control_v1core.v
#               with RTC/rtc_control.v, sim/tb_rtc_control_2.v),
#          ram (unit test of rtl/opensoc_ram.v, sim/tb_opensoc_ram.v),
#          scanpads (the scan-test pads and mode, sim/tb_opensoc_scan_pads.v),
#          all (every test above, one after the other)
# Environment:
#   RUN_DIR   where to compile and run (default sim/run/<test>, git-ignored)
#   DEFINES   extra +define+ lines for the compile, e.g. "+define+OPENSOC_RAM_2BLK"
#   TOOLCHAIN clang/lld for the test programs (sw/tests), if not in PATH
# Needs iverilog/vvp in PATH and the Hazard3 tree (./fetch_hazard3.sh).
# The last line of each run is "TEST <name> PASS" or "TEST <name> FAIL ..."; the
# script's exit status is 0 only if every test passed.
# =====================================================================
set -uo pipefail
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(dirname "$SD")"
TEST="${1:?usage: run_rtl_sim.sh <test> [plusargs]}"; shift
if [ "$TEST" = all ]; then
    rc=0
    for t in boot flash_none flash_bad flash_long flash_busy flash_ok memtest io irq ramirq flashprog jtag sensing rtc ram scanpads; do
        RUN_DIR="${RUN_DIR_BASE:-$SD/run}/$t" "$0" "$t" "$@" | tail -1 || rc=1
    done
    exit $rc
fi
RUN="${RUN_DIR:-$SD/run/$TEST}"
mkdir -p "$RUN"
PLUS=(); [ $# -gt 0 ] && PLUS=("$@")
EXTRA_DEF=""

# the test programs in the flash
SWT="$ROOT/sw/tests"
case "$TEST" in
    flash_ok)   make -s -C "$SWT" BUILD="$RUN/sw" hello >/dev/null || exit 1
                PLUS+=("+flash=$RUN/sw/hello.flash.hex") ;;
    flash_bad)  make -s -C "$SWT" BUILD="$RUN/sw" hello >/dev/null || exit 1
                PLUS+=("+flash=$RUN/sw/hello.badsum.hex") ;;
    memtest)    RAMEND=0x20002000u; case "${DEFINES:-}" in *OPENSOC_RAM_2BLK*) RAMEND=0x20001000u ;; esac
                make -s -C "$SWT" BUILD="$RUN/sw" EXTRA_CFLAGS="-DRAM_END=$RAMEND" memtest >/dev/null || exit 1
                PLUS+=("+flash=$RUN/sw/memtest.flash.hex") ;;
    flash_long) make -s -C "$SWT" BUILD="$RUN/sw" hello >/dev/null || exit 1
                LONG=8196; case "${DEFINES:-}" in *OPENSOC_RAM_2BLK*) LONG=4100 ;; esac
                python3 -I "$ROOT/sw/bootrom/mkflashimg.py" "$RUN/sw/hello.bin" "$RUN/sw/long.hex" --claim-length=$LONG >/dev/null || exit 1
                PLUS+=("+flash=$RUN/sw/long.hex") ;;
    flash_busy) make -s -C "$SWT" BUILD="$RUN/sw" hello >/dev/null || exit 1
                PLUS+=("+flash=$RUN/sw/hello.flash.hex")
                EXTRA_DEF="+define+OF_FLASH_BUSY_NS=3000000" ;;
    ramirq)     make -s -C "$SWT" BUILD="$RUN/sw" ramirq >/dev/null || exit 1
                PLUS+=("+flash=$RUN/sw/ramirq.flash.hex") ;;
    irq)        make -s -C "$SWT" BUILD="$RUN/sw" irq >/dev/null || exit 1
                PLUS+=("+flash=$RUN/sw/irq.flash.hex") ;;
    io)         make -s -C "$SWT" BUILD="$RUN/sw" io >/dev/null || exit 1
                PLUS+=("+flash=$RUN/sw/io.flash.hex") ;;
    sensing)    make -s -C "$SWT" BUILD="$RUN/sw" sensing >/dev/null || exit 1
                PLUS+=("+flash=$RUN/sw/sensing.flash.hex") ;;
    flash_none) PLUS+=("+noflash") ;;
esac

if [ "$TEST" = rtc ]; then
    TOP=tb_rtc_control_2
    { echo "$ROOT/../../agriculture_soc_main/RTC/rtc_control.v"; echo "$ROOT/../../agriculture_soc_main/RTC/rtc_control_v1core.v"
      echo "$SD/tb_rtc_control_2.v"; } > "$RUN/files.f"
elif [ "$TEST" = ram ]; then
    TOP=tb_opensoc_ram
    { echo "$ROOT/rtl/opensoc_ram.v"; echo "$SD/dffram512x32_model.v"; echo "$SD/tb_opensoc_ram.v"; } > "$RUN/files.f"
elif [ "$TEST" = scanpads ]; then
    TOP=tb_opensoc_scan_pads
    python3 -I "$SD/flist.py" xrun "$ROOT/rtl/opensoc.f" "$ROOT/rtl/opensoc_sim.f" > "$RUN/files.f" || exit 1
    echo "$SD/tb_opensoc_scan_pads.v" >> "$RUN/files.f"
else
    TOP=tb_opensoc
    python3 -I "$SD/flist.py" xrun "$ROOT/rtl/opensoc.f" "$ROOT/rtl/opensoc_sim.f" > "$RUN/files.f" || exit 1
    echo "$SD/spiflash_model.v" >> "$RUN/files.f"
    echo "$SD/tb_opensoc.v" >> "$RUN/files.f"
fi
for d in ${DEFINES:-} ${EXTRA_DEF:-}; do echo "$d" >> "$RUN/files.f"; done

cd "$RUN" || exit 1
iverilog -g2012 -s "$TOP" -o sim.vvp -c files.f > compile.log 2>&1 || { cat compile.log; echo "TEST $TEST FAIL (compile)"; exit 1; }
vvp -n sim.vvp +test="$TEST" ${PLUS[@]+"${PLUS[@]}"} > sim.log 2>&1
grep -E "^\[|TEST|\*\*\*" sim.log | tail -40 > summary.log
cat summary.log
grep -q "^TEST $TEST PASS" sim.log
