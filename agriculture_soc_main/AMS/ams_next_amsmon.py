#!/usr/bin/env python3
"""ams_next_amsmon.py LOG [GAIN] [TOL] -- the AMSMON lines of a mixed-signal run, re-judged.

Reads the shim's per-conversion lines (sar_ams_shim.vams or sar_ams_shim_2nd.vams:
"AMSMON t=... lane i KIND code c ideal x err e ...") from LOG (only those lines are
read) and prints, per lane, the conversions checked and the error range as the run
judged them; then the same with the ideal code given the array gain GAIN (default
0.0146, BOARD U2: x' = 128 + (x - 128) (1 + GAIN)) against TOL (default 1.0 LSB):
the check the run makes when it knows the extracted array's gain, without
widening its tolerance. CAL and ZREF lines are not checked (as in the run); an "ofs" field (the zero's
code subtracted, sar_ams_shim_2nd.vams) is kept.
"""
import re
import sys

log = sys.argv[1]
gain = float(sys.argv[2]) if len(sys.argv) > 2 else 0.0146
tol = float(sys.argv[3]) if len(sys.argv) > 3 else 1.0
pat = re.compile(r'AMSMON t=(\S+) lane (\d+) (\S+)\s+code (\d+) ideal (\S+) err (\S+)(?: ofs (\S+))?')
rows = []
with open(log, errors='replace') as f:
    for line in f:
        m = pat.search(line)
        if m and m.group(3) not in ('CAL', 'ZREF'):
            rows.append((float(m.group(1)), int(m.group(2)), m.group(3), int(m.group(4)),
                         float(m.group(5)), float(m.group(6)), float(m.group(7) or 0.0)))
if not rows:
    sys.exit('no AMSMON conversion lines in ' + log)
lanes = sorted(set(r[1] for r in rows))
print('%s: %d conversions checked' % (log.split('/')[-1], len(rows)))
for g, name in ((None, 'as run'), (gain, 'gain %+.4f' % gain)):
    nf = 0
    for ln in lanes:
        es = []
        for t, l, k, c, x, e, o in rows:
            if l != ln:
                continue
            if g is not None:
                x = 128.0 + (x - 128.0) * (1.0 + g)
                e = c - o + 0.5 - x
            es.append(e)
            if abs(e) > tol:
                nf += 1
        print('  %-12s lane %d: %2d conversions, err %+.3f .. %+.3f LSB, %d beyond %.2f' % (
            name, ln, len(es), min(es), max(es), sum(abs(e) > tol for e in es), tol))
    print('  %-12s total outside +-%.2f LSB: %d' % (name, tol, nf))
