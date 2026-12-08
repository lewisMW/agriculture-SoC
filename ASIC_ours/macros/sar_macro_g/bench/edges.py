#!/usr/bin/env python3
"""edges.py RAWDIR V -- from a kept gbench run: at every falling edge of `sample`, the time until the switches'
gates are below 0.3 V (switch off), until the first lifted bit driver's input moves (p6c at V/2), and the top
plates just before the edge and 380 ns after it (the lift)."""
import sys, re, bisect
raw, V = sys.argv[1], float(sys.argv[2])
f = open(raw + '/tr.tran.tran', errors='replace').read()
tr = f[f.index('\nTRACE'):f.index('\nVALUE')]
names = re.findall(r'^"([^"]+)"', tr, re.M)
vals = f[f.index('\nVALUE') + 6:]
toks = re.findall(r'^"([^"]+)"\s+(\S+)', vals, re.M)
data = {n: [] for n in names}; t = []
for n, v in toks:
    if n == 'time': t.append(float(v))
    elif n in data: data[n].append(float(v))
def cross(sig, level, t0, direction):
    s = data[sig]; i = bisect.bisect_left(t, t0)
    for j in range(max(1, i), len(t)):
        a, b = s[j - 1], s[j]
        if (direction < 0 and a >= level > b) or (direction > 0 and a <= level < b):
            return t[j - 1] + (level - a) / (b - a) * (t[j] - t[j - 1])
    return None
def at(sig, tt):
    s = data[sig]; j = bisect.bisect_left(t, tt)
    j = min(max(j, 1), len(t) - 1)
    return s[j - 1] + (s[j] - s[j - 1]) * (tt - t[j - 1]) / (t[j] - t[j - 1])
g = lambda pat: [n for n in names if re.search(pat, n)]
vgp, vgn = g(r'I1\.I10\.Vg$')[0], g(r'I0\.I10\.Vg$')[0]
p6c = g(r'pc\\<6\\>$') + g(r'p6c$'); n7c = g(r'nc7$') + g(r'n7c$'); p0c = g(r'pc\\<0\\>$')
tp, tn = g(r'cdac_pout$')[0], g(r'cdac_nout$')[0]
t0 = 0; k = 0
while True:
    ts = cross('sample', V / 2, t0, -1)
    if ts is None: break
    a = cross(vgp, 0.3, ts, -1); b = cross(vgn, 0.3, ts, -1)
    off = max(a, b) - ts
    line = f"edge {k}: switch off {off*1e9:.2f} ns"
    if p6c:
        mv = [cross(n_[0], V / 2, ts, -1) for n_ in (p6c, n7c, p0c) if n_]
        mv = [x for x in mv if x is not None and x - ts < 300e-9]
        if mv:
            first = min(mv) - ts
            line += f"; first lifted driver moves {first*1e9:.2f} ns; margin {(first-off)*1e9:.2f} ns; ratio {first/off:.1f}"
    vp0, vn0 = at(tp, ts - 2e-9), at(tn, ts - 2e-9)
    vp1, vn1 = at(tp, ts + 380e-9), at(tn, ts + 380e-9)
    line += f"; top plates before {vp0:.4f}/{vn0:.4f} after 380 ns {vp1:.4f}/{vn1:.4f}; lift {vp1-vp0:.4f}/{vn1-vn0:.4f}; diff change {((vp1-vn1)-(vp0-vn0))*1e3:+.3f} mV"
    print(line); k += 1; t0 = ts + 1e-6
