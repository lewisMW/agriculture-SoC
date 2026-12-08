#!/usr/bin/env python3
"""dec.py RAWDIR V -- top plates at every decision (4 ns before each rising edge of clkc), per conversion."""
import sys, re, bisect
raw, V = sys.argv[1], float(sys.argv[2])
f = open(raw + '/tr.tran.tran', errors='replace').read()
names = re.findall(r'^"([^"]+)"', f[f.index('\nTRACE'):f.index('\nVALUE')], re.M)
data = {n: [] for n in names}; t = []
for n, v in re.findall(r'^"([^"]+)"\s+(\S+)', f[f.index('\nVALUE') + 6:], re.M):
    if n == 'time': t.append(float(v))
    elif n in data: data[n].append(float(v))
def at(sig, tt):
    s = data[sig]; j = min(max(bisect.bisect_left(t, tt), 1), len(t) - 1)
    return s[j - 1] + (s[j] - s[j - 1]) * (tt - t[j - 1]) / (t[j] - t[j - 1])
tp = [n for n in names if n.endswith('cdac_pout')][0]; tn = [n for n in names if n.endswith('cdac_nout')][0]
ck = data['clkc']; sm = data['sample']
conv = -1; line = ''
for j in range(1, len(t)):
    if sm[j - 1] > V / 2 >= sm[j]:
        if line: print(line)
        conv += 1; line = f"conv {conv}: sampled P-N {(at(tp, t[j] - 5e-9) - at(tn, t[j] - 5e-9))*1e3:8.2f} mV |"
    if ck[j - 1] < V / 2 <= ck[j] and conv >= 0 and sm[j] < V / 2:
        td = t[j] - 4e-9
        line += f" {at(tp, td):.3f}/{at(tn, td):.3f} d={(at(tp, td) - at(tn, td))*1e3:+.1f}"
print(line)
