#!/bin/bash
# =====================================================================
# run_sram_harden.sh -- the memory wrapper (../rtl/sl_sram_dffram.v) with its
# hardening switches, side by side with the wrapper as it was built before
# (every switch 0), cycle by cycle at the wrapper's pins (tb_sl_sram_harden.v).
#
# Usage: ./run_sram_harden.sh <run_dir> <case> [gl|rtl|pg] [NEG]
#   case   dmem128   AW 10: OF_HARDEN_DMEM_128 on (two DFFRAM128x32) against
#                    the one DFFRAM256x32. After a cycle with CS low the two
#                    differ when the blocks are their gate netlists, and that
#                    is expected (IDLE=differ): the 128-word block returns 0
#                    there, the 256-word block holds its last word
#   model  what the DFFRAM blocks are on both sides:
#            gl   ChipFoundry's gate netlists (OL-DFFRAM hdl/gl), default;
#            rtl  the blocks' structural source (OL-DFFRAM hdl/rtl), same cells;
#            pg   the behavioural model of the chip-level simulations
#                 (dffram_pg_models.v);
#          the standard cells are the PDK's functional models, unit delay.
#   NEG    1 or 2: a negative control (the bench's +NEG): the run must then
#          report mismatches, and this script exits 0 only if it does.
# Env: OPS=<n> random operations (default 20000), SEED=<n>,
#      DUT_PARAMS / REF_PARAMS replace the case's parameter overrides,
#      DFFRAM_ROOT (default ../ip/OL-DFFRAM).
# Prints the bench's result lines; exits 0 when 0 mismatches and 0 reference
# errors were counted over at least 1000 compared cycles (with NEG: when at
# least one mismatch was). A case marked IDLE=differ passes with mismatches in
# the cycle after an idle cycle (their number is printed); any other case does not.
# =====================================================================
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 2 ] || { sed -n '2,24p' "$0"; exit 2; }
mkdir -p "$1"; RUN="$(cd "$1" && pwd)"; CASE="$2"; MODEL="${3:-gl}"; NEG="${4:-}"
REF=", .OF_HARDEN_DMEM_128(0)"
case "$CASE" in
    dmem128) AW=10; DUT=", .OF_HARDEN_DMEM_128(1)"; IDLE=differ;;
    *) echo "case: dmem128"; exit 2;;
esac
DUT="${DUT_PARAMS-$DUT}"; REF="${REF_PARAMS-$REF}"
command -v xrun > /dev/null || { echo "xrun not on PATH"; exit 2; }
DFFRAM_DIR="${DFFRAM_ROOT:-$SD/../ip/OL-DFFRAM}"
PDKV="${OPENFRAME_PDK:-/opt/pdk/sky130A}/libs.ref/sky130_fd_sc_hd/verilog"
W="$RUN/${CASE}_${MODEL}${NEG:+_neg$NEG}"; mkdir -p "$W"; cd "$W" || exit 2
printf '// written by run_sram_harden.sh\n`define REF_PARAMS %s\n`define DUT_PARAMS %s\n' "$REF" "$DUT" > harden_cfg.vh
SRC=(); DEFS=(+define+FUNCTIONAL "+define+UNIT_DELAY=#1")
case "$MODEL" in
    gl)  # the netlists' modules renamed <block>_gl (copies, removed after the run)
         for n in 128 256 512; do
             f="$DFFRAM_DIR/hdl/gl/DFFRAM${n}x32.v"; [ -f "$f" ] || { echo "no $f (../fetch_dffram.sh --sim)"; exit 2; }
             sed "1,3s/^module DFFRAM${n}x32 /module DFFRAM${n}x32_gl /" "$f" > "gl_DFFRAM${n}x32.v"
             grep -q "^module DFFRAM${n}x32_gl " "gl_DFFRAM${n}x32.v" || { echo "could not rename the module of $f"; exit 2; }
             SRC+=("$W/gl_DFFRAM${n}x32.v")
         done
         DEFS+=(+define+BLOCK_GL +define+USE_POWER_PINS);;
    rtl) for f in DFFRAM.v DFFRAM128x32.v DFFRAM256x32.v DFFRAM512x32.v; do
             [ -f "$DFFRAM_DIR/hdl/rtl/$f" ] || { echo "no $DFFRAM_DIR/hdl/rtl/$f"; exit 2; }
             SRC+=("$DFFRAM_DIR/hdl/rtl/$f")
         done;;
    pg)  SRC+=("$SD/dffram_pg_models.v"); DEFS+=(+define+OF_RTL_SIM);;
    *) echo "model: gl, rtl or pg"; exit 2;;
esac
# (the blocks' sources set `default_nettype none: the wrapper and the bench are read first)
xrun -64bit -timescale 1ns/1ps -access +r "${DEFS[@]}" "+define+AW=$AW" "+incdir+$W" \
     "$SD/../rtl/sl_sram_dffram.v" "$SD/tb_sl_sram_harden.v" "$PDKV/primitives.v" "$PDKV/sky130_fd_sc_hd.v" "${SRC[@]}" \
     -top tb_sl_sram_harden ${OPS:+"+OPS=$OPS"} ${SEED:+"+SEED=$SEED"} ${NEG:+"+NEG=$NEG"} -exit -l xrun.log > xrun.out 2>&1
rm -f gl_DFFRAM*.v; rm -rf xcelium.d
echo "=== $CASE, blocks as $MODEL${NEG:+, negative control $NEG}: REF sl_sram #(.AW($AW)$REF)  DUT sl_sram #(.AW($AW)$DUT)"
grep -a -E "^NEG=|^MISMATCH|^REFERENCE|writes, .* reads|the cycle after a write|^SIDE BY SIDE" xrun.log | head -20
RES="$(grep -a '^SIDE BY SIDE' xrun.log | tail -1)"
[ -n "$RES" ] || { echo "no result (see $W/xrun.log)"; grep -a -m5 -E "\*[EF]," xrun.log; exit 1; }
N=$(echo "$RES" | sed -E 's/^SIDE BY SIDE: ([0-9]+) cycles.*/\1/'); M=$(echo "$RES" | sed -E 's/.*: ([0-9]+) MISMATCHES.*/\1/')
I=$(echo "$RES" | sed -E 's/.*access, ([0-9]+) after an idle.*/\1/'); E=$(echo "$RES" | sed -E 's/.*reference errors ([0-9]+).*/\1/')
if [ -n "$NEG" ]; then
    [ "$M" -gt 0 ] && { echo "RESULT: the negative control was caught ($M mismatches after an access)"; exit 0; }
    echo "RESULT: FAIL, the negative control was NOT caught"; exit 1
fi
[ "${IDLE:-}" = differ ] && [ "$I" != 0 ] && { echo "    ($I cycles after an idle cycle differ: expected in this case, see the header)"; I=0; }
[ "$N" -ge 1000 ] && [ "$M" = 0 ] && [ "$I" = 0 ] && [ "$E" = 0 ] && { echo "RESULT: PASS"; exit 0; }
echo "RESULT: FAIL"; exit 1
