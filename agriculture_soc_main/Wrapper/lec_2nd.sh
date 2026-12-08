#!/bin/bash
# lec_2nd.sh <work dir> [<Conformal executable; default: lec on PATH>]: Conformal RTL-to-RTL, the second
# sensing peripheral's two modules (the copies mk_2nd.py writes) against the
# first's (make lec2nd). Golden is always the first peripheral's module.
#
#   wrapper   adc_apb_wrapper_rev2 (Wrapper/adc_apb_wrapper_rev1.v) against
#             adc_apb_wrapper_2nd at its default parameters, submodules black
#             boxes: every output, flop and black-box input must be EQUIVALENT
#             (1 and 2 converters, 12 and 16 address bits).
#   wrapper, negative control: the second with ADC_INST_EN_RESET = 0 (as the
#             subsystem builds it): the enable flops, and only they, must be
#             NON-EQUIVALENT (their reset value is the one difference).
#   ADC       sar_adc against sar_adc_2nd, the macros black boxes, sarlogic read
#             on both sides:
#             - with the two input pairs driven by the same nets: EQUIVALENT
#               (1 and 2 converters): the two differ in nothing but where
#               converter 1's inputs come from and what the macros are called;
#             - with separate input pairs, 2 converters: exactly ONE black box
#               NON-EQUIVALENT, converter 1's macro (its vp/vn come from pair 1,
#               the first peripheral's from pair 0): the intended difference.
# Prints one line per run and "=== LEC-2ND: n PASSED, m FAILED ===".
# Writes only into <work dir>.
W="${1:?work dir}"; LEC="${2:-}"
[ -n "$LEC" ] || LEC="$(command -v lec)"
[ -n "$LEC" ] || { echo "lec_2nd.sh: no Conformal executable (lec) on PATH; name it as the second argument"; exit 2; }
HERE="$(cd "$(dirname "$0")" && pwd)"; AGRI="$(cd "$HERE/.." && pwd)"
SARLOGIC="$AGRI/../analog/cadence/sar_adc/sarlogic/functional/verilog.v"
mkdir -p "$W"; cd "$W" || exit 2
np=0; nf=0

wrap_top() {   # <file> <module> <aw> <n> <extra parameters>
    cat > "$1" <<EOF
module lec_top (
    input  wire        PCLK, CLK1HZ, PRESETn, nPOR, PSEL, PENABLE, PWRITE, APBACTIVE,
    input  wire [1:0]  ADC_VINP, ADC_VINN,
    input  wire [$(($3 - 1)):0] PADDR,
    input  wire [31:0] PWDATA,
    input  wire [2:0]  PPROT,
    input  wire [3:0]  PSTRB,
    output wire [31:0] PRDATA, RTC_PRESCALE,
    output wire        PREADY, PSLVERR, IRQ
);
    $2 #(.ADDR_WIDTH($3), .DATA_WIDTH(32), .NUM_ADC_INSTANCES($4)$5) sensor_wrapper (
        .PCLK(PCLK), .CLK1HZ(CLK1HZ), .RTC_PRESCALE(RTC_PRESCALE), .PRESETn(PRESETn), .nPOR(nPOR),
        .PSEL(PSEL), .PADDR(PADDR), .PENABLE(PENABLE), .PWRITE(PWRITE), .PWDATA(PWDATA),
        .APBACTIVE(APBACTIVE), .PPROT(PPROT), .PSTRB(PSTRB),
        .PRDATA(PRDATA), .PREADY(PREADY), .PSLVERR(PSLVERR), .IRQ(IRQ),
        .ADC_VINP(ADC_VINP), .ADC_VINN(ADC_VINN));
endmodule
EOF
}
adc_top() {    # <file> <module> <n> <vinp expression> <vinn expression>
    cat > "$1" <<EOF
module lec_top (
    input  wire        clk, rstn, en,
    input  wire [$(($3 - 1)):0] cal, inst_en, inst_rst, trim_ovr_en,
    input  wire [7:0]  clk_div, sample_div,
    input  wire [$((5 * $3 - 1)):0] trima_ovr, trimb_ovr,
    output wire [$((5 * $3 - 1)):0] mac_trima, mac_trimb,
    output wire        valid,
    output wire [$((8 * $3 - 1)):0] result,
    input  wire [1:0]  vinp, vinn
);
    $2 #(.NUM_ADC_INSTANCES($3)) u_adc (
        .clk(clk), .rstn(rstn), .en(en), .cal(cal), .clk_div(clk_div), .sample_div(sample_div),
        .inst_en(inst_en), .inst_rst(inst_rst), .trim_ovr_en(trim_ovr_en),
        .trima_ovr(trima_ovr), .trimb_ovr(trimb_ovr), .mac_trima(mac_trima), .mac_trimb(mac_trimb),
        .valid(valid), .result(result), .vinp($4), .vinn($5));
endmodule
EOF
}
# A black box of another module name on the two sides (the ADC module in the
# wrapper, converter 0's macro in the ADC) is not paired by Conformal on its
# own: <map> names such instances, and they are paired by hand, same path on
# both sides. Their inputs are then compared like any other point.
run() {        # <name> <golden files> <revised files> <expect: eq | neq:<count>:<pattern>> <what> <map>
    local c="$1" g="$2" r="$3" exp="$4" what="$5" map="${6:-}" s tot neq names ok=0 m
    {   echo "set log file lec_$c.log -replace"
        echo "set undefined cell black_box -noascend -both"
        echo "read design -verilog2k -golden $g"
        echo "read design -verilog2k -revised $r"
        echo "set root module lec_top -both"
        echo "set mapping method -unreach"
        echo "set system mode lec"
        for m in $map; do echo "add mapped points $m $m -type BBOX BBOX"; done
        echo "report unmapped points -summary"
        echo "add compared points -all"
        echo "compare"
        echo "report compare data -class nonequivalent"
        echo "report compare data -summary"
        echo "report statistics"
        echo "exit -force"; } > "lec_$c.do"
    : > "lec_$c.log"
    "$LEC" -XL -nogui -dofile "lec_$c.do" > "lec_$c.out" 2>&1
    # the table of "report compare data -summary": one row per verdict (points by kind, total)
    s="$(awk '/^\/\/ Command: report compare data -summary/{p=1; next} /^\/\/ Command:/{p=0} p' "lec_$c.log" \
         | grep -E '^(Equivalent|Non-equivalent|Abort|Not-compared|Inverted-equivalent)' | tr -s ' ' | tr '\n' ';')"
    if [ -z "$s" ]; then
        echo "$c ($what): NO RESULT (licence? see $W/lec_$c.out)"; nf=$((nf+1)); return
    fi
    neq="$(echo "$s" | tr ';' '\n' | grep -E '^Non-equivalent' | awk '{print $NF}')"; neq="${neq:-0}"
    if grep -q 'unmapped key points which will not be compared' "lec_$c.log"; then
        echo "$c ($what): NOT as expected: key points left unmapped (not compared): $s"; nf=$((nf+1)); return
    fi
    case "$exp" in
        eq)  if ! echo "$s" | tr ';' '\n' | grep -v '^$' | grep -qv '^Equivalent '; then ok=1; fi ;;
        neq:*)
            local want="${exp#neq:}"; local cnt="${want%%:*}"; local pat="${want#*:}"
            # the points Conformal names as different, and nothing else may differ
            names="$(awk '/^\/\/ Command: report compare data -class nonequivalent/{p=1; next} /^\/\/ Command:/{p=0}
                          p && /^Compared points are: Non-equivalent/{h=1; next}
                          p && h && /\(G\)/{print $NF; h=0}' "lec_$c.log" | sort -u)"
            if [ "$neq" = "$cnt" ] && [ "$(echo "$names" | grep -cE "$pat")" = "$cnt" ] &&
               ! echo "$s" | tr ';' '\n' | grep -v '^$' | grep -qvE '^(Equivalent|Non-equivalent) '; then ok=1; fi
            echo "$names" | cut -c1-160 | sed 's/^/    different: /' ;;
    esac
    if [ $ok = 1 ]; then np=$((np+1)); echo "$c ($what): as expected: $s"
    else nf=$((nf+1)); echo "$c ($what): NOT as expected ($exp): $s"; fi
}

# What is compared with the first peripheral is what mk_2nd.py writes with both
# converters sar_macro_hv and the first peripheral's RTC control (its --trial
# output, in the work directory). While the script's tables say that, these are
# the copies in the tree, byte for byte (checked here). With an improved macro
# or the first team's RTC in the tables the tree's copies differ from the first
# peripheral by design (the macro's extra pins and control bits, another RTC
# control), which no comparison with the first peripheral can cover: this
# script then says so, and their proof is in simulation.
python3 "$HERE/mk_2nd.py" --trial sar_macro_hv,sar_macro_hv,pl031 "$W/base" > /dev/null || { echo "lec_2nd.sh: mk_2nd.py --trial failed"; exit 2; }
REV1="$HERE/adc_apb_wrapper_rev1.v"; SEC="$W/base/adc_apb_wrapper_2nd.v"; SEC_TREE="$HERE/adc_apb_wrapper_2nd.v"
if cmp -s "$SEC" "$SEC_TREE" && cmp -s "$W/base/sar_adc_2nd.v" "$AGRI/ADC/sar_adc_2nd.v"; then
    echo "(the copies in the tree are the script's output with both converters sar_macro_hv and the first peripheral's RTC: they are what is compared)"
else
    echo "(the copies in the tree have another macro or RTC: compared below is the script's output with both converters sar_macro_hv and the first peripheral's RTC)"
fi
for cfg in 1:12 2:12 2:16; do
    n="${cfg%%:*}"; aw="${cfg##*:}"
    wrap_top "wg_n${n}_aw${aw}.v" adc_apb_wrapper_rev2 "$aw" "$n" ""
    wrap_top "wr_n${n}_aw${aw}.v" adc_apb_wrapper_2nd  "$aw" "$n" ""
    run "wrap_n${n}_aw${aw}" "wg_n${n}_aw${aw}.v $REV1" "wr_n${n}_aw${aw}.v $SEC" eq \
        "wrapper, $n converter(s), $aw address bits" /sensor_wrapper/u_adc
done
wrap_top wr_neg.v adc_apb_wrapper_2nd 12 2 ", .ADC_INST_EN_RESET(4'b0000)"
run wrap_neg_enreset "wg_n2_aw12.v $REV1" "wr_neg.v $SEC" 'neq:2:adc_inst_en_reg' \
    "negative control: the second peripheral with its converters off at reset" /sensor_wrapper/u_adc

ADC1="$AGRI/ADC/sar_adc.v"; ADC2="$W/base/sar_adc_2nd.v"
for n in 1 2; do
    adc_top "ag_n${n}_tied.v" sar_adc     "$n" "{vinp[0], vinp[0]}" "{vinn[0], vinn[0]}"
    adc_top "ar_n${n}_tied.v" sar_adc_2nd "$n" "{vinp[0], vinp[0]}" "{vinn[0], vinn[0]}"
    run "adc_n${n}_tied" "ag_n${n}_tied.v $ADC1 $SARLOGIC" "ar_n${n}_tied.v $ADC2 $SARLOGIC" eq \
        "ADC logic, $n converter(s), both input pairs on the same nets" /u_adc/u_afe
done
adc_top ag_n2_sep.v sar_adc     2 vinp vinn
adc_top ar_n2_sep.v sar_adc_2nd 2 vinp vinn
run adc_n2_separate "ag_n2_sep.v $ADC1 $SARLOGIC" "ar_n2_sep.v $ADC2 $SARLOGIC" 'neq:1:g_adc\[1\]\.u_afe' \
    "ADC logic, 2 converters, separate pairs: converter 1's macro is the one difference" /u_adc/u_afe

# ---- the subsystem without the second peripheral against the subsystem before --
# SUB_GOLDEN: nanosoc/system/src/accelerator_subsystem.v as it was before the
# second peripheral (a file taken from the repository's history); SUB_GENDEF: a
# directory with the build's gen_defines.v, which that file includes. Both
# peripherals' modules and the APB bridge are black boxes, but ones whose
# definitions are read (and not translated), so that Conformal knows which of
# their pins are inputs: SUB_BRIDGE names the directory of the bridge's source
# in the licensed kit (the tool reads it; default: its place below
# ARM_IP_LIBRARY_PATH, which must then be set).
#   - ADC2ND = 0 (the default): every output, flop and black-box input
#     EQUIVALENT; the only key points without a partner are the four new input
#     wires of the analog bus (pairs 2 and 3), which reach nothing;
#   - ADC2ND = 1, with the APB split read and the second peripheral a black box
#     whose pin directions are known: exactly TWO points NON-EQUIVALENT, the
#     bridge (what it reads back now comes through the split) and the output
#     EXP_IRQ[1] (the second peripheral's interrupt). The first peripheral's
#     black box is EQUIVALENT: with the second peripheral present, every input
#     of the first is what it was. (This run is also the negative control of
#     the one above.)
run_sub() {    # <name> <revised files> <expect: eq | on> <what>
    local c="$1" r="$2" exp="$3" what="$4" s neq ug ur urbad names ok=0
    {   echo "set log file lec_$c.log -replace"
        echo "set undefined cell black_box -noascend -both"
        # read for their pins' directions, their bodies not translated
        echo "add notranslate modules cmsdk_ahb_to_apb adc_apb_wrapper_rev2 -both"
        [ "$exp" = on ] && echo "add notranslate modules adc_apb_wrapper_2nd -revised"
        echo "add search path $SUB_GENDEF -design -both"
        echo "read design -verilog2k -golden $SUB_GOLDEN $REV1 $SUB_BRIDGE_FILES"
        echo "read design -verilog2k -revised $r $REV1 $SUB_BRIDGE_FILES"
        echo "set root module accelerator_subsystem -both"
        echo "set mapping method -unreach"
        echo "set system mode lec"
        echo "report unmapped points"
        echo "add compared points -all"
        echo "compare"
        echo "report compare data -class nonequivalent"
        echo "report compare data -summary"
        echo "report statistics"
        echo "exit -force"; } > "lec_$c.do"
    : > "lec_$c.log"
    "$LEC" -XL -nogui -dofile "lec_$c.do" > "lec_$c.out" 2>&1
    s="$(awk '/^\/\/ Command: report compare data -summary/{p=1; next} /^\/\/ Command:/{p=0} p' "lec_$c.log" \
         | grep -E '^(Equivalent|Non-equivalent|Abort|Not-compared|Inverted-equivalent)' | tr -s ' ' | tr '\n' ';')"
    if [ -z "$s" ]; then
        echo "$c ($what): NO RESULT (licence? see $W/lec_$c.out)"; nf=$((nf+1)); return
    fi
    neq="$(echo "$s" | tr ';' '\n' | grep -E '^Non-equivalent' | awk '{print $NF}')"; neq="${neq:-0}"
    # key points without a partner, golden and revised
    ug="$(awk '/^\/\/ Command: report unmapped points/{p=1; next} /^\/\/ Command:/{p=0} p && /\(G\)/' "lec_$c.log" | wc -l)"
    ur="$(awk '/^\/\/ Command: report unmapped points/{p=1; next} /^\/\/ Command:/{p=0} p && /\(R\)/' "lec_$c.log" | wc -l)"
    urbad="$(awk '/^\/\/ Command: report unmapped points/{p=1; next} /^\/\/ Command:/{p=0} p && /\(R\)/' "lec_$c.log" \
             | grep -cvE 'ADC_VIN[PN]\[[23]\]')"
    case "$exp" in
        eq)  if ! echo "$s" | tr ';' '\n' | grep -v '^$' | grep -qv '^Equivalent ' &&
                [ "$ug" = 0 ] && [ "$ur" = 4 ] && [ "$urbad" = 0 ]; then ok=1; fi ;;
        on)  names="$(awk '/^\/\/ Command: report compare data -class nonequivalent/{p=1; next} /^\/\/ Command:/{p=0}
                          p && /^Compared points are: Non-equivalent/{h=1; next}
                          p && h && /\(G\)/{print $NF; h=0}' "lec_$c.log" | LC_ALL=C sort -u | tr '\n' ' ')"
             echo "    different: $names"
             [ "$names" = "/EXP_IRQ[1] /ahb_to_apb_bridge " ] && [ "$neq" = 2 ] && ok=1 ;;
    esac
    if [ $ok = 1 ]; then np=$((np+1)); echo "$c ($what): as expected: $s unmatched key points: $ug before, $ur now ($urbad of them not the new input wires)"
    else nf=$((nf+1)); echo "$c ($what): NOT as expected ($exp): $s unmatched key points: $ug before, $ur now ($urbad of them not the new input wires)"; fi
}
if [ -n "${SUB_GOLDEN:-}" ] && [ -n "${SUB_GENDEF:-}" ]; then
    SUB="$AGRI/../nanosoc/system/src/accelerator_subsystem.v"
    SUB_BRIDGE="${SUB_BRIDGE:-${ARM_IP_LIBRARY_PATH:?set ARM_IP_LIBRARY_PATH or SUB_BRIDGE}/Corstone-101/BP210-r1p1-00rel0/BP210-BU-00000-r1p1-00rel0/logical/cmsdk_ahb_to_apb/verilog}"
    SUB_BRIDGE_FILES="$(echo "$SUB_BRIDGE"/*.v)"
    run_sub sub_off "$SUB" eq "subsystem with ADC2ND = 0 against the subsystem before the second peripheral"
    sed 's/^  parameter ADC2ND     = 0$/  parameter ADC2ND     = 1/' "$SUB" > sub_on.v
    if cmp -s "$SUB" sub_on.v; then echo "sub_on: the parameter line was not found"; nf=$((nf+1))
    else run_sub sub_on "$W/sub_on.v $HERE/sens_apb_split.v $SEC_TREE" on \
             "subsystem with ADC2ND = 1: only the bridge's read-back and EXP_IRQ[1] differ, the first peripheral's inputs do not"; fi
else
    echo "(subsystem not compared: set SUB_GOLDEN to accelerator_subsystem.v as it was before the second peripheral, and SUB_GENDEF)"
fi

# ---- the adapter of the first team's RTC, its copy against the original ----------
# RTC/rtc_control_2nd.v (module rtc_control_2nd) against RTC/rtc_control_v1core.v
# (module rtc_control_2), the first team's RTC (RTC/rtc_control.v) read on both
# sides. The copy differs in its name and in one bound (mk_2nd.py): a read whose
# two samples differ is re-run at most three times, counted in rr_n.
#   rtc_adapter        rr_n held at 0 in the copy (the bound never reached, as
#                      within the tick's rule): every output and flop EQUIVALENT,
#                      and rr_n's two flops the only key points without a partner;
#   rtc_adapter_bound  rr_n free: exactly PREADY and PRDATA[31:0] NON-EQUIVALENT
#                      (a read that completes on the bound) and every flop
#                      EQUIVALENT: the bound changes the bus answer and nothing
#                      else. (Also the control of the run above.)
RTCG="$AGRI/RTC/rtc_control_v1core.v"; RTCR="$AGRI/RTC/rtc_control_2nd.v"; RTCC="$AGRI/RTC/rtc_control.v"
rtc_run() {    # <name> <hold: 1 = rr_n held at 0> <what>
    local c="$1" hold="$2" what="$3" s neq names un ok=0
    {   echo "set log file lec_$c.log -replace"
        echo "read design -verilog2k -golden $RTCG $RTCC"
        echo "read design -verilog2k -revised $RTCR $RTCC"
        echo "set root module rtc_control_2 -golden"
        echo "set root module rtc_control_2nd -revised"
        [ "$hold" = 1 ] && echo "add instance constraints 0 rr_n_reg[0] rr_n_reg[1] -revised"
        echo "set mapping method -unreach"
        echo "set system mode lec"
        echo "report unmapped points"
        echo "add compared points -all"
        echo "compare"
        echo "report compare data -class nonequivalent"
        echo "report compare data -summary"
        echo "exit -force"; } > "lec_$c.do"
    : > "lec_$c.log"
    "$LEC" -XL -nogui -dofile "lec_$c.do" > "lec_$c.out" 2>&1
    s="$(awk '/^\/\/ Command: report compare data -summary/{p=1; next} /^\/\/ Command:/{p=0} p' "lec_$c.log" \
         | grep -E '^(Equivalent|Non-equivalent|Abort|Not-compared|Inverted-equivalent)' | tr -s ' ' | tr '\n' ';')"
    if [ -z "$s" ]; then
        echo "$c ($what): NO RESULT (licence? see $W/lec_$c.out)"; nf=$((nf+1)); return
    fi
    neq="$(echo "$s" | tr ';' '\n' | grep -E '^Non-equivalent' | awk '{print $NF}')"; neq="${neq:-0}"
    # the key points without a partner: rr_n's two flops in the copy, nothing else
    un="$(awk '/^\/\/ Command: report unmapped points/{p=1; next} /^\/\/ Command:/{p=0} p && /\([GR]\)/{print $1, $NF}' \
          "lec_$c.log" | LC_ALL=C sort | tr '\n' ' ')"
    names="$(awk '/^\/\/ Command: report compare data -class nonequivalent/{p=1; next} /^\/\/ Command:/{p=0}
                  p && /^Compared points are: Non-equivalent/{h=1; next}
                  p && h && /\(G\)/{print $NF; h=0}' "lec_$c.log" | LC_ALL=C sort -u)"
    if [ "$un" = "(R) /rr_n_reg[0] (R) /rr_n_reg[1] " ]; then
        if [ "$hold" = 1 ]; then
            echo "$s" | tr ';' '\n' | grep -v '^$' | grep -qv '^Equivalent ' || ok=1
        else
            [ "$neq" = 33 ] && [ "$(echo "$names" | grep -cE '^/(PREADY|PRDATA\[[0-9]+\])$')" = 33 ] &&
                ! echo "$s" | tr ';' '\n' | grep -v '^$' | grep -qvE '^(Equivalent|Non-equivalent) ' &&
                ! echo "$s" | tr ';' '\n' | grep -E '^Non-equivalent' | grep -qvE '^Non-equivalent 33 0 33 ?$' && ok=1
            echo "    different: $(echo "$names" | tr '\n' ' ' | cut -c1-160)"
        fi
    fi
    if [ $ok = 1 ]; then np=$((np+1)); echo "$c ($what): as expected: $s without a partner: $un"
    else nf=$((nf+1)); echo "$c ($what): NOT as expected: $s without a partner: ${un:-none}"; fi
}
rtc_run rtc_adapter 1 "the adapter's copy rtc_control_2nd, re-run bound held off, against rtc_control_2 of rtc_control_v1core.v: equivalent"
rtc_run rtc_adapter_bound 0 "the same with the bound free: only PREADY and PRDATA differ"

echo "=== LEC-2ND: $np PASSED, $nf FAILED ==="
[ "$nf" = 0 ]
