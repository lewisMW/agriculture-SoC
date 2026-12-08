#!/bin/bash
# =====================================================================
# fetch_hazard3.sh -- get the Hazard3 sources the open SoC is built from.
#
# Hazard3 (github.com/Wren6991/Hazard3, Apache-2.0) is the RISC-V processor
# with its debug module and JTAG transport; its example SoC's library
# (example_soc/libfpga, a git submodule, github.com/Wren6991/libfpga,
# WTFPL-style "do what you want" licence) provides the bus parts, the UART and
# the SPI controller. Neither is kept in this repository; the RTL file list
# (rtl/opensoc.f) names their files as $HAZARD3/<path>, and the synthesis and
# simulation scripts set HAZARD3 to the directory this script fills.
#
# Usage: ./fetch_hazard3.sh [--from <local clone>] [dir]
#   dir      default: ip/hazard3 beside this script (git-ignored)
#   --from   clone from an existing local copy of the Hazard3 repository (with
#            its example_soc/libfpga submodule checked out) instead of GitHub
# Only the processor tree and the libfpga submodule are fetched, at the
# commits below; the other submodules (tests, scripts) are not needed.
# =====================================================================
set -euo pipefail
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="https://github.com/Wren6991/Hazard3.git"
LIBFPGA_SRC="https://github.com/Wren6991/libfpga.git"
SUBMOD_OPT=()
if [ "${1:-}" = "--from" ]; then
    SRC="$(cd "$2" && pwd)"
    LIBFPGA_SRC="$SRC/example_soc/libfpga"
    SUBMOD_OPT=(-c protocol.file.allow=always)   # git refuses local submodule clones otherwise
    shift 2
fi
DIR="${1:-$SD/ip/hazard3}"
COMMIT=8af99293            # Hazard3 v1.1.1 ("Merge pull request #41")
LIBFPGA_COMMIT=9d50e12e    # libfpga at that Hazard3 commit's submodule pointer

if [ -f "$DIR/hdl/hazard3_cpu_1port.v" ] && [ -f "$DIR/example_soc/libfpga/busfabric/ahbl_splitter.v" ]; then
    echo "already there: $DIR"
else
    mkdir -p "$(dirname "$DIR")"
    git clone -q --no-checkout "$SRC" "$DIR"
    git -C "$DIR" checkout -q "$COMMIT"
    # the submodule from the chosen source, at the pinned commit
    git -C "$DIR" config submodule.example_soc/libfpga.url "$LIBFPGA_SRC"
    git ${SUBMOD_OPT[@]+"${SUBMOD_OPT[@]}"} -C "$DIR" submodule update -q --init example_soc/libfpga
    git -C "$DIR/example_soc/libfpga" checkout -q "$LIBFPGA_COMMIT"
fi
echo "Hazard3 in $DIR at $(git -C "$DIR" rev-parse --short=8 HEAD)," \
     "libfpga at $(git -C "$DIR/example_soc/libfpga" rev-parse --short=8 HEAD)"
[ "$(git -C "$DIR" rev-parse --short=8 HEAD)" = "$COMMIT" ] || { echo "ERROR: wrong Hazard3 commit"; exit 1; }
[ "$(git -C "$DIR/example_soc/libfpga" rev-parse --short=8 HEAD)" = "$LIBFPGA_COMMIT" ] || { echo "ERROR: wrong libfpga commit"; exit 1; }
