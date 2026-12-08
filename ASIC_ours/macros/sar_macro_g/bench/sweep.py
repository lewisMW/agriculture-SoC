#!/usr/bin/env python3
"""sweep.py OUTDIR G_NETLIST HV_NETLIST [SET ...] -- the job lines of the corner sweep, one Spectre run a line.

The netlists are those of analog/cadence/pv/netlist_spectre.sh for sar_macro_g and sar_macro_hv (view list with
schematic_hv first), or the extracted ones of run_pex.sh (then set APS=1 in the environment). 21 combinations:
ss, ff, fs, sf, tt at -40 and 125 C, 1.6 and 1.95 V (vdda = vref), and tt 27 C 1.8 V. Sets (points.py):
  half halfhi hspec    lift 1x: its range, the top of it, its stated limits
  quart quarthi qspec  lift 01: the same
  off                  lift 00 on sar_macro_g          ref refhi rspec   the plain sar_macro_hv (the references)
Run the lines a few at a time (each is one single-thread Spectre run of about a minute on a schematic netlist),
then `tab.py OUTDIR` for the summary: conversions exact and wrong per set, every wrong one, the top plates' extremes.
A run can fail: inputs are at code centres, so an error beyond 0.5 LSB changes the code; with lift 00 the points
of `half` give 63 or 192 (the comparator does not decide)."""
import os, subprocess, sys
out, gnet, hnet = sys.argv[1:4]
sets = sys.argv[4:] or ['half', 'halfhi', 'hspec', 'quart', 'quarthi', 'qspec', 'off', 'ref', 'refhi', 'rspec']
here = os.path.dirname(os.path.abspath(__file__))
pvt = [(c, t, v) for c in ('ss', 'ff', 'fs', 'sf', 'tt') for t in (-40, 125) for v in (1.6, 1.95)] + [('tt', 27, 1.8)]
for c, t, v in pvt:
    for s in sets:
        pts = subprocess.check_output([sys.executable, os.path.join(here, 'points.py'), str(v), s]).decode().strip()
        tag = f"{c}_{t}_{v}_{s}".replace('-', 'm')
        plain = s.startswith('r')
        dut = f"NET={hnet} DUT=sar_macro_hv" if plain else f"NET={gnet} DUT=sar_macro_g"
        print(f"KEEP=1 {dut} SAVE='XCORE.cdac_pout XCORE.cdac_nout' python3 {here}/loop.py {out} {tag} {c} {t} {v} '{pts}' "
              f"> {out}_{tag}.out 2>&1; python3 {here}/minmax.py {out}/{tag}/raw 4e-6 >> {out}_{tag}.out 2>&1; rm -rf {out}/{tag}/raw")
