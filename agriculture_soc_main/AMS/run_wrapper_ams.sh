#!/bin/bash
# -----------------------------------------------------------------------------
# run_wrapper_ams.sh
#
# Wrapper-level mixed-signal simulation: the real APB sensing wrapper
# (module adc_apb_wrapper_rev2) driven by its APB testbench, with sar_ams_shim in
# place of sar_adc (via -define SAR_AMS). The shim instantiates the chip's
# sar_adc, whose macro (sar_macro; sar_macro_hv for odd instances) is bound to
# its transistor-level netlist (amsd_sky130_macro_lv_sch.scs: the wrapper bench
# builds one converter): the macros on the
# analog team's core have no Verilog-AMS view.
#
# Digital: wrapper + sampling FSM + FIFO + RTC (Arm PL031)
#          + sar_adc (divider, sarlogic)                    -> Xcelium
# Analog : the macro (switches, CDACs, comparator, latch)   -> Spectre
#
# Requires: Xcelium + Spectre (see analog/cadence/bashrc), ARM_IP_LIBRARY_PATH.
# Usage:    ./run_wrapper_ams.sh [extra xrun args]
# SENS_CFG (as agriculture_soc_main/verif/sens_rtl.mk): present (default) builds
# the present chip's state machine and wrapper, FSM/wrapper_control.v and
# Wrapper/adc_apb_wrapper_rev1.v; ref2026 the 2026 files FSM/wrapper_control_2.v
# and Wrapper/adc_apb_wrapper_rev2.v (same module names: never both).
# -----------------------------------------------------------------------------
set -e

REPO="${REPO:-$HOME/agriculture-SoC}"
ARM_IP="${ARM_IP_LIBRARY_PATH:-/opt/arm}"
CL="$AMSHOME/tools.lnx86/affirma_ams/etc/connect_lib"

ANA="$REPO/analog/cadence/sar_adc"
SOC="$REPO/agriculture_soc_main"
RTC_IP="$ARM_IP/PL031/PL031-r1p3-00rel0/PL031-BU-00000-r1p3-00rel0/PL031_VC/rtc_pl031/verilog/rtl_source"

case "${SENS_CFG:-present}" in
  present) WRAP_RTL="$SOC/Wrapper/adc_apb_wrapper_rev1.v"; FSM_RTL="$SOC/FSM/wrapper_control.v" ;;
  ref2026) WRAP_RTL="$SOC/Wrapper/adc_apb_wrapper_rev2.v"; FSM_RTL="$SOC/FSM/wrapper_control_2.v" ;;
  *) echo "run_wrapper_ams.sh: SENS_CFG must be present or ref2026"; exit 2 ;;
esac

BUILD="${BUILD:-$HOME/wrapper_ams_build}"
mkdir -p "$BUILD"
cd "$BUILD"

# Analog control file: the transistor-level settings (acf_sky130.scs), with the
# transient's stop time of this bench.
sed 's/stop=50m/stop=300u/' "$SOC/AMS/acf_sky130.scs" > acf.scs
: "${SKY130:?set SKY130 (the sky130 model directory), as for the amsd file}"
export ACCELERATOR_DIR="$SOC"

xrun -64bit -ams -clean -timescale 1ns/1ps \
  -discipline logic \
  -amsconnrules ConnRules_18V_full_fast \
  -analogcontrol acf.scs \
  -define SAR_AMS \
  "$CL/ConnRules18.vams" \
  `# ---- the chip's SAR ADC: sar_adc, sarlogic ----` \
  "$SOC/ADC/sar_adc.v" \
  "$ANA/sarlogic/functional/verilog.v" \
  `# ---- analog: the macros' netlists, bound by the amsd file ----` \
  "$SOC/AMS/amsd_sky130_macro_lv_sch.scs" \
  "$SOC/AMS/sar_ams_shim.vams" \
  `# ---- digital: wrapper, FSM, FIFO, RTC, testbench ----` \
  "$WRAP_RTL" \
  "$SOC/Wrapper/adc_apb_wrapper_rev2_tb.v" \
  "$FSM_RTL" \
  "$SOC/FIFO/fifo_apb_adc.v" \
  "$SOC/Dummy/dummy_amux.v" \
  "$SOC/Dummy/dummy_pll.v" \
  "$SOC/RTC/rtc_control_2.v" \
  `# RtcParams.v is include-only (no module) - reached via -incdir, not compiled` \
  $(find "$RTC_IP" -name '*.v' ! -name 'RtcParams.v') \
  -incdir "$RTC_IP" \
  -top adc_apb_wrapper_rev2_tb \
  `# the chip's ADC timing: this bench clocks PCLK at 100 MHz, ten times the chip,` \
  `# so the dividers' reset values go from 4 and 8 to 40 and 80 (400/800 ns)` \
  -defparam adc_apb_wrapper_rev2_tb.uut.ADC_CLK_DIV=${WAMS_CLK_DIV:-40} \
  -defparam adc_apb_wrapper_rev2_tb.uut.ADC_SAMPLE_DIV=${WAMS_SAMPLE_DIV:-80} \
  -access +rwc "$@"
# the shim's per-conversion check (AMSMON): every conversion within its
# tolerance of the ideal code, and at least one checked
# (not anchored: xmsim's progress dots can come first on the line)
nc=$(grep -o 'AMSMON t=[^ ]* lane [0-9]* CONV ' xrun.log | wc -l); nf=$(grep -o 'AMSMON FAIL' xrun.log | wc -l)
echo "AMSMON: $nc conversions checked, $nf outside the ideal code +- AMS_TOL_LSB"
[ "$nf" = 0 ] && [ "$nc" -gt 0 ]