#!/usr/bin/env python3
"""ams_next_dither.py LOG [LOG ...] [--tol 0.30] -- the dither of tb_ams_next_wrapper.v (+dither), joined over runs.

Reads the "DITHER k <k> ...: codes <c0> <c1>, the law predicts <p0> <p1>" lines of each LOG (only those lines),
one point per trim code k (a k seen twice is an error), and judges as the bench does over the whole sweep:
W_DSTEP at most one code of each converter differs from the law's; W_DMEAN each converter's mean within TOL
of the law's mean; W_DDIFF the two means' difference within TOL of the law's. Exit 0 when all pass.
"""
import re
import sys

args = sys.argv[1:]
tol = 0.30
if '--tol' in args:
    i = args.index('--tol'); tol = float(args[i + 1]); del args[i:i + 2]
pat = re.compile(r'DITHER k (\d+) .*?codes (\d+) (\d+), the law predicts (\d+) (\d+)')
pts = {}
for f in args:
    for line in open(f, errors='replace'):
        m = pat.search(line)
        if m:
            k = int(m.group(1))
            if k in pts:
                sys.exit('trim code %d seen twice' % k)
            pts[k] = tuple(int(m.group(i)) for i in range(2, 6))
if not pts:
    sys.exit('no DITHER lines')
ks = sorted(pts)
n = len(ks)
print('ams_next_dither.py: %d points, trim codes %s' % (n, ' '.join(map(str, ks))))
for k in ks:
    print('  k %2d: codes %d %d, law %d %d' % ((k,) + pts[k]))
off = [sum(pts[k][i] != pts[k][i + 2] for k in ks) for i in (0, 1)]
m = [sum(pts[k][i] for k in ks) / n for i in range(4)]
ok = True
for i in (0, 1):
    r = off[i] <= 1
    ok &= r
    print('W_DSTEP converter %d: %d of %d off the law: %s' % (i, off[i], n, 'PASS' if r else 'FAIL'))
for i in (0, 1):
    r = abs(m[i] - m[i + 2]) <= tol
    ok &= r
    print('W_DMEAN converter %d: mean %.3f, law %.3f: %s' % (i, m[i], m[i + 2], 'PASS' if r else 'FAIL'))
d, pd = m[1] - m[0], m[3] - m[2]
r = abs(d - pd) <= tol
ok &= r
print('W_DDIFF difference %.3f, law %.3f: %s' % (d, pd, 'PASS' if r else 'FAIL'))
sys.exit(0 if ok else 1)
