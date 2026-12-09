#!/usr/bin/env python3
"""frame_pad_judge.py <tb.txt> <netlist .sim.v> <none|late1v8>

The verdict on the pads that are unknown in a run of tb_frame.v, from its "[TB] SAMPLE" lines (the pads sampled
at fixed times after the power-on reset's release, before and after a RESET press).

The netlist says which pads have FIXED controls: every one of the wrapper's pad-control outputs for that pad
(gpio_out, gpio_oeb, gpio_dm0-2, gpio_inp_dis, ...) assigned from a constant (gpio_loopback_one/zero or 1'b0/1'b1).
The others take a control from logic.

  none     (runs A, B, D) no pad unknown at any sample.
  late1v8  (run C: the 1.8 V rails after the frame's power-on reset, no reset until RESET is pressed)
           - while vccd is off: printed only (the PDK's pad model makes every enabled pad unknown then);
           - with vccd on and before the press: EXACTLY the pads whose controls come from logic are unknown
             (their flops have had no reset), and none of the pads with fixed controls; the sample just
             before the press must be there;
           - after the press: no pad unknown; at least one sample after it.
At least two samples must be there in every run. Exit 0 on PASS, 1 on FAIL, 2 on a missing file.
"""
import re
import sys

if len(sys.argv) != 4 or sys.argv[3] not in ("none", "late1v8"):
    sys.exit(__doc__)
tbf, netf, mode = sys.argv[1:]
try:
    tb = open(tbf, errors="replace").read()
    net = open(netf, errors="replace").read()
except OSError as e:
    print("    pads: cannot read %s" % e)
    sys.exit(2)
m = re.search(r"\bmodule\s+\w+\s*\((.*?)\);(.*?)\bendmodule", net, re.S)
body = m.group(2) if m else ""
outs = re.findall(r"^\s*output\s+\[43:0\]\s+(gpio_\w+)\s*;", body, re.M)
const = set()
for a in re.finditer(r"^\s*assign\s+(gpio_\w+)\[(\d+)\]\s*=\s*([^;]+);", body, re.M):
    if re.fullmatch(r"gpio_loopback_(one|zero)\[\d+\]|1'b[01]", a.group(3).strip()):
        const.add((a.group(1), int(a.group(2))))
if not outs:
    print("    pads: no pad-control outputs found in the netlist")
    sys.exit(1)
tied = {k for k in range(44) if all((o, k) in const for o in outs)}
logic = set(range(44)) - tied
print("    pads: %d with fixed controls %s, %d with controls from logic" % (len(tied), sorted(tied), len(logic)))

# the bench prints %0t, in ps
S = re.compile(r"^\[TB\] SAMPLE (\S+) at (\d+): vccd (\S) porb_h (\S) resetb_l (\S): X (\d+):([\d ]*)$", re.M)
samples = [(g[0], int(g[1]), g[2], int(g[5]), {int(x) for x in g[6].split()}) for g in S.findall(tb)]
mp = re.search(r"^\[TB\] RESET pressed at (\d+)", tb, re.M)
tp = int(mp.group(1)) if mp else None
bad = []
if len(samples) < 2:
    bad.append("%d samples (2 at least)" % len(samples))
for tag, t, vccd, n, xs in samples:
    if n != len(xs):
        bad.append("%s: count %d, %d pads listed" % (tag, n, len(xs)))
    if mode == "none":
        verdict = "ok" if not xs else "UNKNOWN PADS"
        if xs:
            bad.append("%s: %d pads unknown %s" % (tag, n, sorted(xs)))
    elif tp is not None and t > tp:
        verdict = "ok (after the press)" if not xs else "UNKNOWN AFTER THE PRESS"
        if xs:
            bad.append("%s (after the press): %d pads unknown %s" % (tag, n, sorted(xs)))
    elif vccd != "1":
        verdict = "printed only (vccd off)"
    else:
        tx, miss = xs & tied, logic - xs
        verdict = "ok (exactly the %d logic-controlled)" % len(logic) if xs == logic else "WRONG SET"
        if tx:
            bad.append("%s: pads with fixed controls unknown %s" % (tag, sorted(tx)))
        if miss:
            bad.append("%s: %d logic-controlled pads not unknown %s (expected all %d)" % (tag, len(miss), sorted(miss), len(logic)))
    print("    pads: %-12s at %9.3f us vccd %s: %2d unknown: %s" % (tag, t / 1e6, vccd, n, verdict))   # %0t: ps
if mode == "late1v8":
    if tp is None:
        bad.append("no RESET press")
    else:
        if not any(tag == "before_press" for tag, *_ in samples):
            bad.append("no sample just before the press")
        if not any(t > tp and vccd == "1" for _, t, vccd, *_ in samples):
            bad.append("no sample after the press")
        if not any(t < tp and vccd == "1" for _, t, vccd, *_ in samples):
            bad.append("no sample with vccd on before the press")
for b in bad:
    print("    pads: FAIL %s" % b)
print("    pads: %s" % ("PASS" if not bad else "FAIL"))
sys.exit(0 if not bad else 1)
