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
#                        The directory must hold THAT hardening's LEF (the two have one
#                        name; the SIZE line tells them apart, config.tcl's own test):
#                        exit 2 with a message naming DFFRAM512_ROOT or DFFRAM_ROOT if
#                        it is missing or the other one's.
# OF_DFFRAM512 (environment, repository | release) takes the place of config.tcl's line:
# run_chain.sh sets it to what the DATABASE under check was built with (build_config.py),
# so that every step takes the block's views of the build, not of this tree.
# Exit 2 with a message if the line is missing or says something else.
# =====================================================================
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
W="$(sed -n 's/^set of_dffram512  *\([A-Za-z0-9_]*\).*$/\1/p' "$SD/../Cadence/scripts/config.tcl" | head -1)"
FROM="config.tcl's of_dffram512"
[ -n "${OF_DFFRAM512:-}" ] && { W="$OF_DFFRAM512"; FROM="OF_DFFRAM512 (environment)"; }
MAIN="${DFFRAM_ROOT:-$SD/../ip/OL-DFFRAM}"
case "$W" in
  repository) DIR="$MAIN" ;;
  release)    DIR="${DFFRAM512_ROOT:-$(dirname "$MAIN")/DFFRAM512x32-v1.0.1}" ;;
  *) echo "dffram512.sh: $FROM is '$W'; repository or release" >&2; exit 2 ;;
esac
case "${1:-which}" in
  which) echo "$W" ;;
  dir)   L="$DIR/layout/lef/DFFRAM512x32.lef"
         if [ ! -f "$L" ]; then
             if [ "$W" = release ]; then
                 echo "dffram512.sh: the released DFFRAM512x32 is not in $DIR (no layout/lef/DFFRAM512x32.lef there). Set DFFRAM512_ROOT to the released block's directory (../fetch_dffram.sh fetches it; without DFFRAM512_ROOT it is looked for as DFFRAM512x32-v1.0.1 beside DFFRAM_ROOT)." >&2
             else
                 echo "dffram512.sh: no $L (the repository's DFFRAM512x32: DFFRAM_ROOT names the blocks' directory, ../fetch_dffram.sh fetches it)." >&2
             fi
             exit 2
         fi
         case "$W" in repository) S="SIZE 1199.160 BY 1031.665" ;; release) S="SIZE 1186.960 BY 1021.295" ;; esac
         head -c 4000 "$L" | grep -q "$S" || {
             echo "dffram512.sh: $L is not the $W DFFRAM512x32 ($S expected in its LEF; $FROM says $W): DFFRAM512_ROOT (the released block's directory) or DFFRAM_ROOT (the repository's) names the other hardening." >&2; exit 2; }
         echo "$DIR" ;;
  *) sed -n '2,15p' "$0"; exit 2 ;;
esac
