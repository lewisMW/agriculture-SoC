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
# "SENSING_CHECK FAIL" line. Logs: macro_<cfg>_<test>.log in the repo root
# (or in MACRO_SUITE_OUT, with the negative control's netlists);
# per-test sim logs under nanosoc/simulate/sim/<test>/logs.
# The nanosoc simulation builds one converter (accelerator_subsystem leaves
# NUM_ADC_INSTANCES at 1): the binding is amsd_sky130_macro_lv_sch.scs. A build
# with more converters needs AMSD=<...>/amsd_sky130_macro_sch.scs.
#
# Before anything runs, both netlists must have the macros' pins as sar_adc.v
# and sar_ams_shim.vams connect them: vdda, vssa, vref and latch_out, and
# neither vdd, vss, outp nor outn (the old macro's).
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

run_one() {  # $1 test, $2 amsd file, $3 log tag
  local T=$1 X=$2 TAG=$3 L
  timeout 7200 make -C nanosoc_tech run_xr TESTNAME=$T ACCELERATOR=yes TOOL_CHAIN=gcc \
      SAR_AMS_INCLUDE=yes XRUN_EXTRA_SRC="$X" AMS_ACF="$A/AMS/acf_sky130.scs" \
      EXTRA_DEFINES=+define+SENSING_CHECK > "$OUT/macro_${TAG}_$T.log" 2>&1
  L=$REPO_ROOT/nanosoc/simulate/sim/$T/logs/run_$T.log
  printf "  spectre      : %s\n" "$(grep -oE 'spectre completes with [0-9]+ errors?, [0-9]+ warnings?' $L | head -1)"
  printf "  inventory    : %s\n" "$(grep -m1 -A3 'Circuit inventory' $L | grep -oE '(bsim4|capacitor|resistor) +[0-9]+' | tr -s ' ' | paste -sd, -)"
  printf "  xrun errors  : %s\n" "$(grep -cE '\*E,' $L)"
  printf "  CHECK fails  : %s\n" "$(grep -c 'SENSING_CHECK FAIL' $L)"
  grep 'SENSING_CHECK FAIL' $L | head -2 | sed 's/^/    /'
  printf "  samples seen : %s\n" "$(grep 'SENSING_CHECK:' $L | tail -1)"
  printf "  firmware     : %s\n" "$(grep -v SENSING_CHECK $L | grep -oE 'Test Passed!|PSLVERR_TEST: PASS \(no hang\)|[Tt]est [Ff]ail[^\"]*|FAIL[^\"]*|did not acquire' | head -1)"
  printf "  time         : %s\n" "$(grep -oE 'Time used: CPU = [0-9.]+ s, elapsed = [0-9.]+ s' $L | head -1)"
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
fi

for T in $TESTS; do
  echo "##################### $CFG: $T #####################"
  run_one "$T" "$XSRC" "$CFG"
done
echo "SUITE_DONE"
