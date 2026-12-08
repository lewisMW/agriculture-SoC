#!/bin/bash
# =====================================================================
# run_wrapper_xip_eq.sh -- is the wrapper's pad logic, with the flash read block's hand-over off, the wrapper it
# was? (tb_wrapper_xip_eq.sv; Icarus Verilog, no licence, a minute.)
#
# Usage: ./run_wrapper_xip_eq.sh <run_dir> [<git revision of the earlier wrapper, default hd/int>]
# Three runs, 200,000 random steps each:
#   reset_state   OF_HARDEN_XIP as committed, the hand-over signal 0: no difference allowed
#   switch_off    a copy of the wrapper with "localparam OF_HARDEN_XIP = 0;", the hand-over signal random: no
#                 difference allowed
#   neg_handover  OF_HARDEN_XIP 1, the hand-over signal random: must differ, on GPIO 36, 37, 39-42 only
# Exits 0 when all three end as they must.
# =====================================================================
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 1 ] || { sed -n '2,13p' "$0"; exit 2; }
mkdir -p "$1"; RUN="$(cd "$1" && pwd)"; REV="${2:-hd/int}"
command -v iverilog > /dev/null || { echo "iverilog not on PATH"; exit 2; }
GIT="${OF_GIT:-git}"
"$GIT" -C "$SD" show "$REV:ASIC_ours/openframe/rtl/openframe_project_wrapper.v" \
    | sed -E 's/^module openframe_project_wrapper \(/module openframe_project_wrapper_ref (/; s/OF_(GPIO_PU|GPIO|P0|P1|PT_OUT|PT_IN)\(/REF_\1(/g' > "$RUN/wrapper_ref.sv" \
    || { echo "no wrapper at revision $REV"; exit 2; }
# (the earlier file's macros are renamed too: the two files define the same names with different arguments)
grep -q "^module openframe_project_wrapper_ref (" "$RUN/wrapper_ref.sv" || { echo "could not rename the earlier wrapper"; exit 2; }
: > "$RUN/gen_defines.v"
printf '`define OF_IMEM_AW 12\n`define OF_DMEM_AW 10\n`define OF_EXPRAM_L_AW 9\n`define OF_EXPRAM_H_AW 9\n`define OF_ADC_INSTANCES 4\n' > "$RUN/of_mem_config.vh"
# the wrapper with its switch off: the one line changed, as it would be to drop the feature
sed -E 's/^localparam OF_HARDEN_XIP = 1;/localparam OF_HARDEN_XIP = 0;/' "$SD/../rtl/openframe_project_wrapper.v" > "$RUN/wrapper_off.sv"
grep -q "^localparam OF_HARDEN_XIP = 0;" "$RUN/wrapper_off.sv" || { echo "no \"localparam OF_HARDEN_XIP = 1;\" line in the wrapper"; exit 2; }
cd "$RUN" || exit 2
rc=0
one () {  # $1 name, $2 expected verdict, $3 plusarg, $4 the wrapper's file
    name="$1"; want="$2"; plus="$3"; shift 3
    iverilog -g2012 -s tb_wrapper_xip_eq -I "$RUN" -I "$SD/../rtl" -DOF_XIP_SIM_XMR -o "$name.vvp" \
        "$SD/tb_wrapper_xip_eq.sv" "$1" "$RUN/wrapper_ref.sv" "$SD/../rtl/CF_gpio_config.v" \
        > "$name.comp.log" 2>&1 || { echo "$name: compile failed"; tail -5 "$name.comp.log"; rc=1; return; }
    vvp -n "$name.vvp" $plus > "$name.log" 2>&1
    line="$(grep -a '^WRAPPER_EQ:' "$name.log" | tail -1)"
    echo "$name: $(grep -a '^steps' "$name.log")"
    case "$line" in "WRAPPER_EQ: $want"*) echo "$name: $line";; *) echo "$name: ${line:-no verdict} -- WRONG, expected $want"; rc=1;; esac
}
one reset_state  "PASS (never"      +XIP_EN=0 "$SD/openframe_project_wrapper_rtl.sv"
one switch_off   "PASS (never"      +XIP_EN=2 "$RUN/wrapper_off.sv"
one neg_handover "PASS (they diff"  +XIP_EN=1 "$SD/openframe_project_wrapper_rtl.sv"
# and the bench's own control: the switch on with the hand-over random must NOT pass the no-difference run
one neg_switch_on "FAIL"            +XIP_EN=2 "$SD/openframe_project_wrapper_rtl.sv"
[ $rc = 0 ] && echo "run_wrapper_xip_eq: PASS" || echo "run_wrapper_xip_eq: FAIL"
exit $rc
