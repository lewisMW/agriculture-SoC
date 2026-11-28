#!/usr/bin/env bash
# =====================================================================
# run_stream_out.sh -- stream the routed OpenFrame wrapper to a merged GDS.
#
# Usage: ./run_stream_out.sh <out_dir> [<routed_db_dir>] [VAR=value ...]
#   <routed_db_dir> defaults to ../Cadence/scripts/openframe_project_wrapper_signoff
#
# The chip flow's stream-out (../../Cadence/signoff/run_stream_out.sh) with the
# two things the OpenFrame wrapper needs:
#   - the frame's power-connection blocks merged from ../Cadence/inputs
#   - the die box written on 235/4 (prBoundary): ChipFoundry's density check
#     takes the chip area from that layer, and their template has it.
#   - a flat netlist as well (.pg.flat.v): ChipFoundry's LVS compares the
#     netlist's module hierarchy with the layout's, and the layout is flat.
# Output as for the chip script: <out_dir>/openframe_project_wrapper.gds,
# .pg.v, .pg_nophys.v, .pg.flat.v, .def.gz, check_gds.txt. Exit status is check_gds.py's.
#
# Only the result of a finished build of this commit is streamed. The sign-off
# stage (../Cadence/scripts/route_drc.tcl) writes a stamp beside its database,
# <routed_db_dir>.stamp, with the commit and the result of its checks. This script
# refuses (exit 2, nothing streamed) when
#   - there is no stamp, or the checks in it did not pass;
#   - the stamp's commit is not this checkout's HEAD, or either tree had tracked
#     files modified;
#   - a file in the database is newer than its stamp;
#   - for the flow's own database: a log of an earlier stage (inputs, synthesis,
#     place, CTS, route) in ../Cadence/logs, or $LOG_DIR, is newer than the stamp,
#     i.e. a later run started and did not get as far as a new sign-off database.
# OF_ALLOW_UNVERIFIED_DB=1 (environment) streams it all the same, says why it
# should not have, and leaves the reasons in <out_dir>/UNVERIFIED_DB.txt.
# The stamp is copied to <out_dir>/signoff_stamp.txt.
# =====================================================================
set -uo pipefail
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 1 ] || { sed -n '2,29p' "$0"; exit 2; }
OUT="$1"; shift
FLOW_DB="$SD/../Cadence/scripts/openframe_project_wrapper_signoff"
DB="$FLOW_DB"
if [ $# -ge 1 ] && [[ "$1" != *=* ]]; then DB="$1"; shift; fi
CHIP="$SD/../../Cadence/signoff"
IN="$(cd "$SD/../Cadence/inputs" && pwd)"

# the database's constraints use $ACCELERATOR_DIR, so it needs the flow environment
# (its stdout is not wanted here; what it has to say about the checkout is on stderr)
source "$SD/../Cadence/scripts/setup_env.sh" > /dev/null || { echo "environment setup failed"; exit 2; }

# ---- is this database the finished build of this commit? ----------------------
[ -d "$DB" ] || { echo "no routed database $DB"; exit 2; }
DB="$(cd "$DB" && pwd)"; STAMP="$DB.stamp"
stamp_get () { sed -n "s/^$1=//p" "$STAMP" 2>/dev/null | head -1; }
WHY=()
if [ ! -f "$STAMP" ]; then
    WHY+=("it has no stamp ($STAMP): no finished sign-off stage wrote it")
else
    [ "$(stamp_get checks)" = pass ] || WHY+=("its sign-off checks did not pass: $(stamp_get why)")
    [ "$(stamp_get commit)" = "$OF_GIT_COMMIT" ] && [ "$OF_GIT_COMMIT" != unknown ] \
        || WHY+=("it was built from commit $(stamp_get commit), and this checkout is at $OF_GIT_COMMIT")
    [ "$(stamp_get dirty)" = 0 ] || WHY+=("it was built with tracked files modified")
    [ "$OF_GIT_DIRTY" = 0 ] || WHY+=("tracked files are modified in this checkout")
    [ -z "$(find "$DB" -newer "$STAMP" -print -quit 2>/dev/null)" ] \
        || WHY+=("the database has files newer than its stamp: it was written again after the checks")
    if [ "$DB" = "$(cd "$FLOW_DB" 2>/dev/null && pwd)" ]; then
        LOGS="${LOG_DIR:-$SD/../Cadence/logs}"
        for l in "$LOGS"/00_*.log "$LOGS"/01_synth.log "$LOGS"/2_place.log "$LOGS"/3_cts.log "$LOGS"/4_route.log; do
            [ -f "$l" ] && [ "$l" -nt "$STAMP" ] \
                && WHY+=("$(basename "$l") is newer than the database: a later run did not reach the sign-off stage")
        done
    fi
fi
mkdir -p "$OUT"; OUT="$(cd "$OUT" && pwd)"
rm -f "$OUT/UNVERIFIED_DB.txt" "$OUT/signoff_stamp.txt"
if [ ${#WHY[@]} -gt 0 ]; then
    echo "run_stream_out.sh: $DB is not the finished build of this commit:"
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

{ cat "$CHIP/sky130_stream.map"
  printf '\n# ---- OpenFrame: die box on prBoundary.boundary\nDIEAREA ALL 235 4\n'
} > "$OUT/openframe_stream.map"

# The memory blocks' layouts, by OF_MEM as in ../Cadence/scripts/config.tcl:
# ChipFoundry's pre-hardened blocks (../fetch_dffram.sh; DFFRAM_ROOT overrides) or
# the DFFRAM compiler's products (DFFRAM_COMPILER_ROOT overrides).
case "${OF_MEM:-prebuilt}" in
  prebuilt)   MEMGDS="${DFFRAM_ROOT:-$SD/../ip/OL-DFFRAM}/layout/gds" ;;
  compiler_*) MEMROOT="${DFFRAM_COMPILER_ROOT:-$SD/../ip/DFFRAM_${OF_MEM#compiler_}}"
              MEMGDS="$MEMROOT/RAM1024/gds $MEMROOT/RAM512/gds" ;;
  *) echo "OF_MEM is '${OF_MEM}'"; exit 2 ;;
esac

exec "$CHIP/run_stream_out.sh" "$DB" "$OUT" \
     "EXTRA_GDS=$IN/vccd1_connection.gds $IN/vssd1_connection.gds" \
     "MACRO_GDS_DIRS=$MEMGDS" \
     "MAP=$OUT/openframe_stream.map" FLAT_NETLIST=1 "$@"
