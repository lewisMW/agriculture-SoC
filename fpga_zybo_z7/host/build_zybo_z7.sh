#!/usr/bin/env bash
# Build the NanoSoC + sensing-peripheral bitstream for the Zybo Z7-10 (PL only,
# debugged over JTAG).
#
# Thin wrapper around the NanoSoC flow (`make build_fpga FPGA=zybo_z7_10`) that
# checks the environment first: each missing piece otherwise fails many
# minutes into the build.
#
# Runs in WSL (or Linux). Vivado can be:
#   - Windows Vivado: set VIVADO_WIN to the WSL path of vivado.bat. The flow
#     then converts the paths it hands Vivado (flows/vivado_windows.sh), so the
#     checkout, the ARM IP and IMPLEMENTATION_DIR must all be on Windows drives.
#   - Linux Vivado: on PATH (source its settings64.sh), VIVADO_WIN unset.
#
# Usage:
#   VIVADO_WIN=/mnt/d/Vivado/2026.1/Vivado/bin/vivado.bat \
#   IMPLEMENTATION_DIR=/mnt/d/nsimp \
#       fpga_zybo_z7/host/build_zybo_z7.sh
#   VIVADO_JOBS=4 ...   parallel synth/impl jobs (default 2)
#   FPGA_CFG=first ...  the first sensing peripheral alone with one converter and
#                       no flash read block. Default: tapeout, the taped-out
#                       configuration (both peripherals, four converters in the
#                       first, the flash read block): fpga/makefile.targets.
#                       Build the firmware with the same FPGA_CFG.
#
# Output: $IMPLEMENTATION_DIR/output/zybo_z7_10/nanosoc_design.bit
# See fpga_zybo_z7/README.md.

set -u

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
NANOSOC="$REPO_ROOT/nanosoc"

fail=0
note() { echo "  [x] $1"; fail=1; }
ok()   { echo "  [+] $1"; }
on_windows_drive() { case "$1" in /mnt/[a-z]/*) return 0 ;; *) return 1 ;; esac; }

echo "== Preflight checks =="

# 1. Vivado
if [ -n "${VIVADO_WIN:-}" ]; then
    if [ -f "$VIVADO_WIN" ]; then ok "Windows Vivado: $VIVADO_WIN"
    else note "VIVADO_WIN=$VIVADO_WIN does not exist"; fi
    command -v cmd.exe >/dev/null 2>&1 && ok "WSL Windows interop (cmd.exe)" \
        || note "cmd.exe not found: WSL Windows interop is off (/etc/wsl.conf [interop] enabled=true, appendWindowsPath=true)"
    on_windows_drive "$REPO_ROOT" && ok "checkout on a Windows drive: $REPO_ROOT" \
        || note "checkout $REPO_ROOT is not on a Windows drive (/mnt/<d>/...): Windows Vivado cannot read it"
    IMPLEMENTATION_DIR="${IMPLEMENTATION_DIR:-}"
    if [ -z "$IMPLEMENTATION_DIR" ]; then
        note "set IMPLEMENTATION_DIR to a short folder on a Windows drive, e.g. /mnt/d/nsimp (Vivado on Windows fails on paths over 260 characters)"
    elif on_windows_drive "$IMPLEMENTATION_DIR"; then
        ok "IMPLEMENTATION_DIR: $IMPLEMENTATION_DIR"
    else
        note "IMPLEMENTATION_DIR=$IMPLEMENTATION_DIR is not on a Windows drive"
    fi
elif command -v vivado >/dev/null 2>&1; then
    ok "vivado: $(command -v vivado)"
    IMPLEMENTATION_DIR="${IMPLEMENTATION_DIR:-$NANOSOC/imp/fpga}"
else
    note "no Vivado: set VIVADO_WIN (Windows vivado.bat) or put Linux vivado on PATH"
fi

# 2. python3 and unzip (the flow's file-list compiler; unpacking the .xsa)
command -v python3 >/dev/null 2>&1 && ok "python3" || note "python3 not on PATH"
command -v unzip   >/dev/null 2>&1 && ok "unzip"   || note "unzip not on PATH (apt: unzip)"

# 3. dependency_env.sh and ARM_IP_LIBRARY_PATH
DEP_ENV="$NANOSOC/env/dependency_env.sh"
if [ -f "$DEP_ENV" ]; then
    # It builds every path from SOCLABS_PROJECT_DIR, and is not written for
    # `set -u` (an unset variable would end this script silently)
    export SOCLABS_PROJECT_DIR="${SOCLABS_PROJECT_DIR:-$NANOSOC}"
    set +u
    # shellcheck disable=SC1090
    source "$DEP_ENV"
    set -u
    if [ -n "${ARM_IP_LIBRARY_PATH:-}" ] && [ -d "$ARM_IP_LIBRARY_PATH" ]; then
        ok "ARM_IP_LIBRARY_PATH: $ARM_IP_LIBRARY_PATH"
        if [ -n "${VIVADO_WIN:-}" ] && ! on_windows_drive "$ARM_IP_LIBRARY_PATH"; then
            note "ARM_IP_LIBRARY_PATH is not on a Windows drive: Windows Vivado cannot read it"
        fi
    else
        note "ARM_IP_LIBRARY_PATH ('${ARM_IP_LIBRARY_PATH:-unset}') is not a directory: set it in $DEP_ENV"
    fi
else
    note "$DEP_ENV missing: it must export ARM_IP_LIBRARY_PATH"
fi

if [ "$fail" -ne 0 ]; then
    echo "Preflight failed: fix the [x] items above and re-run."
    exit 1
fi

echo "== Sourcing the NanoSoC environment (twice: the first pass may only bootstrap) =="
cd "$NANOSOC" || exit 1
set +u    # set_env.sh is not written for `set -u`
source set_env.sh
source set_env.sh
set -u

if [ -z "${SOCLABS_NANOSOC_TECH_DIR:-}" ]; then
    echo "ERROR: SOCLABS_NANOSOC_TECH_DIR still unset after set_env.sh (source it a second time, or check nanosoc/env/dependency_env.sh)."
    exit 1
fi

FPGA_CFG="${FPGA_CFG:-tapeout}"
case "$FPGA_CFG" in tapeout|first) ;; *) echo "ERROR: FPGA_CFG is '$FPGA_CFG': tapeout or first"; exit 1 ;; esac
echo "== Building bitstream, FPGA_CFG=$FPGA_CFG (Vivado package + synth + impl; expect 30-90 min) =="
# ACCELERATOR=yes    -> include the sensing peripheral (ACCELERATOR_SUBSYSTEM define)
# TOOL_CHAIN=gcc     -> testcodes with arm-none-eabi-gcc (the boot ROM keeps its
#                       committed prebuilt image, BOOTROM_TOOL_CHAIN)
# VIVIADO_VERSION    -> picks fpga/targets/zybo_z7_10/vivado_script/<ver>/ (the
#                       misspelling is the flow's real variable name). Only 2021_1
#                       exists; its block design creates Xilinx IP at whatever
#                       version the running Vivado has.
make -C "$SOCLABS_NANOSOC_TECH_DIR" build_fpga \
    FPGA=zybo_z7_10 ACCELERATOR=yes TOOL_CHAIN=gcc \
    VIVIADO_VERSION="${VIVIADO_VERSION:-2021_1}" \
    VIVADO_JOBS="${VIVADO_JOBS:-2}" \
    IMPLEMENTATION_DIR="$IMPLEMENTATION_DIR" \
    FPGA_CFG="$FPGA_CFG" \
    ${VIVADO_WIN:+VIVADO_WIN="$VIVADO_WIN"}
rc=$?

OUT="$IMPLEMENTATION_DIR/output/zybo_z7_10"
if [ $rc -eq 0 ] && [ -f "$OUT/nanosoc_design.bit" ]; then
    echo "== SUCCESS =="
    echo "$FPGA_CFG" > "$OUT/FPGA_CFG.bit.txt"
    ls -l "$OUT/nanosoc_design.bit"
    UTIL="$IMPLEMENTATION_DIR/targets/zybo_z7_10/zybo_z7_10.runs/impl_1/nanosoc_design_wrapper_utilization_placed.rpt"
    [ -f "$UTIL" ] && grep -E "^\| (Slice LUTs|Block RAM Tile)" "$UTIL"
    TIMING="$IMPLEMENTATION_DIR/targets/zybo_z7_10/zybo_z7_10.runs/impl_1/nanosoc_design_wrapper_timing_summary_routed.rpt"
    [ -f "$TIMING" ] && grep -m1 -A3 "WNS(ns)" "$TIMING"
    echo "Next: fpga_zybo_z7/host/build_firmware.sh, then fpga_zybo_z7/README.md section 4."
else
    echo "== BUILD FAILED (rc=$rc): check the last vivado.log:"
    echo "   $IMPLEMENTATION_DIR/run/vivado.log"
    exit 1
fi
