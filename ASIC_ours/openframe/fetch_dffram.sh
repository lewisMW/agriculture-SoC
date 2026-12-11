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
# The released 512-word block (below) goes to <dir>/../DFFRAM512x32-v1.0.1, or to
# $DFFRAM512_ROOT if that is set; the flow looks there too.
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
# The RELEASED 512-word block (Cadence/scripts/config.tcl, of_dffram512 release).
# The repository's main branch has DFFRAM512x32 as re-hardened in March 2024 (commit
# 6757e22: 1199.160 x 1031.665 um); what the shuttle's IP manager installs is the
# release, tag DFFRAM512x32-v1.0.1 of the same repository (commit 02f2636, December
# 2023: 1186.960 x 1021.295 um; its installed LEF, GDS, gate netlist and libraries
# are byte for byte the tag's). The release has far fewer process-antenna
# violations inside it (27 nets over the limit against 89, whole-chip check of
# 8 Dec). Its views go into a directory of their own beside the main-branch copy,
# laid out as the repository is at the tag: the LEF, the GDS, the nine timing/lib
# files (max|nom|min / Slowest|Typical|Fastest, the naming the two small blocks
# have) and the nine extracted models timing/pt-etm (at the tag those ARE this
# layout's). $DFFRAM512_ROOT overrides the place, for this script and for the flow.
REL_TAG=DFFRAM512x32-v1.0.1
REL_COMMIT=02f2636652ab5b6b25d86f13f7c045cd2ab255d0
REL="${DFFRAM512_ROOT:-$(dirname "$DIR")/$REL_TAG}"
if [ ! -f "$REL/layout/lef/DFFRAM512x32.lef" ]; then
    git clone --filter=blob:none --sparse https://github.com/efabless/OL-DFFRAM.git "$REL"
    git -C "$REL" checkout -q "$REL_TAG"
    git -C "$REL" sparse-checkout set --no-cone '/*.md' '/DFFRAM512x32.json' \
        '/hdl/rtl/DFFRAM512x32.v' '/hdl/rtl/DFFRAM.v' '/hdl/sim/DFFRAM512x32.v' \
        '/layout/lef/DFFRAM512x32.lef' '/layout/gds/DFFRAM512x32.gds.gz' \
        '/timing/lib/*/DFFRAM512x32.*.lib' '/timing/pt-etm/DFFRAM512x32/*/*.lib'
    gunzip -c "$REL/layout/gds/DFFRAM512x32.gds.gz" > "$REL/layout/gds/DFFRAM512x32.gds"
else
    echo "already there: $REL"
fi
[ "$(git -C "$REL" rev-parse HEAD)" = "$REL_COMMIT" ] || { echo "ERROR: $REL is not at $REL_TAG ($REL_COMMIT)"; exit 1; }
# the layout must be the release's: the size in the LEF and the GDS as the tag has it
grep -q "SIZE 1186.960 BY 1021.295" "$REL/layout/lef/DFFRAM512x32.lef" || { echo "ERROR: $REL/layout/lef/DFFRAM512x32.lef is not the release's (SIZE 1186.960 BY 1021.295)"; exit 1; }
[ "$(git -C "$REL" hash-object "$REL/layout/gds/DFFRAM512x32.gds.gz")" = 5945945aad5fd9169e5bddb7c4242b3aea5e0c2c ] || { echo "ERROR: $REL/layout/gds/DFFRAM512x32.gds.gz is not the tag's file"; exit 1; }
[ -s "$REL/layout/gds/DFFRAM512x32.gds" ] || { echo "ERROR: $REL/layout/gds/DFFRAM512x32.gds was not unpacked"; exit 1; }
for w in max nom min; do for n in Slowest Typical Fastest; do
    [ -f "$REL/timing/lib/$w/DFFRAM512x32.$n.lib" ] || { echo "ERROR: $REL/timing/lib/$w/DFFRAM512x32.$n.lib was not fetched"; exit 1; }
done; done
for c in ss tt ff; do for w in min nom max; do
    [ -f "$REL/timing/pt-etm/DFFRAM512x32/$c/DFFRAM512x32.$w.lib" ] || { echo "ERROR: $REL/timing/pt-etm/DFFRAM512x32/$c/DFFRAM512x32.$w.lib was not fetched"; exit 1; }
done; done
# The release's nine extracted models misspell the ground pin: pin("VNGD"), where the
# LEF, the netlists and the other libraries have VGND (the repository corrected it
# later, on its main branch: 35e9325). Read as they are, each DFFRAM512x32 instance
# gets a signal input pin VNGD that no netlist connects and no layout has (Innovus:
# "PIN VNGD ... does not have a physical port"), and VGND is "in LEF but not in the
# timing library". Copies with only that name corrected go beside the originals, in
# timing/pt-etm-vgnd; the flow's views take them when they are there
# (Cadence/scripts/openframe_project_wrapper.mmmc) and the originals when not.
for c in ss tt ff; do for w in min nom max; do
    o="$REL/timing/pt-etm/DFFRAM512x32/$c/DFFRAM512x32.$w.lib"
    f="$REL/timing/pt-etm-vgnd/DFFRAM512x32/$c/DFFRAM512x32.$w.lib"
    if [ ! -f "$f" ] || [ "$o" -nt "$f" ]; then
        mkdir -p "$(dirname "$f")"
        sed 's/VNGD/VGND/g' "$o" > "$f.tmp" && mv "$f.tmp" "$f"
    fi
    # exactly the pin's two lines differ, and no VNGD is left
    [ "$(diff "$o" "$f" | grep -c '^<')" = 2 ] && ! grep -q VNGD "$f" || { echo "ERROR: $f is not $o with pin VNGD renamed"; exit 1; }
done; done
if [ -n "$SIM" ] && [ ! -f "$REL/timing/sdf/max/DFFRAM512x32.Slowest.sdf" ]; then
    # the release's gate netlist and SDF (named as the small blocks' are)
    git -C "$REL" sparse-checkout add '/hdl/gl/DFFRAM512x32.v' \
        '/timing/sdf/max/DFFRAM512x32.*.sdf' '/timing/sdf/nom/DFFRAM512x32.*.sdf' '/timing/sdf/min/DFFRAM512x32.*.sdf'
fi
echo "DFFRAM macros in $DIR:"; grep -H -m1 SIZE "$DIR"/layout/lef/*.lef
echo "released 512-word block ($REL_TAG) in $REL:"; grep -H -m1 SIZE "$REL"/layout/lef/DFFRAM512x32.lef
echo "its extracted models with the ground pin's name corrected: $(ls "$REL"/timing/pt-etm-vgnd/DFFRAM512x32/*/*.lib | wc -l) files in timing/pt-etm-vgnd"
echo "extracted timing models: $(ls "$DIR"/timing/pt-etm/*/*/*.lib | wc -l) files (DFFRAM128x32, DFFRAM256x32; ss, tt, ff; min, nom, max)"
[ -z "$SIM" ] || ls "$DIR"/hdl/gl/*.v "$REL"/hdl/gl/*.v
