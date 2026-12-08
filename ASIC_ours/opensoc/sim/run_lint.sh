#!/bin/bash
# =====================================================================
# run_lint.sh -- Verilator lint (-Wall) of the whole open SoC, wrapper down,
# with the simulation models of the macros. Waivers for the files this design
# does not change are in sim/lint_waivers.vlt, each with its reason.
# Usage: sim/run_lint.sh [extra verilator args, e.g. +define+OPENSOC_RAM_2BLK]
# Needs verilator in PATH and the Hazard3 tree (./fetch_hazard3.sh).
# Prints the warnings and "LINT CLEAN" or "LINT: <n> warnings".
# =====================================================================
set -euo pipefail
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(dirname "$SD")"
FILES=$(python3 -I "$SD/flist.py" verilator "$ROOT/rtl/opensoc.f" "$ROOT/rtl/opensoc_sim.f")
set +e
# shellcheck disable=SC2086
OUT=$(verilator --lint-only -Wall --top-module openframe_project_wrapper \
      "$SD/lint_waivers.vlt" $FILES "$@" 2>&1)
RC=$?
set -e
echo "$OUT"
N=$(echo "$OUT" | grep -c '^%Warning' || true)
if [ $RC -eq 0 ] && [ "$N" -eq 0 ]; then echo "LINT CLEAN"; else echo "LINT: $N warnings (exit $RC)"; exit 1; fi
