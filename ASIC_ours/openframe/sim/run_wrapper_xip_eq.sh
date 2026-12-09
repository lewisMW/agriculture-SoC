#!/bin/bash
# =====================================================================
# run_wrapper_xip_eq.sh -- is the wrapper's pad logic, with the flash read block's hand-over off, the wrapper it
# was? (tb_wrapper_xip_eq.sv; Icarus Verilog, no licence, a minute or two.)
#
# Usage: ./run_wrapper_xip_eq.sh <run_dir> [<git revision of the earlier wrapper, default 829b360>]
#   The reference must be a wrapper from BEFORE the flash read block: 829b360 is the integration branch just before
#   the block was merged (merge 4500bda), the wrapper of the build-10 line without it; a829971 (build 7) is another.
#   A revision whose wrapper already has OF_HARDEN_XIP is refused: the reference's stand-in never sees a hand-over,
#   so such a run would compare the wrapper with itself and could not fail on the first two questions below.
#   WRAPPER=<file> checks that file in place of ../rtl/openframe_project_wrapper.v (a candidate, or a mutant).
# Two sets, the second with `define OF_HARDEN_ADC2ND (the second sensing peripheral, as in build 10; run only when
# the reference has that switch too), five runs each, 200,000 random steps a run. When the checked wrapper gives
# that peripheral its own reference (pad 14 analog, FLASH_PROG moved to pad 35: from 9 Dec), the second set's
# reference is the earlier wrapper with the same two pads moved by sed (each rule must change one line), and the
# strap is driven on pad 35 (+FP_GPIO=35): the question stays the hand-over's; the move itself is not this
# bench's (it is a preprocessor comparison of the two wrappers).
#   reset_state   OF_HARDEN_XIP as committed, the hand-over signal 0: no difference allowed
#   switch_off    a copy of the wrapper with "localparam OF_HARDEN_XIP = 0;", the hand-over signal random: no
#                 difference allowed
#   prog_xip_rand OF_HARDEN_XIP as committed, FLASH_PROG high, the hand-over 0, 1 or unknown: no difference allowed
#   neg_handover  OF_HARDEN_XIP 1, the hand-over signal random: must differ, on GPIO 36, 37, 39-42 only
#   neg_switch_on the bench's own control: the switch on with the hand-over random must NOT pass the
#                 no-difference run
# Exits 0 when every run ends as it must, 1 if one does not, 2 if it cannot run.
# =====================================================================
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 1 ] || { sed -n '2,23p' "$0"; exit 2; }
mkdir -p "$1"; RUN="$(cd "$1" && pwd)"; REV="${2:-829b360}"
W="${WRAPPER:-$SD/../rtl/openframe_project_wrapper.v}"
[ -f "$W" ] || { echo "no wrapper file $W"; exit 2; }
command -v iverilog > /dev/null || { echo "iverilog not on PATH"; exit 2; }
GIT="${OF_GIT:-git}"
"$GIT" -C "$SD" show "$REV:ASIC_ours/openframe/rtl/openframe_project_wrapper.v" \
    | sed -E 's/^module openframe_project_wrapper \(/module openframe_project_wrapper_ref (/; s/OF_(GPIO_PU|GPIO|P0|P1|PT_OUT|PT_IN)\(/REF_\1(/g' > "$RUN/wrapper_ref.sv" \
    || { echo "no wrapper at revision $REV"; exit 2; }
# (the earlier file's macros are renamed too: the two files define the same names with different arguments)
grep -q "^module openframe_project_wrapper_ref (" "$RUN/wrapper_ref.sv" || { echo "could not rename the earlier wrapper"; exit 2; }
if grep -q "OF_HARDEN_XIP" "$RUN/wrapper_ref.sv"; then
    echo "the wrapper at $REV already has the flash read block (OF_HARDEN_XIP): a run against it would compare the"
    echo "wrapper with itself. Give a revision from before the block (default 829b360; build 7 is a829971)."
    exit 2
fi
cp "$W" "$RUN/wrapper_on.sv"
# the wrapper with its switch off: the one line changed, as it would be to drop the feature
sed -E 's/^localparam OF_HARDEN_XIP = 1;/localparam OF_HARDEN_XIP = 0;/' "$W" > "$RUN/wrapper_off.sv"
grep -q "^localparam OF_HARDEN_XIP = 0;" "$RUN/wrapper_off.sv" || { echo "no \"localparam OF_HARDEN_XIP = 1;\" line in the wrapper"; exit 2; }
printf '`define OF_IMEM_AW 12\n`define OF_DMEM_AW 10\n`define OF_EXPRAM_L_AW 9\n`define OF_EXPRAM_H_AW 9\n`define OF_ADC_INSTANCES 4\n' > "$RUN/of_mem_config.vh"
echo "reference: the wrapper at $REV; checked: $W"
cd "$RUN" || exit 2
rc=0
one () {  # $1 set, $2 name, $3 expected verdict, $4 plusarg, $5 the wrapper's file
    set_="$1"; name="$1_$2"; want="$3"; plus="$4"; dutf="$5"
    iverilog -g2012 -s tb_wrapper_xip_eq -I "$RUN/$set_" -I "$RUN" -I "$SD/../rtl" -o "$name.vvp" \
        "$SD/tb_wrapper_xip_eq.sv" "$dutf" "${REFF:-$RUN/wrapper_ref.sv}" "$SD/../rtl/CF_gpio_config.v" \
        > "$name.comp.log" 2>&1 || { echo "$name: compile failed"; tail -5 "$name.comp.log"; rc=1; return; }
    vvp -n "$name.vvp" $plus > "$name.log" 2>&1
    line="$(grep -a '^WRAPPER_EQ:' "$name.log" | tail -1)"
    case "$line" in "WRAPPER_EQ: $want"*) v=ok;; *) v="WRONG, expected $want"; rc=1;; esac
    printf '%-26s %-4s %s | %s\n' "$name" "$v" "${line:-no verdict}" "$(grep -a '^steps' "$name.log")"
}
SETS=plain
# the second set only against a reference that has the second peripheral's pads (build 7's has not)
if grep -q "OF_HARDEN_ADC2ND" "$RUN/wrapper_ref.sv"; then SETS="plain adc2nd"
else echo "set adc2nd: not run (the wrapper at $REV has no OF_HARDEN_ADC2ND to compare with)"; fi
for set_ in $SETS; do
    mkdir -p "$RUN/$set_"
    if [ $set_ = adc2nd ]; then echo '`define OF_HARDEN_ADC2ND' > "$RUN/$set_/gen_defines.v"; else : > "$RUN/$set_/gen_defines.v"; fi
    REFF="$RUN/wrapper_ref.sv"; FP=
    if [ $set_ = adc2nd ] && grep -q "^\`OF_GPIO(35, 3'd2, 1'b0, flash_prog, 1'b1)" "$W"; then
        # the checked wrapper moves FLASH_PROG to pad 35 and makes pad 14 analog with the second peripheral:
        # the reference gets the same two pads (in this set the define is always on)
        REFF="$RUN/$set_/wrapper_ref_moved.sv"; FP=+FP_GPIO=35
        sed -E "s/^\`REF_GPIO\(14, 3'd2, 1'b0, flash_prog, 1'b1\)/\`REF_GPIO(14, 3'd0, 1'b0, , 1'b1)/; s/^\`REF_P0\(35, 11\)/\`REF_GPIO(35, 3'd2, 1'b0, flash_prog, 1'b1) assign pad_gpio_port0_i[11] = 1'b0;/" \
            "$RUN/wrapper_ref.sv" > "$REFF"
        nmv=$(diff "$RUN/wrapper_ref.sv" "$REFF" | grep -c '^>'); nmw=2
        if grep -q "^\`OF_GPIO(33, 3'd3, 1'b1, pad_gpio_port1_i\[7\], 1'b1)" "$W"; then
            # the checked wrapper also has the host link's data 3 and mode strap on pads 32 and 33 (from pads 10
            # and 11, whose ties go): the reference gets the same, four lines more
            sed -i -E "s/^assign pad_gpio_port1_i\[6\] = 1'b0;/\/\/ (P1[6]: pad 32)/; s/^assign pad_gpio_port1_i\[7\] = 1'b1;/\/\/ (P1[7]: pad 33)/; s/^\`REF_P0\(32, 8\)/\`REF_P1(32, 6) assign pad_gpio_port0_i[8] = 1'b0;/; s/^\`REF_P0\(33, 9\)/\`REF_GPIO(33, 3'd3, 1'b1, pad_gpio_port1_i[7], 1'b1) assign pad_gpio_port0_i[9] = 1'b0;/" "$REFF"
            nmv=$(diff "$RUN/wrapper_ref.sv" "$REFF" | grep -c '^>'); nmw=6
            echo "set adc2nd: the reference with data 3 and the mode strap on pads 32 and 33 as well"
        fi
        [ "$nmv" = $nmw ] || { echo "set adc2nd: moving the reference's pads changed $nmv lines, not $nmw"; rc=1; continue; }
        echo "set adc2nd: the reference with pad 14 analog and FLASH_PROG on pad 35, as the checked wrapper has them"
    fi
    one $set_ reset_state   "PASS (never"      "+XIP_EN=0 $FP" "$RUN/wrapper_on.sv"
    one $set_ switch_off    "PASS (never"      "+XIP_EN=2 $FP" "$RUN/wrapper_off.sv"
    one $set_ prog_xip_rand "PASS (never"      "+XIP_EN=3 $FP" "$RUN/wrapper_on.sv"
    one $set_ neg_handover  "PASS (they diff"  "+XIP_EN=1 $FP" "$RUN/wrapper_on.sv"
    one $set_ neg_switch_on "FAIL"             "+XIP_EN=2 $FP" "$RUN/wrapper_on.sv"
done
[ $rc = 0 ] && echo "run_wrapper_xip_eq: PASS" || echo "run_wrapper_xip_eq: FAIL"
exit $rc
