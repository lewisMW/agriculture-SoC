#!/bin/bash
# =====================================================================
# run_xip_unit.sh -- the flash read block (rtl/of_xip_flash.v, rtl/spimemio.v) against the flash model, as a unit
# (tb_xip_flash.v). Icarus Verilog (iverilog and vvp on PATH); no licence, a few seconds.
#
# Usage: ./run_xip_unit.sh <run_dir> [<gate netlist of module of_xip_flash>]
# Runs the bench at the board's 10 MHz and at the 30 ns clock the chip is timed for, then the three negative
# controls (a flash that returns one wrong bit; a wrong expectation; an 8 ns clock, at which the flash's clock is
# high for less than the model's 9 ns limit: its timing checks must speak), which must FAIL. Exits 0 when all five did what
# they must.
# With a netlist (the block synthesised alone: read_hdl the two files, elaborate of_xip_flash, syn_generic,
# syn_map, write_hdl) the bench runs on it as well, with the PDK's cell models at unit delay (OPENFRAME_PDK,
# default /opt/pdk/sky130A): gates whose flops start unknown, where the RTL runs cannot show whether an
# unknown reaches the bus or the pads.
# =====================================================================
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 1 ] || { sed -n '2,10p' "$0"; exit 2; }
mkdir -p "$1"; RUN="$(cd "$1" && pwd)"; cd "$RUN" || exit 2
command -v iverilog > /dev/null || { echo "iverilog not on PATH"; exit 2; }
# the flash's contents: 64 kbyte of bytes that differ from their neighbours
python3 -c "
import random
random.seed(20261208)
print(''.join('%02x\n' % random.randrange(256) for _ in range(65536)), end='')" > flash.hex
: > openframe_gl_paths.vh            # spiflash_model.v's second module includes it; it is not elaborated here
build () {  # $1 output, $2... extra options
    out="$1"; shift
    iverilog -g2012 -s tb_xip_flash -I "$RUN" "$@" -o "$out" "$SD/tb_xip_flash.v" "$SD/spiflash_model.v" \
        "$SD/../rtl/of_xip_flash.v" "$SD/../rtl/spimemio.v" || exit 2
}
build xip_unit.vvp
build xip_unit_bad.vvp -DOF_FLASH_BAD_READS=3 -DOF_FLASH_BAD_ADDR=8209
rc=0
one () {  # $1 name, $2 expected word, $3... command
    name="$1"; want="$2"; shift 2
    "$@" > "$name.log" 2>&1
    line="$(grep -a '^XIP_UNIT:' "$name.log" | tail -1)"
    grep -a -E "^(first read|wait cycles)" "$name.log" | sed 's/^/    /'
    case "$line" in
        "XIP_UNIT: $want"*) echo "$name: $line  -- as it must";;
        *) echo "$name: ${line:-no verdict} -- WRONG, expected $want"; grep -a -m5 -E "^FAIL|ERROR" "$name.log" | sed 's/^/    /'; rc=1;;
    esac
}
one board_10MHz   PASS vvp -n xip_unit.vvp
one timed_30ns    PASS vvp -n xip_unit.vvp +HALF=15
one neg_flash_bit FAIL vvp -n xip_unit_bad.vvp
one neg_expect    FAIL vvp -n xip_unit.vvp +BREAK=2
one neg_timing    FAIL vvp -n xip_unit.vvp +HALF=4
grep -a -m2 "flash timing" neg_timing.log | sed 's/^/    /' 
if [ -n "${2:-}" ]; then
    NET="$(cd "$(dirname "$2")" && pwd)/$(basename "$2")"; SC="${OPENFRAME_PDK:-/opt/pdk/sky130A}/libs.ref/sky130_fd_sc_hd/verilog"
    [ -s "$NET" ] && [ -f "$SC/sky130_fd_sc_hd.v" ] || { echo "no netlist $NET or no cell models in $SC"; exit 2; }
    iverilog -g2012 -s tb_xip_flash -I "$RUN" -DFUNCTIONAL -DUNIT_DELAY=#1 -o xip_unit_gate.vvp "$SD/tb_xip_flash.v" \
        "$SD/spiflash_model.v" "$NET" "$SC/primitives.v" "$SC/sky130_fd_sc_hd.v" > gate.comp.log 2>&1 \
        || { echo "gate netlist: compile failed"; tail -5 gate.comp.log; exit 2; }
    one gate_10MHz PASS vvp -n xip_unit_gate.vvp
    one gate_30ns  PASS vvp -n xip_unit_gate.vvp +HALF=15
fi
[ $rc = 0 ] && echo "run_xip_unit: PASS" || echo "run_xip_unit: FAIL"
exit $rc
