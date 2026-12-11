#!/usr/bin/env bash
# =====================================================================
# run_signal_reff.sh -- effective resistance of the ADC's analog inputs, from the
# wrapper's pins (input pair 0: analog_io[16]/[17], ADC 0-1; pair 1: analog_io[12]/[13],
# ADC 2-3; with six converters ADC 4 on analog_io[22]/[23] and ADC 5 on analog_io[10]/[11],
# the second peripheral's two) to the ADC macros' analog input pins (vp/vn; vinp/vinn on the earlier sar_afe), in the routed wiring (signal_reff.tcl extracts it; the resistor network is
# solved here).
#
# Usage: ./run_signal_reff.sh <out_dir> [<routed_db_dir>]
#   <routed_db_dir> defaults to ../Cadence/scripts/openframe_project_wrapper_signoff
# Prints and writes <out_dir>/signal_reff_summary.txt: per input the resistance
# from pin to pin, the total capacitance of the net, wire length per layer and the
# vias. Not in it: the frame's pad and its 150 ohm from the pad to each analog_io pin.
# Expected (adc_macros.py, from ../Cadence/scripts/config.tcl's adc_macros): one row per
# converter, as many as the configuration names, each with both inputs solved, and each
# input on the analog_io pad the board's contract gives that converter (adc_macros.py
# pads: 16/17 for converters 0-1, 12/13 for 2-3, and a pad pair each for converters 4
# and 5 where the chip has them). The resistances themselves are reported, not judged.
#   SIGREFF_JUDGE_ONLY=1  solve and judge an earlier run's <out_dir> again (no tool run)
# Exit 0 when every expected converter was solved on its expected pads.
# =====================================================================
set -uo pipefail
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 1 ] || { sed -n '2,14p' "$0"; exit 2; }
OUT="$1"; DB="${2:-$SD/../Cadence/scripts/openframe_project_wrapper_signoff}"
[ -d "$DB" ] || { echo "no routed database $DB"; exit 2; }
DB="$(cd "$DB" && pwd)"
NADC="$(python3 "$SD/adc_macros.py" count)" && PADS="$(python3 "$SD/adc_macros.py" pads)" || { echo "adc_macros.py failed"; exit 2; }
OUT="${OUT%/}"
if [ "${SIGREFF_JUDGE_ONLY:-0}" != 1 ]; then
# an earlier output directory is moved aside (<out>.prev-<time>), never removed
[ -e "$OUT" ] && mv "$OUT" "$OUT.prev-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$OUT/work"; OUT="$(cd "$OUT" && pwd)"
# OF_FLOW_DIR (environment): the Cadence directory of the design to check, if not this one's (the open design's sign-off wrappers set it)
source "${OF_FLOW_DIR:-$SD/../Cadence}/scripts/setup_env.sh" > /dev/null || { echo "environment setup failed"; exit 2; }
cd "$OUT/work" || exit 2
innovus -stylus -no_gui -batch -execute "set DB {$DB}; set OUT {$OUT}" -files "$SD/signal_reff.tcl" \
    -log "$OUT/signal_reff" < /dev/null > /dev/null 2>&1
fi
[ -f "$OUT/SIGNAL_REFF_DONE" ] || { echo "the extraction did not finish: see $OUT/signal_reff.log"; grep -a "SIGNAL_REFF" "$OUT/signal_reff.log"; exit 2; }
OUT="$(cd "$OUT" && pwd)"
python3 - "$OUT" "$NADC" "$PADS" <<'EOF'
import os, re, sys
out = sys.argv[1]
info = open(os.path.join(out, "nets.txt")).read()
UNIT = {"OHM": 1.0, "KOHM": 1e3, "MOHM": 1e6, "F": 1e15, "PF": 1e3, "FF": 1.0, "NF": 1e6}

def spef_name(s):
    return s.replace("\\", "")

def solve(n, g, a, b):
    """effective resistance between nodes a and b of the conductance list g {(i,j): G}"""
    # Laplacian with node b grounded; inject 1 A at a; R = V(a)
    idx = [k for k in range(n) if k != b]
    pos = {k: i for i, k in enumerate(idx)}
    m = len(idx)
    A = [[0.0] * m for _ in range(m)]
    for (i, j), G in g.items():
        for p, q in ((i, j), (j, i)):
            if p != b:
                A[pos[p]][pos[p]] += G
                if q != b:
                    A[pos[p]][pos[q]] -= G
    rhs = [0.0] * m
    rhs[pos[a]] = 1.0
    for c in range(m):                       # Gaussian elimination, partial pivoting
        piv = max(range(c, m), key=lambda r: abs(A[r][c]))
        if abs(A[piv][c]) < 1e-30:
            raise ValueError("the network does not join the two ends")
        A[c], A[piv] = A[piv], A[c]; rhs[c], rhs[piv] = rhs[piv], rhs[c]
        for r in range(c + 1, m):
            f = A[r][c] / A[c][c]
            if f:
                for k in range(c, m):
                    A[r][k] -= f * A[c][k]
                rhs[r] -= f * rhs[c]
    x = [0.0] * m
    for r in range(m - 1, -1, -1):
        x[r] = (rhs[r] - sum(A[r][k] * x[k] for k in range(r + 1, m))) / A[r][r]
    return x[pos[a]]

rows, bad = [], 0
res_by = {}            # (adc, pin) -> ohm: from the wrapper's port of that ADC's own net to that ADC's macro pin
pair_of = {}           # adc -> (pair, {pin: port})
cap_by = {}
groups = sorted({(int(pp), pin) for pin, pp in re.findall(r"^PIN (\S+) PAIR (\d+) ", info, re.M)})
m_in = re.search(r"^INPUTS (\S+) (\S+)$", info, re.M)
PLUS, MINUS = (m_in.group(1), m_in.group(2)) if m_in else ("vinp", "vinn")
for pin in (PLUS, MINUS):
    if not any(p == pin for _, p in groups):
        rows.append("%-5s: no PIN line" % pin); bad = 1
for pp, pin in groups:
    tag = "%s.%d" % (pin, pp)
    ms = re.findall(r"^PIN %s PAIR %d NET (\S+) PORT (\S+) INSTPIN (\S+) ADC (\d+)" % (pin, pp), info, re.M)
    net, port = ms[0][0], ms[0][1]
    txt = open(os.path.join(out, tag + ".spef")).read()
    ru = UNIT[re.search(r"^\*R_UNIT\s+[\d.]+\s+(\S+)", txt, re.M).group(1).upper()] * float(re.search(r"^\*R_UNIT\s+([\d.]+)", txt, re.M).group(1))
    cu = UNIT[re.search(r"^\*C_UNIT\s+[\d.]+\s+(\S+)", txt, re.M).group(1).upper()] * float(re.search(r"^\*C_UNIT\s+([\d.]+)", txt, re.M).group(1))
    names = {}
    nm = re.search(r"^\*NAME_MAP\s*\n(.*?)^\*(?:PORTS|D_NET|POWER_NETS|GROUND_NETS)", txt, re.M | re.S)
    if nm:
        for line in nm.group(1).splitlines():
            p = line.split(None, 1)
            if len(p) == 2:
                names[p[0]] = spef_name(p[1].strip())
    def full(tok):
        mm = re.match(r"(\*\d+)(.*)", tok)
        return spef_name(names.get(mm.group(1), mm.group(1)) + mm.group(2)) if mm else spef_name(tok)
    dm = re.search(r"^\*D_NET\s+(\S+)\s+([\d.eE+-]+)(.*?)^\*END", txt, re.M | re.S)
    if not dm:
        rows.append("%-7s %s: no D_NET in the SPEF" % (tag, net)); bad = 1; continue
    ctot = float(dm.group(2)) * cu
    body = dm.group(3)
    nodes, g = {}, {}
    def node(tok):
        k = full(tok)
        if k not in nodes:
            nodes[k] = len(nodes)
        return nodes[k]
    res = re.search(r"^\*RES\s*\n(.*?)(?=^\*[A-Z]|\Z)", body, re.M | re.S)
    nres = 0
    for line in (res.group(1).splitlines() if res else []):
        p = line.split()
        if len(p) >= 4:
            i, j, r = node(p[1]), node(p[2]), float(p[3]) * ru
            if i == j:
                continue
            key = (min(i, j), max(i, j))
            g[key] = g.get(key, 0.0) + (1.0 / r if r > 0 else 1e9)
            nres += 1
    ports = [k for k in nodes if k == spef_name(port)]
    if len(ports) != 1:
        rows.append("%-7s %s: the port %s is not in the SPEF" % (tag, net, port)); bad = 1; continue
    wires = ["%s %s um (w %s)" % w for w in re.findall(r"^WIRE %s (\S+) length_um (\S+) widths_um (.*)$" % re.escape(tag), info, re.M)]
    vias = ["%s x%s" % v for v in re.findall(r"^VIA %s (\S+) (\d+)$" % re.escape(tag), info, re.M)]
    rows.append("%-7s %-14s C %7.1f fF (the whole net)  %d resistors, %d nodes" % (tag, net, ctot, nres, len(nodes)))
    rows.append("      wires: %s" % "; ".join(wires))
    rows.append("      vias:  %s" % ("; ".join(vias) or "none"))
    for (_n, _p, instpin, adc) in ms:
        # the macro pin's node: instance:pin (SPEF delimiter :, divider /)
        inst = spef_name(instpin.rsplit("/", 1)[0])
        cand = [k for k in nodes if k == inst + ":" + pin or k == inst + "/" + pin]
        if len(cand) != 1:
            rows.append("      ADC %s: the pin %s is not in the SPEF (%d matches)" % (adc, instpin, len(cand))); bad = 1; continue
        res_by[(int(adc), pin)] = solve(len(nodes), g, nodes[ports[0]], nodes[cand[0]])
        pair_of.setdefault(int(adc), (pp, {}))[1][pin] = port
adcs = sorted({a for (a, _) in res_by})
# what the configuration expects: the converters, and the pads of each one's inputs
nadc = int(sys.argv[2])
pads = [tuple(int(x) for x in e.split(",")) for e in sys.argv[3].split()]
rows.append("expected: %d converter(s) (adc_macros.py: config.tcl's adc_macros), inputs on analog_io pads %s (plus/minus, converter 0 first)"
            % (nadc, " ".join("%d/%d" % p for p in pads)))
afes = re.findall(r"^AFE (\d+) (\S+) CELL (\S+)$", info, re.M)
if afes:
    rows.append("the converters found (numbered through the peripheral instances, the first peripheral's first):")
    for k, name, cell in afes:
        rows.append("  ADC %s = %s  %s" % (k, cell, re.sub(r"^.*u_region_exp_", "", name)))
rows.append("per ADC, from the wrapper's pin of its input pair to its own macro's pin (each solved on its own):")
for a in sorted(set(adcs) | set(range(nadc))):
    rp, rn = res_by.get((a, PLUS)), res_by.get((a, MINUS))
    if a >= nadc:
        rows.append("  ADC %d: FAIL, a converter the configuration does not have (%d expected)" % (a, nadc)); bad = 1; continue
    if rp is None or rn is None:
        rows.append("  ADC %d: FAIL, incomplete or not found (no macro of this converter with both inputs solved)" % a); bad = 1; continue
    pp, pt = pair_of[a]
    want = ("analog_io[%d]" % pads[a][0], "analog_io[%d]" % pads[a][1])
    got = (pt.get(PLUS, "?"), pt.get(MINUS, "?"))
    padok = got == want
    bad = bad or not padok
    rows.append("  ADC %d (pair %d: %s / %s)  %s %8.3f ohm   %s %8.3f ohm   difference %6.3f ohm (%.1f %%)%s"
                % (a, pp, got[0], got[1], PLUS, rp, MINUS, rn, rp - rn, 100.0 * abs(rp - rn) / max(rp, rn),
                   "" if padok else "   FAIL: expected on %s / %s" % want))
npairs = len({pair_of[a][0] for a in adcs if a in pair_of})
rows.append("SIGNAL_REFF: %s (%d of %d converter(s) solved, %d input pair(s), %d expected by the pads above)"
            % ("FAIL" if bad else "PASS", len([a for a in adcs if a < nadc]), nadc, npairs, len(set(pads))))
hdr = ["ADC analog inputs: effective resistance from the wrapper's pin to the macro's pin, routed wiring only",
       "(extraction as the flow's: the LEF's sheet and via resistances unless OF_QRC_TECH; the frame's pad and",
       " its 150 ohm between each analog_io pad and its pin are NOT included)"]
open(os.path.join(out, "signal_reff_summary.txt"), "w").write("\n".join(hdr + rows) + "\n")
print("\n".join(hdr + rows))
sys.exit(1 if bad else 0)
EOF
