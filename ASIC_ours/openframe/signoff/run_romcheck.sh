#!/usr/bin/env bash
# =====================================================================
# run_romcheck.sh -- the boot ROM as synthesised against the reviewed image: every word
# (512 on the chip of 8 Dec; as many as the synthesised module's address width gives)
# read out of module bootrom of the synthesis netlist (standard cells, the PDK's functional
# models, Icarus Verilog: no licence, about a minute) and compared word by word with the
# image the flow built it from, whose sha256 must first equal the repository's record:
# ../sw/bootrom/of_bootrom.ref, or of_bootrom_xip.ref (the ROM that falls back to a program
# in the flash) when the netlist holds the flash read block (instances named g_xip.*).
# Which record must match follows the netlist, not the image: a chip with the block and
# the ROM without the fallback, or the other way round, fails here.
# The equivalence check (run_lec.sh, synthesis to routed)
# carries the result to the layout. From the boot study of review round 4 (8 Dec 2026),
# which caught a flipped bit with it.
#
#   ./run_romcheck.sh <synthesis netlist, ..._gate.v> <of_bootrom.bin> <out_dir>
#   (in a build tree: ../Cadence/outputs/openframe_project_wrapper_gate.v and
#    ../Cadence/outputs/bootrom/of_bootrom.bin)
#   IVERILOG=, VVP=  Icarus Verilog (default: iverilog and vvp on PATH)
#   OPENFRAME_PDK=   the sky130A PDK (default /opt/pdk/sky130A), for the cell models
#   ROM_REF=         the record to compare the image's sha256 with, if not the one the
#                    netlist calls for (to try the check on a changed image)
#
# Expected, and stated in the output: the image's sha256 is the recorded one (a ROM that
# changed, e.g. for the start from the flash, needs its new image reviewed and the record
# brought up to date first), the image fits the ROM, and every word read back equals it.
# Pass (exit 0): "ROMCHECK words=<n> mismatches=0 x=0", n = 2^(address width).
# =====================================================================
set -uo pipefail
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 3 ] || { sed -n '2,17p' "$0"; exit 2; }
NET=$1; BIN=$2; OUT=${3%/}
[ -s "$NET" ] && [ -s "$BIN" ] || { echo "ROMCHECK: missing input ($NET, $BIN)"; exit 2; }
[ -e "$OUT" ] && mv "$OUT" "$OUT.prev-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$OUT"; OUT="$(cd "$OUT" && pwd)"
SC="${OPENFRAME_PDK:-/opt/pdk/sky130A}/libs.ref/sky130_fd_sc_hd/verilog"
# the record that must match: by what the netlist holds
if grep -q 'g_xip\.' "$NET"; then XIP=1; REF="$SD/../sw/bootrom/of_bootrom_xip.ref"; WHY="the netlist holds the flash read block (g_xip.*): the ROM with the fallback"
else XIP=0; REF="$SD/../sw/bootrom/of_bootrom.ref"; WHY="the netlist has no flash read block: the ROM of 8 Dec"; fi
[ -n "${ROM_REF:-}" ] && { REF="$ROM_REF"; WHY="$WHY; ROM_REF given"; }
[ -f "$REF" ] || { echo "ROMCHECK: $WHY, but there is no record $(basename "$REF") beside the boot ROM's sources"; exit 1; }
want=$(awk '$1 == "sha256" {print $2}' "$REF"); got=$(sha256sum "$BIN" | awk '{print $1}')
if [ -z "$want" ] || [ "$want" != "$got" ]; then
    echo "ROMCHECK: the image's sha256 $got is not the recorded ${want:-none} ($(basename "$REF"): $WHY)"; exit 1
fi
awk '/^module bootrom\(/{f=1} f{print} f&&/^endmodule/{exit}' "$NET" > "$OUT/bootrom_gate.v"
[ -s "$OUT/bootrom_gate.v" ] || { echo "ROMCHECK: no module bootrom in $NET"; exit 1; }
# the ROM's size: the synthesised module's word-address width
MSB=$(sed -n -E 's/^\s*input\s*\[([0-9]+):0\]\s*word_addr\s*;.*/\1/p' "$OUT/bootrom_gate.v" | head -1)
[ -n "$MSB" ] || { echo "ROMCHECK: no 'input [n:0] word_addr' in module bootrom"; exit 1; }
AW=$((MSB + 1)); WORDS=$((1 << AW)); BYTES=$(stat -c %s "$BIN")
echo "ROMCHECK: expected: image sha256 ${want:0:16}... as recorded in $(basename "$REF") ($WHY); the ROM has $WORDS words (word_addr[$MSB:0]); the image is $BYTES bytes"
[ "$BYTES" -le $((4 * WORDS)) ] || { echo "ROMCHECK: the image ($BYTES bytes) does not fit the ROM ($((4 * WORDS)) bytes)"; exit 1; }
python3 - "$BIN" "$OUT/expect.hex" "$WORDS" <<'PY'
import struct, sys
n = int(sys.argv[3])
b = open(sys.argv[1], 'rb').read(); b += b'\x00' * (4 * n - len(b))
open(sys.argv[2], 'w').write(''.join('%08x\n' % struct.unpack('<I', b[4*i:4*i+4])[0] for i in range(n)))
PY
cp "$SD/rom/tb_rom.v" "$OUT/"
cd "$OUT" || exit 2
"${IVERILOG:-iverilog}" -g2005 -DFUNCTIONAL -DUNIT_DELAY=#1 -Ptb.AW=$AW -o rom.vvp tb_rom.v bootrom_gate.v \
    "$SC/primitives.v" "$SC/sky130_fd_sc_hd.v" > comp.log 2>&1 || { tail -5 comp.log; echo "ROMCHECK: compile failed"; exit 2; }
"${VVP:-vvp}" -n rom.vvp > run.log 2>&1
grep -E "ROMCHECK|MISMATCH|^X at" run.log | head -12
grep -q "^ROMCHECK words=$WORDS mismatches=0 x=0$" run.log
