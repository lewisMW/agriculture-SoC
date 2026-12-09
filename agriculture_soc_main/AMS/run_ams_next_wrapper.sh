#!/bin/bash
# -----------------------------------------------------------------------------
# run_ams_next_wrapper.sh -- tb_ams_next_wrapper.v: the SECOND sensing
# peripheral's wrapper (Wrapper/adc_apb_wrapper_2nd.v, two converters) over its
# APB port, both macros (sar_macro_zg2) at transistor level. The wrapper's
# SAR_AMS branch instantiates sar_ams_shim: this bench compiles it from
# sar_ams_shim_2nd_as_shim.vams (sar_ams_shim_2nd around sar_adc_2nd), never
# sar_ams_shim.vams. No licensed block (the second peripheral's RTC control is
# the first team's RTC, RTC/rtc_control_2nd.v + RTC/rtc_control.v); the state
# machine is the present chip's (FSM/wrapper_control.v).
#
# Usage:  BUILD=<dir> [NET0=<spec>] [NET1=<spec>] ./run_ams_next_wrapper.sh <+basic +cal +dither>
#   NET0, NET1, CORNER, TEMP, VDD, AMS_GAIN, SPECTRE_ARGS, STOP: as run_ams_next_pair.sh
# Pass: "=== AMS_NEXT_WRAPPER: N PASSED, 0 FAILED ..." (exit 0).
# -----------------------------------------------------------------------------
set -e
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SOC="$(dirname "$SD")"
REPO="$(dirname "$SOC")"
CL="$AMSHOME/tools.lnx86/affirma_ams/etc/connect_lib"
: "${SKY130:?set SKY130 (the sky130 model directory)}"
export ACCELERATOR_DIR="$SOC"
BUILD="${BUILD:-$PWD/ams_next_wrapper_build}"
NET0="${NET0:-}"; NET1="${NET1:-sch}"
CORNER="${CORNER:-tt}"; TEMP="${TEMP:-27}"; VDD="${VDD:-1.8}"
mkdir -p "$BUILD"
cd "$BUILD"

DEFS=""; CELLS="sar_macro_zg2"
if [ -n "$NET0" ]; then
  python3 "$SD/ams_next_mknet.py" "$BUILD/macros.scs" "sar_macro_zg2=$NET1" "sar_macro_zg2_r=$NET0"
  DEFS="-define SAR_ADC_2ND_MIRROR_0"; CELLS="sar_macro_zg2 sar_macro_zg2_r"
else
  python3 "$SD/ams_next_mknet.py" "$BUILD/macros.scs" "sar_macro_zg2=$NET1"
fi
{
  echo "// written by run_ams_next_wrapper.sh: corner $CORNER, $TEMP C, vdda = vref = $VDD V"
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
  echo "tran1 tran start=0 stop=${STOP:-2m} method=trap errpreset=conservative"
} > acf.scs
python3 "$SD/ams_next_rtlcopy.py" "$SOC/ADC/sar_adc_2nd.v" "$BUILD/sar_adc_2nd_ams.v"
[ "$VDD" = "1.8" ] || { echo "run_ams_next_wrapper.sh: only VDD 1.8 (the pair bench takes corners)"; exit 2; }

xrun -64bit -ams -clean -timescale 1ns/1ps \
  -discipline logic \
  -amsconnrules ConnRules_18V_full_fast \
  -analogcontrol acf.scs \
  -define SAR_AMS $DEFS \
  "$CL/ConnRules18.vams" \
  "$BUILD/sar_adc_2nd_ams.v" \
  "$REPO/analog/cadence/sar_adc/sarlogic/functional/verilog.v" \
  "$SD/sar_ams_shim_2nd.vams" \
  "$SD/sar_ams_shim_2nd_as_shim.vams" \
  "$SOC/Wrapper/adc_apb_wrapper_2nd.v" \
  "$SOC/FSM/wrapper_control.v" \
  "$SOC/FIFO/fifo_apb_adc.v" \
  "$SOC/Dummy/dummy_amux.v" \
  "$SOC/Dummy/dummy_pll.v" \
  "$SOC/RTC/rtc_control_2nd.v" \
  "$SOC/RTC/rtc_control.v" \
  "$SD/tb_ams_next_wrapper.v" \
  amsd.scs \
  -top tb_ams_next_wrapper \
  -defparam tb_ams_next_wrapper.AMS_GAIN0=${AMS_GAIN:-0.0} \
  -defparam tb_ams_next_wrapper.uut.u_adc.u2.AMS_GAIN0=${AMS_GAIN:-0.0} \
  ${SPECTRE_ARGS:+-spectre_args "$SPECTRE_ARGS"} \
  -access +r "$@" > xrun.out 2>&1 || true
nc=$(grep -a -o 'AMSMON t=[^ ]* lane [0-9]* [A-Z]* ' xrun.out | grep -c -v ' CAL \| ZREF ' || true)
nf=$(grep -a -c 'AMSMON FAIL' xrun.out || true)
grep -a -h "AMSMON\|^FAIL\|FAIL \[\|=== AMS_NEXT_WRAPPER\|CALIBRATION\|CALSEQ\|CHARACTERISATION\|DIVMON\|SEGMENT\|WRAPPER t=\|DITHER\|EDGE FAIL" xrun.out > bench.txt || true
echo "run_ams_next_wrapper.sh: AMSMON $nc conversions checked, $nf outside the ideal code +- AMS_TOL_LSB"
grep -a -h '=== AMS_NEXT_WRAPPER' xrun.out || echo "run_ams_next_wrapper.sh: no verdict line (see the errors of our own files in xrun.out)"
grep -a -q '=== AMS_NEXT_WRAPPER: [0-9]* PASSED, 0 FAILED' xrun.out && [ "$nf" = 0 ] && [ "$nc" -gt 0 ]
