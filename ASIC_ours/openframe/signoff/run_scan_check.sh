#!/usr/bin/env bash
# =====================================================================
# run_scan_check.sh -- scan-chain check of the routed OpenFrame wrapper:
# a gate-level simulation (../sim/tb_scan_gl.v) that enters scan mode as on
# silicon (TEST high through reset), shifts a pseudo-random stream through every
# chain and requires each scan-out to be its scan-in delayed by exactly the chain's
# length; then, after a functional reset, that SE alone shifts nothing.
#
# Usage: ./run_scan_check.sh <out_dir> [<routed_db_dir>]
#   <routed_db_dir> defaults to ../Cadence/scripts/openframe_project_wrapper_signoff
# The chains expected (pins, clock edge, length) come from synthesis's report,
# ../Cadence/outputs/openframe_project_wrapper_scan_chains_44pin.rep (SCAN_REPORT=); it
# must hold SCAN_CHAINS of them (default 4), so that an empty report cannot pass.
# Before the simulation, scan_membership.py traces every chain through the routed
# netlist and requires the same flops as synthesis put in it (and chain_ACCEL to be
# the accelerator subsystem only), and the scan flops that are on no chain to be exactly
# those the build's own records give (build_config.py offchain: the mode-capture block's
# 16 self-looped cells and, for each flip-flop memory kept off the chains, its address
# register by name and width; SCAN_OFFCHAIN overrides, in scan_membership.py's --off-chain
# form): a scan flop stitched nowhere else fails by name. The chains' lengths are synthesis's,
# whatever they are (the flip-flop memories make them longer); the bench holds chains
# up to its TMAX - 400 bits (../sim/tb_scan_gl.v) and says so if one is longer.
# TOOL_LOCK_INNOVUS, TOOL_LOCK_XCELIUM (environment; run_chain.sh sets them): a command
# prefix, "flock <lock file>", under which the Innovus run and the simulation are started,
# each for its own run only: the Innovus slot is free again before the simulator's is
# waited for. Without them nothing is locked here (a caller's own lock is then the only one).
# Output: <out_dir>/net (sim netlist), xrun.log, scan_check.txt. Exit 0 only if both pass.
# =====================================================================
set -uo pipefail
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 1 ] || { sed -n '2,13p' "$0"; exit 2; }
OUT="$1"; DB="${2:-$SD/../Cadence/scripts/openframe_project_wrapper_signoff}"
REP="${SCAN_REPORT:-$SD/../Cadence/outputs/openframe_project_wrapper_scan_chains_44pin.rep}"
DFT="$SD/../Cadence/scripts/dft_setup.tcl"
mkdir -p "$OUT"; OUT="$(cd "$OUT" && pwd)"
DB="$(cd "$DB" && pwd)" || { echo "no database $DB"; exit 2; }
[ -f "$REP" ] || { echo "no scan-chain report $REP"; exit 2; }
# OF_FLOW_DIR (environment): the Cadence directory of the design to check, if not this one's (the open design's sign-off wrappers set it)
source "${OF_FLOW_DIR:-$SD/../Cadence}/scripts/setup_env.sh" > /dev/null || { echo "environment setup failed"; exit 2; }
SC="${OPENFRAME_PDK:-/opt/pdk/sky130A}/libs.ref/sky130_fd_sc_hd/verilog"

# 1. flat netlist with power pins from the routed database
if [ ! -f "$OUT/net/SIM_NETLIST_OK" ]; then
    ${TOOL_LOCK_INNOVUS:-} innovus -stylus -no_gui -batch -execute "set DB $DB; set OUT $OUT/net" \
        -files "$SD/../sim/write_sim_netlist.tcl" < /dev/null > "$OUT/netlist.log" 2>&1
    [ -f "$OUT/net/SIM_NETLIST_OK" ] || { echo "sim netlist failed, see $OUT/netlist.log"; exit 1; }
fi

# 2. the chains synthesis built, as plusargs
ARGS="$(python3 - "$REP" "$DFT" <<'EOF'
import os, re, sys
rep, dft = open(sys.argv[1]).read(), open(sys.argv[2]).read()
pin = lambda s: int(re.search(r'gpio_(?:in|out)\[(\d+)\]', s).group(1))
var = lambda v: pin(re.search(r'^set\s+%s\s+(\S+)' % v, dft, re.M).group(1))
chains = re.split(r'^Chain \d+: ', rep, flags=re.M)[1:]
# as many chains as the design has (SCAN_CHAINS, default 4): none, or fewer, must not pass
want = int(os.environ.get('SCAN_CHAINS', '4'))
if len(chains) != want:
    sys.exit('%d chain(s) in the scan report, %d expected (SCAN_CHAINS)' % (len(chains), want))
args, clk = [], 0
for i, c in enumerate(chains):
    si = pin(re.search(r'scan_in:\s+(\S+)', c).group(1))
    so = pin(re.search(r'scan_out:\s+(\S+)', c).group(1))
    n = int(re.search(r'length:\s+(\d+)', c).group(1))
    # every bit with its test clock pin and edge, in shift order
    bits = re.findall(r'^\s*bit\s+\d+\s+\S+\s+<(\S+)\s+\((rise|fall)\)>', c, re.M)
    if len(bits) != n:
        sys.exit('chain %d: %d bits listed, length %d' % (i, len(bits), n))
    for p, _ in bits:
        clk |= 1 << pin(p)
    # shift latency: the first stage takes a cycle on a rising edge and half a cycle on
    # a falling one (the scan input changes just after the rising edge); each later
    # stage a cycle on the same edge as the one before it, half a cycle across an edge
    t = 1.0 if bits[0][1] == 'rise' else 0.5
    for k in range(1, n):
        t += 1.0 if bits[k][1] == bits[k - 1][1] else 0.5
    args += ['+SI%d=%d' % (i, si), '+SO%d=%d' % (i, so), '+LEN%d=%d' % (i, n),
             '+FALL%d=%d' % (i, all(e == 'fall' for _, e in bits)), '+EXP%d=%d' % (i, int(t))]
args += ['+NCH=%d' % len(chains), '+CLKPINS=%x' % clk, '+TEST=%d' % var('TEST'), '+SE=%d' % var('SE')]
print(' '.join(args))
EOF
)" || { echo "could not read the chains from $REP"; exit 2; }
echo "chains: $ARGS" | tee "$OUT/scan_check.txt"

# 2a. the build's strap FLASH_PROG (../sim/tb_scan_gl.v pulses only that pad): GPIO 35 on a
#    chip with the second sensing peripheral, else GPIO 14, from the build's records
#    (strap_pad_check.py --print-strap: of_mem_config.vh's `define OF_HARDEN_ADC2ND; OF_BUILD_OUTPUTS,
#    which run_chain.sh sets, else the flow directory's outputs). The netlist must agree: the
#    second peripheral's macros are in it exactly when the records say so (as ../sim/run_gl_sim.sh
#    tells a netlist's peripherals). The bench gets the define OF_HARDEN_ADC2ND then, as the other
#    gate-level benches do.
RECS="${OF_BUILD_OUTPUTS:-${OF_FLOW_DIR:-$SD/../Cadence}/outputs}"
STRAP="$(python3 "$SD/strap_pad_check.py" --print-strap --outputs "$RECS")" \
    || { echo "run_scan_check.sh: the build's records ($RECS) could not be read for the strap FLASH_PROG" | tee -a "$OUT/scan_check.txt"; exit 2; }
REC2ND=0; [ "$STRAP" = "gpio_in[35]" ] && REC2ND=1
NET2ND=0; grep -q -E "^ *sar_macro[A-Za-z0-9_]* +\\\\[^ ]*sensor2_wrapper" "$OUT/net/openframe_project_wrapper.sim.v" && NET2ND=1
if [ "$REC2ND" != "$NET2ND" ]; then
    echo "run_scan_check.sh: the build's records ($RECS) give the strap $STRAP, but the netlist has $([ $NET2ND = 1 ] && echo "the" || echo "no") second sensing peripheral: not the build's netlist" | tee -a "$OUT/scan_check.txt"
    exit 2
fi
STRAPDEF=""; [ "$REC2ND" = 1 ] && STRAPDEF="-define OF_HARDEN_ADC2ND"
echo "strap: $STRAP (the build's records, $RECS; the netlist $([ $NET2ND = 1 ] && echo "has the" || echo "has no") second sensing peripheral)" | tee -a "$OUT/scan_check.txt"

# 2b. which flops each chain holds in the routed netlist, against synthesis: place and
#    route may move flops between chains (reorder_scan swaps within a partition);
#    chain_ACCEL must stay the accelerator subsystem alone (SCAN_ONLY= to change)
# (the build's records: OF_BUILD_OUTPUTS, which run_chain.sh sets, else the flow directory's outputs)
OFFCHAIN="${SCAN_OFFCHAIN:-}"
if [ -z "$OFFCHAIN" ]; then
    OFFCHAIN="$(python3 "$SD/build_config.py" offchain ${OF_BUILD_OUTPUTS:+--outputs "$OF_BUILD_OUTPUTS"} $([ -z "${OF_BUILD_OUTPUTS:-}" ] && echo "--outputs ${OF_FLOW_DIR:-$SD/../Cadence}/outputs") 2>> "$OUT/scan_check.txt")" \
        || { echo "run_scan_check.sh: the build's records could not be read for the off-chain scan cells: $OFFCHAIN" | tee -a "$OUT/scan_check.txt"; OFFCHAIN="NO_RECORDS_OF_THE_BUILD=0"; }
fi
python3 "$SD/scan_membership.py" "$OUT/net/openframe_project_wrapper.sim.v" "$REP" \
    --def "${SCAN_DEF:-$SD/../Cadence/outputs/openframe_project_wrapper.def}" \
    --only "${SCAN_ONLY:-chain_ACCEL=u_ss_accelerator}" \
    --off-chain "$OFFCHAIN" | tee -a "$OUT/scan_check.txt"
MEMBERSHIP=${PIPESTATUS[0]}

# the behavioural model of the ADC macros the netlist instantiates: sar_macro_model.v
# for sar_macro* (sar_macro, sar_macro_hv and their _r variants), sar_afe_model.v for
# the earlier sar_afe
adc_models () {
    local m=""
    grep -q -E '^\s*sar_macro[A-Za-z0-9_]*\s' "$1" && m="$m $ACCELERATOR_DIR/ADC/sim/sar_macro_model.v"
    grep -q -E '^\s*sar_afe[A-Za-z0-9_]*\s' "$1" && m="$m $ACCELERATOR_DIR/ADC/sim/sar_afe_model.v"
    [ -n "$m" ] || { echo "no ADC macro (sar_macro*, sar_afe*) in $1" >&2; return 1; }
    echo "$m"
}
MODELS="$(adc_models "$OUT/net/openframe_project_wrapper.sim.v")" || exit 2
# 3. simulate: unit-delay power-aware cell models, as run_gl_sim.sh
cd "$OUT"
${TOOL_LOCK_XCELIUM:-} xrun -64bit -q -timescale 1ns/1ps -define USE_POWER_PINS -define FUNCTIONAL -define UNIT_DELAY=#1 $STRAPDEF \
     -top tb_scan_gl "$SD/../sim/tb_scan_gl.v" "$OUT/net/openframe_project_wrapper.sim.v" \
     "$SC/primitives.v" "$SC/sky130_fd_sc_hd.v" "$SD/../sim/dffram_pg_models.v" \
     $MODELS $ARGS -l "$OUT/xrun.log" > /dev/null 2>&1
grep "^SCAN_CHECK" "$OUT/xrun.log" | tee -a "$OUT/scan_check.txt"
grep -q "^SCAN_CHECK: PASS$" "$OUT/xrun.log" && [ "$MEMBERSHIP" -eq 0 ]
