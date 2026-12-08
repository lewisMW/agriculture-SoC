#!/usr/bin/env python3
"""logic.py NETLIST [CORE] -- static check of the gates of the core of sar_macro_s (CORE sar_s) or sar_macro_g (CORE sar_g) against the intended table: the netlist's
inverter / sarg_nor2 / sarg_dly instances of subckt CORE are evaluated for every lift setting, `sample`, the delayed
`sample` and every control word, and the words the two arrays receive are compared with the table. NEG=1 swaps two
trunks in the expectation (the check must then fail)."""
import re, sys, os, itertools
net = open(sys.argv[1]).read().replace('\\\n', ' ')
core = sys.argv[2] if len(sys.argv) > 2 else 'sar_s'
body = re.search(r'^subckt %s .*?^ends %s' % (core, core), net, re.M | re.S).group(0)
gates = []; arr = {}
for l in body.splitlines()[1:-1]:
    m = re.match(r'\s*(\S+) \((.*?)\) (\S+)', l)
    if not m: continue
    name, pins, cell = m.group(1), m.group(2).replace('\\', '').split(), m.group(3)
    if cell == 'inverter': gates.append((name, 'inv', [pins[0]], pins[1]))
    elif cell == 'sarg_dly': gates.append((name, 'inv', [pins[0]], pins[3]))
    elif cell == 'sarg_nor2': gates.append((name, 'nor', pins[:2], pins[4]))
    elif cell == 'cdac_8b': arr['P' if 'cdac_pout' in pins else 'N'] = pins[:8]          # bit 7 first
ours = [g for g in gates if g[0].startswith('X')]
print(f"{core}: {len(ours)} gates of ours ({sum(g[1]=='nor' for g in ours)} NOR, {sum(g[1]=='inv' for g in ours)} inverting); arrays: P {arr['P']} N {arr['N']}")
def ev(inp):
    v = dict(inp); todo = list(ours)
    while todo:
        rest = []
        for g in todo:
            if all(i in v for i in g[2]):
                v[g[3]] = int(not any(v[i] for i in g[2]))
            else: rest.append(g)
        assert len(rest) < len(todo), ('loop or undriven', [g[0] for g in rest])
        todo = rest
    return v
neg = os.environ.get('NEG', '0') == '1'
bad = 0; n = 0
for l1, l0, s, sd in itertools.product((0, 1), repeat=4):
    hold = s | sd; lift = 2 * l1 + l0
    for cp in range(256):
        cn = 255 - cp if cp % 3 else (cp * 7 + 3) % 256          # the logic's own pairs, and unrelated words as well
        inp = {'lift<1>': l1, 'lift<0>': l0, 'sample': s}
        for i in range(8): inp[f'ctlp<{i}>'] = (cp >> i) & 1; inp[f'ctln<{i}>'] = (cn >> i) & 1
        # the delayed sample: the six delay stages give `sample`; force the last stage's output to sd instead
        v = dict(inp); v0 = ev(inp)
        g5 = [g for g in ours if g[3] == 'd5'][0]
        saved = ours[:]; ours[:] = [g for g in ours if g[3] != 'd5']; inp2 = dict(inp); inp2['d5'] = sd
        v = ev(inp2); ours[:] = saved
        P = sum(v[p] << (7 - i) for i, p in enumerate(arr['P'])); N = sum(v[p] << (7 - i) for i, p in enumerate(arr['N']))
        if lift == 0: eP, eN = cp, cn
        elif core == 'sar_g':            # 01: a quarter (P 0xC0, N 0xBF while held); 1x: a half (P 0xFF, N 0xFE while held)
            if lift == 1: eP, eN = (cp | 0x40, (cn | 0x80) & 0xBF) if hold else (cp, cn)
            else:         eP, eN = (cp | 0x7F, (cn | 0x80) & 0xFE) if hold else (cp, cn)
            if neg and lift == 1: eP = (cp | 0x20 if hold else cp)
        elif lift == 2: eP, eN = (cp | 0x7F, (cn | 0x80) & 0xFE) if hold else (cp, cn)
        elif lift == 3: eP, eN = (cp | 0x40 if hold else cp), (0xFF if hold else 0x7F)
        else: eP, eN = cp, (0xFF if hold else 0x7F)
        if neg and core != 'sar_g' and lift == 3: eP = (cp | 0x20 if hold else cp)
        n += 1
        if (P, N) != (eP, eN):
            bad += 1
            if bad <= 5: print(f"  WRONG lift={lift:02b} sample={s} delayed={sd} ctlp={cp:02x} ctln={cn:02x}: arrays get P={P:02x} N={N:02x}, table says P={eP:02x} N={eN:02x}")
print(f"{n} states checked, {bad} wrong: {'LOGIC OK' if bad == 0 else 'LOGIC WRONG'}")
