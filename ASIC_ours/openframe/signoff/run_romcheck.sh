#!/usr/bin/env bash
# =====================================================================
# run_romcheck.sh -- the boot ROM as synthesised against the reviewed image: all 512 words
# read out of module bootrom of the synthesis netlist (standard cells, the PDK's functional
# models, Icarus Verilog: no licence, about a minute) and compared word by word with the
# image the flow built it from, whose sha256 must first equal the repository's record
# (../sw/bootrom/of_bootrom.ref, or of_bootrom_xip.ref for the ROM of a chip with the
# flash read block: which of the two a build takes follows the wrapper's OF_HARDEN_XIP,
# ../sw/bootrom/Makefile, and the flow has checked that). The equivalence check (run_lec.sh, synthesis to routed)
# carries the result to the layout. From the boot study of review round 4 (8 Dec 2026),
# which caught a flipped bit with it.
#
#   ./run_romcheck.sh <synthesis netlist, ..._gate.v> <of_bootrom.bin> <out_dir>
#   (in a build tree: ../Cadence/outputs/openframe_project_wrapper_gate.v and
#    ../Cadence/outputs/bootrom/of_bootrom.bin)
#   IVERILOG=, VVP=  Icarus Verilog (default: iverilog and vvp on PATH)
#   OPENFRAME_PDK=   the sky130A PDK (default /opt/pdk/sky130A), for the cell models
#
# Pass (exit 0): "ROMCHECK words=512 mismatches=0 x=0" and the image's sha256 as recorded.
# =====================================================================
set -uo pipefail
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 3 ] || { sed -n '2,17p' "$0"; exit 2; }
NET=$1; BIN=$2; OUT=${3%/}
[ -s "$NET" ] && [ -s "$BIN" ] || { echo "ROMCHECK: missing input ($NET, $BIN)"; exit 2; }
[ -e "$OUT" ] && mv "$OUT" "$OUT.prev-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$OUT"; OUT="$(cd "$OUT" && pwd)"
SC="${OPENFRAME_PDK:-/opt/pdk/sky130A}/libs.ref/sky130_fd_sc_hd/verilog"
got=$(sha256sum "$BIN" | awk '{print $1}'); want=; REF=
for r in "$SD/../sw/bootrom/of_bootrom.ref" "$SD/../sw/bootrom/of_bootrom_xip.ref"; do
    [ -f "$r" ] || continue
    w=$(awk '$1 == "sha256" {print $2}' "$r"); want="${want:+$want or }${w:-none}"
    [ -n "$w" ] && [ "$w" = "$got" ] && REF="$r"
done
if [ -z "$REF" ]; then
    echo "ROMCHECK: the image's sha256 $got is not the recorded ${want:-none} (../sw/bootrom/of_bootrom*.ref)"; exit 1
fi
echo "ROMCHECK: the image is the one recorded in $(basename "$REF")"
awk '/^module bootrom\(/{f=1} f{print} f&&/^endmodule/{exit}' "$NET" > "$OUT/bootrom_gate.v"
[ -s "$OUT/bootrom_gate.v" ] || { echo "ROMCHECK: no module bootrom in $NET"; exit 1; }
python3 - "$BIN" "$OUT/expect.hex" <<'PY'
import struct, sys
b = open(sys.argv[1], 'rb').read(); b += b'\x00' * (2048 - len(b))
open(sys.argv[2], 'w').write(''.join('%08x\n' % struct.unpack('<I', b[4*i:4*i+4])[0] for i in range(512)))
PY
cp "$SD/rom/tb_rom.v" "$OUT/"
cd "$OUT" || exit 2
"${IVERILOG:-iverilog}" -g2005 -DFUNCTIONAL -DUNIT_DELAY=#1 -o rom.vvp tb_rom.v bootrom_gate.v \
    "$SC/primitives.v" "$SC/sky130_fd_sc_hd.v" > comp.log 2>&1 || { tail -5 comp.log; echo "ROMCHECK: compile failed"; exit 2; }
"${VVP:-vvp}" -n rom.vvp > run.log 2>&1
grep -E "ROMCHECK|MISMATCH|^X at" run.log | head -12
grep -q "^ROMCHECK words=512 mismatches=0 x=0$" run.log
