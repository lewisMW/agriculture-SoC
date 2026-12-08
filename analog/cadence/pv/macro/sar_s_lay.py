#!/usr/bin/env python3
"""sar_s_lay.py -- the layout of the core of `sar_macro_s`, the converter with a single-ended mode.

  python3 sar_s_lay.py OUT.il [STRIP.txt]      then, from a directory whose cds.lib includes analog/cadence/cds.lib:
  virtuoso -nograph -replay OUT.il

`sar_macro_s` is `sar_macro_g` (sar_g_lay.py: the common-mode lift on the core's own arrays) with two single-ended
modes in place of the quarter lift. In them the N array is lifted by 128 units and then held still for the whole
conversion, whatever the chip's logic drives on ctln; only the P array searches, so a code is vref/256 (7 mV)
instead of vref/128:

    lift   P array                N array                        code
    00     as driven              as driven                      128 + 128 (vp - vn) / vref   (sar_macro_hv)
    10     +127 units, as driven  +127 units, as driven          128 + 128 (vp - vn) / vref   (both inputs near ground)
    11     +64 units, as driven   +128 units, then held 0x7F      64 + 256 (vp - vn) / vref   (single-ended, from ground)
    01     not lifted, as driven  +128 units, then held 0x7F           256 (vp - vn) / vref   (single-ended, up to vdda)

    hold = sample | (sample delayed)        se = lift0 (static, buffered)
    hla  = hold & (lift1 | lift0)    hl6 = hold & lift1    hlhp = hold & lift1 & !lift0
    P:  (ctlp<6> & ctlp<6> delayed) | hl6           ctlp<5:0> | hlhp
    N:  (ctln<7> & !se) | hla   ctln<6:1> | se   (ctln<0> | se) & !hlhp

It writes sar_adc/sar_s:layout, a COPY of the analog team's `sar:layout_hv` in which fifteen control lines are cut
right of the arrays and taken through rows of `sarg_nor2` and the team's `inverter` (the leaf cells and the method
are sar_g_lay.py's: this script imports them). Coordinates are in the MACRO's frame. Before it writes, it checks
its met1/met2/met3 shapes against each other by net and, with STRIP.txt (a dump of the hv macro's shapes in the
strip, as for sar_g_lay.py), against the core's own metal.
"""
import os, re, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sar_g_lay as G
from sar_g_lay import Core, check, HEAD, DX, DY, EDGE, DLY_W, DLY_H

TR = {'hlhp': [268.96], 'hla': [269.96], 'hl6': [270.96], 'se': [274.2, 275.2]}    # trunks' centre lines
XIN = 287.4
XVDD, XVSS = 278.67, 283.27
W = {'sarg_nor2': 5.24, 'inverter': 2.62}
PAD = 3.13                                           # a NOR's b contact, from its own left edge
PW = {'vdd': 'vdda', 'vss': 'vssa'}

def OR(pin, tr, core, mid, gi, ii):                  # core = pin | tr
    return [('sarg_nor2', gi, pin, mid, tr), ('inverter', ii, mid, core, None)]

ROWS = [  # name, line centre y, pin, core-side net, cells in the order the signal passes them, placement
    ('p6', 372.98, 'ctlp<6>', 'pc<6>', OR('ctlp<6>', 'hl6', 'pc<6>', 'pb6', 'XGP6', 'XIP6'), None),
    ('p5', 381.82, 'ctlp<5>', 'pc<5>', OR('ctlp<5>', 'hlhp', 'pc<5>', 'pb5', 'XGP5', 'XIP5'), None),
    ('p3', 389.98, 'ctlp<3>', 'pc<3>', OR('ctlp<3>', 'hlhp', 'pc<3>', 'pb3', 'XGP3', 'XIP3'), None),
    ('p0', 398.14, 'ctlp<0>', 'pc<0>', OR('ctlp<0>', 'hlhp', 'pc<0>', 'pb0', 'XGP0', 'XIP0'), None),
    ('p1', 399.50, 'ctlp<1>', 'pc<1>', OR('ctlp<1>', 'hlhp', 'pc<1>', 'pb1', 'XGP1', 'XIP1'), ('above', 398.14)),
    ('p2', 406.98, 'ctlp<2>', 'pc<2>', OR('ctlp<2>', 'hlhp', 'pc<2>', 'pb2', 'XGP2', 'XIP2'), None),
    ('p4', 423.30, 'ctlp<4>', 'pc<4>', OR('ctlp<4>', 'hlhp', 'pc<4>', 'pb4', 'XGP4', 'XIP4'), None),
    ('n7', 205.02, 'ctln<7>', 'nc7', [('inverter', 'XIN7', 'ctln<7>', 'n7b', None), ('sarg_nor2', 'XGN7A', 'n7b', 't7', 'se'),
                                      ('sarg_nor2', 'XGN7B', 't7', 'nb7', 'hla'), ('inverter', 'XIN7B', 'nb7', 'nc7', None)], None),
    ('n6', 196.18, 'ctln<6>', 'nc6', OR('ctln<6>', 'se', 'nc6', 'nb6', 'XGN6', 'XIN6'), None),
    ('n5', 187.34, 'ctln<5>', 'nc5', OR('ctln<5>', 'se', 'nc5', 'nb5', 'XGN5', 'XIN5'), None),
    ('n3', 179.18, 'ctln<3>', 'nc3', OR('ctln<3>', 'se', 'nc3', 'nb3', 'XGN3', 'XIN3'), None),
    ('n0', 171.70, 'ctln<0>', 'nc0', [('sarg_nor2', 'XGN0A', 'ctln<0>', 'x0', 'se'), ('sarg_nor2', 'XGN0B', 'x0', 'nc0', 'hlhp')], None),
    ('n1', 170.34, 'ctln<1>', 'nc1', OR('ctln<1>', 'se', 'nc1', 'nb1', 'XGN1', 'XIN1'), ('below', 171.70)),
    ('n2', 162.86, 'ctln<2>', 'nc2', OR('ctln<2>', 'se', 'nc2', 'nb2', 'XGN2', 'XIN2'), None),
    ('n4', 145.86, 'ctln<4>', 'nc4', OR('ctln<4>', 'se', 'nc4', 'nb4', 'XGN4', 'XIN4'), None),
]
SE_LINE = {'n7': 275.2}                              # which of the two `se` lines a row's first NOR sits under (default 274.2)

# SARS_D6 (odd, 7 to 11; default 11; 0 = none): that many delay cells on ctlp<6>, so that bit 6 of the P array is SET
# some tens of ns after the logic asks for it (and cleared at once): pc<6> = (ctlp<6> & ctlp<6> delayed) | hl6.
# Why: sar_macro_s.il.
D6 = int(os.environ.get('SARS_D6', '11'))
if D6:
    assert D6 % 2 == 1, 'SARS_D6 must be odd'
    TR['ndl6'] = [276.2]
    ROWS[0] = ('p6', 372.98, 'ctlp<6>', 'pc<6>', [('inverter', 'XIP6A', 'ctlp<6>', 'p6b', None), ('sarg_nor2', 'XGP6A', 'p6b', 't6', 'ndl6'),
                                                 ('sarg_nor2', 'XGP6', 't6', 'pb6', 'hl6'), ('inverter', 'XIP6', 'pb6', 'pc<6>', None)], None)

def core():
    c = Core()
    c.dx, c.dy = DX, DY
    pads = {}                                        # (net, x) -> [y of every contact on that trunk line]
    def rails(xl, yvss, yvdd, xr):
        c.rect('met1', xl, yvss, XVSS + 0.23, yvss + 0.14, 'vssa'); c.via('M1M2_C', XVSS, yvss + 0.07, 'vssa')
        c.rect('met1', xl, yvdd, max(XVDD + 0.23, xr), yvdd + 0.14, 'vdda'); c.via('M1M2_C', XVDD, yvdd + 0.07, 'vdda')
    left = {}                                        # line centre y -> the row's left edge
    for name, yl, pin, cnet, cells, place in ROWS:
        # the row's right edge: its first NOR's contact under a line of that NOR's trunk
        off = 0.0; xr = None
        for cell, inst, a, y, b in cells:
            if cell == 'sarg_nor2' and xr is None:
                xt = SE_LINE.get(name, TR[b][0]) if b == 'se' else TR[b][0]
                xr = round(xt + off + PAD, 3)       # the cells are mirrored: a NOR's contact is PAD from its right edge
            off += W[cell]
        xl = round(xr - off, 3)
        left[yl] = xl
        if place is None:
            y0 = yl - 2.005; yo = y0; orient = 'MY'; ypin = yl
        elif place[0] == 'above':                    # upside down on the row of the line `place[1]`, sharing its vdd rail
            y0 = place[1] - 2.005 + 4.0; yo = y0 + 4.14; orient = 'R180'; ypin = yo - 2.005
        else:                                        # upside down under that row, sharing its vss rail
            y0 = place[1] - 2.005 - 4.0; yo = y0 + 4.14; orient = 'R180'; ypin = yo - 2.005
        x = xr
        for cell, inst, a, y, b in cells:
            if cell == 'sarg_nor2':
                c.inst(cell, inst, x, yo, orient, dict(PW, a=a, b=b, y=y))
                xp = round(x - PAD, 3); yp = (yo + 2.01) if orient == 'MY' else (yo - 2.01)
                assert any(abs(xp - t) < 1e-6 for t in TR[b]), f"{name}: {inst}'s contact at x {xp} is under no {b} line {TR[b]}"
                pads.setdefault((b, xp), []).append(yp)
            else:
                c.inst(cell, inst, x, yo, orient, dict(PW, **{'in': a, 'out': y}))
            x = round(x - W[cell], 3)
        c.stack13(XIN, yl, pin)
        if place is None:
            c.rect('met1', xr, yl - 0.07, XIN, yl + 0.07, pin)
            # the core-side stack: left of the row, clear of every trunk line (its met2 pad is 0.28 wide)
            xs = next(round(xl - d, 3) for d in (0.5, 1.0, 1.5, 2.0, 2.5)
                      if all(abs(xl - d - t) >= 0.65 for ts in TR.values() for t in ts))
            c.stack13(xs, yl, cnet)
            c.rect('met1', xs, yl - 0.065, xl, yl + 0.075, cnet)
            rails(xl, y0, y0 + 4.0, xr)
        else:
            c.rect('met1', XIN - 0.07, min(yl, ypin - 0.07), XIN + 0.07, max(yl, ypin + 0.07), pin)   # from its own line to the row
            c.rect('met1', xr, ypin - 0.07, XIN + 0.07, ypin + 0.07, pin)
            xs = round(min(xl, left[place[1]]) - 0.87, 3)                              # left of both rows
            c.stack13(xs, yl, cnet)
            c.rect('met1', xs - 0.07, min(yl, ypin - 0.075), xs + 0.07, max(yl, ypin + 0.065), cnet)
            c.rect('met1', xs - 0.07, ypin - 0.075, xl, ypin + 0.065, cnet)
            if place[0] == 'above':                  # its vss rail is on top; one well with the row below
                c.rect('met1', xl, yo - 0.14, XVSS + 0.23, yo, 'vssa'); c.via('M1M2_C', XVSS, yo - 0.07, 'vssa')
                x = xr
                for cell, inst, a, y, b in cells:
                    nw = (x - 4.46, x - 0.8) if cell == 'sarg_nor2' else (x - 1.84, x - 0.8)
                    c.rect('nwell', nw[0], y0 - 0.4, nw[1], y0 + 0.55)
                    x = round(x - W[cell], 3)
            else:                                    # its vdd rail is at the bottom
                c.rect('met1', xl, y0, max(XVDD + 0.23, xr), y0 + 0.14, 'vdda'); c.via('M1M2_C', XVDD, y0 + 0.07, 'vdda')
        c.cut(pin, yl, xs + 0.25, XIN - 0.25)
        c.rect('met3', 212.69, yl - 0.2, xs + 0.25, yl + 0.2, cnet); c.il.pop()      # for the checks; sgCut draws them
        c.rect('met3', XIN - 0.25, yl - 0.2, EDGE, yl + 0.2, pin); c.il.pop()

    # supply trunks (0.6 wide) under the straps, one pair per side of the comparator, each tied up to its strap
    for ya, yb, ys in ((329.8, 425.7, 360.0), (143.6, 215.7, 215.0)):
        for x, n in ((XVDD, 'vdda'), (XVSS, 'vssa')):
            c.rect('met2', x - 0.3, ya, x + 0.3, yb, n)
            c.rect('met3', x - 0.4, ys - 0.5, x + 0.4, ys + 0.5, n)
            for dy in (-0.3, 0.3):
                c.via('M2M3_C', x, ys + dy, n); c.via('M3M4_C', x, ys + dy, n)

    # ---- the lift control. Delay line: six stages, left to right, y 340 .. 347.6 (as in sar_g)
    YD, XD0 = 340.0, 214.9
    nets = ['sample', 'd0', 'd1', 'd2', 'd3', 'd4', 'd5']
    for i in range(6):
        c.inst('sarg_dly', f'XD{i}', XD0 + i * DLY_W, YD, 'R0', dict(PW, a=nets[i], y=nets[i + 1]))
    xde = XD0 + 6 * DLY_W
    c.rect('met1', xde, YD, XVSS + 0.23, YD + 0.3, 'vssa'); c.via('M1M2_C', XVSS, YD + 0.15, 'vssa')
    c.rect('met1', xde, YD + 7.3, XVDD + 0.23, YD + 7.6, 'vdda'); c.via('M1M2_C', XVDD, YD + 7.45, 'vdda')
    for lay, pur in (('diff', 'fill_block'), ('poly', 'fill_block'), ('li1', 'fill_block'), ('met1', 'fill_block'),
                     ('cfom', 'waffleDrop'), ('cmm1', 'waffleDrop')):
        c.mark(lay, pur, XD0 - 1.0, YD - 1.0, xde + 1.0, YD + DLY_H + 1.0)
    YS = 323.34                                      # the `sample` line
    c.via('M2M3_C', XD0 - 0.35, YS, 'sample')
    c.rect('met2', XD0 - 0.48, YS, XD0 - 0.22, YD + 3.05 + 0.16, 'sample')
    c.via('M1M2_C', XD0 - 0.35, YD + 3.05, 'sample')
    c.rect('met1', XD0 - 0.48, YD + 2.98, XD0, YD + 3.12, 'sample')

    if D6:
        # the second delay line, ctlp<6> -> ndl6, in two rows above the first one, both ending where it ends (xde):
        # row C (the first D6 - 6 cells, mirrored, right to left) takes ctlp<6> straight from the stack at its row's
        # pin end; row B (the last six, left to right) hands the inverted delayed copy to its trunk on met1
        assert 7 <= D6 <= 12, 'the layout holds 7 to 12 delay cells on ctlp<6>'
        YE, YC = 351.0, 361.4
        nC = D6 - 6
        en = ['ctlp<6>'] + [f'e{i}' for i in range(D6 - 1)] + ['ndl6']
        for j in range(nC):                              # row C: cell j's right edge at xde - j W
            c.inst('sarg_dly', f'XE{j}', xde - j * DLY_W, YC, 'MY', dict(PW, a=en[j], y=en[j + 1]))
        XB0 = xde - 6 * DLY_W
        for j in range(6):
            c.inst('sarg_dly', f'XE{nC + j}', XB0 + j * DLY_W, YE, 'R0', dict(PW, a=en[nC + j], y=en[nC + j + 1]))
        for yr, x0 in ((YE, XB0), (YC, xde - nC * DLY_W)):
            c.rect('met1', xde, yr, XVSS + 0.23, yr + 0.3, 'vssa'); c.via('M1M2_C', XVSS, yr + 0.15, 'vssa')
            c.rect('met1', xde, yr + 7.3, XVDD + 0.23, yr + 7.6, 'vdda'); c.via('M1M2_C', XVDD, yr + 7.45, 'vdda')
            for lay, pur in (('diff', 'fill_block'), ('poly', 'fill_block'), ('li1', 'fill_block'), ('met1', 'fill_block'),
                             ('cfom', 'waffleDrop'), ('cmm1', 'waffleDrop')):
                c.mark(lay, pur, x0 - 1.0, yr - 1.0, xde + 1.0, yr + DLY_H + 1.0)
        # ctlp<6> in: down a met2 riser from the stack of its row (XIN, 372.98), then met1 to row C's right end
        yi = YC + 3.05
        c.rect('met2', XIN - 0.13, yi - 0.16, XIN + 0.13, 372.98, 'ctlp<6>'); c.via('M1M2_C', XIN, yi, 'ctlp<6>')
        c.rect('met1', xde, yi - 0.07, XIN + 0.13, yi + 0.07, 'ctlp<6>')
        # row C's left end -> row B's left end
        xlc = xde - nC * DLY_W; xa = XB0 - 0.35; yo = YE + 3.05; link = en[nC]
        c.rect('met1', xa - 0.13, yi - 0.07, xlc, yi + 0.07, link); c.via('M1M2_C', xa, yi, link)
        c.rect('met2', xa - 0.13, yo - 0.16, xa + 0.13, yi + 0.16, link); c.via('M1M2_C', xa, yo, link)
        c.rect('met1', xa - 0.13, yo - 0.07, XB0, yo + 0.07, link)
        # ndl6 out: met1 from row B's right end to its trunk, which runs up to the contact in the p6 row
        xt = TR['ndl6'][0]
        c.rect('met1', xde, yo - 0.07, xt + 0.13, yo + 0.07, 'ndl6'); c.via('M1M2_C', xt, yo, 'ndl6')
        pads.setdefault(('ndl6', xt), []).append(yo)
        c.rect('met2', xt - 0.2, yo - 0.3, xt + 0.2, max(pads[('ndl6', xt)]) + 0.3, 'ndl6')

    # two rows of gates, each with a channel of met1 tracks above it and met2 risers from the pins
    def gates(yc, row):
        for cell, nm, x, o, nn in row:
            c.inst(cell, nm, x, yc, o, dict(PW, **nn))
        x0 = min(r[2] - (W[r[0]] if r[3] == 'MY' else 0) for r in row)
        c.rect('met1', x0, yc, XVSS + 0.23, yc + 0.14, 'vssa'); c.via('M1M2_C', XVSS, yc + 0.07, 'vssa')
        c.rect('met1', x0, yc + 4.0, XVDD + 0.23, yc + 4.14, 'vdda'); c.via('M1M2_C', XVDD, yc + 4.07, 'vdda')
    def channel(yc, trk, taps, ends):
        """taps: net -> [(x, kind)]: 'pad' a NOR's b contact; 'L' an input on a left edge; 'R' / 'Lo' an output on a
        right / left edge; 'mid' a via on an inverter's output wire, 2.1 from the inverter's left edge.
        ends: net -> [x of a riser that comes from elsewhere (drawn by the caller) or of a trunk]"""
        yp = yc + 2.005
        for net, lst in taps.items():
            yt = trk[net]; xs_ = []
            for x, k in lst:
                if k == 'L':
                    xv = x - 0.35; c.via('M1M2_C', xv, yp, net); c.rect('met1', xv - 0.13, yp - 0.07, x, yp + 0.07, net)
                elif k == 'Lo':
                    xv = x - 0.35; c.via('M1M2_C', xv, yc + 2.01, net); c.rect('met1', xv - 0.13, yc + 1.94, x, yc + 2.08, net)
                elif k == 'R':
                    xv = x + 0.35; c.via('M1M2_C', xv, yc + 2.01, net); c.rect('met1', x, yc + 1.94, xv + 0.13, yc + 2.08, net)
                elif k == 'mid':
                    xv = x + 2.1; c.via('M1M2_C', xv, yc + 2.01, net)
                else:
                    xv = x
                c.rect('met2', xv - 0.13, yp - 0.16, xv + 0.13, yt + 0.16, net)
                c.via('M1M2_C', xv, yt, net)
                xs_.append(xv)
            for x in ends.get(net, []):
                xs_.append(x); c.via('M1M2_C', x, yt, net)
            c.rect('met1', min(xs_) - 0.13, yt - 0.07, max(xs_) + 0.13, yt + 0.07, net)
    L1, L0 = 'lift<1>', 'lift<0>'
    YA = 330.0
    rowA = [('inverter', 'XL1B', 217.80, 'R0', {'in': L1, 'out': 'l1b'}),
            ('sarg_nor2', 'XH6', 220.42, 'R0', {'a': 'l1b', 'b': 'holdb', 'y': 'hl6'}),
            ('sarg_nor2', 'XHF', 227.06, 'R0', {'a': 'l1b', 'b': L0, 'y': 'half'}),
            ('inverter', 'XHFB', 232.30, 'R0', {'in': 'half', 'out': 'halfb'}),
            ('sarg_nor2', 'XHH', 234.92, 'R0', {'a': 'halfb', 'b': 'holdb', 'y': 'hlhp'}),
            ('sarg_nor2', 'XLN', 241.56, 'R0', {'a': L0, 'b': L1, 'y': 'lnone'}),
            ('sarg_nor2', 'XHA', 246.80, 'R0', {'a': 'lnone', 'b': 'holdb', 'y': 'hla'}),
            ('inverter', 'XSB1', 253.44, 'R0', {'in': L0, 'out': 'l0b'}),
            ('inverter', 'XSB2', 256.06, 'R0', {'in': 'l0b', 'out': 'se'}),
            ('sarg_nor2', 'XHB', 265.20, 'MY', {'a': 'd5', 'b': 'sample', 'y': 'holdb'})]
    gates(YA, rowA)
    XL1, XL0 = 263.4, 264.4                          # the risers from the two pins' met3 lines
    trkA = {'holdb': 334.90, L1: 335.50, L0: 336.10, 'l1b': 336.70, 'hl6': 337.30, 'hlhp': 337.90, 'hla': 338.50, 'se': 339.10}
    channel(YA, trkA,
            {L1: [(217.80, 'L'), (241.56 + PAD, 'pad')], 'l1b': [(217.80, 'mid'), (227.06, 'L')],
             'holdb': [(220.42 + PAD, 'pad'), (234.92 + PAD, 'pad'), (246.80 + PAD, 'pad'), (265.20 - 5.24, 'Lo')],
             L0: [(227.06 + PAD, 'pad'), (241.56, 'L'), (253.44, 'L')],
             'hl6': [(220.42 + 5.24, 'R')], 'hlhp': [(234.92 + 5.24, 'R')], 'hla': [(246.80 + 5.24, 'R')],
             'se': [(256.06 + 2.62, 'R')]},
            {L1: [XL1], L0: [XL0], 'hl6': TR['hl6'], 'hlhp': TR['hlhp'], 'hla': TR['hla'], 'se': TR['se']})
    # trunks: every line from its lowest to its highest contact (the rows' and the channel's)
    for net in ('hl6', 'hlhp', 'hla', 'se'):
        for x in TR[net]:
            ys_ = pads.get((net, x), []) + [trkA[net]]
            assert len(ys_) > 1, f"the {net} line at x {x} has no consumer"
            c.rect('met2', x - 0.2, min(ys_) - 0.3, x + 0.2, max(ys_) + 0.3, net)
    # sample -> XHB.b: straight up from the `sample` line; d5: last stage -> XHB.a, down a met2 riser
    YP = YA + 2.005
    xb = 265.20 - PAD
    c.via('M2M3_C', xb, YS, 'sample')
    c.rect('met2', xb - 0.13, YS, xb + 0.13, YP + 0.16, 'sample')
    xv = 265.20 + 0.35
    c.rect('met1', xde, YD + 2.98, xv + 0.13, YD + 3.12, 'd5'); c.via('M1M2_C', xv, YD + 3.05, 'd5')
    c.rect('met2', xv - 0.13, YP - 0.16, xv + 0.13, YD + 3.05 + 0.16, 'd5')
    c.via('M1M2_C', xv, YP, 'd5'); c.rect('met1', 265.20, YP - 0.07, xv + 0.13, YP + 0.07, 'd5')
    # the two pins: met3 from the core's right edge to a riser down to the pin's track
    for net, yl, x in ((L0, 340.34, XL0), (L1, 347.14, XL1)):
        c.pin(net, 'input', 'met3', EDGE - 0.6, yl - 0.2, EDGE, yl + 0.2)
        c.rect('met3', x - 0.25, yl - 0.2, EDGE, yl + 0.2, net)
        c.via('M2M3_C', x, yl, net)
        c.rect('met2', x - 0.13, trkA[net] - 0.16, x + 0.13, yl + 0.185, net)
    return c

def main():
    out = sys.argv[1]
    G.LEAF['sarg_nor2'] = G.leaf_nor2().sh; G.LEAF['sarg_dly'] = G.leaf_dly().sh; G.LEAF['inverter'] = G.INV_SH
    c = core()
    others = []
    if len(sys.argv) > 2:
        gated = {round(r[1], 2) for r in ROWS}
        for l in open(sys.argv[2]):
            m = re.match(r'(\d+)/(\d+) \((\S+) (\S+)\)-\((\S+) (\S+)\)', l)
            if not m: continue
            lay = {(68, 20): 'met1', (69, 20): 'met2', (70, 20): 'met3'}.get((int(m.group(1)), int(m.group(2))))
            if not lay: continue
            x0, y0, x1, y1 = (float(m.group(k)) for k in (3, 4, 5, 6))
            yc = round((y0 + y1) / 2, 2)
            if lay == 'met3' and y1 - y0 < 0.41 and yc in gated: continue             # the lines that are cut, and their vias' pads
            others.append((lay, x0, y0, x1, y1, 'sample' if lay == 'met3' and abs(yc - 323.34) < 0.01 else f'core{len(others)}'))
    bad = check(c.sh, 'sar_s', others)
    print(f"sar_s: {len(c.cuts)} lines cut; {sum(1 for s in c.il if s.startswith('sgInst'))} instances placed")
    if bad: sys.exit(f"{bad} problems: nothing written")
    il = [HEAD, 'let((src cv)',
          '  src = dbOpenCellViewByType("sar_adc" "sar" "layout_hv" nil "r")',
          '  unless(src error("no sar_adc/sar/layout_hv"))',
          '  cv = dbCopyCellView(src "sar_adc" "sar_s" "layout" nil nil t)',
          '  unless(cv error("cannot copy the core to sar_adc/sar_s/layout"))',
          '  dbClose(src)',
          '  printf("SARS sar_s: copied from sar/layout_hv: %d shapes, %d instances\\n" length(cv~>shapes) length(cv~>instances))'] + \
         ['  ' + s for s in c.il] + \
         ['  printf("SARS sar_s: %d shapes, %d instances, bbox %L\\n" length(cv~>shapes) length(cv~>instances) cv~>bBox)',
          '  dbSave(cv) dbClose(cv))', 'exit()']
    open(out, 'w').write('\n'.join(il) + '\n')
    print(f"wrote {out}")

if __name__ == '__main__':
    main()
