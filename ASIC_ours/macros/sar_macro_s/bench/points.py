#!/usr/bin/env python3
"""points.py V SET -- test points at code centres (an error beyond +-0.5 LSB changes the code). V = vdda = vref.
Sets: half halfhi (lift 1x)   quart quarthi (lift 01)   off (lift 00, also run on the plain macro as `ref`)
      refhi (plain macro at the top plates' levels and at the inputs of the *hi sets)"""
import sys
V = float(sys.argv[1]); S = sys.argv[2]
lsb = V / 128
def se_p(code): return ((code - 128 + 0.5) * lsb, 0.0)             # vn = 0
def se_n(code): return (0.0, -(code - 128 + 0.5) * lsb)            # vp = 0
def cm(c, code):
    d = (code - 128 + 0.5) * lsb
    return (c + d / 2, c - d / 2)
def se_n_at(c):                                                     # vp = 0, vn about 2c, at a code centre
    code = round(128 - 0.5 - 2 * c / lsb)
    return se_n(code)
h = V / 2; q = V / 4; tq = 0.75 * V
top = [0.5 * lsb / 2, 0.05, 0.1, 0.15]                             # distance of the common mode from the top
if S == 'half':
    P = [se_p(128), se_n(127), se_p(131), se_n(124), se_p(160), se_n(96), se_p(185), se_n(70),
         cm(0.05, 130), cm(q, 128), cm(q, 100), cm(0.1, 139), cm(0.02, 126), cm(q, 156)]; L = 2
elif S == 'halfhi':
    P = [cm(h - d, c) for d in top for c in (128, 127)] + [se_p(191), se_n(64)]; L = 2
elif S == 'quart':
    P = []
    for c in (0.20, 0.25, 0.30, 0.35, 0.40): P += [se_n_at(c), cm(c, 128)]
    P += [cm(0.45, 128), cm(0.45, 80), cm(0.6, 190), se_p(200)]; L = 1
elif S == 'quarthi':
    P = [cm(tq - d, c) for d in top for c in (128, 127)] + [se_p(223), se_p(215)]; L = 1
elif S in ('off', 'ref'):
    P = [cm(h, c) for c in (128, 127, 0, 255, 64, 192, 100, 171, 30, 225)] + [cm(0.75, 128), cm(0.75, 150), cm(1.2, 128), cm(1.2, 90)]; L = 0
elif S == 'refhi':
    P = [cm(V - d, c) for d in top for c in (128, 127)]                         # the comparator's common mode of the *hi sets
    P += [(h + 63.5 * lsb, h), se_p(223), se_p(215), (q + 95.5 * lsb, q), (q + 87.5 * lsb, q), (h, h + 63.5 * lsb)]; L = 0
elif S == 'hspec':     # lift 1x at the limits of its stated range: inputs 0 .. V/2 - 0.1, common mode <= V/2 - 0.2
    def code_at(d): return round(128 - 0.5 + d / lsb)
    cu = code_at(h - 0.1)
    P = [cm(h - 0.2, 128), cm(h - 0.2, 127), se_p(cu), se_n(256 - 1 - cu), cm(h - 0.2, code_at(0.2)), cm(h - 0.2, 255 - code_at(0.2)),
         cm(h - 0.25, 128), cm(h - 0.25, 127), se_p(128), se_n(127), cm(0.0036, 128), cm(0.0036, 127)]; L = 2
elif S == 'qspec':     # lift 01 at the limits: vp from 0, vn 0.3 .. 3V/4 - 0.1, common mode 0.3 .. 3V/4 - 0.2
    def code_at(d): return round(128 - 0.5 + d / lsb)
    def vn_at(vn, c): return (vn + (c - 128 + 0.5) * lsb, vn)
    P = [se_n_at(0.30), cm(0.305, 128), cm(0.305, 127), vn_at(0.3, code_at(tq - 0.1 - 0.3)), vn_at(0.3, code_at(0.0)), vn_at(0.3, code_at(0.3)),
         cm(tq - 0.2, 128), cm(tq - 0.2, 127), cm(tq - 0.2, code_at(-0.2)), cm(tq - 0.2, code_at(0.2)),
         se_n(256 - 1 - code_at(tq - 0.1)), cm(tq - 0.25, 128), vn_at(0.6, code_at(-0.6 + 0.0036)), vn_at(0.45, code_at(-0.3))]; L = 1
elif S == 'rspec':     # the plain macro with its top plates where hspec and qspec put theirs (comparator common mode V - 0.2, V - 0.25)
    P = [cm(V - 0.2, 128), cm(V - 0.2, 127), cm(V - 0.25, 128), cm(V - 0.25, 127), cm(V - 0.2, round(128 - 0.5 + 0.2 / lsb)), cm(V - 0.2, 255 - round(128 - 0.5 + 0.2 / lsb))]; L = 0
elif S in ('s1', 's1spec'):   # sar_macro_s, lift 11 (single-ended): code = 64 + 256 (vp - vn) / V; vp 0 .. 3V/4 - 0.1, vn 0 .. V/2 - 0.25
    u = V / 256
    def pt(vn, c): return (vn + (c - 64 + 0.5) * u, vn)
    ctop = int(64 + (tq - 0.1) / u)
    if S == 's1':
        P = [pt(0, 64), pt(0, 65), pt(0, 66), pt(0, 70), pt(0, 100), pt(0, 127), pt(0, 128), pt(0, 200), pt(0, ctop),
             pt(0.05, 62), pt(0.2, 40), pt(0.4, 10)]
    else:
        # vn up to 0.2 V is the stated range (a sensor's ground); 0.3 V shows the room (ff 125 C is 1 code off from 0.4 V)
        P = [pt(0.2, 64), pt(0.2, 63), pt(0.2, int(64 + (tq - 0.1 - 0.2) / u)), pt(0.3, 64), pt(0.3, 30), pt(0, ctop - 1)]
    L = 3
elif S == 's0':   # sar_macro_s, lift 01 (single-ended, P not lifted): code = 256 (vp - vn) / V; vp up to V - 0.01; where is its floor?
    u = V / 256
    def pt(vn, c): return (vn + (c + 0.5) * u, vn)
    P = [pt(0, c) for c in (0, 1, 2, 3, 7, 14, 28, 50, 64, 100, 128, 200, int((V - 0.01) / u) - 1)] + \
        [pt(0.1, 5), pt(0.1, 200), pt(0.2, 2), pt(0.2, 64), pt(0.2, int((V - 0.01 - 0.2) / u) - 1), pt(0.3, 64)]
    L = 1
else:
    sys.exit('unknown set')
print(' '.join('%.5f,%.5f,%d' % (max(0, a), max(0, b), L) for a, b in P))
