#!/usr/bin/env bash
# =====================================================================
# run_tb.sh -- DC / transient / energy testbench for sar_adc/inverter_V2
# over the five sky130 process corners (1.8 V, 27 C).
#
# Usage:
#   ./run_tb.sh            # schematic
#   ./run_tb.sh --pex      # av_extracted view (run pv/run_pex.sh first)
#
# Output: runs/<view>/ next to this script (gitignored), and a markdown
# table on stdout (the same columns as README.md).
# Env: SKY130 (PDK dir), CDSLIB (default ../cds.lib).
# Needs spectre and virtuoso on PATH (source ../bashrc).
# =====================================================================
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKY130="${SKY130:-/opt/pdk/cadence_SKY130/sky130_release_0.1.0}"; SKY130="${SKY130%/}"
MODELS="$SKY130/models/sky130.lib.spice"
[ -f "$MODELS" ] || { echo "ERROR: models not found: $MODELS (set \$SKY130)" >&2; exit 2; }

VIEW=schematic; VIEWS=""
[ "${1:-}" = "--pex" ] && { VIEW=av_extracted; VIEWS="av_extracted spectre cmos_sch cmos.sch schematic veriloga"; }
RUN="$DIR/runs/$VIEW"; rm -rf "$RUN"; mkdir -p "$RUN"; cd "$RUN"

# shellcheck disable=SC2086
RUNDIR="$RUN/netlist" "$DIR/../pv/netlist_spectre.sh" sar_adc inverter_V2 "$RUN/dut.scs" $VIEWS > netlist.out 2>&1 \
  || { cat netlist.out; exit 2; }

echo "| Corner | VM (mV) | Gain | VIL / VIH (mV) | NML / NMH (mV) | 10 fF tpLH / tpHL (ps) | 10 fF tr / tf (ps) | FO4 tpLH / tpHL (ps) | FO4 tr / tf (ps) | E/cycle 10 fF (fJ) | Leakage 2 inv (nW) |"
echo "|---|---|---|---|---|---|---|---|---|---|---|"
for c in tt ss ff sf fs; do
  sed -e "s#@MODELS@#$MODELS#" -e "s#@CORNER@#$c#" -e "s#@DUT@#$RUN/dut.scs#" "$DIR/tb_inverter.scs" > "tb_$c.scs"
  spectre -64 "tb_$c.scs" -raw "$c" +log "$c.log" > /dev/null 2>&1 || { echo "ERROR: spectre $c failed (see $RUN/$c.log)" >&2; exit 1; }
  python3 -I "$DIR/meas.py" "$RUN/$c" "$c"
done
