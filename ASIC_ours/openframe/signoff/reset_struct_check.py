#!/usr/bin/env python3
"""reset_struct_check.py <netlist.v[.gz]> [--hier] [--strap <port>]

Structural check of the chip's reset and test-mode capture path, text only.
  default : the flat routed netlist (sim/write_sim_netlist.tcl: <TOP>.sim.v)
  --hier  : a synthesis netlist (Cadence/outputs/*_gate.v); only the wrapper's
            top module and the nanosoc_chip_cfg module are read and flattened
Traces every asynchronous clear (RESET_B/SET_B) and the scan pins of the cells
below back through combinational cells (buffers, P&R's FE_* cells included) to
flops and ports, and requires:
  C1 nrst_hold_reg[0..63]: 64 flops, none a scan cell; clear only from the ports
     porb_l, resetb_l and ONE FLASH_PROG strap: gpio_in[14], or gpio_in[35] on a
     chip whose second sensing peripheral has its own reference (pad 14 analog).
     --strap <port> names the build's strap (strap_pad_check.py --print-strap, from
     the build's records): then C1 requires exactly that one
  C2 u_nanosoc_chip_cfg/sync_nrst_sr_reg[*]: clear only from nrst_hold_reg[63]
  C3 u_nanosoc_chip_cfg/cfg_{scan,bist,alt,sys}_reg, cfg_mode_reg[*]: clear only
     from u_nanosoc_chip_cfg/sync_nrst_sr_reg[6]
  C4 every scan cell in u_nanosoc_chip_cfg: SCD is its own Q, SCE comes from
     flops of that block only (never the SE pad gpio_in[19])
  C5 no other sequential cell at the wrapper's top level
Processor-internal names are never printed. Exit 0 only on PASS.
"""
import gzip, re, sys
HIDE = ('u_cpu_0', 'cortexm0')
PWR = {'VPWR', 'VGND', 'VPB', 'VNB', 'KAPWR', 'VPWRIN', 'LOWLVPWR'}
OUTS = {'X', 'Y', 'Q', 'Q_N', 'HI', 'LO', 'COUT', 'SUM', 'GCLK'}
SEQ = {'CLK', 'CLK_N', 'GATE', 'GATE_N'}
norm = lambda s: s.strip().lstrip('\\').strip()
show = lambda s: '<processor-internal>' if any(h in s for h in HIDE) else s

def read(path):
    op = gzip.open if path.endswith('.gz') else open
    with op(path, 'rt', errors='replace') as f:
        return f.read()

INST = re.compile(r'^\s*([A-Za-z_]\w*)\s+(\\\S+|[A-Za-z_][\w\[\]\.]*)\s*\((.*)\)\s*$', re.S)
PIN = re.compile(r'\.(\w+)\s*\(\s*([^()]*?)\s*\)', re.S)
ASSIGN = re.compile(r'^\s*assign\s+(\S+(?:\s*\])?)\s*=\s*(.+?)\s*$', re.S)
KEYW = {'module', 'input', 'output', 'inout', 'wire', 'reg', 'assign', 'supply0', 'supply1', 'endmodule'}

def statements(text):
    text = re.sub(r'//[^\n]*', '', text)
    for s in text.split(';'):
        yield s

def parse_flat(text):
    cells, alias, ports = [], {}, set()
    for s in statements(text):
        a = ASSIGN.match(s)
        if a:
            alias[norm(a.group(1))] = norm(a.group(2)); continue
        m = re.match(r'^\s*(input|inout)\s+(\[[^\]]+\]\s*)?(.*)$', s, re.S)
        if m:
            rng = m.group(2)
            for n in m.group(3).split(','):
                n = norm(n)
                if not n: continue
                if rng:
                    hi, lo = [int(x) for x in re.findall(r'\d+', rng)[:2]]
                    for b in range(min(hi, lo), max(hi, lo) + 1): ports.add('%s[%d]' % (n, b))
                else: ports.add(n)
            continue
        m = INST.match(s)
        if m and m.group(1) not in KEYW:
            pins = {k: norm(v) for k, v in PIN.findall(m.group(3))}
            cells.append((m.group(1), norm(m.group(2)), pins))
    return cells, alias, ports

def modules(text, names):
    out = {}
    for m in re.finditer(r'(?ms)^\s*module\s+(\w+)\b.*?^\s*endmodule', text):
        for n in names:
            if re.fullmatch(n, m.group(1)): out[n] = (m.group(1), m.group(0))
    return out

def widths(mtext):
    w = {}
    for d in re.finditer(r'\b(?:input|output|inout|wire)\s+(\[(\d+):(\d+)\]\s*)?([^;]*);', mtext):
        for n in d.group(4).split(','):
            n = norm(n)
            if n: w[n] = (int(d.group(2)), int(d.group(3))) if d.group(1) else None
    return w

def bits(expr, w):
    expr = expr.strip()
    if not expr: return []
    if expr.startswith('{'):
        r = []
        for e in re.split(r',(?![^\[]*\])', expr.strip('{}')): r += bits(e, w)
        return r
    m = re.fullmatch(r'(\\?\S+?)\s*\[(\d+):(\d+)\]', expr)
    if m:
        hi, lo = int(m.group(2)), int(m.group(3)); st = -1 if hi >= lo else 1
        return ['%s[%d]' % (norm(m.group(1)), b) for b in range(hi, lo + st, st)]
    n = norm(expr)
    if n in w and w[n]:
        hi, lo = w[n]; st = -1 if hi >= lo else 1
        return ['%s[%d]' % (n, b) for b in range(hi, lo + st, st)]
    return [n]

def parse_hier(text):
    mods = modules(text, ['openframe_project_wrapper', r'nanosoc_chip_cfg\w*'])
    tname, ttext = mods['openframe_project_wrapper']
    cname, ctext = mods[r'nanosoc_chip_cfg\w*']
    tc, ta, tp = parse_flat(ttext)
    cc, ca, _ = parse_flat(ctext)
    tw, cw = widths(ttext), widths(ctext)
    cells, alias = [], dict(ta)
    for typ, name, pins in tc:
        if typ != cname: cells.append((typ, name, pins)); continue
        pre = name + '/'
        portmap = {}
        for p, e in pins.items():
            pb, eb = bits(p, cw), bits(e, tw)
            for a, b in zip(pb, eb): portmap[a] = b
        ren = lambda n: portmap.get(n, n if n.startswith("1'b") else pre + n)
        for typ2, name2, pins2 in cc:
            cells.append((typ2, pre + name2, {k: ren(v) for k, v in pins2.items()}))
        for a, b in ca.items(): alias[ren(a)] = ren(b)
    return cells, alias, tp

def main():
    argv = sys.argv[1:]
    strap = None
    if '--strap' in argv:
        k = argv.index('--strap')
        if k + 1 >= len(argv) or not re.fullmatch(r'gpio_in\[(14|35)\]', argv[k + 1]): print(__doc__); sys.exit(2)
        strap = 'port:' + argv[k + 1]; del argv[k:k + 2]
    args = [a for a in argv if not a.startswith('--')]
    if len(args) != 1: print(__doc__); sys.exit(2)
    text = read(args[0])
    cells, alias, ports = parse_hier(text) if '--hier' in sys.argv else parse_flat(text)
    del text
    drv, typ_of, seq = {}, {}, set()
    for typ, name, pins in cells:
        typ_of[name] = (typ, pins)
        std = typ.startswith('sky130_')
        if std and SEQ & set(pins): seq.add(name)
        for p, n in pins.items():
            if (std and p in OUTS) or (not std and n not in drv):
                if std or n not in ports: drv[n] = (name, p)
    def starts(net, seen=None):
        seen = set() if seen is None else seen
        net = norm(net)
        if net in seen: return set()
        seen.add(net)
        if net in ("1'b0", "1'b1"): return {'const:' + net}
        if net in drv:
            name, p = drv[net]; typ, pins = typ_of[name]
            if name in seq or not typ.startswith('sky130_'): return {name + '/' + p}
            r = set()
            for q, n in pins.items():
                if q not in OUTS and q not in PWR: r |= starts(n, seen)
            return r
        if net in alias: return starts(alias[net], seen)
        return {('port:' if net in ports else 'undriven:') + net}
    bad = 0
    def report(tag, insts, pin, allowed, cellcheck=None):
        nonlocal bad
        sp, fails = set(), []
        for i in insts:
            typ, pins = typ_of[i]
            if cellcheck:
                e = cellcheck(i, typ, pins)
                if e: fails.append(e)
            if pin in pins: sp |= starts(pins[pin])
        odd = sorted(s for s in sp if not any(re.fullmatch(a, s) for a in allowed))
        cellsets = sorted(set(typ_of[i][0].replace('sky130_fd_sc_hd__', '') for i in insts))
        print('RESET_STRUCT %s: %d cells %s; %s from: %s' % (tag, len(insts), cellsets, pin, ' '.join(show(s) for s in sorted(sp))))
        if odd: print('RESET_STRUCT %s: UNEXPECTED: %s' % (tag, ' '.join(show(s) for s in odd))); bad += 1
        if fails: print('RESET_STRUCT %s: %d cells fail: %s' % (tag, len(fails), '; '.join(fails[:3])))
        if fails: bad += 1
        return sp
    names = list(typ_of)
    sel = lambda rx: sorted(n for n in names if re.fullmatch(rx, n))
    hold = sel(r'nrst_hold_reg\[\d+\]')
    if len(hold) != 64: print('RESET_STRUCT C1: %d nrst_hold flops, expected 64' % len(hold)); bad += 1
    noscan = lambda i, t, p: ('%s is a scan cell (%s)' % (i, t)) if 'SCE' in p else None
    c1 = report('C1 reset-hold clear', hold, 'RESET_B', [r'port:(porb_l|resetb_l|gpio_in\[14\]|gpio_in\[35\])'], noscan)
    straps = sorted(s for s in c1 if s in ('port:gpio_in[14]', 'port:gpio_in[35]'))
    if len(straps) != 1: print('RESET_STRUCT C1: %d FLASH_PROG straps reach the clear (%s), expected one' % (len(straps), ' '.join(straps))); bad += 1
    elif strap and straps != [strap]: print('RESET_STRUCT C1: the FLASH_PROG strap that reaches the clear is %s; the build\'s strap is %s (--strap)' % (straps[0], strap)); bad += 1
    elif strap: print('RESET_STRUCT C1: the strap is the build\'s, %s (--strap)' % strap)
    CFG = 'u_nanosoc_chip_cfg/'
    sync = sel(re.escape(CFG) + r'sync_nrst_sr_reg\[\d\]')
    if len(sync) != 8: print('RESET_STRUCT C2: %d sync_nrst_sr flops, expected 8' % len(sync)); bad += 1
    report('C2 cfg reset synchroniser clear', sync, 'RESET_B', [r'nrst_hold_reg\[63\]/Q'])
    modes = sel(re.escape(CFG) + r'(cfg_(scan|bist|alt|sys)_reg|cfg_mode_reg\[\d\])')
    if not any(n.endswith('cfg_scan_reg') for n in modes): print('RESET_STRUCT C3: no cfg_scan_reg'); bad += 1
    report('C3 mode-capture clear', modes, 'RESET_B', [re.escape(CFG) + r'sync_nrst_sr_reg\[6\]/Q'])
    sc = [n for n in names if n.startswith(CFG) and 'SCE' in typ_of[n][1]]
    def own_q(i, t, p):
        s = starts(p['SCD'])
        return None if s == {i + '/Q'} else '%s SCD from %s, not its own Q' % (i, ' '.join(sorted(map(show, s))))
    report('C4 cfg scan cells SCE', sc, 'SCE', [re.escape(CFG) + r'\S+_reg(\[\d+\])?/Q'], own_q)
    top = [n for n in seq if '/' not in n and not re.fullmatch(r'nrst_hold_reg\[\d+\]', n)]
    print('RESET_STRUCT C5 other top-level sequential cells: %s' % (' '.join(map(show, sorted(top))) or 'none'))
    if top: bad += 1
    print('RESET_STRUCT %s' % ('FAIL (%d)' % bad if bad else 'PASS'))
    sys.exit(1 if bad else 0)

if __name__ == '__main__':
    main()
