#!/usr/bin/env bash
# =====================================================================
# write_sim_netlist.sh -- netlist and SDF of the routed open design for gate-level
# simulation: the present design's ASIC_ours/openframe/sim/write_sim_netlist.tcl,
# unchanged (flat netlist with power pins and no fill/tap/decap cells; SDF triplets
# fast : typical : slow from cold_analysis_view_hold, typical_analysis_view and
# default_analysis_view_setup, which this design's .mmmc has too), run in this
# design's environment.
#
# Usage: ./write_sim_netlist.sh <out_dir> [<routed_db_dir>]
#   <routed_db_dir> defaults to ../Cadence/scripts/openframe_project_wrapper_signoff
# Writes <out_dir>/openframe_project_wrapper.sim.v, .sim.sdf, SIM_NETLIST_OK.
# The SDF names instances by hierarchy and the netlist is flat: run
# ASIC_ours/openframe/sim/sdf_flat_names.py on it before annotating.
# =====================================================================
set -uo pipefail
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 1 ] || { sed -n '2,15p' "$0"; exit 2; }
OUT="$1"; DB="${2:-$SD/../Cadence/scripts/openframe_project_wrapper_signoff}"
[ -d "$DB" ] || { echo "no routed database $DB"; exit 2; }
DB="$(cd "$DB" && pwd)"; mkdir -p "$OUT/work"; OUT="$(cd "$OUT" && pwd)"
source "$SD/../Cadence/scripts/setup_env.sh" > /dev/null || { echo "environment setup failed"; exit 2; }
cd "$OUT/work" || exit 2
innovus -stylus -no_gui -batch -execute "set DB {$DB}; set OUT {$OUT}" \
    -files "$SD/../../openframe/sim/write_sim_netlist.tcl" -log "$OUT/sim_netlist" < /dev/null > /dev/null 2>&1
[ -f "$OUT/SIM_NETLIST_OK" ] || { echo "no netlist: see $OUT/sim_netlist.log"; exit 2; }
grep -a "^SIM_NETLIST" "$OUT/sim_netlist.log"
