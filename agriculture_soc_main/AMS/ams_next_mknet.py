#!/usr/bin/env python3
"""ams_next_mknet.py OUT CELL=SPEC [CELL=SPEC ...]

One Spectre netlist for an AMS run of the second sensing peripheral
(run_ams_next_pair.sh): each CELL (a kind of KINDS below: converter 1, and
converter 0 without SAR_ADC_2ND_MIRROR_0; <kind>_r: converter 0 with it) is
bound to the circuit SPEC names. Bench variants are written to OUT only, never
to AMS/spice. (sar_macro_zg2 is the example below; sar_macro_zg4 the same with
its own core sar_zg4 and comparator comparator_binw.)

SPEC:
  sch                     the committed schematic netlist (AMS/spice/sar_macro_zg2.sch.scs)
  sch:os=MV[:cmp=PEX]     a copy with MV millivolts in series with the comparator's
                          vp input (the core's I2 takes cmp_vp, a source joins it to
                          cdac_pout: a comparator offset favouring vp); cmp= puts
                          that extracted comparator_bin (macro-trim's) in place of
                          the schematic one, as the macro builder's calibration bench
  sch:tie=PIN=NET         a copy whose core (XCORE) has PIN on NET instead
                          (lift\\<1\\>=vssa: a lift bit tied off at the macro)
  pex=FILE[:os=MV]        an extracted netlist (one flat subckt sar_macro_zg2), with MV
                          in series with the comparator's vp device (XCORE|I2|NM3's
                          gate), the review's macro_r1_mkos.py edit
A copy's subckts are prefixed CELL__ so that copies coexist. The committed
netlist's alias sar_macro_zg2_r is dropped (a CELL entry defines it).
"""
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
# the macro kinds this script knows: the core cell and the comparator inside each (its committed
# schematic netlist: AMS/spice/<kind>.sch.scs)
KINDS = {'sar_macro_zg2': ('sar_zg2', 'comparator_bin'), 'sar_macro_zg4': ('sar_zg4', 'comparator_binw')}


def blocks(txt):
    out, cur, buf = [], None, []
    for l in txt.splitlines(keepends=True):
        m = re.match(r'subckt\s+(\S+)', l)
        if m:
            if buf:
                out.append((None, ''.join(buf)))
            cur, buf = m.group(1), [l]
            continue
        buf.append(l)
        if cur and re.match(r'ends\s+' + re.escape(cur) + r'[ \t]*$', l):
            out.append((cur, ''.join(buf)))
            cur, buf = None, []
    if buf:
        out.append((None, ''.join(buf)))
    return out


def sch_copy(cell, opts):
    TOP = cell[:-2] if cell.endswith('_r') else cell
    CORE, CMP = KINDS[TOP]
    SCH = os.path.join(HERE, 'spice', TOP + '.sch.scs')
    txt = ''.join(b for n, b in blocks(open(SCH).read()) if n != TOP + '_r' and n is not None)
    if cell != TOP:
        txt = re.sub(r'\b' + TOP + '__', cell + '__', txt)
        txt = re.sub(r'^subckt ' + TOP + ' ', 'subckt ' + cell + ' ', txt, flags=re.M)
        txt = re.sub(r'^ends ' + TOP + r'[ \t]*$', 'ends ' + cell, txt, flags=re.M)
    extra = ''
    if 'os' in opts:
        core = cell + '__' + CORE
        m = re.search(r'(?ms)^subckt %s .*?^ends %s\n' % (core, core), txt)
        assert m, core
        blk = m.group(0)
        a = 'cdac_nout cdac_pout vssa) %s__%s\n' % (cell, CMP)
        assert blk.count(a) == 1, blk.count(a)
        master = cell + '__' + CMP
        if 'cmp' in opts:
            master = cell + '__' + CMP + '_x'
            pex = open(opts['cmp']).read()
            assert pex.count('subckt %s ' % CMP) == 1 and len(re.findall(r'ends %s\b' % CMP, pex)) == 1
            extra = (pex.replace('subckt %s ' % CMP, 'subckt %s ' % master)
                        .replace('ends %s' % CMP, 'ends %s' % master))
        blk2 = blk.replace(a, 'cdac_nout cmp_vp vssa) %s\n    Vosbench (cmp_vp cdac_pout) vsource dc=%sm type=dc\n'
                           % (master, opts['os']))
        txt = txt[:m.start()] + blk2 + txt[m.end():]
    if 'tie' in opts:
        pin, net = opts['tie'].split('=')
        m = re.search(r'(?m)^(\s*XCORE \()([^)]*)(\) %s__%s)$' % (re.escape(cell), CORE), txt)
        assert m, 'XCORE line'
        toks = m.group(2).split()
        assert toks.count(pin) == 1, (pin, toks.count(pin))
        toks[toks.index(pin)] = net
        txt = txt[:m.start()] + m.group(1) + ' '.join(toks) + m.group(3) + txt[m.end():]
    head = '// %s: the schematic %s (AMS/spice/%s.sch.scs)%s\n' % (
        cell, TOP, TOP, ''.join(' %s=%s' % kv for kv in sorted(opts.items())) and
        ' with' + ''.join(' %s=%s' % (k, os.path.basename(v)) for k, v in sorted(opts.items())))
    return head + txt + extra


def pex_copy(cell, path, opts):
    TOP = cell[:-2] if cell.endswith('_r') else cell
    s = open(path).read()
    assert s.count('subckt %s ' % TOP) == 1 and len(re.findall(r'(?m)^ends %s[ \t]*$' % TOP, s)) == 1
    if 'os' in opts:
        pat = r'(XCORE\\\|I2\\\|NM3 \(\S+ )XCORE\\\|cdac_pout( )'
        assert len(re.findall(pat, s)) == 1, re.findall(pat, s)
        s = re.sub(pat, r'\1osb_vp\2', s)
        s = re.sub(r'(?m)^ends %s[ \t]*$' % TOP,
                   'Vosbench (osb_vp XCORE\\\\|cdac_pout) vsource dc=%sm type=dc\nends %s' % (opts['os'], TOP), s)
    s = s.replace('subckt %s ' % TOP, 'subckt %s ' % cell, 1)
    s = re.sub(r'(?m)^ends %s[ \t]*$' % TOP, 'ends %s' % cell, s)
    return '// %s: the extracted %s (%s)%s\n' % (
        cell, TOP, os.path.basename(path), (' with os=%sm' % opts['os']) if 'os' in opts else '') + s


def main():
    out = sys.argv[1]
    parts = []
    for a in sys.argv[2:]:
        cell, spec = a.split('=', 1)
        assert (cell[:-2] if cell.endswith('_r') else cell) in KINDS, cell
        f = spec.split(':')
        opts = {}
        for o in f[1:]:
            k, v = o.split('=', 1)
            opts[k] = v
        if f[0] == 'sch':
            parts.append(sch_copy(cell, opts))
        elif f[0].startswith('pex='):
            parts.append(pex_copy(cell, f[0][4:], opts))
        else:
            sys.exit('unknown spec ' + spec)
    with open(out, 'w') as fo:
        fo.write('// written by AMS/ams_next_mknet.py: ' + ' '.join(os.path.basename(x) for x in sys.argv[2:]) + '\n')
        for p in parts:
            fo.write(p)
            fo.write('\n')
    print('ams_next_mknet.py: %s (%s)' % (out, ', '.join(sys.argv[2:])))


if __name__ == '__main__':
    main()
