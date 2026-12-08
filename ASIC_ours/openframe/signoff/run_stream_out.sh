#!/usr/bin/env bash
# =====================================================================
# run_stream_out.sh -- stream the routed OpenFrame wrapper to a merged GDS.
#
# Usage: ./run_stream_out.sh <out_dir> [<routed_db_dir>] PDK_ROOT=<dir> [VAR=value ...]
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
# PDK_ROOT=<the sky130A directory> has to be given, as one of the VAR=value
# arguments: the standard cells' and pads' GDS is merged from it, a cell of the
# same name wins over the copy inside a macro's GDS, and two PDK copies need not
# hold the same cell (sky130_fd_sc_hd__conb_1 differs by 0.52 um2 on two layers
# between the open PDK installed on the build machine and the one ChipFoundry's
# pre-hardened memory blocks were built with, 3,072 instances). For a
# ChipFoundry submission it is <project_dir>/dependencies/pdks/sky130A. There is
# no default; the choice is printed and written to <out_dir>/stream_out_stamp.txt.
#
# Only the result of a finished build of these inputs is streamed. The sign-off
# stage (../Cadence/scripts/route_drc.tcl) writes a stamp beside its database,
# <routed_db_dir>.stamp, with the commit, the stamps of the stages before it and
# the result of its checks. This script refuses (exit 2, nothing streamed) when
#   - there is no stamp, or the checks in it did not pass;
#   - the database, or a stage it was built from, is of a commit whose build
#     inputs differ from this checkout's HEAD (git_state.sh says what counts as
#     an input: a later commit that only touches documentation or a script that
#     runs after the build, this one included, does not stop the stream-out);
#   - the database, a stage before it, or this checkout had inputs modified, or
#     the build was a trial one (OF_ALLOW_DIRTY), or a stage has no stamp;
#   - a file in the database is newer than its stamp;
#   - for the flow's own database: a log of an earlier stage (inputs, synthesis,
#     place, CTS, route) in ../Cadence/logs, or $LOG_DIR, is newer than the stamp,
#     i.e. a later run started and did not get as far as a new sign-off database.
# OF_ALLOW_UNVERIFIED_DB=1 (environment) streams it all the same, says why it
# should not have, and leaves the reasons in <out_dir>/UNVERIFIED_DB.txt.
# The database's stamp is copied to <out_dir>/signoff_stamp.txt.
# =====================================================================
set -uo pipefail
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 1 ] || { sed -n '2,41p' "$0"; exit 2; }
# (paths made absolute here: setup_env.sh, sourced below, changes directory)
abs () { case "$1" in /*) echo "$1" ;; *) echo "$PWD/$1" ;; esac; }
OUT="$(abs "$1")"; shift
FLOW_DB="$SD/../Cadence/scripts/openframe_project_wrapper_signoff"
DB="$FLOW_DB"
if [ $# -ge 1 ] && [[ "$1" != *=* ]]; then DB="$(abs "$1")"; shift; fi
CHIP="$SD/../../Cadence/signoff"
IN="$(cd "$SD/../Cadence/inputs" && pwd)"

# ---- which PDK copy the cells' layout comes from --------------------------------
PDK_ROOT_ARG=""
for a in "$@"; do case "$a" in PDK_ROOT=*) PDK_ROOT_ARG="$(abs "${a#PDK_ROOT=}")" ;; esac; done
if [ -z "$PDK_ROOT_ARG" ]; then
    echo "run_stream_out.sh: give PDK_ROOT=<the sky130A directory> (no default: see the header)."
    echo "Nothing streamed."
    exit 2
fi
if [ ! -f "$PDK_ROOT_ARG/libs.ref/sky130_fd_sc_hd/gds/sky130_fd_sc_hd.gds" ]; then
    echo "run_stream_out.sh: PDK_ROOT=$PDK_ROOT_ARG has no libs.ref/sky130_fd_sc_hd/gds/sky130_fd_sc_hd.gds"
    exit 2
fi

# the database's constraints use $ACCELERATOR_DIR, so it needs the flow environment
# (its stdout is not wanted here; what it has to say about the checkout is on stderr)
source "$SD/../Cadence/scripts/setup_env.sh" > /dev/null || { echo "environment setup failed"; exit 2; }

# ---- is this database the finished build of these inputs? ------------------------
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
    [ "$(stamp_get dirty)" = 0 ] || WHY+=("it was built with tracked inputs modified")
    [ "$(stamp_get allow_dirty)" = 0 ] || WHY+=("it is a trial build (OF_ALLOW_DIRTY), or its stamp does not say")
    for st in 1_synth 2_place 3_cts 4_route; do
        read -r sc sd sa <<< "$(stamp_get "stage_$st")"
        if [ -z "${sc:-}" ] || [ "$sc" = none ]; then WHY+=("stage $st has no stamp")
        else
            of_same_inputs "$sc" "$OF_GIT_COMMIT" || WHY+=("stage $st was run at commit $sc, whose build inputs are not those of this checkout")
            [ "${sd:-1}" = 0 ] && [ "${sa:-1}" = 0 ] || WHY+=("stage $st was run with tracked inputs modified, or as a trial build")
        fi
    done
    [ "$OF_GIT_DIRTY" = 0 ] || WHY+=("tracked inputs are modified in this checkout")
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
echo "run_stream_out.sh: standard cells and pads from PDK_ROOT=$PDK_ROOT_ARG ($(readlink -f "$PDK_ROOT_ARG"))"
{ echo "pdk_root=$PDK_ROOT_ARG"; echo "pdk_root_resolved=$(readlink -f "$PDK_ROOT_ARG")"
  echo "streamed_at_commit=$OF_GIT_COMMIT"; echo "database=$DB"; echo "database_commit=$(stamp_get commit)"
  echo "verified=$([ ${#WHY[@]} -eq 0 ] && echo yes || echo NO)"; echo "date=$(date '+%F %T %z')"
} > "$OUT/stream_out_stamp.txt"

{ cat "$CHIP/sky130_stream.map"
  printf '\n# ---- OpenFrame: die box on prBoundary.boundary\nDIEAREA ALL 235 4\n'
} > "$OUT/openframe_stream.map"

# The memory blocks' layouts, by OF_MEM as in ../Cadence/scripts/config.tcl:
# ChipFoundry's pre-hardened blocks (../fetch_dffram.sh; DFFRAM_ROOT overrides) or
# the DFFRAM compiler's products (DFFRAM_COMPILER_ROOT overrides).
case "${OF_MEM:-prebuilt}" in
  prebuilt)   MEMGDS="${DFFRAM_ROOT:-$SD/../ip/OL-DFFRAM}/layout/gds"
              # the 512-word block: its own directory FIRST when the build has the
              # released block (config.tcl's of_dffram512; dffram512.sh). The first
              # directory that holds <master>.gds is the one taken (stream_out.tcl).
              # Which one: what the DATABASE was built with (build_config.py reads its own
              # LEF and cross-checks the build's log and this tree's config.tcl), not what
              # this tree's config.tcl says today.
              K512="$(python3 "$SD/build_config.py" dffram512 --db "$DB" ${OF_DFFRAM512:+--other-build})" \
                  || { echo "$K512"; echo "run_stream_out.sh: the 512-word block of the database is not the one this run would stream"; exit 2; }
              [ "$K512" = none ] || export OF_DFFRAM512="$K512"
              D512="$("$SD/dffram512.sh" dir)" || exit 2
              "$SD/dffram512.sh" which > "$OUT/dffram512.txt"     # (run_lvs.sh takes the block's pins by this record)
              if [ "$D512/layout/gds" != "$MEMGDS" ]; then
                  [ -s "$D512/layout/gds/DFFRAM512x32.gds" ] || { echo "no $D512/layout/gds/DFFRAM512x32.gds (../fetch_dffram.sh; DFFRAM512_ROOT)"; exit 2; }
                  MEMGDS="$D512/layout/gds $MEMGDS"
              fi
              echo "run_stream_out.sh: DFFRAM512x32 is the $("$SD/dffram512.sh" which) block, from $D512/layout/gds"
              # ... and that has to be the block the DATABASE was built with: the two
              # hardenings have one cell name, and this script reads the choice from this
              # tree's config.tcl, which need not be the tree that built the database (a
              # chain run on another build's database). The database keeps the LEFs it
              # read (libs/lef); the 512-word block's must be this directory's.
              if [ -e "$DB/libs/lef/DFFRAM512x32.lef" ] && ! cmp -s "$DB/libs/lef/DFFRAM512x32.lef" "$D512/layout/lef/DFFRAM512x32.lef"; then
                  echo "run_stream_out.sh: $DB was built with another DFFRAM512x32 ($(grep -m1 SIZE "$DB/libs/lef/DFFRAM512x32.lef" | tr -s ' ')) than this tree's config.tcl names ($("$SD/dffram512.sh" which):$(grep -m1 SIZE "$D512/layout/lef/DFFRAM512x32.lef" | tr -s ' ')). Nothing streamed: its GDS would not be the block of the layout."
                  exit 2
              fi ;;
  compiler_*) MEMROOT="${DFFRAM_COMPILER_ROOT:-$SD/../ip/DFFRAM_${OF_MEM#compiler_}}"
              MEMGDS="$MEMROOT/RAM1024/gds $MEMROOT/RAM512/gds" ;;
  *) echo "OF_MEM is '${OF_MEM}'"; exit 2 ;;
esac

exec "$CHIP/run_stream_out.sh" "$DB" "$OUT" \
     "EXTRA_GDS=$IN/vccd1_connection.gds $IN/vssd1_connection.gds" \
     "MACRO_GDS_DIRS=$MEMGDS" \
     "MAP=$OUT/openframe_stream.map" FLAT_NETLIST=1 "$@" "PDK_ROOT=$PDK_ROOT_ARG"
