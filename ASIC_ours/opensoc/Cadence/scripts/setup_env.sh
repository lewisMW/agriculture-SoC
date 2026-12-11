#!/bin/bash
# Environment for the open design's ASIC flow (ASIC_ours/opensoc). SOURCE it:
#   source setup_env.sh
#
# The open design is built from its own RTL file list (../../rtl/opensoc.f) and
# the third-party tree that ../../fetch_hazard3.sh fetches; nothing of the SoC
# Labs project set-up is needed, and nothing of it is sourced here. What is set
# is what the flow's scripts read:
#   PATH                   Genus, Innovus (DDI221) and Conformal (CONFRML241:
#                          1_synthesis.tcl's check_cpf shells out to it)
#   SOCLABS_ASIC_FLOW_DIR  where the stage scripts are: the P&R stages source
#                          $SOCLABS_ASIC_FLOW_DIR/Cadence/procs.tcl. The stage
#                          scripts (nanosoc/asic_flow/Cadence/*.tcl) are generic
#                          Tcl of the SoC Labs flow and are used as they are.
#   ACCELERATOR_DIR        the sensing peripheral's directory: the constraints
#                          source its ADC/sar_adc.sdc (and a database read later
#                          re-reads them, so sign-off scripts need it too)
#   HAZARD3                the fetched Hazard3 tree, for $HAZARD3/ paths in the
#                          file list (fixed: ../../ip/hazard3)
#   OF_GIT_COMMIT, OF_GIT_DIRTY, OF_GIT_BRANCH
#                          the commit the build is of, for the stamps
#                          (../../signoff/git_state.sh says what counts)
# and two shell functions for run_flow.sh and the sign-off wrappers:
#   of_git_state, of_same_inputs (git_state.sh)
# The licence server comes from the caller's environment (CDS_LIC_FILE).

_OS_SETUP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export REPO_ROOT="$(cd "$_OS_SETUP_DIR/../../../.." && pwd)"
_OS_DIR="$REPO_ROOT/ASIC_ours/opensoc"

of_git_state ()   { "$_OS_DIR/signoff/git_state.sh"; }
of_same_inputs () { "$_OS_DIR/signoff/git_state.sh" same "$1" "$2"; }

export PATH=/opt/cadence/installs/DDI221/bin:/opt/cadence/installs/CONFRML241/bin:$PATH

if [ -z "${CDS_LIC_FILE:-}${LM_LICENSE_FILE:-}" ]; then
    echo "ERROR: set CDS_LIC_FILE to your Cadence licence server (port@host) first." >&2
    return 1
fi

export SOCLABS_ASIC_FLOW_DIR="$REPO_ROOT/nanosoc/asic_flow"
export ACCELERATOR_DIR="$REPO_ROOT/agriculture_soc_main"
export HAZARD3="$_OS_DIR/ip/hazard3"

for _f in "$SOCLABS_ASIC_FLOW_DIR/Cadence/1_synthesis.tcl" "$SOCLABS_ASIC_FLOW_DIR/Cadence/procs.tcl" \
          "$ACCELERATOR_DIR/ADC/sar_adc.sdc" "$_OS_DIR/rtl/opensoc.f"; do
    [ -f "$_f" ] || { echo "ERROR: setup_env.sh: missing $_f" >&2; return 1; }
done
if [ ! -f "$HAZARD3/hdl/hazard3_cpu_1port.v" ]; then
    echo "ERROR: setup_env.sh: no Hazard3 tree in $HAZARD3; run ASIC_ours/opensoc/fetch_hazard3.sh first" >&2
    return 1
fi

# For the stamps: the commit this environment was set up in, and the commits of
# the fetched third-party tree (not in git here; fetch_hazard3.sh pins them).
read -r OF_GIT_COMMIT OF_GIT_DIRTY OF_GIT_BRANCH <<< "$(of_git_state)"
export OF_GIT_COMMIT OF_GIT_DIRTY OF_GIT_BRANCH
_os_git="$("$_OS_DIR/signoff/git_state.sh" git 2>/dev/null)"
OS_HAZARD3_COMMIT=unknown; OS_LIBFPGA_COMMIT=unknown
if [ -n "$_os_git" ]; then
    OS_HAZARD3_COMMIT="$("$_os_git" -C "$HAZARD3" rev-parse HEAD 2>/dev/null || echo unknown)"
    OS_LIBFPGA_COMMIT="$("$_os_git" -C "$HAZARD3/example_soc/libfpga" rev-parse HEAD 2>/dev/null || echo unknown)"
fi
export OS_HAZARD3_COMMIT OS_LIBFPGA_COMMIT
unset _f _os_git

cd "$_OS_SETUP_DIR" || return 1
echo "env ready: open design flow in $_OS_SETUP_DIR"
echo "           commit $OF_GIT_COMMIT ($OF_GIT_BRANCH), build inputs $([ "$OF_GIT_DIRTY" = 0 ] && echo 'as committed' || echo 'MODIFIED or not committed')"
echo "           Hazard3 ${OS_HAZARD3_COMMIT:0:8}, libfpga ${OS_LIBFPGA_COMMIT:0:8}"
