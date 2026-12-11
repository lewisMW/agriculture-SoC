#!/usr/bin/env bash
# =====================================================================
# run_lvs.sh -- LVS of the open design: the present design's
# ../../openframe/signoff/run_lvs.sh, unchanged, called with this design's
# expectation for the ADC macro's supplies.
#
# Usage: ./run_lvs.sh <stream_dir> <out_dir> [run_chip_lvs.sh options]
#
# After the comparison that script checks, in the extracted layout, which
# top-level net each supply pin of the ADC macro is on. Its default for the
# reference pin comes from the PRESENT design's config.tcl (adc_vref_pin); this
# design has a setting of its own in ../Cadence/scripts/config.tcl, so the
# expectation is taken from there and passed on (MACRO_SUPPLY_ARGS). Without
# this the comparison matches and the supply check still reports a failure
# whenever the two designs use different pins of pad 15.
# =====================================================================
set -uo pipefail
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CFG="$SD/../Cadence/scripts/config.tcl"
pin="$(sed -n 's/^set adc_vref_pin[[:space:]]*\([a-z]*\).*/\1/p' "$CFG" | head -1)"
case "$pin" in
    esd)   net='analog_io[15]' ;;
    noesd) net='analog_noesd_io[15]' ;;
    *) echo "run_lvs.sh: no 'set adc_vref_pin esd|noesd' in $CFG"; exit 2 ;;
esac
export MACRO_SUPPLY_ARGS="--expect vdda=vccd2 --expect vssa=vssd2 --expect vref=$net"
echo "run_lvs.sh: ADC reference expected on $net (adc_vref_pin $pin)"
cd "$SD/../../openframe" && exec signoff/run_lvs.sh "$@"
