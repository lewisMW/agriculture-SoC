#!/usr/bin/env python3
"""meas.py <psf dir> [label] -- measurements for tb_inverter.scs (psfascii).

Prints one line: switching point VM, peak DC gain, VIL/VIH (gain = -1 points),
noise margins, 50 % delays and 20-80 % edges into 10 fF and FO4, energy per
cycle of the 10 fF DUT, and leakage of the two idle inverters.
"""
import glob, os, re, sys

VCC = 1.8


def psf(path):
    body = open(path).read().split("VALUE", 1)[1]
    data = {}
    for name, val in re.findall(r'"([^"]+)"\s+([-\d.eE+]+)', body):
        data.setdefault(name, []).append(float(val))
    return data


def cross(t, y, lvl, edge, after=0.0):
    for i in range(1, len(t)):
        if t[i] < after:
            continue
        if (edge > 0 and y[i - 1] < lvl <= y[i]) or (edge < 0 and y[i - 1] > lvl >= y[i]):
            return t[i - 1] + (lvl - y[i - 1]) * (t[i] - t[i - 1]) / (y[i] - y[i - 1])
    raise ValueError("no crossing at %g" % lvl)


d = sys.argv[1]
label = sys.argv[2] if len(sys.argv) > 2 else os.path.basename(d.rstrip("/"))

dc = psf(glob.glob(d + "/dc1.dc")[0])
x, y = dc["dc"], dc["odc"]
vm = next(x[i] for i in range(len(x)) if y[i] <= x[i])
g = [(y[i + 1] - y[i]) / (x[i + 1] - x[i]) for i in range(len(x) - 1)]
vil = next(x[i] for i in range(len(g)) if g[i] <= -1)
vih = next(x[i] for i in reversed(range(len(g))) if g[i] <= -1)
nml, nmh = vil - y[-1], y[0] - vih

tr = psf(glob.glob(d + "/tr1.tran*")[0])
t = tr["time"]


def edges(out):
    a, o = tr["a"], tr[out]
    tplh = cross(t, o, VCC / 2, +1, 2e-9) - cross(t, a, VCC / 2, -1, 2e-9)
    tphl = cross(t, o, VCC / 2, -1, 8e-9) - cross(t, a, VCC / 2, +1, 8e-9)
    trise = cross(t, o, 0.8 * VCC, +1, 2e-9) - cross(t, o, 0.2 * VCC, +1, 2e-9)
    tfall = cross(t, o, 0.2 * VCC, -1, 8e-9) - cross(t, o, 0.8 * VCC, -1, 8e-9)
    return tplh, tphl, trise, tfall


L, F = edges("y"), edges("y4")
i = tr["VDDD:p"]
e = sum(-VCC * (i[k] + i[k - 1]) / 2 * (t[k] - t[k - 1]) for k in range(1, len(t)) if t[k] > 2e-9)
leak = -VCC * tr["VDDM:p"][-1]
ps = lambda v: "%.0f" % (v * 1e12)
print("| %s | %.0f | %.1f | %.0f / %.0f | %.0f / %.0f | %s / %s | %s / %s | %s / %s | %s / %s | %.0f | %.2g |" % (
    label, vm * 1e3, min(g), vil * 1e3, vih * 1e3, nml * 1e3, nmh * 1e3,
    ps(L[0]), ps(L[1]), ps(L[2]), ps(L[3]), ps(F[0]), ps(F[1]), ps(F[2]), ps(F[3]), e * 1e15, leak * 1e9))
