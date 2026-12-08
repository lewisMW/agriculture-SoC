#!/usr/bin/env python3
"""tab.py OUTDIR -- summary of a sweep (the files OUTDIR_<tag>.out of sweep.py's job lines): per set, conversions exact / wrong, every wrong one, and the top-plate extremes."""
import sys, glob, re, collections
pre = sys.argv[1]
tot = collections.Counter(); bad = collections.defaultdict(list); nores = []
mn = collections.defaultdict(lambda: (9, '')); mx = collections.defaultdict(lambda: (-9, ''))
for f in sorted(glob.glob(pre + '_*.out')):
    tag = f[len(pre) + 1:-4]; st = tag.split('_')[-1]
    txt = open(f).read()
    rows = re.findall(r'k=(\d+) vp=(\S+) vn=(\S+) cm=(\S+) lift=(\d) code=(\d+) ideal=(\d+) err=([+-]\d+)', txt)
    if not rows: nores.append(tag)
    for k, vp, vn, cm, lf, code, ideal, err in rows:
        tot[st] += 1
        if int(err) != 0: bad[st].append(f"{tag} k={k} vp={vp} vn={vn} cm={cm} code={code} ideal={ideal} err={err}")
    for n, a, ta, b, tb in re.findall(r'(cdac_[pn]out): min (\S+) V at (\S+) us; max (\S+) V at (\S+) us', txt):
        if float(a) < mn[st][0]: mn[st] = (float(a), f"{tag} {n} at {ta} us")
        if float(b) > mx[st][0]: mx[st] = (float(b), f"{tag} {n} at {tb} us")
for st in sorted(tot):
    print(f"{st}: {tot[st]} conversions, {tot[st]-len(bad[st])} exact, {len(bad[st])} wrong; top plates min {mn[st][0]:.3f} V ({mn[st][1]}), max {mx[st][0]:.3f} V ({mx[st][1]})")
    for b in bad[st]: print("   " + b)
if nores: print("NO RESULTS:", nores)
