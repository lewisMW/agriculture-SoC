#!/bin/bash
# =====================================================================
# run_ffram_gl_unit.sh -- the memory wrapper with a memory of flip-flops as a
# flat mapped netlist (Genus), against a reference array (tb_ffram_gl.v): the
# flop backdoor (ffram_gl_preload.py), 6000 random cycles, every word read back.
#
# Usage: ./run_ffram_gl_unit.sh <run_dir> <netlist.v> <AW> [NEG]
#   <netlist.v>  a flat netlist of sl_sram with a flip-flop memory behind it,
#                standard cells without supply pins (Genus write_hdl after
#                ungroup -flatten -all); its last module is the wrapper
#   <AW>         9 (512 byte: RDATA is 0 after an idle cycle), 10 or 12
#   NEG          1: one bit of one word is deposited wrong; the run must then
#                fail, and this script exits 0 only if it does
# Env: SIMULATOR=iverilog runs Icarus Verilog in place of xrun.
# Prints one line and exits 0 only if every check passed.
# =====================================================================
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 3 ] || { sed -n '2,16p' "$0"; exit 2; }
mkdir -p "$1"; RUN="$(cd "$1" && pwd)"; NET="$(cd "$(dirname "$2")" && pwd)/$(basename "$2")"; AW="$3"; NEG="${4:-}"
[ -f "$NET" ] || { echo "no $NET"; exit 2; }
MOD="$(grep -E '^module ' "$NET" | tail -1 | sed -E 's/^module +([^ (]+).*/\1/')"
PDKV="${OPENFRAME_PDK:-/opt/pdk/sky130A}/libs.ref/sky130_fd_sc_hd/verilog"
W="$RUN/$(basename "$NET" .v)${NEG:+_neg$NEG}"; mkdir -p "$W"; cd "$W" || exit 2
DEFS=(FUNCTIONAL "UNIT_DELAY=#1" "DUTMOD=$MOD" "AW=$AW")
if [ "$AW" = 12 ]; then
    python3 "$SD/ffram_gl_preload.py" preload.vh "$NET" 'u_lo=dut:u_ff_lo:512' 'u_hi=dut:u_ff_hi:512' || exit 2
    DEFS+=(TWO_HALVES)
else
    python3 "$SD/ffram_gl_preload.py" preload.vh "$NET" "u=dut:.:$(( 1 << (AW - 2) ))" || exit 2
fi
[ "$AW" = 9 ] && DEFS+=(IDLE0)
grep -q -E '^ *input +SE *;|input +SE\b' "$NET" && DEFS+=(DUT_SE)
if [ "${SIMULATOR:-xrun}" = iverilog ]; then
    iverilog -g2005 $(printf -- '-D%s ' "${DEFS[@]}") -I "$W" -s tb_ffram_gl -o sim.vvp "$PDKV/primitives.v" "$PDKV/sky130_fd_sc_hd.v" "$NET" "$SD/tb_ffram_gl.v" > xrun.out 2>&1 &&
    vvp -n sim.vvp ${NEG:+"+NEG=$NEG"} > xrun.log 2>&1
    rm -f sim.vvp
else
    xrun -64bit -timescale 1ns/1ps -access +rwc $(printf -- '+define+%s ' "${DEFS[@]}") "+incdir+$W" \
         "$PDKV/primitives.v" "$PDKV/sky130_fd_sc_hd.v" "$NET" "$SD/tb_ffram_gl.v" -top tb_ffram_gl ${NEG:+"+NEG=$NEG"} -exit -l xrun.log > xrun.out 2>&1
    rm -rf xcelium.d
fi
RES="$(grep -a 'PASSED' xrun.log | tail -1)"
printf '%s (%s, AW %s)%s: %s\n' "$(basename "$NET")" "$MOD" "$AW" "${NEG:+ negative control $NEG}" "${RES:-no result (see $W/xrun.log)}"
if [ -n "$NEG" ]; then echo "$RES" | grep -q ' 0 FAILED' && { echo "    the negative control was NOT caught"; exit 1; }; [ -n "$RES" ] && exit 0; exit 1; fi
echo "$RES" | grep -q ' 0 FAILED'
