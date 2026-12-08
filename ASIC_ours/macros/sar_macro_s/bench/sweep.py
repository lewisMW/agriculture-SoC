#!/usr/bin/env python3
"""sweep.py OUT -- the job lines of the 21-corner sweep of sar_macro_s: per corner run A (the single-ended modes:
sets s1, s1spec, s0) and run B (lift 10 and lift 00: sets half, hspec, off), each about 39 conversions, one shell
line per run. Run them from this directory with NET pointing at the macro's netlist; then tab.py OUT."""
import subprocess, sys
out = sys.argv[1]
pvt = [(c, t, v) for c in ('ss', 'ff', 'fs', 'sf', 'tt') for t in (-40, 125) for v in (1.6, 1.95)] + [('tt', 27, 1.8)]
def pts(v, s): return subprocess.check_output(['python3', 'points.py', str(v), s]).decode().split()
def dummy(p):
    f = p[0].split(','); f[2] = str(int(f[2]) + 8); return [','.join(f)] + p        # one conversion to discard after a change of mode
for c, t, v in pvt:
    tag = f"{c}_{t}_{v}".replace('-', 'm')
    A = dummy(pts(v, 's1') + pts(v, 's1spec')) + dummy(pts(v, 's0'))
    Bq = dummy(pts(v, 'half') + pts(v, 'hspec')[:8]) + dummy(pts(v, 'off'))
    for nm, P in (('A', A), ('B', Bq)):
        print(f"SMODE=1 KEEP=1 DUT=sar_macro_s SAVE='XCORE.cdac_pout XCORE.cdac_nout' python3 loop.py {out} {tag}_{nm} {c} {t} {v} '{' '.join(P)}' "
              f"> {out}_{tag}_{nm}.out 2>&1; python3 minmax.py {out}/{tag}_{nm}/raw 12e-6 >> {out}_{tag}_{nm}.out 2>&1; rm -rf {out}/{tag}_{nm}/raw")
