#!/bin/bash
# -----------------------------------------------------------------------------
# run_ams_next_pair.sh -- tb_ams_next_pair.v: the SECOND sensing peripheral's
# logic (ADC/sar_adc_2nd.v, its two sarlogic) with both converters' macros
# (the tree's kinds: sar_macro_zg2, sar_macro_zg4) at transistor level, through
# sar_ams_shim_2nd.vams.
#
# Usage:  BUILD=<dir> [NET0=<spec>] [NET1=<spec>] [CORNER=tt TEMP=27 VDD=1.8]
#         ./run_ams_next_pair.sh <plusargs: +plain +zero +lift +cal +neg_... >
#   KIND0, KIND1  each converter's macro kind, default as ADC/sar_adc_2nd.v has
#         them (its u_afe lines, as sim/run_adc2nd.sh reads them); each must be a
#         kind ams_next_mknet.py knows (AMS/spice/<kind>.sch.scs)
#   NET1  converter 1's circuit (cell KIND1), default "sch": the committed
#         schematic netlist AMS/spice/<KIND1>.sch.scs
#   NET0  converter 0's circuit, default the schematic of KIND0. Any other spec
#         (ams_next_mknet.py: sch:os=MV[:cmp=PEX], sch:tie=PIN=NET,
#         pex=FILE[:os=MV]) is bound to <KIND0>_r, which sar_adc_2nd
#         instantiates for converter 0 with SAR_ADC_2ND_MIRROR_0 (the mirrored
#         cell is the same circuit; here it carries the variant)
#   CAL0_EXP, R13_OFS0, CAL1_LO, CAL1_HI  the bench's expectations of +cal (its
#         parameters: converter 0's calibration code, its lifted zero's code above
#         128 after it, converter 1's range), by KIND0's measurements; defaults
#         the bench's (sar_macro_zg2 with +28.1 mV: 22, +1, 14..17)
#   CORNER, TEMP, VDD  the model corner (sky130 corners/<CORNER>.spice, typical
#         R and C), the temperature, vdda = vref = the logic's level (the
#         connect rules are written for VDD when it is not 1.8 V)
#   AMS_GAIN0, AMS_GAIN1  the known array gain of converter 0's / 1's macro for
#         the check (0; an extraction: 0.0146, BOARD U2); AMS_GAIN = AMS_GAIN0
#   SPECTRE_ARGS  e.g. "++aps +mt=8" (extracted netlists)
#   STOP  the transient's stop time (default 400u; the bench ends with $finish)
# Requires Xcelium AMS + Spectre and SKY130 (the model directory).
# Pass: "=== AMS_NEXT_PAIR: N PASSED, 0 FAILED ..." (exit 0); the script also
# prints the AMSMON count and exits 1 on any FAIL or none checked.
# -----------------------------------------------------------------------------
set -e
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SOC="$(dirname "$SD")"
REPO="$(dirname "$SOC")"
CL="$AMSHOME/tools.lnx86/affirma_ams/etc/connect_lib"
: "${SKY130:?set SKY130 (the sky130 model directory)}"
export ACCELERATOR_DIR="$SOC"
BUILD="${BUILD:-$PWD/ams_next_pair_build}"
NET0="${NET0:-}"; NET1="${NET1:-sch}"
CORNER="${CORNER:-tt}"; TEMP="${TEMP:-27}"; VDD="${VDD:-1.8}"
mkdir -p "$BUILD"
cd "$BUILD"

# each converter's macro kind (the mirrored cell <kind>_r counts as <kind>)
A2V="$SOC/ADC/sar_adc_2nd.v"
KIND0="${KIND0:-$(sed -n 's/^    \(sar_macro[a-z0-9_]*\) u_afe ($/\1/p' "$A2V" | head -1 | sed 's/_r$//')}"
KIND1="${KIND1:-$(sed -n 's/^            \(sar_macro[a-z0-9_]*\) u_afe ($/\1/p' "$A2V" | head -1 | sed 's/_r$//')}"
[ -n "$KIND0" ] && [ -n "$KIND1" ] || { echo "run_ams_next_pair.sh: the kinds of $A2V were not found"; exit 2; }
echo "run_ams_next_pair.sh: converter 0 $KIND0, converter 1 $KIND1"
# the netlist and the binding
DEFS=""; CELLS="$KIND1"
if [ -n "$NET0" ]; then
  python3 "$SD/ams_next_mknet.py" "$BUILD/macros.scs" "$KIND1=$NET1" "${KIND0}_r=$NET0"
  DEFS="-define SAR_ADC_2ND_MIRROR_0"; CELLS="$KIND1 ${KIND0}_r"
elif [ "$KIND0" != "$KIND1" ]; then
  python3 "$SD/ams_next_mknet.py" "$BUILD/macros.scs" "$KIND1=$NET1" "$KIND0=sch"
  CELLS="$KIND1 $KIND0"
else
  python3 "$SD/ams_next_mknet.py" "$BUILD/macros.scs" "$KIND1=$NET1"
fi
{
  echo "// written by run_ams_next_pair.sh: corner $CORNER, $TEMP C, vdda = vref = $VDD V"
  echo "simulator lang=spectre"
  echo "simulator lang=spice"
  echo ".include \"\$SKY130/models/corners/$CORNER.spice\""
  echo ".include \"\$SKY130/models/r+c/res_typical__cap_typical.spice\""
  echo ".include \"\$SKY130/models/r+c/res_typical__cap_typical__lin.spice\""
  echo "simulator lang=spectre"
  echo "include \"$BUILD/macros.scs\""
  echo "amsd {"
  for c in $CELLS; do
    echo "    portmap subckt=$c porttype=name"
    echo "    config  cell=$c use=spice"
  done
  echo "}"
} > amsd.scs
{
  echo "simulator lang=spectre"
  echo "ams_next_temp options temp=$TEMP tnom=27"
  echo "tran1 tran start=0 stop=${STOP:-400u} method=trap errpreset=conservative"
} > acf.scs

# the RTL: the generated sar_adc_2nd.v. Since mk_2nd.py writes the macros' pins on
# module-level nets under SAR_AMS (afe0_lift_m, afe1_samplep_m, ...) it is used as it
# is; an older copy without them gets them from ams_next_rtlcopy.py (Xcelium AMS
# refuses converter 1's generate-local nets on a SPICE-bound macro, FGINNS); the
# copy script on a file that has them would declare them twice (DUPIDN)
if grep -q 'afe1_samplep_m' "$SOC/ADC/sar_adc_2nd.v"; then
  cp "$SOC/ADC/sar_adc_2nd.v" "$BUILD/sar_adc_2nd_ams.v"
  echo "run_ams_next_pair.sh: ADC/sar_adc_2nd.v has the module-level nets for SAR_AMS: used as it is"
else
  python3 "$SD/ams_next_rtlcopy.py" "$SOC/ADC/sar_adc_2nd.v" "$BUILD/sar_adc_2nd_ams.v"
fi

# connect rules: the library's 1.8 V rules, or the same rules at VDD
if [ "$VDD" = "1.8" ]; then
  CR_SRC="$CL/ConnRules18.vams"; CR_NAME=ConnRules_18V_full_fast
else
  CR_SRC="$BUILD/connrules_vdd.vams"; CR_NAME=ConnRules_ams_next
  python3 - "$VDD" > "$CR_SRC" <<'PY'
import sys
v = float(sys.argv[1])
print('// written by run_ams_next_pair.sh: the 1.8 V full_fast rules (ConnRules18.vams) at %.3f V' % v)
print('`include "disciplines.vams"')
print('connectrules ConnRules_ams_next;')
print('  connect L2E_2 #(.vsup(%.4f), .vlo(0), .tr(0.2n), .tf(0.2n), .rlo(200), .rhi(200), .rx(40), .rz(10M),'
      ' .r_SUPPLY(4), .r_PULL(1.5e3), .r_LARGE(9.0e3), .r_WEAK(5.5e4), .r_MEDIUM(3.2e5), .r_SMALL(1.9e6));' % v)
print('  connect E2L_2 #(.vsup(%.4f), .vthi(%.4f), .vtlo(%.4f), .tr(0.2n));' % (v, v * 2 / 3, v / 3))
print('  connect Bidir_2 #(.vsup(%.4f), .vthi(%.4f), .vtlo(%.4f), .vlo(0), .tr(0.2n), .tf(0.2n), .rlo(200), .rhi(200),'
      ' .rx(40), .rz(10M), .r_SUPPLY(4), .r_PULL(1.5e3), .r_LARGE(9.0e3), .r_WEAK(5.5e4), .r_MEDIUM(3.2e5),'
      ' .r_SMALL(1.9e6));' % (v, v * 2 / 3, v / 3))
print('endconnectrules')
PY
fi

xrun -64bit -ams -clean -timescale 1ns/1ps \
  -discipline logic \
  -amsconnrules $CR_NAME \
  -analogcontrol acf.scs \
  -define SAR_AMS $DEFS \
  "$CR_SRC" \
  "$BUILD/sar_adc_2nd_ams.v" \
  "$REPO/analog/cadence/sar_adc/sarlogic/functional/verilog.v" \
  "$SD/sar_ams_shim_2nd.vams" \
  "$SD/tb_ams_next_pair.v" \
  amsd.scs \
  -top tb_ams_next_pair \
  -defparam tb_ams_next_pair.VDDA=$VDD -defparam tb_ams_next_pair.VREF=$VDD \
  -defparam tb_ams_next_pair.AMS_GAIN0=${AMS_GAIN0:-${AMS_GAIN:-0.0}} \
  -defparam tb_ams_next_pair.AMS_GAIN1=${AMS_GAIN1:-0.0} \
  ${CAL0_EXP:+-defparam tb_ams_next_pair.CAL0_EXP=$CAL0_EXP} ${R13_OFS0:+-defparam tb_ams_next_pair.R13_OFS0=$R13_OFS0} \
  ${CAL1_LO:+-defparam tb_ams_next_pair.CAL1_LO=$CAL1_LO} ${CAL1_HI:+-defparam tb_ams_next_pair.CAL1_HI=$CAL1_HI} \
  ${SPECTRE_ARGS:+-spectre_args "$SPECTRE_ARGS"} \
  -access +r "$@" > xrun.out 2>&1 || true
# the verdict, from our own bench's lines only (the log's other lines are not ours to print)
nc=$(grep -a -o 'AMSMON t=[^ ]* lane [0-9]* [A-Z]* ' xrun.out | grep -c -v ' CAL \| ZREF ' || true)
nf=$(grep -a -c 'AMSMON FAIL' xrun.out || true)
grep -a -h 'AMSMON\|^FAIL\|FAIL \[\|=== AMS_NEXT_PAIR\|CALIBRATION\|RULE13\|ZTWIN\|NEGATIVE CONTROL\|SEGMENT\|TRIM OVERRIDE\|CONVERSION\|EDGE FAIL' xrun.out > bench.txt || true
echo "run_ams_next_pair.sh: AMSMON $nc conversions checked, $nf outside the ideal code +- AMS_TOL_LSB"
grep -a -h '=== AMS_NEXT_PAIR' xrun.out || echo "run_ams_next_pair.sh: no verdict line (see the errors of our own files in xrun.out)"
grep -a -q '=== AMS_NEXT_PAIR: [0-9]* PASSED, 0 FAILED' xrun.out && [ "$nf" = 0 ] && [ "$nc" -gt 0 ]
