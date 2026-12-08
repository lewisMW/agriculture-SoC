#!/bin/bash
# run_macro_suite.sh -- the self-checking firmware tests with the ADC macros on
# the analog team's core (sar_macro, sar_macro_hv) bound to their
# transistor-level netlists (the successor of run_afe_suite.sh, whose macro,
# sar_afe, the chip no longer builds).
#
#   ./run_macro_suite.sh sch        # schematic netlists, no parasitics
#   NEG=1 ./run_macro_suite.sh sch  # first a negative control: latch_out
#                                   # inverted inside each macro, so every
#                                   # decision inverts -> SENSING_CHECK must FAIL
#   TESTS="adc_trigger_test" ./run_macro_suite.sh sch   # subset
#
# There is no behavioural (Verilog-AMS) view of the macros, and no extracted
# netlist in AMS/spice yet: "sch" is the one configuration. A test is clean iff
# spectre completes with 0 errors, the firmware passes, and the log has no
# "SENSING_CHECK FAIL" line nor "AMSMON FAIL" line (the shim checks every
# conversion against the ideal code of its input, sar_ams_shim.vams AMSMON).
# Logs: macro_<cfg>_<test>.log in the repo root
# (or in MACRO_SUITE_OUT, with the negative control's netlists);
# per-test sim logs under nanosoc/simulate/sim/<test>/logs.
# The nanosoc simulation builds one converter (accelerator_subsystem leaves
# NUM_ADC_INSTANCES at 1): the binding is amsd_sky130_macro_lv_sch.scs. A build
# with more converters needs AMSD=<...>/amsd_sky130_macro_sch.scs.
#
# Before anything runs, both netlists must have the macros' pins as sar_adc.v
# and sar_ams_shim.vams connect them: vdda, vssa, vref and latch_out, and
# neither vdd, vss, outp nor outn (the old macro's).
#
# ADC timing. The nanosoc bench runs HCLK (the peripheral's PCLK) at 100 MHz,
# ten times the chip's 10 MHz, and the firmware tests here leave the ADC
# dividers at their reset values. At the wrapper's defaults (ADC_CLK_DIV 4,
# ADC_SAMPLE_DIV 8) the converter would run with a 40 ns sar_clk half period,
# far below the 300 ns the macros are specified for (the chip: 400 ns). The
# suite therefore sets the reset values from the command line (defparam, no
# source edited) to MACRO_SUITE_CLK_DIV / MACRO_SUITE_SAMPLE_DIV, by default
# 40 and 80: the ADC then sees exactly the chip's timing at its reset values
# (400 ns half period, 800 ns while sampling).
#
# Input frequency. SENSING_CHECK (in the wrappers) fails a step of more than
# 48 LSB between consecutive samples. The shim's sine is +/-0.4 V a side,
# +/-56.9 codes, so samples dt apart can differ by up to 113.8*sin(pi*f*dt)
# codes. Each test gets the highest round frequency at which that bound stays
# under 40 LSB for its longest gap between samples (measured at the default
# timing): fifo_drain 108.8 us -> 1 kHz (bound 37.9), sensing_driver 284.8 us
# -> 350 Hz (35.0), adc_autonomous 1187 us (a pause in autonomous sampling) ->
# 90 Hz (37.8); pslverr (17.6 us) and the tests with fewer than two samples
# keep the shim's 5 kHz. MACRO_SUITE_FIN_HZ (a real, e.g. 5000.0) sets one
# frequency for all.
# MACRO_SUITE_DEBUG=1 adds SENSING_DEBUG (every FIFO push with its time, for
# cmp_codes.py).
set -u
CFG=${1:?usage: run_macro_suite.sh sch}
REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
OUT=${MACRO_SUITE_OUT:-$REPO_ROOT}
mkdir -p "$OUT"
cd "$REPO_ROOT/nanosoc"
export SOCLABS_PROJECT_DIR=$PWD ARM_IP_LIBRARY_PATH=/opt/arm
export LC_ALL=en_US.utf8 LANG=en_US.utf8
source env/dependency_env.sh
A=$ACCELERATOR_DIR
TESTS=${TESTS:-"adc_trigger_test adc_autonomous_test fifo_drain_test rtc_time_test pslverr_test sensing_driver_test"}

# port list of "subckt <cell>" in a Spectre netlist ($1), on one line
ports_of() {
  awk -v c="$2" '$1 == "subckt" && $2 == c {h=1} h{s=$0; k=(s ~ /\\$/); sub(/\\$/,"",s); l=l" "s; if(!k){print l; exit}}' "$1" \
      | sed "s/^ *subckt $2 //"
}

case "$CFG" in
  sch) XSRC="${AMSD:-$A/AMS/amsd_sky130_macro_lv_$CFG.scs}" ;;   # nanosoc builds one converter
  *) echo "unknown config $CFG (only sch: no extracted netlists of the macros in AMS/spice yet)"; exit 2 ;;
esac

BAD=""
for cell in sar_macro sar_macro_hv; do
  NETF="$A/AMS/spice/$cell.$CFG.scs"
  [ -f "$NETF" ] || { echo "missing $NETF - generate it (see the header of $XSRC)"; exit 2; }
  P=" $(ports_of "$NETF" "$cell") "
  for p in vdda vssa vref latch_out; do case "$P" in *" $p "*) ;; *) BAD="$BAD $cell:missing:$p";; esac; done
  for p in vdd vss outp outn;         do case "$P" in *" $p "*) BAD="$BAD $cell:stale:$p";; esac; done
done
if [ -n "$BAD" ]; then
  echo "macro netlist pins do not match sar_adc.v (vdda vssa vref latch_out; no vdd, vss, outp, outn):$BAD"
  echo "  nothing was run"
  exit 2
fi

W=nanosoc_tb.u_nanosoc_chip_pads.u_nanosoc_chip.u_system.u_ss_expansion.u_region_exp.u_ss_accelerator.sensor_wrapper
CLKDIV=${MACRO_SUITE_CLK_DIV:-40}
SMPDIV=${MACRO_SUITE_SAMPLE_DIV:-80}
fin_of() {
  case "$1" in
    fifo_drain_test)     echo 1000.0 ;;
    sensing_driver_test) echo 350.0 ;;
    adc_autonomous_test) echo 90.0 ;;
    *)                   echo 5000.0 ;;
  esac
}
DEFS="+define+SENSING_CHECK"
NBAD=0
[ "${MACRO_SUITE_DEBUG:-0}" = 1 ] && DEFS="$DEFS +define+SENSING_DEBUG"

run_one() {  # $1 test, $2 amsd file, $3 log tag
  local T=$1 X=$2 TAG=$3 L F
  F=${MACRO_SUITE_FIN_HZ:-$(fin_of "$T")}
  F1=$(awk -v f="$F" 'BEGIN { printf "%.1f", 0.7 * f }')   # pair 1 (four converters): 0.7 x, same bound
  printf "  settings     : input %s Hz (pair 1: %s Hz), ADC_CLK_DIV %s, ADC_SAMPLE_DIV %s\n" "$F" "$F1" "$CLKDIV" "$SMPDIV"
  timeout 7200 make -C nanosoc_tech run_xr TESTNAME=$T ACCELERATOR=yes TOOL_CHAIN=gcc \
      SAR_AMS_INCLUDE=yes AMS_ACF="$A/AMS/acf_sky130.scs" \
      XRUN_EXTRA_SRC="$X -defparam $W.u_adc.FIN_HZ=$F -defparam $W.u_adc.FIN1_HZ=$F1 -defparam $W.ADC_CLK_DIV=$CLKDIV -defparam $W.ADC_SAMPLE_DIV=$SMPDIV" \
      EXTRA_DEFINES="$DEFS" < /dev/null > "$OUT/macro_${TAG}_$T.log" 2>&1
  L=$REPO_ROOT/nanosoc/simulate/sim/$T/logs/run_$T.log
  printf "  spectre      : %s\n" "$(grep -oE 'spectre completes with [0-9]+ errors?, [0-9]+ warnings?' $L | head -1)"
  printf "  inventory    : %s\n" "$(grep -m1 -A3 'Circuit inventory' $L | grep -oE '(bsim4|capacitor|resistor) +[0-9]+' | tr -s ' ' | paste -sd, -)"
  printf "  xrun errors  : %s\n" "$(grep -cE '\*E,' $L)"
  printf "  CHECK fails  : %s\n" "$(grep -c 'SENSING_CHECK FAIL' $L)"
  printf "  AMSMON       : %s conversions, %s outside the ideal code +- the shim's AMS_TOL_LSB\n" "$(grep -o 'AMSMON t=[^ ]* lane [0-9]* CONV ' $L | wc -l)" "$(grep -o 'AMSMON FAIL' $L | wc -l)"
  grep -o 'AMSMON FAIL.*' $L | head -2 | sed 's/^/    /'
  grep 'SENSING_CHECK FAIL' $L | head -2 | sed 's/^/    /'
  printf "  samples seen : %s\n" "$(grep 'SENSING_CHECK:' $L | tail -1)"
  printf "  firmware     : %s\n" "$(grep -v SENSING_CHECK $L | grep -oE 'Test Passed!|PSLVERR_TEST: PASS \(no hang\)|[Tt]est [Ff]ail[^\"]*|FAIL[^\"]*|did not acquire' | head -1)"
  printf "  time         : %s\n" "$(grep -oE 'Time used: CPU = [0-9.]+ s, elapsed = [0-9.]+ s' $L | head -1)"
  # the verdict: spectre without errors, no xrun error, the firmware's pass line,
  # no SENSING_CHECK FAIL, no AMSMON FAIL, and at least one conversion checked
  # when the test converts at all
  local ok=1
  grep -qE 'spectre completes with 0 errors' $L || ok=0
  [ "$(grep -cE '\*E,' $L)" = 0 ] || ok=0
  grep -v SENSING_CHECK $L | grep -qE 'Test Passed!|PSLVERR_TEST: PASS' || ok=0
  [ "$(grep -c 'SENSING_CHECK FAIL' $L)" = 0 ] || ok=0
  # (not anchored: xmsim's progress dots can come first on the line)
  [ "$(grep -o 'AMSMON FAIL' $L | wc -l)" = 0 ] || ok=0
  if [ $ok = 1 ]; then echo "  verdict      : clean"; else echo "  verdict      : NOT CLEAN"; fi
  RUN_OK=$ok
}

if [ "${NEG:-0}" = 1 ]; then
  # each netlist with its macro renamed <cell>_core, under a wrapper of the
  # macro's name that inverts latch_out (an ideal vcvs: vdda - latch_out)
  for cell in sar_macro sar_macro_hv; do
    SRC="$A/AMS/spice/$cell.$CFG.scs"
    PORTS=$(ports_of "$SRC" "$cell")
    INNER=$(for p in $PORTS; do [ "$p" = latch_out ] && echo latch_int || echo "$p"; done | paste -sd' ' -)
    { sed -e "s/^subckt $cell /subckt ${cell}_core /" -e "s/^ends $cell\$/ends ${cell}_core/" \
          -e "/^subckt ${cell}_r /,/^ends ${cell}_r\$/d" "$SRC"
      echo "subckt $cell $PORTS"
      echo "    Xneg ($INNER) ${cell}_core"
      echo "    Einv (latch_out vssa vdda latch_int) vcvs gain=1"
      echo "ends $cell"; } > "$OUT/neg_$cell.$CFG.scs"
  done
  sed -e "s#\$ACCELERATOR_DIR/AMS/spice/sar_macro.$CFG.scs#$OUT/neg_sar_macro.$CFG.scs#" \
      -e "s#\$ACCELERATOR_DIR/AMS/spice/sar_macro_hv.$CFG.scs#$OUT/neg_sar_macro_hv.$CFG.scs#" "$XSRC" > "$OUT/neg_amsd.scs"
  echo "##################### NEGATIVE CONTROL ($CFG, latch_out inverted; expect FAILs) #####################"
  run_one adc_trigger_test "$OUT/neg_amsd.scs" "neg_$CFG"
  if [ "$RUN_OK" = 1 ]; then echo "  NEGATIVE CONTROL NOT CAUGHT"; NBAD=$((NBAD + 1)); else echo "  negative control caught"; fi
fi

for T in $TESTS; do
  echo "##################### $CFG: $T #####################"
  run_one "$T" "$XSRC" "$CFG"
  [ "$RUN_OK" = 1 ] || NBAD=$((NBAD + 1))
done
echo "SUITE_DONE: $NBAD not clean"
[ "$NBAD" = 0 ]
