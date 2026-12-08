#!/usr/bin/env python3
"""macro_trim_count.py LAYOUT.spi TOPCELL: the trim units per bit, counted from the LAYOUT side of an LVS run
(Pegasus' netlist extracted from the GDS; the trim's unit capacitors are black boxes there, so each unit is an
instance with its two nets). The netlist is flattened; every unit's cn net is followed to the switch whose drain it
is (an nfet with its source on the unit's ground), and that switch's gate to a pin of the top cell.
Prints per side (the common plate a unit's cp sits on) and per gate pin: full units, half units, and the dummies
(cn on a supply). The short unit sarcta__C0b counts 0.75 (its nominal fraction)."""
import re, sys, collections
spi, top = sys.argv[1], sys.argv[2]
sub = {}; cur = None
for raw in open(spi):
    line = raw.rstrip('\n')
    if line.startswith('+') and cur is not None:
        if sub[cur]['body']: sub[cur]['body'][-1] += ' ' + line[1:]
        else: sub[cur]['ports'] += line[1:].split()
        continue
    m = re.match(r'^\.subckt\s+(\S+)\s*(.*)$', line, re.I)
    if m:
        cur = m.group(1); sub[cur] = {'ports': m.group(2).split(), 'body': []}; continue
    if re.match(r'^\.ends', line, re.I): cur = None; continue
    if cur and line and line[0] in 'XxMm': sub[cur]['body'].append(line)
units = []; mos = []
def flat(cell, conn, path):
    s = sub[cell]
    for line in s['body']:
        toks = line.split('$')[0].split()
        name = toks[0]
        if name[0] in 'Mm':
            d, g, src, b = toks[1:5]
            mos.append((path + name, conn.get(d, path + d), conn.get(g, path + g), conn.get(src, path + src)))
        else:
            # X name nets... cell
            nets, c = toks[1:-1], toks[-1]
            mapped = [conn.get(n, path + n) for n in nets]
            if c in ('sarcta__C0', 'sarcta__C0b'):
                p = dict(zip(sub[c]['ports'], mapped)) if c in sub else {'cp': mapped[0], 'cn': mapped[1]}
                units.append((path + name, c, p['cp'], p['cn']))
            elif c in sub:
                flat(c, dict(zip(sub[c]['ports'], mapped)), path + name + '/')
            else:
                sys.exit('unknown cell %s' % c)
flat(top, {p: p for p in sub[top]['ports']}, '')
drain_gate = collections.defaultdict(set)
for (n, d, g, s) in mos:
    drain_gate[d].add(g); drain_gate[s].add(g)
tab = collections.defaultdict(float); kinds = collections.defaultdict(collections.Counter)
for (n, c, cp, cn) in units:
    w = 0.75 if c == 'sarcta__C0b' else 1.0
    if cn.lower() in ('vss', 'vssa', 'gnd', '0'):
        key = (cp, 'DUMMY(%s)' % cn)
    else:
        gs = sorted(g for g in drain_gate.get(cn, set()) if g in sub[top]['ports'])
        key = (cp, '/'.join(gs) if gs else 'NO SWITCH (%s)' % cn)
    tab[key] += w; kinds[key][c] += 1
print('%s: %d units (%d short, 0.75 each), %d MOS' % (top, len(units), sum(1 for u in units if u[1] == 'sarcta__C0b'), len(mos)))
for key in sorted(tab):
    print('  plate %-6s %-22s %5.2f units  %s' % (key[0], key[1], tab[key], dict(kinds[key])))
