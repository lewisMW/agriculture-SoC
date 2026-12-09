#!/bin/bash
# =====================================================================
# run_sram_harden.sh -- the memory wrapper (../rtl/sl_sram_dffram.v) with its
# hardening switches, side by side with the wrapper as it was built before
# (every switch 0), cycle by cycle at the wrapper's pins (tb_sl_sram_harden.v).
#
# Usage: ./run_sram_harden.sh <run_dir> <case> [gl|rtl|pg] [NEG]
#   case   the setting under test (REF is always every switch 0):
#            dmem128       AW 10  OF_HARDEN_DMEM_128 (two DFFRAM128x32)
#            dmemff256     AW 10  the one DFFRAM256x32 + flip-flops for the top 256 bytes
#            dmemff512     AW 10  the same, top 512 bytes
#            dmem128ff256  AW 10  two DFFRAM128x32 + flip-flops for the top 256 bytes
#            dmem128ff512  AW 10  one DFFRAM128x32 + flip-flops for the upper half
#            dmemff1024    AW 10  all flip-flops
#            imemff2048    AW 12  flip-flops for the lower half + one DFFRAM512x32
#            imemff4096    AW 12  all flip-flops
#            expramff512   AW  9  all flip-flops
#            expram2k      AW 11  the 2 kbyte expansion memory (config.tcl's of_expram_2k 1:
#                                 one DFFRAM512x32, g_2k.u_ram): the only arrangement of that
#                                 width, so REF and DUT are the same wrapper and the test is the
#                                 bench's own array model ("reference errors": every word written
#                                 and read back, random traffic, the cycle after a write)
#          add _en for flops with a write enable in place of the clock gates
#          (OF_HARDEN_FF_CG 0), e.g. imemff4096_en.
#          The cases with DFFRAM128x32 in the data memory are marked IDLE=differ
#          when the blocks are their gate netlists: after a cycle with CS low
#          the 128-word netlist returns 0 where the 256-word block of the
#          reference holds its last word. Only that is let through: RDATA of
#          the wrapper under test all 0 where the reference is not; any other
#          difference after an idle cycle fails, and with the blocks' source or
#          model (which hold in both) every difference fails. expramff512 does
#          as the 128-word block's netlist does, and so shows that same 0
#          against its source and its model (IDLE=differ with rtl and pg).
#   model  what the DFFRAM blocks are on both sides:
#            gl   ChipFoundry's gate netlists (OL-DFFRAM hdl/gl), default;
#            rtl  the blocks' structural source (OL-DFFRAM hdl/rtl), same cells;
#            pg   the behavioural model of the chip-level simulations
#                 (dffram_pg_models.v). It returns the word as it was BEFORE a
#                 write in the cycle after the write; the netlists, the source
#                 and the flip-flop memories return the word as written, so a
#                 flip-flop case fails against it, and has to;
#          the standard cells are the PDK's functional models, unit delay.
#   NEG    1 or 2: a negative control (the bench's +NEG): the run must then
#          report mismatches, and this script exits 0 only if it does.
# Env: OPS=<n> random operations (default 20000), SEED=<n>,
#      DUT_PARAMS / REF_PARAMS replace the case's parameter overrides,
#      DFFRAM_ROOT (default ../ip/OL-DFFRAM), DFFRAM512_ROOT: the 512-word block's
#      gate netlist from there (the released block, config.tcl's of_dffram512 release)
#      in place of DFFRAM_ROOT's,
#      WRAPPER=<file> another copy of the wrapper for both sides (a mutated one:
#      does the bench see the change?),
#      SIMULATOR=iverilog runs Icarus Verilog in place of xrun (slow: minutes).
# Prints the bench's result lines; exits 0 when 0 mismatches and 0 reference
# errors were counted over at least 1000 compared cycles (with NEG: when at
# least one mismatch was). A case marked IDLE=differ passes with mismatches in
# the cycle after an idle cycle (their number is printed); any other case does not.
# =====================================================================
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 2 ] || { sed -n '2,44p' "$0"; exit 2; }
mkdir -p "$1"; RUN="$(cd "$1" && pwd)"; CASE="$2"; MODEL="${3:-gl}"; NEG="${4:-}"
REF=", .OF_HARDEN_DMEM_128(0), .OF_HARDEN_DMEM_FF(0), .OF_HARDEN_IMEM_FF(0), .OF_HARDEN_EXPRAM_FF(0)"
CGV=1; BASE="$CASE"; case "$CASE" in *_en) CGV=0; BASE="${CASE%_en}";; esac
IDLE=
case "$BASE" in
    dmem128)      AW=10; DUT=", .OF_HARDEN_DMEM_128(1), .OF_HARDEN_DMEM_FF(0)"; [ "$MODEL" = gl ] && IDLE=differ;;
    dmemff256)    AW=10; DUT=", .OF_HARDEN_DMEM_128(0), .OF_HARDEN_DMEM_FF(256)";;
    dmemff512)    AW=10; DUT=", .OF_HARDEN_DMEM_128(0), .OF_HARDEN_DMEM_FF(512)";;
    dmem128ff256) AW=10; DUT=", .OF_HARDEN_DMEM_128(1), .OF_HARDEN_DMEM_FF(256)"; [ "$MODEL" = gl ] && IDLE=differ;;
    dmem128ff512) AW=10; DUT=", .OF_HARDEN_DMEM_128(1), .OF_HARDEN_DMEM_FF(512)"; [ "$MODEL" = gl ] && IDLE=differ;;
    dmemff1024)   AW=10; DUT=", .OF_HARDEN_DMEM_FF(1024)";;
    imemff2048)   AW=12; DUT=", .OF_HARDEN_IMEM_FF(2048)";;
    imemff4096)   AW=12; DUT=", .OF_HARDEN_IMEM_FF(4096)";;
    expramff512)  AW=9;  DUT=", .OF_HARDEN_EXPRAM_FF(512)"
                  # (the flip-flops return 0 after an idle cycle as the 128-word block's NETLIST does; its source and its model hold)
                  [ "$MODEL" = gl ] || IDLE=differ;;
    expram2k)     AW=11; DUT="$REF";;
    *) echo "case: dmem128 dmemff256 dmemff512 dmem128ff256 dmem128ff512 dmemff1024 imemff2048 imemff4096 expramff512 (each also with _en), expram2k"; exit 2;;
esac
DUT="$DUT, .OF_HARDEN_FF_CG($CGV)"
DUT="${DUT_PARAMS-$DUT}"; REF="${REF_PARAMS-$REF}"
[ "${SIMULATOR:-xrun}" = iverilog ] || command -v xrun > /dev/null || { echo "xrun not on PATH"; exit 2; }
DFFRAM_DIR="${DFFRAM_ROOT:-$SD/../ip/OL-DFFRAM}"
WRAPPER="${WRAPPER:-$SD/../rtl/sl_sram_dffram.v}"
PDKV="${OPENFRAME_PDK:-/opt/pdk/sky130A}/libs.ref/sky130_fd_sc_hd/verilog"
W="$RUN/${CASE}_${MODEL}${NEG:+_neg$NEG}"; mkdir -p "$W"; cd "$W" || exit 2
printf '// written by run_sram_harden.sh\n`define REF_PARAMS %s\n`define DUT_PARAMS %s\n' "$REF" "$DUT" > harden_cfg.vh
SRC=(); DEFS=(+define+FUNCTIONAL "+define+UNIT_DELAY=#1")
case "$MODEL" in
    gl)  # the netlists' modules renamed <block>_gl (copies, removed after the run)
         for n in 128 256 512; do
             f="$DFFRAM_DIR/hdl/gl/DFFRAM${n}x32.v"
             [ "$n" = 512 ] && [ -n "${DFFRAM512_ROOT:-}" ] && f="$DFFRAM512_ROOT/hdl/gl/DFFRAM512x32.v"
             [ -f "$f" ] || { echo "no $f (../fetch_dffram.sh --sim)"; exit 2; }
             echo "    DFFRAM${n}x32: $f"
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
if [ "${SIMULATOR:-xrun}" = iverilog ]; then
    command -v iverilog > /dev/null || { echo "iverilog not on PATH"; exit 2; }
    IDEFS=(); for d in "${DEFS[@]}"; do IDEFS+=("-D${d#+define+}"); done
    iverilog -g2005 "${IDEFS[@]}" "-DAW=$AW" -I "$W" -s tb_sl_sram_harden -o sim.vvp \
        "$WRAPPER" "$SD/tb_sl_sram_harden.v" "$PDKV/primitives.v" "$PDKV/sky130_fd_sc_hd.v" "${SRC[@]}" > xrun.out 2>&1 &&
    vvp -n sim.vvp ${OPS:+"+OPS=$OPS"} ${SEED:+"+SEED=$SEED"} ${NEG:+"+NEG=$NEG"} > xrun.log 2>&1
    rm -f sim.vvp
else
    xrun -64bit -timescale 1ns/1ps -access +r "${DEFS[@]}" "+define+AW=$AW" "+incdir+$W" \
         "$WRAPPER" "$SD/tb_sl_sram_harden.v" "$PDKV/primitives.v" "$PDKV/sky130_fd_sc_hd.v" "${SRC[@]}" \
         -top tb_sl_sram_harden ${OPS:+"+OPS=$OPS"} ${SEED:+"+SEED=$SEED"} ${NEG:+"+NEG=$NEG"} -exit -l xrun.log > xrun.out 2>&1
fi
rm -f gl_DFFRAM*.v; rm -rf xcelium.d
echo "=== $CASE, blocks as $MODEL${NEG:+, negative control $NEG}: REF sl_sram #(.AW($AW)$REF)  DUT sl_sram #(.AW($AW)$DUT)"
grep -a -E "^NEG=|^MISMATCH|^REFERENCE|writes, .* reads|the cycle after a write|^SIDE BY SIDE" xrun.log | head -20
RES="$(grep -a '^SIDE BY SIDE' xrun.log | tail -1)"
[ -n "$RES" ] || { echo "no result (see $W/xrun.log)"; grep -a -m5 -E "\*[EF]," xrun.log; exit 1; }
N=$(echo "$RES" | sed -E 's/^SIDE BY SIDE: ([0-9]+) cycles.*/\1/'); M=$(echo "$RES" | sed -E 's/.*: ([0-9]+) MISMATCHES.*/\1/')
I=$(echo "$RES" | sed -E 's/.*access, ([0-9]+) after an idle.*/\1/'); E=$(echo "$RES" | sed -E 's/.*reference errors ([0-9]+).*/\1/')
Z=$(echo "$RES" | sed -n -E 's/.*idle cycle \(([0-9]+) of them: all 0 at the wrapper under test\).*/\1/p'); Z="${Z:-0}"
if [ -n "$NEG" ]; then
    [ "$M" -gt 0 ] && { echo "RESULT: the negative control was caught ($M mismatches after an access)"; exit 0; }
    echo "RESULT: FAIL, the negative control was NOT caught"; exit 1
fi
[ "${IDLE:-}" = differ ] && [ "$I" != 0 ] && { echo "    ($Z of the $I cycles that differ after an idle cycle are the expected zero, see the header)"; I=$(( I - Z )); }
[ "$N" -ge 1000 ] && [ "$M" = 0 ] && [ "$I" = 0 ] && [ "$E" = 0 ] && { echo "RESULT: PASS"; exit 0; }
echo "RESULT: FAIL"; exit 1
