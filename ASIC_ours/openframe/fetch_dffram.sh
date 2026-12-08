#!/bin/bash
# =====================================================================
# fetch_dffram.sh -- get the DFFRAM macros the OpenFrame wrapper uses.
#
# ChipFoundry's pre-hardened DFFRAM blocks (github.com/efabless/OL-DFFRAM,
# Apache-2.0): DFFRAM512x32 (2 kbyte), DFFRAM256x32 (1 kbyte), DFFRAM128x32
# (512 byte), each with LEF, GDS, timing libraries and Verilog. They are not
# kept in this repository (about 110 MB); this fetches the views the flow
# needs, at the commit the flow was run with.
#
# Timing models. timing/lib has a library per corner for each block. For the two
# small blocks those are scalar files of an older run (one clock transition; in
# the typical and fast files the clock-to-output delays are the slow corner's),
# and the repository also has better ones, extracted from the blocks' netlists:
# timing/pt-etm/<block>/{ss,tt,ff}/<block>.{min,nom,max}.lib. Those are fetched
# for DFFRAM256x32 and DFFRAM128x32 and the flow uses them when they are there
# (Cadence/scripts/openframe_project_wrapper.mmmc, OF_DFFRAM_ETM). Not for
# DFFRAM512x32: its pt-etm models predate its final layout, and its timing/lib
# files are proper per-corner libraries. Running this script again on an
# existing copy adds them.
#
# Usage: ./fetch_dffram.sh [--sim] [dir]   default dir: ip/OL-DFFRAM beside this script
# The flow looks there, or in $DFFRAM_ROOT if that is set.
#   --sim  also fetch each block's gate netlist (hdl/gl) and its SDF for the
#          slow, typical and fast corners (about 330 MB more), for the gate-level
#          simulation with the memories as gates (sim/run_gl_sim.sh, MEM_GATES=1).
#          Can be run after a plain fetch.
# =====================================================================
set -euo pipefail
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SIM=""; if [ "${1:-}" = "--sim" ]; then SIM=1; shift; fi
DIR="${1:-$SD/ip/OL-DFFRAM}"
COMMIT=8aaa518          # 29 Sep 2025
if [ ! -f "$DIR/layout/lef/DFFRAM512x32.lef" ]; then
    mkdir -p "$(dirname "$DIR")"
    git clone --filter=blob:none --sparse https://github.com/efabless/OL-DFFRAM.git "$DIR"
    git -C "$DIR" checkout -q "$COMMIT"
    git -C "$DIR" sparse-checkout set --no-cone '/*.md' '/*.txt' '/*.yaml' \
        '/hdl/rtl/' '/hdl/sim/' '/layout/lef/' '/layout/gds/' '/timing/lib/' '/PnR/'
    for g in "$DIR"/layout/gds/*.gds.gz; do gunzip -c "$g" > "${g%.gz}"; done    # (gzip 1.5 has no -k)
else
    echo "already there: $DIR"
fi
# the two small blocks' extracted timing models (about 8 MB; the .db files beside
# them are not needed)
if [ ! -f "$DIR/timing/pt-etm/DFFRAM128x32/ss/DFFRAM128x32.max.lib" ] || [ ! -f "$DIR/timing/pt-etm/DFFRAM256x32/ss/DFFRAM256x32.max.lib" ]; then
    git -C "$DIR" sparse-checkout add '/timing/pt-etm/DFFRAM128x32/*/*.lib' '/timing/pt-etm/DFFRAM256x32/*/*.lib'
fi
for b in DFFRAM128x32 DFFRAM256x32; do for c in ss tt ff; do for w in min nom max; do
    [ -f "$DIR/timing/pt-etm/$b/$c/$b.$w.lib" ] || { echo "ERROR: $DIR/timing/pt-etm/$b/$c/$b.$w.lib was not fetched"; exit 1; }
done; done; done
if [ -n "$SIM" ] && [ ! -f "$DIR/timing/sdf/max/DFFRAM128x32.Slowest.sdf" ]; then
    # the 512-word block's SDF files are one directory per corner; the other two
    # blocks' are max/nom/min directories holding Slowest, Typical and Fastest
    git -C "$DIR" sparse-checkout add '/hdl/gl/' \
        '/timing/sdf/max_ss_100C_1v60/' '/timing/sdf/nom_tt_025C_1v80/' '/timing/sdf/min_ff_n40C_1v95/' \
        '/timing/sdf/max/' '/timing/sdf/nom/' '/timing/sdf/min/'
fi
echo "DFFRAM macros in $DIR:"; grep -H -m1 SIZE "$DIR"/layout/lef/*.lef
echo "extracted timing models: $(ls "$DIR"/timing/pt-etm/*/*/*.lib | wc -l) files (DFFRAM128x32, DFFRAM256x32; ss, tt, ff; min, nom, max)"
[ -z "$SIM" ] || ls "$DIR"/hdl/gl/*.v
