#!/usr/bin/env python3
"""window.py RAWDIR T0_us T1_us [STEP_ns] [name-regexp] -- the saved signals in a time window, one line per time point
(at most one line every STEP ns), to see what the top plates do at an edge."""
import sys, re
raw, t0, t1 = sys.argv[1], float(sys.argv[2]) * 1e-6, float(sys.argv[3]) * 1e-6
step = float(sys.argv[4]) * 1e-9 if len(sys.argv) > 4 else 0.0
pat = re.compile(sys.argv[5]) if len(sys.argv) > 5 else None
f = open(raw + '/tr.tran.tran', errors='replace').read()
vals = f[f.index('\nVALUE') + 6:]
rows = []; cur = None; names = []
for n, v in re.findall(r'^"([^"]+)"\s+(\S+)', vals, re.M):
    if n == 'time':
        if cur and t0 <= cur[0] <= t1: rows.append(cur)
        cur = [float(v), {}]
        continue
    if pat and not pat.search(n): continue
    cur[1][n] = float(v)
    if n not in names: names.append(n)
if cur and t0 <= cur[0] <= t1: rows.append(cur)
short = [re.sub(r'^XSAR\.(XCORE\.)?', '', n) for n in names]
print('t_us      ' + ' '.join(f"{s[-9:]:>9}" for s in short))
last = -1
for t, d in rows:
    if t - last < step: continue
    last = t
    print(f"{t*1e6:9.4f} " + ' '.join(f"{d.get(n, float('nan')):9.3f}" for n in names))
