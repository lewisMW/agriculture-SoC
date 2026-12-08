#!/usr/bin/env python3
"""sar_g_lay.py -- the layouts of the lift for `sar_macro_g` (the converter for a sensor near ground).

  python3 sar_g_lay.py OUT.il [leaf|core|all]       then, from a directory whose cds.lib includes analog/cadence/cds.lib:
  virtuoso -nograph -replay OUT.il

It writes SKILL that draws, in the library sar_adc:
  sarg_nor2:layout   two-input NOR: the two device pcells of the analog team's `inverter`, twice, in its 4.14 um row
  sarg_dly:layout    one stage of the delay line: thick-oxide inverter and MOS capacitor
  sar_g:layout       a COPY of the team's core `sar:layout_hv` in which ten control lines are cut and taken
                     through the lift gates (the team's cells are placed as they are: `inverter` here, and
                     `cdac_8b`, `comparator`, `RS_latch`, ... inside the copy)
Everything is rectangles, the PDK's device pcells and its standard single-cut vias, at fixed coordinates, so the
script is the drawing. Coordinates below are in the MACRO's frame (the core sits at (6.7, 70.04) in the macro);
`sar_g` is written in the core's frame. The schematics come from sar_macro_g.il, the top cell from sar_macro.il
(MACRO_CORE=sar_g). Before it writes anything the script checks its own met1/met2/met3 shapes against each other
by net (shorts and spacing); the sign-off checks are Pegasus DRC and LVS.

Floorplan (macro frame, um). The strip right of the capacitor arrays (x 213 .. 292) holds nothing of the core
below met3 except the comparator and the latch (y 255 .. 320).
  - every gated control line (ctlp<6:0>, ctln<7>, ctln<6>, ctln<0>) gets a two-cell row under its own met3 line,
    which is cut from x 267 to 287: pin side -> met1 -> gates -> cdac side;
  - three met2 trunks hlq, hla, hlh at x 270.2, 271.2, 272.2 run over the rows; a row sits so that its NOR's
    second input is under its trunk; met2 supply trunks run under the core's own vdda and vssa met4 straps;
  - the lift control (delay line, decode) is between the `sample` line and ctlp<7>, y 330 .. 348.
"""
import sys

DX, DY = 6.7, 70.04                     # the core in the macro
EDGE = 291.795                          # the core's right edge, macro frame
GRID = 0.005

def g(v):
    r = round(v / GRID) * GRID
    assert abs(r - v) < 1e-6, f"off grid: {v}"
    return ('%.3f' % r).rstrip('0').rstrip('.') if '.' in '%.3f' % r else '%.3f' % r

VIA = {  # the standard vias' own metal, half sizes (x, y): for the checks only
    'M1M2_C': [('met1', 0.13, 0.16), ('met2', 0.13, 0.16)],
    'M2M3_C': [('met2', 0.14, 0.185), ('met3', 0.165, 0.165)],
    'M3M4_C': [('met3', 0.16, 0.19)],
    'L1M1_C': [('met1', 0.115, 0.145)],
    'polyConn': [('met1', 0.145, 0.115)],
}

class Draw:
    """collects SKILL for one cellview, and its metal shapes with nets (macro frame) for the checks"""
    def __init__(self, frame=(0.0, 0.0)):
        self.dx, self.dy = frame
        self.il = []
        self.sh = []                    # (layer, x0, y0, x1, y1, net)
    def rect(self, lay, x0, y0, x1, y1, net=None):
        x0, x1 = sorted((x0, x1)); y0, y1 = sorted((y0, y1))
        assert x1 - x0 > 1e-6 and y1 - y0 > 1e-6, (lay, x0, y0, x1, y1)
        self.il.append(f'sgRect(cv "{lay}" {g(x0 - self.dx)} {g(y0 - self.dy)} {g(x1 - self.dx)} {g(y1 - self.dy)})')
        if lay in ('met1', 'met2', 'met3'): self.sh.append((lay, x0, y0, x1, y1, net))
    def via(self, name, x, y, net=None):
        self.il.append(f'sgVia(cv "{name}" {g(x - self.dx)} {g(y - self.dy)})')
        for lay, hx, hy in VIA[name]: self.sh.append((lay, x - hx, y - hy, x + hx, y + hy, net))
    def pin(self, name, direction, lay, x0, y0, x1, y1):
        self.il.append(f'sgPin(cv "{name}" "{direction}" "{lay}" {g(x0 - self.dx)} {g(y0 - self.dy)} {g(x1 - self.dx)} {g(y1 - self.dy)})')
        if lay in ('met1', 'met2', 'met3'): self.sh.append((lay, x0, y0, x1, y1, name))
    def dev(self, cell, name, x, y, params):
        self.il.append(f'sgDev(cv "{cell}" "{name}" {g(x)} {g(y)} list({" ".join(params)}))')
    def mark(self, lay, purpose, x0, y0, x1, y1):
        self.il.append(f'dbCreateRect(cv list("{lay}" "{purpose}") list({g(x0 - self.dx)}:{g(y0 - self.dy)} {g(x1 - self.dx)}:{g(y1 - self.dy)}))')
    def raw(self, s): self.il.append(s)

# ------------------------------------------------------------------ leaf cells (their own frames) --
def P(name, typ, val):
    return f'list("{name}" "{typ}" {val})'
TAPB, TAPT = P('bottomTap', 'boolean', 't'), P('topTap', 'boolean', 't')

def leaf_nor2():
    """y = !(a | b). Two copies of the inverter's device pair, 2.62 um apart, wired as a NOR:
       NM0 (a): source 1.105 vss, drain 1.535 y        NM1 (b): 3.725 y, 4.155 vss
       PM0 (a): 1.105 vdd, 1.535 n1                    PM1 (b): 3.725 n1, 4.155 y
    a: met1 on the left edge, y: met1 on the right edge (as the inverter's in and out), b: met2 over its contact."""
    d = Draw()
    for i, x in enumerate((1.245, 3.865)):
        d.dev('nfet_01v8', f'NM{i}', x, 1.22, [TAPB])
        d.dev('pfet_01v8', f'PM{i}', x, 2.38, [TAPT])
        d.rect('poly', x, 1.79, x + 0.15, 2.23)                         # gate to gate
        xc = x - 0.735                                                  # the gate contact, left of the pair
        d.rect('poly', xc, 1.935, x + 0.15, 2.085)
        d.rect('poly', xc - 0.165, 1.875, xc + 0.165, 2.145)            # encloses the contact (licon.8)
        d.via('polyConn', xc, 2.01, 'ab'[i])
    d.rect('nwell', 0.8, 2.2, 4.46, 3.74)                               # one well for both p-channel devices
    for x, y, n in ((1.105, 1.43, 'vss'), (1.535, 1.43, 'y'), (1.105, 2.655, 'vdd'), (1.535, 2.655, 'n1'),
                    (3.725, 1.43, 'y'), (4.155, 1.43, 'vss'), (3.725, 2.655, 'n1'), (4.155, 2.655, 'y')):
        d.via('L1M1_C', x, y, n)
    # the pcells' own tap metal (for the checks): n-channel taps below, p-channel taps above
    for x in (1.245, 3.865):
        d.sh.append(('met1', x - 0.255, 0.59, x + 0.405, 0.86, 'vss'))
        d.sh.append(('met1', x - 0.255, 3.28, x + 0.405, 3.55, 'vdd'))
    d.rect('met1', 0.0, 0.0, 5.24, 0.14, 'vss')
    d.rect('met1', 0.0, 4.0, 5.24, 4.14, 'vdd')
    d.rect('met1', 1.035, 0.14, 1.175, 1.43, 'vss')                     # NM0 source and its tap
    d.rect('met1', 1.035, 2.655, 1.175, 4.0, 'vdd')                     # PM0 source and its tap
    d.rect('met1', 4.085, 0.14, 4.225, 1.43, 'vss')                     # NM1 source and its tap
    d.rect('met1', 3.87, 3.415, 4.01, 4.0, 'vdd')                       # PM1's well tap
    d.rect('met1', 1.535, 1.36, 3.725, 1.5, 'y')                        # the two n-channel drains
    d.rect('met1', 3.655, 1.43, 3.795, 2.08, 'y')
    d.rect('met1', 3.655, 1.94, 5.24, 2.08, 'y')
    d.rect('met1', 4.085, 1.94, 4.225, 2.655, 'y')                      # up to PM1's drain
    d.rect('met1', 1.535, 2.585, 3.725, 2.725, 'n1')                    # PM0 drain to PM1 source
    d.rect('met1', 0.0, 1.93, 0.51, 2.08, 'a')
    d.rect('met1', 2.985, 1.85, 3.275, 2.17, 'b')                       # one rectangle under the via
    d.via('M1M2_C', 3.13, 2.01, 'b')
    d.pin('a', 'input', 'met1', 0.0, 1.93, 0.18, 2.08)
    d.pin('y', 'output', 'met1', 5.06, 1.94, 5.24, 2.08)
    d.pin('b', 'input', 'met2', 3.0, 1.85, 3.26, 2.17)
    d.pin('vdd', 'inputOutput', 'met1', 0.0, 4.0, 5.24, 4.14)
    d.pin('vss', 'inputOutput', 'met1', 0.0, 0.0, 5.24, 0.14)
    d.raw('sgBoundary(cv 0 0 5.24 4.14)')
    return d

DLY_W, DLY_H = 8.4, 7.6
def leaf_dly():
    """one delay stage: an inverter of the sampling switch's thick-oxide devices (1/0.5), loaded by a thick-oxide
    MOS capacitor (5 x 4). a: met1 on the left edge, y: met1 on the right edge at the same height (stages abut)."""
    d = Draw()
    hv = [P('l', 'string', '"500n"'), P('fw', 'string', '"1u"')]
    d.dev('nfet_g5v0d10v5', 'NM0', 1.6, 1.5, hv + [TAPB])
    d.dev('pfet_g5v0d10v5', 'PM0', 1.6, 3.6, hv + [TAPT])
    d.dev('nfet_g5v0d10v5', 'NC0', 3.7, 1.5, [P('l', 'string', '"4u"'), P('fw', 'string', '"5u"'),
                                               P('connectGates', 'string', '"Top"'), TAPB])
    d.rect('hvi', 0.0, 0.0, DLY_W, DLY_H)
    d.rect('poly', 1.6, 2.65, 2.1, 3.45)                                # gate to gate
    d.rect('poly', 0.865, 2.975, 1.6, 3.125)
    d.rect('poly', 0.7, 2.915, 1.03, 3.185)
    d.via('polyConn', 0.865, 3.05, 'a')
    for x, y, n in ((1.46, 2.0, 'vss'), (2.24, 2.0, 'y'), (1.46, 4.1, 'vdd'), (2.24, 4.1, 'y'),
                    (3.56, 1.75, 'vss'), (7.84, 1.75, 'vss')):
        d.via('L1M1_C', x, y, n)
    d.sh.append(('met1', 1.345, 0.79, 2.355, 1.06, 'vss'))              # the pcells' own metal, for the checks
    d.sh.append(('met1', 1.345, 4.95, 2.355, 5.22, 'vdd'))
    d.sh.append(('met1', 3.445, 0.79, 7.955, 1.06, 'vss'))
    d.sh.append(('met1', 3.7, 6.69, 7.7, 6.96, 'y'))
    d.rect('met1', 0.0, 0.0, DLY_W, 0.3, 'vss')
    d.rect('met1', 0.0, 7.3, DLY_W, DLY_H, 'vdd')
    d.rect('met1', 1.39, 0.3, 1.53, 2.0, 'vss')                         # NM0 source and its tap
    d.rect('met1', 1.39, 4.1, 1.53, 7.3, 'vdd')                         # PM0 source and its tap
    d.rect('met1', 2.17, 2.0, 2.31, 4.1, 'y')                           # the two drains
    d.rect('met1', 2.17, 2.98, DLY_W, 3.12, 'y')                        # across the capacitor to the next stage
    d.rect('met1', 5.63, 2.98, 5.77, 6.96, 'y')                         # up to the capacitor's gate bar
    d.rect('met1', 3.49, 0.3, 3.63, 1.75, 'vss')                        # the capacitor's source, drain and tap
    d.rect('met1', 7.77, 0.3, 7.91, 1.75, 'vss')
    d.rect('met1', 0.0, 2.98, 0.865, 3.12, 'a')
    d.pin('a', 'input', 'met1', 0.0, 2.98, 0.18, 3.12)
    d.pin('y', 'output', 'met1', DLY_W - 0.18, 2.98, DLY_W, 3.12)
    d.pin('vdd', 'inputOutput', 'met1', 0.0, 7.3, DLY_W, DLY_H)
    d.pin('vss', 'inputOutput', 'met1', 0.0, 0.0, DLY_W, 0.3)
    d.raw(f'sgBoundary(cv 0 0 {DLY_W} {DLY_H})')
    return d

# the analog team's inverter: its metal by net, read from its layout (for the checks)
INV_SH = [('met1', 0.0, 0.0, 2.62, 0.14, 'vss'), ('met1', 0.0, 4.0, 2.62, 4.14, 'vdd'),
          ('met1', 0.0, 1.93, 0.51, 2.08, 'in'), ('met1', 0.365, 1.895, 0.655, 2.125, 'in'),
          ('met1', 0.99, 0.59, 1.65, 0.86, 'vss'), ('met1', 0.99, 3.28, 1.65, 3.55, 'vdd'),
          ('met1', 1.035, 0.14, 1.175, 1.43, 'vss'), ('met1', 1.035, 2.655, 1.175, 4.0, 'vdd'),
          ('met1', 0.99, 1.285, 1.22, 1.575, 'vss'), ('met1', 0.99, 2.51, 1.22, 2.8, 'vdd'),
          ('met1', 1.42, 1.285, 1.65, 1.575, 'out'), ('met1', 1.42, 2.51, 1.65, 2.8, 'out'),
          ('met1', 1.465, 1.43, 1.605, 2.655, 'out'), ('met1', 1.535, 1.94, 2.62, 2.08, 'out')]
LEAF = {}

# ------------------------------------------------------------------------------- the core's copy --
T = {'hlq': 270.2, 'hla': 271.2, 'hlh': 272.2}       # the trunks' centre lines
XIN = 287.4                                          # where a pin-side line piece comes down to met1
XVDD, XVSS = 277.27, 283.27                          # supply trunks, under the core's vdda and vssa straps
ROWS = [  # name, kind, line centre y, trunk, pin, core-side net, middle net, NOR instance, inverter instance
    ('p6', 'OR', 372.98, 'hla', 'ctlp<6>', 'pc<6>', 'pb6', 'XGP6', 'XIP6'),
    ('p5', 'OR', 381.82, 'hlh', 'ctlp<5>', 'pc<5>', 'pb5', 'XGP5', 'XIP5'),
    ('p3', 'OR', 389.98, 'hlh', 'ctlp<3>', 'pc<3>', 'pb3', 'XGP3', 'XIP3'),
    ('p0', 'OR', 398.14, 'hlh', 'ctlp<0>', 'pc<0>', 'pb0', 'XGP0', 'XIP0'),
    ('p1', 'OR', 399.50, 'hlh', 'ctlp<1>', 'pc<1>', 'pb1', 'XGP1', 'XIP1'),      # drawn upside down on top of p0's row
    ('p2', 'OR', 406.98, 'hlh', 'ctlp<2>', 'pc<2>', 'pb2', 'XGP2', 'XIP2'),
    ('p4', 'OR', 423.30, 'hlh', 'ctlp<4>', 'pc<4>', 'pb4', 'XGP4', 'XIP4'),
    ('n7', 'OR', 205.02, 'hla', 'ctln<7>', 'nc7', 'nb7', 'XGN7', 'XIN7'),
    ('n6', 'ANDN', 196.18, 'hlq', 'ctln<6>', 'nc6', 'nb6', 'XGN6', 'XIN6'),
    ('n0', 'ANDN', 171.70, 'hlh', 'ctln<0>', 'nc0', 'nb0', 'XGN0', 'XIN0'),
]

class Core(Draw):
    def __init__(self):
        super().__init__((DX, DY))
        self.cuts = []
    def inst(self, cell, name, x, y, orient, nets):
        """place a leaf; nets maps the leaf's net names to the core's (others become local to the instance)"""
        self.il.append(f'sgInst(cv "{cell}" "{name}" {g(x - self.dx)} {g(y - self.dy)} "{orient}")')
        sx = -1 if orient in ('MY', 'R180') else 1
        sy = -1 if orient in ('MX', 'R180') else 1
        for lay, x0, y0, x1, y1, n in LEAF[cell]:
            a, b = sorted((x + sx * x0, x + sx * x1)); c, e = sorted((y + sy * y0, y + sy * y1))
            self.sh.append((lay, a, c, b, e, nets.get(n, f'{name}.{n}')))
    def stack13(self, x, y, net):
        self.via('M1M2_C', x, y, net); self.via('M2M3_C', x, y, net)
    def cut(self, term, yc, xa, xb):
        self.cuts.append((term, yc, xa, xb))
        self.il.append(f'sgCut(cv "{term}" {g(yc - 0.2 - self.dy)} {g(yc + 0.2 - self.dy)} {g(xa - self.dx)} {g(xb - self.dx)} {g(EDGE - 0.6 - self.dx)})')

def core():
    c = Core()
    PW = {'vdd': 'vdda', 'vss': 'vssa'}
    def rails(xl, yvss, yvdd, xr_cells):
        """the row's rails, carried on to the supply trunks, with a via at each"""
        c.rect('met1', xl, yvss, XVSS + 0.23, yvss + 0.14, 'vssa'); c.via('M1M2_C', XVSS, yvss + 0.07, 'vssa')
        c.rect('met1', xl, yvdd, max(XVDD + 0.23, xr_cells), yvdd + 0.14, 'vdda'); c.via('M1M2_C', XVDD, yvdd + 0.07, 'vdda')
    for name, kind, yl, tr, pin, cnet, mid, gi, ii in ROWS:
        xr = T[tr] + (3.13 if kind == 'OR' else 5.75)
        xl = xr - 7.86
        flip = name == 'p1'
        if not flip:
            y0 = yl - 2.005; yo = y0; orient = 'MY'; ypin = yl
        else:
            y0 = 398.14 - 2.005 + 4.0; yo = y0 + 4.14; orient = 'R180'; ypin = yo - 2.005     # shares p0's vdd rail
        if kind == 'OR':     # pin -> NOR.a ; NOR.y -> inverter -> core
            c.inst('sarg_nor2', gi, xr, yo, orient, dict(PW, a=pin, b=tr, y=mid))
            c.inst('inverter', ii, xr - 5.24, yo, orient, dict(PW, **{'in': mid, 'out': cnet}))
        else:                # pin -> inverter -> NOR.a ; NOR.y -> core
            c.inst('inverter', ii, xr, yo, orient, dict(PW, **{'in': pin, 'out': mid}))
            c.inst('sarg_nor2', gi, xr - 2.62, yo, orient, dict(PW, a=mid, b=tr, y=cnet))
        if not flip:
            c.stack13(XIN, yl, pin)
            c.rect('met1', xr, yl - 0.07, XIN, yl + 0.07, pin)
            xs = xl - 0.5
            c.stack13(xs, yl, cnet)
            c.rect('met1', xs, yl - 0.065, xl, yl + 0.075, cnet)
            rails(xl, y0, y0 + 4.0, xr)
        else:
            c.stack13(XIN, yl, pin)                                               # on its own line, then up to the row
            c.rect('met1', XIN - 0.07, yl, XIN + 0.07, ypin + 0.07, pin)
            c.rect('met1', xr, ypin - 0.07, XIN + 0.07, ypin + 0.07, pin)
            xs = xl - 0.87
            c.stack13(xs, yl, cnet)
            c.rect('met1', xs - 0.07, yl, xs + 0.07, ypin + 0.07, cnet)
            c.rect('met1', xs - 0.07, ypin - 0.075, xl, ypin + 0.065, cnet)
            c.rect('met1', xl, yo - 0.14, XVSS + 0.23, yo, 'vssa'); c.via('M1M2_C', XVSS, yo - 0.07, 'vssa')
            # one well with p0's row below: the two rows' p-channel devices face each other across the vdd rail
            for a, b in ((xr - 4.46, xr - 0.8), (xr - 7.08, xr - 6.04)):
                c.rect('nwell', a, y0 - 0.4, b, y0 + 0.55)
        c.cut(pin, yl, xs + 0.25, XIN - 0.25)
        c.rect('met3', 212.69, yl - 0.2, xs + 0.25, yl + 0.2, cnet)               # for the checks; sgCut draws it
        c.il.pop()
        c.rect('met3', XIN - 0.25, yl - 0.2, EDGE, yl + 0.2, pin)
        c.il.pop()
    # the trunks (0.4 wide), from their lowest to their highest consumer; hlq ends at its track
    c.rect('met2', T['hlq'] - 0.2, 196.185 - 0.3, T['hlq'] + 0.2, 336.9, 'hlq')
    c.rect('met2', T['hla'] - 0.2, 205.025 - 0.3, T['hla'] + 0.2, 372.985 + 0.3, 'hla')
    c.rect('met2', T['hlh'] - 0.2, 171.705 - 0.3, T['hlh'] + 0.2, 423.305 + 0.3, 'hlh')
    # supply trunks (0.6 wide) under the straps, one pair per side of the comparator, each tied up to its strap
    for ya, yb, ys in ((329.8, 425.7, 350.0), (169.5, 215.7, 215.0)):
        for x, n in ((XVDD, 'vdda'), (XVSS, 'vssa')):
            c.rect('met2', x - 0.3, ya, x + 0.3, yb, n)
            c.rect('met3', x - 0.4, ys - 0.5, x + 0.4, ys + 0.5, n)
            for dy in (-0.3, 0.3):
                c.via('M2M3_C', x, ys + dy, n); c.via('M3M4_C', x, ys + dy, n)

    # ---- the lift control. Delay line: six stages, left to right, y 340 .. 347.6
    YD, XD0 = 340.0, 214.9
    nets = ['sample', 'd0', 'd1', 'd2', 'd3', 'd4', 'd5']
    for i in range(6):
        c.inst('sarg_dly', f'XD{i}', XD0 + i * DLY_W, YD, 'R0', dict(PW, a=nets[i], y=nets[i + 1]))
    xde = XD0 + 6 * DLY_W                                                         # 265.3
    c.rect('met1', xde, YD, XVSS + 0.23, YD + 0.3, 'vssa'); c.via('M1M2_C', XVSS, YD + 0.15, 'vssa')
    c.rect('met1', xde, YD + 7.3, XVDD + 0.23, YD + 7.6, 'vdda'); c.via('M1M2_C', XVDD, YD + 7.45, 'vdda')
    # no front-end or met1 fill in the thick-oxide row (the fill deck may put diffusion fill inside hvi): the layers
    # the macro's top cell blocks with, on the row and 1 um round it
    for lay, pur in (('diff', 'fill_block'), ('poly', 'fill_block'), ('li1', 'fill_block'), ('met1', 'fill_block'),
                     ('cfom', 'waffleDrop'), ('cmm1', 'waffleDrop')):
        c.mark(lay, pur, XD0 - 1.0, YD - 1.0, xde + 1.0, YD + DLY_H + 1.0)
    # sample -> first stage: down from the `sample` line (met3, y 323.34) left of the row
    YS = 323.34
    c.via('M2M3_C', XD0 - 0.35, YS, 'sample')
    c.rect('met2', XD0 - 0.48, YS, XD0 - 0.22, YD + 3.05 + 0.16, 'sample')
    c.via('M1M2_C', XD0 - 0.35, YD + 3.05, 'sample')
    c.rect('met1', XD0 - 0.48, YD + 2.98, XD0, YD + 3.12, 'sample')
    # the gates' row, y 330 .. 334.14
    YC = 330.0; YP = YC + 2.005
    row = [('inverter', 'XL0B', 221.00, 'R0', {'in': 'lift<0>', 'out': 'l0b'}),
           ('sarg_nor2', 'XQ', 223.62, 'R0', {'a': 'l0b', 'b': 'lift<1>', 'y': 'q'}),
           ('inverter', 'XQB', 228.86, 'R0', {'in': 'q', 'out': 'qb'}),
           ('sarg_nor2', 'XHQ', 231.48, 'R0', {'a': 'qb', 'b': 'holdb', 'y': 'hlq'}),
           ('inverter', 'XL1B', 238.12, 'R0', {'in': 'lift<1>', 'out': 'l1b'}),
           ('sarg_nor2', 'XHH', 240.74, 'R0', {'a': 'l1b', 'b': 'holdb', 'y': 'hlh'}),
           ('sarg_nor2', 'XLN', 247.38, 'R0', {'a': 'lift<0>', 'b': 'lift<1>', 'y': 'lnone'}),
           ('sarg_nor2', 'XHA', 252.62, 'R0', {'a': 'lnone', 'b': 'holdb', 'y': 'hla'}),
           ('sarg_nor2', 'XHB', 265.20, 'MY', {'a': 'd5', 'b': 'sample', 'y': 'holdb'})]
    for cell, nm, x, o, nn in row:
        c.inst(cell, nm, x, YC, o, dict(PW, **nn))
    c.rect('met1', 221.0, YC, XVSS + 0.23, YC + 0.14, 'vssa'); c.via('M1M2_C', XVSS, YC + 0.07, 'vssa')
    c.rect('met1', 221.0, YC + 4.0, XVDD + 0.23, YC + 4.14, 'vdda'); c.via('M1M2_C', XVDD, YC + 4.07, 'vdda')
    # channel above the row: one met1 track per net, met2 risers from the pins
    TRK = {'holdb': 334.90, 'lift<1>': 335.50, 'lift<0>': 336.10, 'hlq': 336.70, 'hlh': 337.30, 'hla': 337.90}
    taps = {  # net: [(x, kind)]   'pad' = a NOR's b contact (its via is in the cell); an edge pin: 'L' an input on
              # a left edge, 'R' an output on a right edge, 'Lo' an output on a left edge (the mirrored XHB)
        'holdb': [(231.48 + 3.13, 'pad'), (240.74 + 3.13, 'pad'), (252.62 + 3.13, 'pad'), (265.20 - 5.24, 'Lo')],
        'lift<1>': [(223.62 + 3.13, 'pad'), (238.12, 'L'), (247.38 + 3.13, 'pad')],
        'lift<0>': [(221.00, 'L'), (247.38, 'L')],
        'hlq': [(231.48 + 5.24, 'R')], 'hlh': [(240.74 + 5.24, 'R')], 'hla': [(252.62 + 5.24, 'R')],
    }
    ends = {'lift<1>': 263.4, 'lift<0>': 264.4, 'hlq': T['hlq'], 'hlh': T['hlh'], 'hla': T['hla']}
    for net, lst in taps.items():
        yt = TRK[net]; xs_ = []
        for x, k in lst:
            # an output's met1 is 5 nm higher than an input's (the inverter's own pins): the stub takes the pin's own span
            if k == 'L':
                xv = x - 0.35
                c.via('M1M2_C', xv, YP, net); c.rect('met1', xv - 0.13, YP - 0.07, x, YP + 0.07, net)
            elif k == 'Lo':
                xv = x - 0.35
                c.via('M1M2_C', xv, YC + 2.01, net); c.rect('met1', xv - 0.13, YC + 1.94, x, YC + 2.08, net)
            elif k == 'R':
                xv = x + 0.35
                c.via('M1M2_C', xv, YC + 2.01, net); c.rect('met1', x, YC + 1.94, xv + 0.13, YC + 2.08, net)
            else:
                xv = x
            c.rect('met2', xv - 0.13, YP - 0.16, xv + 0.13, yt + 0.16, net)
            c.via('M1M2_C', xv, yt, net)
            xs_.append(xv)
        if net in ends:
            xs_.append(ends[net]); c.via('M1M2_C', ends[net], yt, net)
        c.rect('met1', min(xs_) - 0.13, yt - 0.07, max(xs_) + 0.13, yt + 0.07, net)
    # sample -> XHB.b (its contact is at x 265.20 - 3.13): straight up from the `sample` line
    xb = 265.20 - 3.13
    c.via('M2M3_C', xb, YS, 'sample')
    c.rect('met2', xb - 0.13, YS, xb + 0.13, YP + 0.16, 'sample')
    # d5: last stage -> XHB.a (the right edge of the mirrored NOR), down a met2 riser
    xv = 265.20 + 0.35
    c.rect('met1', xde, YD + 2.98, xv + 0.13, YD + 3.12, 'd5'); c.via('M1M2_C', xv, YD + 3.05, 'd5')
    c.rect('met2', xv - 0.13, YP - 0.16, xv + 0.13, YD + 3.05 + 0.16, 'd5')
    c.via('M1M2_C', xv, YP, 'd5'); c.rect('met1', 265.20, YP - 0.07, xv + 0.13, YP + 0.07, 'd5')
    # the two new pins: met3 from the core's right edge to a riser down to the pin's track
    for net, yl in (('lift<0>', 340.34), ('lift<1>', 347.14)):
        x = ends[net]
        c.pin(net, 'input', 'met3', EDGE - 0.6, yl - 0.2, EDGE, yl + 0.2)
        c.rect('met3', x - 0.25, yl - 0.2, EDGE, yl + 0.2, net)
        c.via('M2M3_C', x, yl, net)
        c.rect('met2', x - 0.13, TRK[net] - 0.16, x + 0.13, yl + 0.185, net)
    return c

# -------------------------------------------------------------------------------------- checks --
SPACE = {'met1': 0.14, 'met2': 0.14, 'met3': 0.30}
def check(sh, what, others=()):
    """no two shapes of different nets closer than the layer's spacing; `others`: (layer, box, net) already there"""
    bad = 0
    allsh = list(sh) + list(others)
    for lay in SPACE:
        L = sorted((s for s in allsh if s[0] == lay), key=lambda s: s[1])
        s_ = SPACE[lay]
        for i, a in enumerate(L):
            for b in L[i + 1:]:
                if b[1] >= a[3] + s_: break
                if a[5] == b[5] and a[5] is not None: continue
                if a in others and b in others: continue
                gx = max(b[1] - a[3], a[1] - b[3]); gy = max(b[2] - a[4], a[2] - b[4])
                if gx < s_ - 1e-6 and gy < s_ - 1e-6 and (max(gx, 0) ** 2 + max(gy, 0) ** 2) ** 0.5 < s_ - 1e-6:
                    bad += 1
                    if bad <= 40: print(f"CHECK {what} {lay}: {a[5]} ({a[1]:.3f} {a[2]:.3f})-({a[3]:.3f} {a[4]:.3f}) and {b[5]} ({b[1]:.3f} {b[2]:.3f})-({b[3]:.3f} {b[4]:.3f}): gap {max(gx, gy):.3f}")
    print(f"CHECK {what}: {len(sh)} shapes, {bad} problems")
    return bad

HEAD = r'''; GENERATED by analog/cadence/pv/macro/sar_g_lay.py -- do not edit; edit the script
procedure(sgRect(cv lay x0 y0 x1 y1) dbCreateRect(cv list(lay "drawing") list(x0:y0 x1:y1)))
procedure(sgVia(cv name x y)
  let((vd) vd = techFindViaDefByName(techGetTechFile(cv) name)
    unless(vd error("no via %s" name))
    dbCreateVia(cv vd x:y "R0" nil)))
procedure(sgPin(cv tn dir lay x0 y0 x1 y1)
  let((net fig bb) bb = list(x0:y0 x1:y1)
    net = dbMakeNet(cv tn)
    unless(net~>term dbCreateTerm(net tn dir))
    fig = dbCreateRect(cv list(lay "pin") bb)
    dbCreatePin(net fig tn)
    dbCreateLabel(cv list(lay "pin") centerBox(bb) tn "centerCenter" "R0" "roman" 0.1)
    dbCreateRect(cv list(lay "drawing") bb)))
procedure(sgDev(cv cell nm x y params)
  unless(dbCreateParamInstByMasterName(cv "sky130_fd_pr_main" cell "layout" nm x:y "R0" 1 params)
    error("cannot place %s" nm)))
procedure(sgInst(cv cell nm x y orient)
  let((m) m = dbOpenCellViewByType("sar_adc" cell "layout" nil "r")
    unless(m error("no layout of sar_adc/%s" cell))
    dbCreateInst(cv m nm x:y orient)))
procedure(sgBoundary(cv x0 y0 x1 y1) dbCreatePRBoundary(cv list(x0:y0 x1:y0 x1:y1 x0:y1)))
; cut the met3 line of terminal tn (y0 .. y1) between xa and xb: the part left of xa stays as the cdac's side,
; the part right of xb stays with the pin; the pin's figure and label go onto that part (from xpin)
procedure(sgCut(cv tn y0 y1 xa xb xpin)
  let((n)
    n = 0
    foreach(s setof(x cv~>shapes x~>layerName == "met3" && x~>objType == "rect" &&
                    abs(cadar(x~>bBox) - y0) < 0.001 && abs(cadadr(x~>bBox) - y1) < 0.001)
      let((b) b = s~>bBox
        cond(
          (s~>purpose == "pin"
            unless(s~>net~>name == tn error("the pin at y %g is %s, not %s" y0 s~>net~>name tn))
            s~>bBox = list(max(caar(b) xpin):y0 caadr(b):y1) n++)
          (s~>purpose == "drawing"
            when(caar(b) < xa - 0.001 dbCreateRect(cv list("met3" "drawing") list(caar(b):y0 xa:y1)))
            when(caadr(b) > xb + 0.001 dbCreateRect(cv list("met3" "drawing") list(max(caar(b) xb):y0 caadr(b):y1)))
            dbDeleteObject(s) n++))))
    foreach(s setof(x cv~>shapes x~>objType == "label" && x~>layerName == "met3" && x~>theLabel == tn)
      s~>xy = list(xpin - 2.0 (y0 + y1) / 2.0) n++)      ; on the pin's part of the line, inside the outline
    printf("SARG cut %s: %d objects\n" tn n)
    unless(n >= 3 error("the line of %s was not found as expected" tn))))
'''

def emit_leaf(name, d):
    return [f'let((cv) cv = dbOpenCellViewByType("sar_adc" "{name}" "layout" "maskLayout" "w")',
            f'  unless(cv error("cannot open sar_adc/{name}/layout"))'] + ['  ' + s for s in d.il] + \
           [f'  printf("SARG {name}: %d shapes, %d instances, bbox %L\\n" length(cv~>shapes) length(cv~>instances) cv~>bBox)',
            '  dbSave(cv) dbClose(cv))']

def main():
    out = sys.argv[1]; what = sys.argv[2] if len(sys.argv) > 2 else 'all'
    nor2, dly = leaf_nor2(), leaf_dly()
    LEAF['sarg_nor2'] = nor2.sh; LEAF['sarg_dly'] = dly.sh; LEAF['inverter'] = INV_SH
    bad = check(nor2.sh, 'sarg_nor2') + check(dly.sh, 'sarg_dly')
    il = [HEAD]
    if what in ('leaf', 'all'):
        il += emit_leaf('sarg_nor2', nor2) + emit_leaf('sarg_dly', dly)
    if what in ('core', 'all'):
        c = core()
        others = []
        if len(sys.argv) > 3:           # the core's own metal in the strip, from `gv.py rects` of the hv macro's GDS
            import re
            gated = {round(r[2], 2) for r in ROWS}
            for l in open(sys.argv[3]):
                m = re.match(r'(\d+)/(\d+) \((\S+) (\S+)\)-\((\S+) (\S+)\)', l)
                if not m: continue
                lay = {(68, 20): 'met1', (69, 20): 'met2', (70, 20): 'met3'}.get((int(m.group(1)), int(m.group(2))))
                if not lay: continue
                x0, y0, x1, y1 = (float(m.group(k)) for k in (3, 4, 5, 6))
                yc = round((y0 + y1) / 2, 2)
                if lay == 'met3' and y1 - y0 < 0.41 and yc in gated: continue                # the lines that are cut, and their vias' pads
                net = 'sample' if lay == 'met3' and abs(yc - 323.34) < 0.01 else f'core{len(others)}'
                others.append((lay, x0, y0, x1, y1, net))
        bad += check(c.sh, 'sar_g', others)
        il += ['let((src cv)',
               '  src = dbOpenCellViewByType("sar_adc" "sar" "layout_hv" nil "r")',
               '  unless(src error("no sar_adc/sar/layout_hv"))',
               '  cv = dbCopyCellView(src "sar_adc" "sar_g" "layout" nil nil t)',
               '  unless(cv error("cannot copy the core to sar_adc/sar_g/layout"))',
               '  dbClose(src)',
               '  printf("SARG sar_g: copied from sar/layout_hv: %d shapes, %d instances\\n" length(cv~>shapes) length(cv~>instances))'] + \
              ['  ' + s for s in c.il] + \
              ['  printf("SARG sar_g: %d shapes, %d instances, bbox %L\\n" length(cv~>shapes) length(cv~>instances) cv~>bBox)',
               '  dbSave(cv) dbClose(cv))']
        print(f"sar_g: {len(c.cuts)} lines cut; {sum(1 for s in c.il if s.startswith('sgInst'))} instances placed")
    il.append('exit()')
    if bad:
        sys.exit(f"{bad} problems: nothing written")
    open(out, 'w').write('\n'.join(il) + '\n')
    print(f"wrote {out}")

if __name__ == '__main__':
    main()
