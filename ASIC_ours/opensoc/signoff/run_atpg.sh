#!/usr/bin/env bash
# =====================================================================
# run_atpg.sh -- stuck-at ATPG (Cadence Modus) of the routed open design, with every
# pattern set simulated in Xcelium on the same netlist with the sign-off SDF: the
# present design's ASIC_ours/openframe/signoff/run_atpg.sh (with its atpg/ pin
# assignment and scan-entry sequence), called unchanged with this design's flow
# directory (OF_FLOW_DIR: environment, synthesis session, the ATPG cell library that
# run_flow.sh's first stage writes to ../Cadence/outputs/atpg) and the ADC's
# instance in this design's hierarchical netlist (OF_ATPG_ADC). That script's
# header describes the two parts: "full" (the whole chip, committed patterns) and
# "adc" (the ADC alone with its comparator mocked; not for production).
#
# Usage: ./run_atpg.sh <out_dir> [<routed_db_dir>]
#   <routed_db_dir> defaults to ../Cadence/scripts/openframe_project_wrapper_signoff
#   NET_DIR=, PARTS=, SDF_MTM=, SEQDEPTH=, MODUS= as in that script
#   <out_dir> must be new: that script would replace it.
# Output: <out_dir>/atpg_summary.txt. Exit 0 only if every part traces all four
# chains and its simulation has no miscompare.
# =====================================================================
set -uo pipefail
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 1 ] || { sed -n '2,19p' "$0"; exit 2; }
[ ! -e "$1" ] || { echo "$1 exists; give a new <out_dir>"; exit 2; }
export OF_FLOW_DIR="$(cd "$SD/../Cadence" && pwd)"
# The ADC's block (u_soc/u_sensing/u_adc, kept as a level of hierarchy by
# ../Cadence/scripts/dft_setup.tcl) as the hierarchical netlist names it: the levels
# synthesis kept joined with ".", the ones it dissolved with "_" (on 6 Dec:
# u_soc_u_sensing_u_adc). Found in the synthesis netlist, whose hierarchy the routed
# one keeps.
if [ -z "${OF_ATPG_ADC:-}" ]; then
    OF_ATPG_ADC="$(python3 - "$OF_FLOW_DIR/outputs/openframe_project_wrapper_gate.v" <<'PY'
import re, sys
t = open(sys.argv[1]).read()
mods = {}                      # module -> its text
for m in re.finditer(r"(?ms)^module\s+(\S+?)\s*\(.*?^endmodule", t):
    mods[m.group(1)] = m.group(0)
def parent(child):             # (module, instance) that instantiates module child
    for name, body in mods.items():
        m = re.search(r"(?m)^\s*%s\s+([^\s(]+)\s*\(" % re.escape(child), body)
        if m and name != child:
            return name, m.group(1)
    return None
adc = [n for n in mods if n.startswith("sar_adc")]
if len(adc) != 1:
    sys.exit("run_atpg.sh: %d sar_adc modules in the synthesis netlist" % len(adc))
path, cur = [], adc[0]
while cur != "openframe_project_wrapper":
    p = parent(cur)
    if p is None:
        sys.exit("run_atpg.sh: no instance of module %s" % cur)
    cur, inst = p
    path.insert(0, inst.lstrip("\\"))
print(".".join(path))
PY
)" || exit 2
fi
export OF_ATPG_ADC
echo "run_atpg.sh: the ADC's block is $OF_ATPG_ADC"
exec "$SD/../../openframe/signoff/run_atpg.sh" "$1" "${2:-$OF_FLOW_DIR/scripts/openframe_project_wrapper_signoff}"
