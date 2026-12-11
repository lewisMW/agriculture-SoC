#!/usr/bin/env bash
# =====================================================================
# run_stream_out.sh -- stream the routed open design to a merged GDS.
#
# Usage: ./run_stream_out.sh <out_dir> [<routed_db_dir>] PDK_ROOT=<dir> [VAR=value ...]
#   <routed_db_dir> defaults to ../Cadence/scripts/openframe_project_wrapper_signoff
#
# The present design's ASIC_ours/openframe/signoff/run_stream_out.sh (its header
# says what is checked and why), adapted only where that script names its own
# design: this design's environment (../Cadence/scripts/setup_env.sh, no SoC Labs
# set-up), its database and logs, its git_state.sh, and one memory block type
# (DFFRAM512x32, from DFFRAM_ROOT or ASIC_ours/openframe/ip/OL-DFFRAM). The work
# itself is the chip flow's ASIC_ours/Cadence/signoff/run_stream_out.sh, as there,
# with the frame's power-connection blocks merged, the die box on 235/4 and a flat
# netlist (.pg.flat.v) as well.
# Output: <out_dir>/openframe_project_wrapper.gds, .pg.v, .pg_nophys.v, .pg.flat.v,
# .def.gz, check_gds.txt, signoff_stamp.txt, stream_out_stamp.txt. Refuses (exit 2)
# a database that is not the finished, passing build of this checkout's committed
# inputs, unless OF_ALLOW_UNVERIFIED_DB=1.
# =====================================================================
set -uo pipefail
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 1 ] || { sed -n '2,21p' "$0"; exit 2; }
abs () { case "$1" in /*) echo "$1" ;; *) echo "$PWD/$1" ;; esac; }
OUT="$(abs "$1")"; shift
FLOW_DB="$SD/../Cadence/scripts/openframe_project_wrapper_signoff"
DB="$FLOW_DB"
if [ $# -ge 1 ] && [[ "$1" != *=* ]]; then DB="$(abs "$1")"; shift; fi
CHIP="$SD/../../Cadence/signoff"
IN="$(cd "$SD/../../openframe/Cadence/inputs" && pwd)"   # the frame's connection blocks (unchanged)

PDK_ROOT_ARG=""
for a in "$@"; do case "$a" in PDK_ROOT=*) PDK_ROOT_ARG="$(abs "${a#PDK_ROOT=}")" ;; esac; done
if [ -z "$PDK_ROOT_ARG" ]; then
    echo "run_stream_out.sh: give PDK_ROOT=<the sky130A directory> (no default). Nothing streamed."; exit 2
fi
if [ ! -f "$PDK_ROOT_ARG/libs.ref/sky130_fd_sc_hd/gds/sky130_fd_sc_hd.gds" ]; then
    echo "run_stream_out.sh: PDK_ROOT=$PDK_ROOT_ARG has no libs.ref/sky130_fd_sc_hd/gds/sky130_fd_sc_hd.gds"; exit 2
fi

# the database's constraints use $ACCELERATOR_DIR: this design's environment
source "$SD/../Cadence/scripts/setup_env.sh" > /dev/null || { echo "environment setup failed"; exit 2; }

[ -d "$DB" ] || { echo "no routed database $DB"; exit 2; }
DB="$(cd "$DB" && pwd)"; STAMP="$DB.stamp"
stamp_get () { sed -n "s/^$1=//p" "$STAMP" 2>/dev/null | head -1; }
WHY=()
if [ ! -f "$STAMP" ]; then
    WHY+=("it has no stamp ($STAMP): no finished sign-off stage wrote it")
else
    [ "$(stamp_get checks)" = pass ] || WHY+=("its sign-off checks did not pass: $(stamp_get why)")
    of_same_inputs "$(stamp_get commit)" "$OF_GIT_COMMIT" \
        || WHY+=("it was built from commit $(stamp_get commit), whose build inputs are not those of this checkout ($OF_GIT_COMMIT)")
    [ "$(stamp_get dirty)" = 0 ] || WHY+=("it was built with inputs modified or not committed")
    [ "$(stamp_get allow_dirty)" = 0 ] || WHY+=("it is a trial build (OF_ALLOW_DIRTY), or its stamp does not say")
    for st in 1_synth 2_place 3_cts 4_route; do
        read -r sc sd sa <<< "$(stamp_get "stage_$st")"
        if [ -z "${sc:-}" ] || [ "$sc" = none ]; then WHY+=("stage $st has no stamp")
        else
            of_same_inputs "$sc" "$OF_GIT_COMMIT" || WHY+=("stage $st was run at commit $sc, whose build inputs are not those of this checkout")
            [ "${sd:-1}" = 0 ] && [ "${sa:-1}" = 0 ] || WHY+=("stage $st was run with inputs modified, or as a trial build")
        fi
    done
    [ "$OF_GIT_DIRTY" = 0 ] || WHY+=("inputs are modified or not committed in this checkout")
    [ -z "$(find "$DB" -newer "$STAMP" -print -quit 2>/dev/null)" ] \
        || WHY+=("the database has files newer than its stamp: it was written again after the checks")
    if [ "$DB" = "$(cd "$FLOW_DB" 2>/dev/null && pwd)" ]; then
        LOGS="${LOG_DIR:-$SD/../Cadence/logs}"
        for l in "$LOGS"/00_*.log "$LOGS"/01_synth.log "$LOGS"/2_place.log "$LOGS"/3_cts.log "$LOGS"/4_route.log; do
            [ -f "$l" ] && [ "$l" -nt "$STAMP" ] \
                && WHY+=("$(basename "$l") is newer than the database: a later run did not reach the sign-off stage")
        done
        # the synthesis this database was built from must be of the same Hazard3 tree
        S1="$SD/../Cadence/outputs/stamp_1_synth.txt"
        if [ -f "$S1" ] && [ "$(sed -n 's/^hazard3=//p' "$S1")" != "$OS_HAZARD3_COMMIT" ]; then
            WHY+=("the synthesis was made from Hazard3 $(sed -n 's/^hazard3=//p' "$S1"), this checkout's tree is at $OS_HAZARD3_COMMIT")
        fi
    fi
fi
mkdir -p "$OUT"; OUT="$(cd "$OUT" && pwd)"
rm -f "$OUT/UNVERIFIED_DB.txt" "$OUT/signoff_stamp.txt" "$OUT/stream_out_stamp.txt"
if [ ${#WHY[@]} -gt 0 ]; then
    echo "run_stream_out.sh: $DB is not the finished build of this checkout's inputs:"
    printf '    - %s\n' "${WHY[@]}"
    if [ "${OF_ALLOW_UNVERIFIED_DB:-0}" != 1 ]; then
        echo "Nothing streamed. Run the flow to the end on a committed tree, or set"
        echo "OF_ALLOW_UNVERIFIED_DB=1 to stream this database for a look, not for sending."
        exit 2
    fi
    echo "WARNING: streaming it all the same (OF_ALLOW_UNVERIFIED_DB=1); see $OUT/UNVERIFIED_DB.txt"
    printf '%s\n' "${WHY[@]}" > "$OUT/UNVERIFIED_DB.txt"
fi
[ -f "$STAMP" ] && cp "$STAMP" "$OUT/signoff_stamp.txt"
echo "run_stream_out.sh: database of commit $(stamp_get commit), checks $(stamp_get checks) ($(stamp_get date))"
echo "run_stream_out.sh: standard cells from PDK_ROOT=$PDK_ROOT_ARG ($(readlink -f "$PDK_ROOT_ARG"))"
{ echo "design=opensoc"; echo "pdk_root=$PDK_ROOT_ARG"; echo "pdk_root_resolved=$(readlink -f "$PDK_ROOT_ARG")"
  echo "streamed_at_commit=$OF_GIT_COMMIT"; echo "hazard3=$OS_HAZARD3_COMMIT"; echo "libfpga=$OS_LIBFPGA_COMMIT"
  echo "database=$DB"; echo "database_commit=$(stamp_get commit)"
  echo "verified=$([ ${#WHY[@]} -eq 0 ] && echo yes || echo NO)"; echo "date=$(date '+%F %T %z')"
} > "$OUT/stream_out_stamp.txt"

{ cat "$CHIP/sky130_stream.map"
  printf '\n# ---- OpenFrame: die box on prBoundary.boundary\nDIEAREA ALL 235 4\n'
} > "$OUT/openframe_stream.map"

MEMGDS="${DFFRAM_ROOT:-$SD/../../openframe/ip/OL-DFFRAM}/layout/gds"
[ -f "$MEMGDS/DFFRAM512x32.gds" ] || { echo "run_stream_out.sh: no $MEMGDS/DFFRAM512x32.gds (set DFFRAM_ROOT)"; exit 2; }

exec "$CHIP/run_stream_out.sh" "$DB" "$OUT" \
     "EXTRA_GDS=$IN/vccd1_connection.gds $IN/vssd1_connection.gds" \
     "MACRO_GDS_DIRS=$MEMGDS" \
     "MAP=$OUT/openframe_stream.map" FLAT_NETLIST=1 "$@" "PDK_ROOT=$PDK_ROOT_ARG"
