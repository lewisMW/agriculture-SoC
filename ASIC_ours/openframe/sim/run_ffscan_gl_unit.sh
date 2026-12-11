#!/bin/bash
# =====================================================================
# run_ffscan_gl_unit.sh -- the memory wrapper with a flip-flop memory ON the scan
# chains, as a flat mapped netlist with scan pins (Genus), in tb_ffscan_gl.v:
# a stream shifted through every flop and out; a memory image loaded through the
# scan inputs and read through the port; an image written through the port and
# dumped through the scan outputs, with the contents put back (ffscan_image.py
# makes the stream from the image and the image from the stream, from the chains'
# order as traced in the netlist).
#
# Usage: ./run_ffscan_gl_unit.sh <run_dir> <netlist.v> <AW> [NEG]
#   <netlist.v>  a flat netlist of sl_sram built with OF_HARDEN_FF_SCAN 1, scan
#                inserted: ports SE, si0.., so0.. (Genus write_hdl after
#                ungroup -flatten -all); its last module is the wrapper
#   <AW>         9, 10 or 12 (12: both halves flip-flops)
#   NEG          a control; the run must then FAIL, and this script exits 0 only
#                if it does:
#                  gate    one clock gate's test enable tied low in the netlist
#                          (its eight flops no longer shift): step 1
#                  order   two flops swapped in the chains' order given to
#                          ffscan_image.py: step 2
#                  tehigh  the scan enable high during ONE write through the
#                          port, i.e. a test enable not held low in mission
#                          mode: step 3
#                  dump    one bit of the dumped stream flipped: the image read
#                          back is not the one written
# Env: SIMULATOR=xrun runs Xcelium in place of Icarus Verilog (iverilog, vvp on PATH
#      or IVERILOG, VVP).
# Prints the bench's lines and one result line; exits 0 only if every check passed.
# =====================================================================
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 3 ] || { sed -n '2,29p' "$0"; exit 2; }
mkdir -p "$1"; RUN="$(cd "$1" && pwd)"; NET="$(cd "$(dirname "$2")" && pwd)/$(basename "$2")"; AW="$3"; NEG="${4:-}"
[ -f "$NET" ] || { echo "no $NET"; exit 2; }
case "$NEG" in ""|gate|order|tehigh|dump) ;; *) echo "NEG is gate, order, tehigh or dump"; exit 2;; esac
MOD="$(python3 -c 'import re,sys; print(re.findall(r"(?m)^module\s+(\S+?)\s*\(", open(sys.argv[1]).read())[-1])' "$NET")"
PDKV="${OPENFRAME_PDK:-/opt/pdk/sky130A}/libs.ref/sky130_fd_sc_hd/verilog"
W="$RUN/$(basename "$NET" .v)${NEG:+_neg_$NEG}"; mkdir -p "$W"; cd "$W" || exit 2
N=$(( 1 << (AW - 2) ))
if [ "$NEG" = gate ]; then
    # the first clock gate with a test enable: its SCE pin to constant 0
    python3 - "$NET" gate.v <<'PY' || exit 2
import re, sys
t = open(sys.argv[1]).read()
m = re.search(r"sky130_fd_sc_hd__sdlclkp_\d\s+(\\\S+|\w+)\s*\((.*?)\);", t, re.S)
if not m: sys.exit("no sky130_fd_sc_hd__sdlclkp cell in the netlist")
body, n = re.subn(r"\.SCE\s*\([^()]*\)", ".SCE(1'b0)", m.group(2))
if n != 1: sys.exit("no SCE pin on %s" % m.group(1))
open(sys.argv[2], "w").write(t[:m.start(2)] + body + t[m.end(2):])
print("    control: SCE of %s tied to 0" % m.group(1))
PY
    NET="$W/gate.v"
fi
python3 "$SD/ffscan_image.py" order "$NET" order.txt --by-port > order.out || { cat order.out; exit 2; }
cat order.out
# two images, and where each memory's words are in them
python3 - "$N" <<'PY'
import random, sys
n = int(sys.argv[1])
for name, seed in (("image1", 1), ("image2", 2)):
    r = random.Random(seed)
    words = ["%08x" % r.getrandbits(32) for _ in range(n)]
    open(name + ".hex", "w").write("\n".join(words) + "\n")
    if n == 1024:
        open(name + "_lo.hex", "w").write("\n".join(words[:512]) + "\n")
        open(name + "_hi.hex", "w").write("\n".join(words[512:]) + "\n")
PY
if [ "$AW" = 12 ]; then MEMS=(u_ff_lo u_ff_hi); SUF=(_lo _hi); MW=512; else MEMS=(RAM_reg); SUF=(""); MW=$N; fi
ORD=order.txt
if [ "$NEG" = order ]; then
    # swap the first two memory flops of different words
    python3 - <<'PY' || exit 2
import re
L = [l.split() for l in open("order.txt")]
k = [i for i, l in enumerate(L) if re.search(r"RAM_reg\[\d+\]\[\d+\]$", l[2])]
i = k[0]; j = next(x for x in k if re.search(r"RAM_reg\[(\d+)\]", L[x][2]).group(1) != re.search(r"RAM_reg\[(\d+)\]", L[i][2]).group(1))
L[i][2], L[j][2] = L[j][2], L[i][2]
open("order_neg.txt", "w").write("".join(" ".join(l) + "\n" for l in L))
print("    control: %s and %s swapped in the order" % (L[j][2], L[i][2]))
PY
    ORD=order_neg.txt
fi
SPECS=(); for i in "${!MEMS[@]}"; do SPECS+=("${MEMS[$i]}=image1${SUF[$i]}.hex"); done
python3 "$SD/ffscan_image.py" load "$ORD" load1.bits "${SPECS[@]}" || exit 2
NCH=$(awk '{print $1}' order.txt | uniq | wc -l)
LENS=$(awk '{n[$1]++; if (!($1 in o)) {o[$1]=++k; nm[k]=$1}} END {s=""; for (i=1;i<=k;i++) s = s (i>1?",":"") "32'"'"'d" n[nm[i]]; print "{" s "}"}' order.txt)
LMAX=$(wc -l < load1.bits)
DEFS=(FUNCTIONAL "UNIT_DELAY=#1" "DUTMOD=$MOD" "AW=$AW" "NCH=$NCH" "LMAX=$LMAX" "LENS=$LENS")
for i in 2 3 4; do [ "$NCH" -ge $i ] && DEFS+=("CH$i"); done
PLUS=(); [ "$NEG" = tehigh ] && PLUS+=("+TEHIGH=1")
rm -f dump2.bits
if [ "${SIMULATOR:-iverilog}" = iverilog ]; then
    ${IVERILOG:-iverilog} -g2005 $(printf -- '-D%s ' "${DEFS[@]}") -s tb_ffscan_gl -o sim.vvp "$PDKV/primitives.v" "$PDKV/sky130_fd_sc_hd.v" "$NET" "$SD/tb_ffscan_gl.v" > xrun.out 2>&1 &&
    ${VVP:-vvp} -n sim.vvp "${PLUS[@]}" > xrun.log 2>&1
    rm -f sim.vvp
else
    xrun -64bit -timescale 1ns/1ps -access +rwc $(printf -- '+define+%s ' "${DEFS[@]}") \
         "$PDKV/primitives.v" "$PDKV/sky130_fd_sc_hd.v" "$NET" "$SD/tb_ffscan_gl.v" -top tb_ffscan_gl "${PLUS[@]}" -exit -l xrun.log > xrun.out 2>&1
    rm -rf xcelium.d
fi
grep -a '^FFSCAN\|^    ' xrun.log
RES="$(grep -a '^FFSCAN: ' xrun.log | tail -1)"
# step 4's stream back into an image: must be image2
DUMP=FAILED
if [ -s dump2.bits ]; then
    [ "$NEG" = dump ] && { python3 - <<'PY'
L = open("dump2.bits").read().split("\n")
k = len(L) // 3
L[k] = ("1" if L[k][0] == "0" else "0") + L[k][1:]
open("dump2.bits", "w").write("\n".join(L))
print("    control: one bit of the dumped stream flipped (clock %d)" % k)
PY
    }
    ok=1
    for i in "${!MEMS[@]}"; do
        python3 "$SD/ffscan_image.py" dump order.txt dump2.bits "${MEMS[$i]}" "$MW" "dump2${SUF[$i]}.hex" > dump.out 2>&1 || ok=0
        cmp -s "dump2${SUF[$i]}.hex" "image2${SUF[$i]}.hex" || ok=0
    done
    [ $ok = 1 ] && DUMP=ok
fi
echo "FFSCAN 4 DUMP: the image from the scan outputs against the image written through the port: $DUMP"
VERDICT=FAIL; echo "$RES" | grep -q ' 0 FAILED' && [ "$DUMP" = ok ] && VERDICT=PASS
printf '%s (%s, AW %s, %s chain(s), longest %s)%s: %s; dump %s: %s\n' "$(basename "$NET")" "$MOD" "$AW" "$NCH" "$LMAX" "${NEG:+ CONTROL $NEG}" "${RES:-no result (see $W/xrun.log)}" "$DUMP" "$VERDICT"
if [ -n "$NEG" ]; then
    [ -n "$RES" ] || exit 1
    [ "$VERDICT" = FAIL ] && { echo "    the control was caught"; exit 0; }
    echo "    the control was NOT caught"; exit 1
fi
[ "$VERDICT" = PASS ]
