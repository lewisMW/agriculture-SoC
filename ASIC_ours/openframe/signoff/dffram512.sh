#!/usr/bin/env bash
# =====================================================================
# dffram512.sh -- which DFFRAM512x32 the build is made with, for the scripts that run
# after it. The switch is ONE line of ../Cadence/scripts/config.tcl, "set of_dffram512
# repository|release" (the reasons are there); this reads it.
#
#   dffram512.sh which   repository | release
#   dffram512.sh dir     the directory that holds the block's views, laid out as the
#                        blocks' repository is (layout/lef, layout/gds, timing, hdl):
#                          repository  $DFFRAM_ROOT, or ../ip/OL-DFFRAM
#                          release     $DFFRAM512_ROOT, or DFFRAM512x32-v1.0.1 beside
#                                      the former (../fetch_dffram.sh puts it there)
# Exit 2 with a message if the line is missing or says something else.
# =====================================================================
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
W="$(sed -n 's/^set of_dffram512  *\([A-Za-z0-9_]*\).*$/\1/p' "$SD/../Cadence/scripts/config.tcl" | head -1)"
MAIN="${DFFRAM_ROOT:-$SD/../ip/OL-DFFRAM}"
case "$W" in
  repository) DIR="$MAIN" ;;
  release)    DIR="${DFFRAM512_ROOT:-$(dirname "$MAIN")/DFFRAM512x32-v1.0.1}" ;;
  *) echo "dffram512.sh: config.tcl's of_dffram512 is '$W'; repository or release" >&2; exit 2 ;;
esac
case "${1:-which}" in
  which) echo "$W" ;;
  dir)   echo "$DIR" ;;
  *) sed -n '2,15p' "$0"; exit 2 ;;
esac
