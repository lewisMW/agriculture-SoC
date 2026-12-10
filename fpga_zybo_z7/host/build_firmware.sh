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
# The bitstream's configuration (FPGA_CFG, as for build_zybo_z7.sh; default
# tapeout) is passed to the tests as well, for the checks that depend on it:
#   tapeout  four converters in the first peripheral, a second peripheral 0x1000
#            above it (-DSENSING_ADC_INSTANCES=4u -DSENSING_HAS_2ND), and the
#            chip's test of the second peripheral, of_adc2nd_test
#            (ASIC_ours/openframe/sw/testcodes), is built with the others;
#   first    the first peripheral alone with one converter: the tests as the
#            simulations build them.
# Either way the converters are the FPGA stand-ins (-DSENSING_ADC_STANDIN: their
# codes are pseudo-random, so 0x00 and 0xFF are codes like any other).
#
# Usage:  [FPGA_CFG=tapeout|first] [IMPLEMENTATION_DIR=/mnt/d/nsimp] fpga_zybo_z7/host/build_firmware.sh [test ...]
#         (no arguments: every test in testcodes/software_list.txt, and with
#         FPGA_CFG=tapeout of_adc2nd_test)
# Output: $IMPLEMENTATION_DIR/output/zybo_z7_10/firmware/<test>.bin and .hex
#         (IMPLEMENTATION_DIR defaults to nanosoc/imp/fpga, as for the bitstream)

set -u

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TESTCODES="$REPO_ROOT/nanosoc/system/testcodes"
# The chip's own programs: of_adc2nd_test includes headers from here and from
# TESTCODES by relative paths, so both trees are copied with their places kept
OF_SW="$REPO_ROOT/ASIC_ours/openframe/sw"
OUT="${IMPLEMENTATION_DIR:-$REPO_ROOT/nanosoc/imp/fpga}/output/zybo_z7_10/firmware"
WORK="$OUT/build"

# 25 MHz HCLK: rtc_prescale (half period of the 1 Hz tick) resets to 12.5 M
PRESCALE_RESET=12500000u

FPGA_CFG="${FPGA_CFG:-tapeout}"
case "$FPGA_CFG" in
    tapeout) CFG_DEFINES="-DSENSING_ADC_STANDIN -DSENSING_ADC_INSTANCES=4u -DSENSING_HAS_2ND" ;;
    first)   CFG_DEFINES="-DSENSING_ADC_STANDIN" ;;
    *) echo "ERROR: FPGA_CFG is '$FPGA_CFG': tapeout or first"; exit 1 ;;
esac
echo "Configuration: FPGA_CFG=$FPGA_CFG ($CFG_DEFINES)"

command -v arm-none-eabi-gcc >/dev/null 2>&1 || {
    echo "ERROR: arm-none-eabi-gcc not on PATH (apt: gcc-arm-none-eabi)"; exit 1; }

# The testcode makefiles locate CMSIS and the retarget code through this
export SOCLABS_NANOSOC_TECH_DIR="${SOCLABS_NANOSOC_TECH_DIR:-$REPO_ROOT/nanosoc/nanosoc_tech}"

if [ $# -gt 0 ]; then
    TESTS=("$@")
else
    mapfile -t TESTS < <(grep -v '^\s*$' "$TESTCODES/software_list.txt" | tr -d '\r')
    [ "$FPGA_CFG" = tapeout ] && TESTS+=(of_adc2nd_test)
fi

rm -rf "$WORK"
# The two source trees under $WORK with the places they have in the repository
# (the chip's programs reach the shared headers by relative paths)
W_TC="$WORK/nanosoc/system/testcodes"
W_OF="$WORK/ASIC_ours/openframe/sw"
mkdir -p "$W_TC" "$W_OF"
# Sources only: the build products in the tree belong to the simulation runs
(cd "$TESTCODES" && find . -type f \( -name '*.c' -o -name '*.h' -o -name '*.s' -o -name 'makefile' \) \
    -exec cp --parents {} "$W_TC/" \;)
(cd "$OF_SW" && find . -maxdepth 1 -type f -name '*.h' -exec cp {} "$W_OF/" \; \
    && find testcodes -type f \( -name '*.c' -o -name '*.h' -o -name '*.s' \) \
    -exec cp --parents {} "$W_OF/" \;)
# Each of the chip's programs has, for its makefile, a link to fifo_drain_test's
# here (a checkout on a Windows drive may hold the link as a text file): the
# copy gets the makefile itself
for d in "$W_OF"/testcodes/*/; do cp "$TESTCODES/fifo_drain_test/makefile" "$d/makefile"; done

fail=0
for t in "${TESTS[@]}"; do
    if   [ -d "$W_TC/$t" ]; then D="$W_TC/$t"
    elif [ -d "$W_OF/testcodes/$t" ]; then D="$W_OF/testcodes/$t"
    else echo "[x] $t: no such testcode directory"; fail=1; continue
    fi
    extra=""
    # On the board the image stays in IMEM across a reset, so fault_recovery_test
    # can do the real round trip: HardFault -> backstop SYSRESETREQ -> reboot ->
    # resetinfo[0] = 1 -> PASS. (The simulation build catches the fault instead.)
    [ "$t" = fault_recovery_test ] && extra=" -DFAULT_TEST_REAL_RESET"
    # rtc_realtime_test times RTC seconds at the reset prescale: real seconds
    # on the board (simulation measures at small prescale values instead).
    [ "$t" = rtc_realtime_test ] && extra=" -DRTC_REALTIME_RESET"
    if make -C "$D" all TESTNAME="$t" CPU_PRODUCT=CORTEX_M0 TOOL_CHAIN=gcc \
            USER_DEFINE="-DCORTEX_M0 -DSENSING_RTC_PRESCALE_RESET=$PRESCALE_RESET $CFG_DEFINES$extra" \
            > "$D/build.log" 2>&1; then
        cp "$D/$t.bin" "$D/$t.hex" "$OUT/"
        printf "[+] %-24s %6d bytes\n" "$t" "$(stat -c %s "$OUT/$t.bin")"
    else
        echo "[x] $t: build failed, see $D/build.log"; fail=1
    fi
done

echo "$FPGA_CFG" > "$OUT/FPGA_CFG"
echo "Firmware in $OUT (built for FPGA_CFG=$FPGA_CFG: run it on a bitstream of the same configuration)"
exit $fail
