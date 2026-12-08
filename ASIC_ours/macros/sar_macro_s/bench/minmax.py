#!/usr/bin/env python3
"""minmax.py RAWDIR -- lowest and highest value of every saved top-plate node over the run, and when."""
import sys, re
T0 = float(sys.argv[2]) if len(sys.argv) > 2 else 0.0
f = open(sys.argv[1] + '/tr.tran.tran', errors='replace').read()
vals = f[f.index('\nVALUE') + 6:]
t = None; mn = {}; mx = {}
for n, v in re.findall(r'^"([^"]+)"\s+(\S+)', vals, re.M):
    v = float(v)
    if n == 'time': t = v; continue
    if t < T0: continue
    if not re.search(r'cdac_[pn]out$', n): continue
    if n not in mn or v < mn[n][0]: mn[n] = (v, t)
    if n not in mx or v > mx[n][0]: mx[n] = (v, t)
for n in mn:
    print(f"{n}: min {mn[n][0]:.3f} V at {mn[n][1]*1e6:.4f} us; max {mx[n][0]:.3f} V at {mx[n][1]*1e6:.4f} us")
