#!/usr/bin/env bash
# =====================================================================
# run_scan_check.sh -- scan-chain check of the routed open design: the present
# design's ASIC_ours/openframe/signoff/run_scan_check.sh (with scan_membership.py
# and ../sim/tb_scan_gl.v), called unchanged with this design's environment
# (OF_FLOW_DIR), synthesis scan-chain report and scan DEF, and chain_ACCEL required
# to hold the sensing peripheral's flops only (u_sensing). That script: every chain
# traced through the routed netlist must hold the flops synthesis put in it; then a
# gate-level simulation enters scan mode as on silicon, shifts a pseudo-random
# stream through every chain (each scan-out must be its scan-in delayed by exactly
# the chain's length), checks that SE alone shifts nothing after a functional
# reset, and that each reset source with TEST low leaves scan mode.
#
# Usage: ./run_scan_check.sh <out_dir> [<routed_db_dir>]
#   <routed_db_dir> defaults to ../Cadence/scripts/openframe_project_wrapper_signoff
#   SCAN_REPORT=, SCAN_DEF=, SCAN_ONLY= as in that script (defaults: this design's)
#   A netlist already in <out_dir>/net (openframe_project_wrapper.sim.v with
#   SIM_NETLIST_OK beside it) is used instead of writing one from the database.
# Output: <out_dir>/net (sim netlist), xrun.log, scan_check.txt. Exit 0 only if both pass.
# =====================================================================
set -uo pipefail
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 1 ] || { sed -n '2,20p' "$0"; exit 2; }
export OF_FLOW_DIR="$(cd "$SD/../Cadence" && pwd)"
export SCAN_REPORT="${SCAN_REPORT:-$OF_FLOW_DIR/outputs/openframe_project_wrapper_scan_chains_44pin.rep}"
export SCAN_DEF="${SCAN_DEF:-$OF_FLOW_DIR/outputs/openframe_project_wrapper.def}"
export SCAN_ONLY="${SCAN_ONLY:-chain_ACCEL=u_sensing}"
exec "$SD/../../openframe/signoff/run_scan_check.sh" "$1" "${2:-$OF_FLOW_DIR/scripts/openframe_project_wrapper_signoff}"
