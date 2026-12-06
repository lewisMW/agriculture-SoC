#!/usr/bin/env bash
# =====================================================================
# run_lec.sh -- logic equivalence (Conformal LEC) of the open design: the present
# design's ASIC_ours/openframe/signoff/run_lec.sh, called unchanged with this
# design's flow directory (OF_FLOW_DIR: environment, Genus' dofile, netlists) and
# scan-select flop (OF_LEC_CFG: u_scan_cfg/cfg_scan_reg, ../rtl/opensoc_scan_cfg.v):
#   lec1  RTL -> synthesis netlist   (Genus' dofile, adjusted by that script)
#   lec2  synthesis netlist -> signoff netlist (routed database)
# Scan is held off in both, as there: cfg_scan constrained to 0 in golden and
# revised, so the scan chains and their reordering are out of the comparison while
# every output, the scan-out pads' functional values included, is compared.
#
# Usage: ./run_lec.sh <out_dir> [lec1|lec2|both] [<routed_db_dir>]
#   <routed_db_dir> defaults to ../Cadence/scripts/openframe_project_wrapper_signoff
#   <out_dir> must not have lec1/ or lec2/ in it yet (that script replaces them)
# Output: <out_dir>/lec1, lec2 (dofile, log, reports); lec_summary.txt.
# Exit 0 only if every compare run passes.
# =====================================================================
set -uo pipefail
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 1 ] || { sed -n '2,18p' "$0"; exit 2; }
OUT="$1"; WHAT="${2:-both}"
for d in lec1 lec2; do
    [ ! -e "$OUT/$d" ] || { echo "$OUT/$d exists; use a new <out_dir>"; exit 2; }
done
export OF_FLOW_DIR="$(cd "$SD/../Cadence" && pwd)"
export OF_LEC_CFG=u_scan_cfg/cfg_scan_reg
exec "$SD/../../openframe/signoff/run_lec.sh" "$OUT" "$WHAT" "${3:-$OF_FLOW_DIR/scripts/openframe_project_wrapper_signoff}"
