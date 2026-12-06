#!/usr/bin/env bash
# Build the sensing firmware tests for the Zybo Z7-10 bitstream.
#
# The tests are the same sources socsim runs; only the constants that depend on
# the board clock change. On this board HCLK is 25 MHz, so the rtc_prescale
# reset value is 12,500,000 (the bitstream sets it through the
# SENSING_HCLK_25MHZ define) and the tests that check that reset value must be
# built to expect it.
#
# Builds in a copy of nanosoc/system/testcodes, so the simulation build
# products in the source tree are left alone. Needs arm-none-eabi-gcc only (no
# Vivado, no ARM IP).
#
# Usage:  [IMPLEMENTATION_DIR=/mnt/d/nsimp] fpga_zybo_z7/host/build_firmware.sh [test ...]
#         (no arguments: every test in testcodes/software_list.txt)
# Output: $IMPLEMENTATION_DIR/output/zybo_z7_10/firmware/<test>.bin and .hex
#         (IMPLEMENTATION_DIR defaults to nanosoc/imp/fpga, as for the bitstream)

set -u

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TESTCODES="$REPO_ROOT/nanosoc/system/testcodes"
OUT="${IMPLEMENTATION_DIR:-$REPO_ROOT/nanosoc/imp/fpga}/output/zybo_z7_10/firmware"
WORK="$OUT/build"

# 25 MHz HCLK: rtc_prescale (half period of the 1 Hz tick) resets to 12.5 M
PRESCALE_RESET=12500000u

command -v arm-none-eabi-gcc >/dev/null 2>&1 || {
    echo "ERROR: arm-none-eabi-gcc not on PATH (apt: gcc-arm-none-eabi)"; exit 1; }

# The testcode makefiles locate CMSIS and the retarget code through this
export SOCLABS_NANOSOC_TECH_DIR="${SOCLABS_NANOSOC_TECH_DIR:-$REPO_ROOT/nanosoc/nanosoc_tech}"

if [ $# -gt 0 ]; then
    TESTS=("$@")
else
    mapfile -t TESTS < <(grep -v '^\s*$' "$TESTCODES/software_list.txt" | tr -d '\r')
fi

rm -rf "$WORK"
mkdir -p "$WORK"
# Sources only: the build products in the tree belong to the simulation runs
(cd "$TESTCODES" && find . -type f \( -name '*.c' -o -name '*.h' -o -name '*.s' -o -name 'makefile' \) \
    -exec cp --parents {} "$WORK/" \;)

fail=0
for t in "${TESTS[@]}"; do
    if [ ! -d "$WORK/$t" ]; then
        echo "[x] $t: no such testcode directory"; fail=1; continue
    fi
    extra=""
    # On the board the image stays in IMEM across a reset, so fault_recovery_test
    # can do the real round trip: HardFault -> backstop SYSRESETREQ -> reboot ->
    # resetinfo[0] = 1 -> PASS. (The simulation build catches the fault instead.)
    [ "$t" = fault_recovery_test ] && extra=" -DFAULT_TEST_REAL_RESET"
    # rtc_realtime_test times RTC seconds at the reset prescale: real seconds
    # on the board (simulation measures at small prescale values instead).
    [ "$t" = rtc_realtime_test ] && extra=" -DRTC_REALTIME_RESET"
    if make -C "$WORK/$t" all TESTNAME="$t" CPU_PRODUCT=CORTEX_M0 TOOL_CHAIN=gcc \
            USER_DEFINE="-DCORTEX_M0 -DSENSING_RTC_PRESCALE_RESET=$PRESCALE_RESET$extra" \
            > "$WORK/$t/build.log" 2>&1; then
        cp "$WORK/$t/$t.bin" "$WORK/$t/$t.hex" "$OUT/"
        printf "[+] %-24s %6d bytes\n" "$t" "$(stat -c %s "$OUT/$t.bin")"
    else
        echo "[x] $t: build failed, see $WORK/$t/build.log"; fail=1
    fi
done

echo "Firmware in $OUT"
exit $fail
