#!/bin/bash
# -----------------------------------------------------------------------------
# run_macro_pair_ams.sh -- tb_macro_pair_ams.v: the chip's sar_adc with four
# converters, the macros (sar_macro, sar_macro_hv) bound to their
# transistor-level netlists (amsd_sky130_macro_sch.scs), two input pairs.
#
# Usage:  BUILD=<dir> ./run_macro_pair_ams.sh [extra xrun args, e.g. +cal]
#   SAR_ADC_V  the converter file (default ADC/sar_adc.v)
#   AMSD       the binding of the macros (default amsd_sky130_macro_sch.scs), e.g. a
#              netlist with a comparator offset for a negative control
#   AMS_GAIN   the arrays' known gain in the per-conversion check (A4): unset or 0
#              for schematic netlists, 0.0146 for extracted ones (BOARD U2)
# Requires Xcelium AMS + Spectre and the sky130 models (SKY130), as
# run_wrapper_ams.sh. Pass: "=== MACRO_PAIR_AMS: N PASSED, 0 FAILED ===".
# -----------------------------------------------------------------------------
set -e
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SOC="$(dirname "$SD")"
REPO="$(dirname "$SOC")"
CL="$AMSHOME/tools.lnx86/affirma_ams/etc/connect_lib"
: "${SKY130:?set SKY130 (the sky130 model directory)}"
export ACCELERATOR_DIR="$SOC"
BUILD="${BUILD:-$PWD/macro_pair_ams_build}"
mkdir -p "$BUILD"
cd "$BUILD"
xrun -64bit -ams -clean -timescale 1ns/1ps \
  -discipline logic \
  -amsconnrules ConnRules_18V_full_fast \
  -analogcontrol "$SD/acf_sky130.scs" \
  -define SAR_AMS \
  "$CL/ConnRules18.vams" \
  "${SAR_ADC_V:-$SOC/ADC/sar_adc.v}" \
  "$REPO/analog/cadence/sar_adc/sarlogic/functional/verilog.v" \
  "$SD/sar_ams_shim.vams" \
  "$SD/tb_macro_pair_ams.v" \
  "${AMSD:-$SD/amsd_sky130_macro_sch.scs}" \
  -top tb_macro_pair_ams \
  ${AMS_GAIN:+-defparam tb_macro_pair_ams.u_shim.AMS_GAIN=$AMS_GAIN} \
  -access +r "$@"
