#!/usr/bin/env python3
"""tab.py PREFIX -- summary of the sar_macro_s sweep (files PREFIX_<corner>_A.out / _B.out): per lift mode the
conversions exact and wrong (the one after each change of mode is not counted), every wrong one, the top plates'
extremes, and, where the files s2_<corner>_ref.out of sar_macro_g's sweep of the plain sar_macro_hv lie beside
them (the same inputs), lift 00 against those codes."""
import sys, glob, re, collections
pre = sys.argv[1]
MODE = {0: 'lift 00 (plain)', 1: 'lift 01 (single-ended, to the top)', 2: 'lift 10 (both lifted)', 3: 'lift 11 (single-ended, from ground)'}
tot = collections.Counter(); bad = collections.defaultdict(list); files = 0; nores = []
outside = collections.Counter(); outbad = collections.Counter()
mn, mx = (9, ''), (-9, '')
refcmp = [0, 0, 0]
for f in sorted(glob.glob(pre + '_*_[AB].out')):
    tag = f[len(pre) + 1:-4]; txt = open(f).read(); files += 1
    rows = re.findall(r'k=(\d+) vp=(\S+) vn=(\S+) cm=(\S+) lift=(\d) code=(\d+) ideal=(\d+) (err|dummy)=([+-]\d+) frac=(\S+)', txt)
    if not rows: nores.append(tag); continue
    off = []
    for k, vp, vn, cm, lf, code, ideal, kind, err, frac in rows:
        if kind == 'dummy': continue
        lf = int(lf); tot[lf] += 1
        if lf == 0: off.append(int(code))
        if lf in (1, 3) and float(vn) > 0.105:          # single-ended modes: vn is stated within 0.1 V of ground
            tot[lf] -= 1; outside[lf] += 1; outbad[lf] += int(err) != 0; continue
        if int(err) != 0:
            bad[lf].append(f"{tag} k={k} vp={vp} vn={vn} code={code} ideal={ideal} err={err} (at {frac} of the code)")
    for n, a, ta, b, tb in re.findall(r'(cdac_[pn]out): min (\S+) V at (\S+) us; max (\S+) V at (\S+) us', txt):
        if float(a) < mn[0]: mn = (float(a), f"{tag} {n}")
        if float(b) > mx[0]: mx = (float(b), f"{tag} {n}")
    if off:
        r = glob.glob('s2_' + tag[:-2] + '_ref.out')
        if r:
            rc = [int(c) for c in re.findall(r' code=(\d+) ', open(r[0]).read())]
            refcmp[0] += 1; refcmp[1] += len(off); refcmp[2] += sum(1 for a, b in zip(off, rc) if a == b) if len(off) == len(rc) else 0
for lf in sorted(tot):
    print(f"{MODE[lf]}: {tot[lf]} conversions, {tot[lf] - len(bad[lf])} exact, {len(bad[lf])} wrong")
    for b in bad[lf]: print("   " + b)
    if outside[lf]: print(f"   (not counted: {outside[lf]} conversions with vn above 0.1 V, {outbad[lf]} of them wrong)")
print(f"{files} files; top plates min {mn[0]:.3f} V ({mn[1]}), max {mx[0]:.3f} V ({mx[1]})")
if refcmp[0]: print(f"lift 00 against the plain macro (s2 ref): {refcmp[2]} of {refcmp[1]} codes the same, {refcmp[0]} corners")
if nores: print("NO RESULTS:", nores)
