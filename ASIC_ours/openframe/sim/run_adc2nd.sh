#!/bin/bash
# =====================================================================
# run_adc2nd.sh -- the second sensing peripheral on the chip's RTL:
# ../sw/testcodes/of_adc2nd_test reads both peripherals (reset values, separate
# registers, six samples from each on its own trigger, both interrupt lines at
# the processor, each peripheral sampling on its own RTC's alarm, conversions
# with the improved macros' control bits set).
#
# Usage: ./run_adc2nd.sh <run_dir>
# The chip is built with the second peripheral for this run (OF_ADC2ND=1 for
# run_gl_sim.sh, and the switch OF_HARDEN_ADC2ND as a define on the simulator's
# command line for a runner that does not know OF_ADC2ND: it reaches the
# wrapper, which then gives the subsystem the second peripheral and the four
# pads, and the frame model's pad check).
# BOARD=1: the host link in its FT1248 mode with UART2, the only mode a chip
# with the second peripheral has (its mode strap is tied high inside; the
# testbench's default, HOSTIO4, needs the strap low and pad 10, which is now an
# analog input: a run without BOARD=1 never gets its program started).
# The test bench must know such a chip: the frame model's pad check (pads 10,
# 11, 22 and 23 are analog) and the boot monitor's UART2 listener (the strap is
# no longer on pad 11); and the two new converters' models want input
# frequencies of their own for the lane check.
# NEG=1: the negative control, the chip without the second peripheral: its
# window then reads 0, the first checks fail and the program waits for a
# peripheral that is not there: the run must FAIL (exits 0 only if it does;
# it ends on the time-out, about three minutes).
# The improved macros. The runner reads the cell of each of the second
# peripheral's converters from ADC/sar_adc_2nd.v and judges what the program
# printed with their control bits set (of_adc2nd_aux_mon.sv watches the pins):
#   converter 0 with the zero (sar_macro_z, sar_macro_zb, sar_macro_zg and its revisions sar_macro_zg2, ...): "zero2"
#     must read mid-scale in lane 0 (0x7F or 0x80), that sampling must have gone
#     through samplez, and samplep and samplez must never have been high
#     together;
#   converter 1 with the lift (sar_macro_g, sar_macro_zg*): lift must have gone
#     to 11 and back to 00, each time while converter 1 waited;
#   converter 1 with the zero (sar_macro_zg*; register bit 10): "zl2" must read
#     mid-scale in lane 1, through samplez;
#   converter 0 with the lift (sar_macro_zg*; register bits [3:2]): its lift must
#     have gone to 10 and back to 00, each time while converter 0 waited.
#   every converter, the firmware's dither ("dither2", sensing_adc.h, h = 2 about the
#     reset code): the trims its macro got at its samplings, by the macro's comparator
#     (read from the macro's CDL: a subcircuit <cell>__comparator_bin, or its revisions
#     comparator_binl / comparator_binw (sar_macro_zg3 / sar_macro_zg4: the same 32-level
#     binary trim), or not): on such a comparator (sar_macro_zg2, sar_macro_zg4) the code stepped by one with the two pins
#     complementary, 15/16 17/14 16/15 15/16 14/17 13/18 (trima/trimb); on the
#     team's comparator units, two codes a step, 15/16 12/20 14/18 16/16 18/14 20/12. (The
#     override registers put back afterwards: the program checks them; no sampling follows.)
#     A program built for the other comparator (e.g. SW_DEFS=SENSING_ADC_BIN_LANES_2ND=0
#     on sar_macro_zg2: the control) fails it.
# AUXNEG=zero, lift, zero1 or lift0: negative controls, converter 0's selection,
# converter 1's lift, converter 1's selection or converter 0's lift held: the
# run must FAIL (exits 0 only if it does).
# Exits as run_gl_sim.sh does (0 = TEST PASSED). The sample words in the log
# ("sample 0x...", "sample2 0x...") are for adc_lane_check.py.
# =====================================================================
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 1 ] || { sed -n '2,40p' "$0"; exit 2; }
export RTL=1 SMALL_SW=1 BOARD=1
export MAKE_ARGS="PROJ_SW_DIR=$(cd "$SD/../sw/testcodes" && pwd) ${MAKE_ARGS:-}"
export TIMEOUT_NS="${TIMEOUT_NS:-40000000}"
# the cell of each converter of the second peripheral (the mirrored cell <cell>_r counts as <cell>)
A2V="$SD/../../../agriculture_soc_main/ADC/sar_adc_2nd.v"
K0="$(sed -n 's/^    \(sar_macro[a-z0-9_]*\) u_afe ($/\1/p' "$A2V" | head -1 | sed 's/_r$//')"
K1="$(sed -n 's/^            \(sar_macro[a-z0-9_]*\) u_afe ($/\1/p' "$A2V" | head -1 | sed 's/_r$//')"
[ -n "$K0" ] && [ -n "$K1" ] || { echo "run_adc2nd.sh: the macros of $A2V were not found by their u_afe lines"; exit 2; }
# which control each converter's macro has: the zero on the input side, the lift
# (sar_macro_zg[0-9]*: sar_macro_zg's revisions, sar_macro_zg2, ..., the same pins and logic)
Z0=; case "$K0" in sar_macro_z|sar_macro_zb|sar_macro_zg|sar_macro_zg[0-9]*) Z0=1 ;; esac
Z1=; case "$K1" in sar_macro_z|sar_macro_zb|sar_macro_zg|sar_macro_zg[0-9]*) Z1=1 ;; esac
G0=; case "$K0" in sar_macro_g|sar_macro_zg|sar_macro_zg[0-9]*) G0=1 ;; esac
G1=; case "$K1" in sar_macro_g|sar_macro_zg|sar_macro_zg[0-9]*) G1=1 ;; esac
# which comparator each macro has: comparator_bin (32 trim levels; the firmware dithers its code) or the team's
MD="$SD/../../macros"
bincmp() { [ -f "$MD/$1/$1.cdl" ] || { echo "run_adc2nd.sh: no $MD/$1/$1.cdl" >&2; return 2; }
           grep -q -E "^\.SUBCKT $1__comparator_bin[lw]? " "$MD/$1/$1.cdl"; }
B0=; bincmp "$K0"; case $? in 0) B0=1 ;; 1) ;; *) exit 2 ;; esac
B1=; bincmp "$K1"; case $? in 0) B1=1 ;; 1) ;; *) exit 2 ;; esac
if [ -n "${NEG:-}" ]; then export OF_ADC2ND=0
else
    export OF_ADC2ND=1 XRUN_OPTS="${XRUN_OPTS:-} +define+OF_HARDEN_ADC2ND"
    MON=" +define+OF_ADC2ND_TRIMS"
    [ -n "$Z0" ] && MON="$MON +define+OF_ADC2ND_Z0"
    [ -n "$Z1" ] && MON="$MON +define+OF_ADC2ND_Z1"
    [ -n "$G0" ] && MON="$MON +define+OF_ADC2ND_G0"
    [ -n "$G1" ] && MON="$MON +define+OF_ADC2ND_G1"
    case "${AUXNEG:-}" in
        "")    ;;
        zero)  [ -n "$Z0" ] || { echo "AUXNEG=zero: converter 0 is $K0, which has no zero"; exit 2; }; MON="$MON +define+OF_ADC2ND_NEG_ZERO" ;;
        lift)  [ -n "$G1" ] || { echo "AUXNEG=lift: converter 1 is $K1, which has no lift"; exit 2; }; MON="$MON +define+OF_ADC2ND_NEG_LIFT" ;;
        zero1) [ -n "$Z1" ] || { echo "AUXNEG=zero1: converter 1 is $K1, which has no zero"; exit 2; }; MON="$MON +define+OF_ADC2ND_NEG_ZERO1" ;;
        lift0) [ -n "$G0" ] || { echo "AUXNEG=lift0: converter 0 is $K0, which has no lift"; exit 2; }; MON="$MON +define+OF_ADC2ND_NEG_LIFT0" ;;
        *)     echo "AUXNEG is '$AUXNEG'; zero, lift, zero1 or lift0"; exit 2 ;;
    esac
    [ -n "$MON" ] && export XRUN_OPTS="$XRUN_OPTS $SD/of_adc2nd_aux_mon.sv -top of_adc2nd_aux_mon$MON"
fi
"$SD/run_gl_sim.sh" - "$1" of_adc2nd_test
rc=$?
if [ -n "${NEG:-}" ]; then
    [ $rc -ne 0 ] && { echo "NEGATIVE CONTROL: failed, as it must"; exit 0; }
    echo "NEGATIVE CONTROL: passed on a chip without the second peripheral: the test cannot fail"; exit 1
fi
# the improved macros' control bits, by the macros of this build
if [ $rc -eq 0 ]; then
    RL="$1/of_adc2nd_test/logs/run_of_adc2nd_test.log"
    word() { sed -n "s/^$1 0x\([0-9A-Fa-f]\{8\}\).*/\1/p" "$RL" | tail -1 | tr a-f A-F; }
    WZ="$(word zero2)"; WL="$(word lift2)"; WP="$(word plain2)"; WZL="$(word zl2)"
    echo "    the second peripheral's macros: converter 0 $K0, converter 1 $K1; zero2 0x$WZ, lift2 0x$WL, zl2 0x$WZL, plain2 0x$WP"
    if [ -z "$WZ" ] || [ -z "$WL" ] || [ -z "$WP" ] || [ -z "$WZL" ]; then echo "    ERROR: the program did not print zero2, lift2, zl2 and plain2"; rc=1; fi
    if grep -a -q '^\[ADC2ND\] ERROR' "$RL"; then echo "    ERROR: $(grep -a -m1 '^\[ADC2ND\] ERROR' "$RL")"; rc=1; fi
    if [ -n "$Z0" ]; then
        case "${WZ:6:2}" in
            7F|80) echo "    converter 0 ($K0): the zero reads mid-scale (0x${WZ:6:2})" ;;
            *)     echo "    ERROR: converter 0 ($K0): the zero reads 0x${WZ:6:2}, not mid-scale"; rc=1 ;;
        esac
        grep -a -q '^\[ADC2ND\] converter 0: sampling [0-9]* through samplez' "$RL" \
            || { echo "    ERROR: converter 0 ($K0): no sampling went through samplez"; rc=1; }
    fi
    if [ -n "$G1" ]; then
        if grep -a '^\[ADC2ND\] converter 1: lift ' "$RL" | sed -n '/lift 11/,$p' | grep -q 'lift 00'; then
            echo "    converter 1 ($K1): lift went to 11 and back to 00, each time while it waited"
        else echo "    ERROR: converter 1 ($K1): lift did not go to 11 and back to 00"; rc=1; fi
    fi
    if [ -n "$Z1" ]; then
        case "${WZL:4:2}" in
            7F|80) echo "    converter 1 ($K1): the zero (bit 10) reads mid-scale (0x${WZL:4:2})" ;;
            *)     echo "    ERROR: converter 1 ($K1): the zero (bit 10) reads 0x${WZL:4:2}, not mid-scale"; rc=1 ;;
        esac
        grep -a -q '^\[ADC2ND\] converter 1: sampling [0-9]* through samplez' "$RL" \
            || { echo "    ERROR: converter 1 ($K1): no sampling went through samplez"; rc=1; }
    fi
    if [ -n "$G0" ]; then
        if grep -a '^\[ADC2ND\] converter 0: lift ' "$RL" | sed -n '/lift 10/,$p' | grep -q 'lift 00'; then
            echo "    converter 0 ($K0): lift went to 10 and back to 00, each time while it waited"
        else echo "    ERROR: converter 0 ($K0): lift did not go to 10 and back to 00"; rc=1; fi
    fi
    # the dither's trims, by each macro's comparator (see the header)
    grep -a -q '^dither2 ' "$RL" || { echo "    ERROR: the program did not print dither2"; rc=1; }
    for c in 0 1; do
        if [ $c = 0 ]; then K=$K0; B=$B0; else K=$K1; B=$B1; fi
        if [ -n "$B" ]; then CMP="comparator_bin's binary trim"; WANT="15/16 17/14 16/15 15/16 14/17 13/18"
        else CMP="the team's comparator"; WANT="15/16 12/20 14/18 16/16 18/14 20/12"; fi
        GOT="$(grep -a "^\[ADC2ND\] converter $c: trims " "$RL" | sed 's/.* trims \([0-9x]*\/[0-9x]*\) .*/\1/' | paste -s -d ' ')"
        if [ "$GOT" = "$WANT" ]; then echo "    converter $c ($K, $CMP): the dither's trims $GOT"
        else echo "    ERROR: converter $c ($K, $CMP): the dither's trims were '$GOT', not '$WANT'"; rc=1; fi
    done
fi
if [ -n "${AUXNEG:-}" ]; then
    [ $rc -ne 0 ] && { echo "NEGATIVE CONTROL ($AUXNEG held): failed, as it must"; exit 0; }
    echo "NEGATIVE CONTROL ($AUXNEG held): passed: the check cannot fail"; exit 1
fi
exit $rc
