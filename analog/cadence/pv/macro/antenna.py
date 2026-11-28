# antenna.py -- per-pin antenna data of a sar_afe macro variant, traced from
# its GDS, for the LEF (export_macro.py --ant).
#
#   klayout -b -r antenna.py -rd gds=CELL.gds -rd cell=CELL -rd pins=CELL.pins -rd out=CELL.ant
#
# pins is the dump of afe_pins.il (pin name, direction, layer, rectangle).
# For every input and output pin it writes
#   GATE  <pin> <gate area> <source/drain and tap area>      um2, on the pin's net
#   METAL <pin> <layer> <area> <side area>                   um2, layer li1..met5
#   CUT   <pin> <cut layer> <area>                           um2, mcon, via..via4
# METAL and CUT are the "partial" areas of the LEF: what hangs on the pin's
# gates at the moment that layer is etched, when nothing above it exists yet.
# For layer L that is the metal of L on every net, built from the layers up
# to L only, that holds a gate of the pin's net, or the pin shape itself once
# L has reached the pin's layer. The side area is the outline's perimeter
# times the layer's thickness. The sky130 antenna rules are side-area ratios
# on the metals (400 x the gate area on met1..met5 and 75 on li1 without
# diffusion on the net) and area ratios on the cuts; the place-and-route
# tool adds its own wire to these figures.
#
# A flat trace with KLayout's net extractor. Layer numbers are the GDS
# numbers of the SkyWater stream map; thicknesses are those of the
# sky130_fd_sc_hd technology LEF.
import pya

GDS = {"diff": (65, 20), "tap": (65, 44), "poly": (66, 20), "licon": (66, 44),
       "li1": (67, 20), "mcon": (67, 44), "met1": (68, 20), "via": (68, 44),
       "met2": (69, 20), "via2": (69, 44), "met3": (70, 20), "via3": (70, 44),
       "met4": (71, 20), "via4": (71, 44), "met5": (72, 20), "capm": (89, 44)}
METALS = ["li1", "met1", "met2", "met3", "met4", "met5"]
CUT_BELOW = {"li1": "licon", "met1": "mcon", "met2": "via", "met3": "via2", "met4": "via3", "met5": "via4"}
THICKNESS = {"li1": 0.1, "met1": 0.35, "met2": 0.35, "met3": 0.8, "met4": 0.8, "met5": 1.2}

ly = pya.Layout()
ly.read(gds)
top = ly.cell(cell)
if top is None:
    raise RuntimeError("no cell %s in %s" % (cell, gds))
top.flatten(True)
dbu = ly.dbu


def read_pins(path):
    out = {}
    for line in open(path):
        w = line.split()
        if w and w[0] == "PIN" and w[2] in ("input", "output"):
            out.setdefault(w[1], []).append((w[3], [float(v) for v in w[4:8]]))
    return out


def extract(upto):
    """nets built from the layers up to metal `upto`; returns the extractor and its layers"""
    l2n = pya.LayoutToNetlist(pya.RecursiveShapeIterator(ly, top, []))
    H = {}

    def orig(n):
        li = ly.find_layer(*GDS[n])
        H[n] = l2n.make_layer(li, n) if li is not None else pya.Region()
        return H[n]

    def derived(n, region):
        l2n.register(region, n)
        H[n] = region
        return region

    poly, diff, tap, licon = orig("poly"), orig("diff"), orig("tap"), orig("licon")
    sd = derived("sd", (diff - poly) + tap)          # source/drain and taps: the gates split the diffusion
    derived("gate", poly & diff)
    lic_poly = derived("lic_poly", licon & poly)
    lic_sd = derived("lic_sd", licon & sd)
    l2n.connect(poly)
    l2n.connect(sd)
    prev = None
    for m in METALS:
        met = orig(m)
        l2n.connect(met)
        if m == "li1":
            for c, below in ((lic_poly, poly), (lic_sd, sd)):
                l2n.connect(c)
                l2n.connect(c, below)
                l2n.connect(c, met)
        elif m == "met4":
            # a via3 on a MIM capacitor lands on its top plate (capm), not on met3
            via3, capm = orig("via3"), orig("capm")
            v_m3 = derived("via3_met3", via3 - capm)
            v_cap = derived("via3_capm", via3 & capm)
            l2n.connect(capm)
            for c, below in ((v_m3, H[prev]), (v_cap, capm)):
                l2n.connect(c)
                l2n.connect(c, below)
                l2n.connect(c, met)
        else:
            cut = orig(CUT_BELOW[m])
            l2n.connect(cut)
            l2n.connect(cut, H[prev])
            l2n.connect(cut, met)
        prev = m
        if m == upto:
            break
    l2n.extract_netlist()
    return l2n, H


def inside_point(poly):
    """a point inside a polygon (its box centre, or the centre of one of its trapezoids)"""
    c = poly.bbox().center()
    if poly.inside(c):
        return c
    return next(pya.Region(poly).decompose_trapezoids_to_region().each()).bbox().center()


def um2(region):
    return region.area() * dbu * dbu


pins = read_pins(pins)
full, HF = extract("met5")
stage = {m: extract(m) for m in METALS[:-1]}
stage["met5"] = (full, HF)
lines, summary = [], []
for name in sorted(pins):
    layer, r = pins[name][0]
    centre = pya.Point(int(round((r[0] + r[2]) / 2 / dbu)), int(round((r[1] + r[3]) / 2 / dbu)))
    net = full.probe_net(HF[layer], centre)
    if net is None:
        raise RuntimeError("%s: no %s net at the pin (%.3f, %.3f)" % (name, layer, centre.x * dbu, centre.y * dbu))
    gates = full.shapes_of_net(net, HF["poly"], True) & HF["gate"]
    lines.append("GATE %s %.4f %.4f" % (name, um2(gates), um2(full.shapes_of_net(net, HF["sd"], True))))
    worst = (0.0, "-")
    for m in METALS:
        l2n, H = stage[m]
        nets = {}
        for g in gates.each():
            n = l2n.probe_net(H["poly"], inside_point(g))
            if n is not None:
                nets[n.cluster_id] = n
        if METALS.index(m) >= METALS.index(layer):
            n = l2n.probe_net(H[layer], centre)
            if n is not None:
                nets[n.cluster_id] = n
        metal, cuts = pya.Region(), pya.Region()
        for n in nets.values():
            metal += l2n.shapes_of_net(n, H[m], True)
            if m == "met4":
                cuts += l2n.shapes_of_net(n, H["via3_met3"], True) + l2n.shapes_of_net(n, H["via3_capm"], True)
            elif m != "li1":
                cuts += l2n.shapes_of_net(n, H[CUT_BELOW[m]], True)
        metal.merge()
        side = metal.perimeter() * dbu * THICKNESS[m]
        if um2(metal) > 0:
            lines.append("METAL %s %s %.4f %.4f" % (name, m, um2(metal), side))
        if um2(cuts) > 0:
            lines.append("CUT %s %s %.4f" % (name, CUT_BELOW[m], um2(cuts.merged())))
        if um2(gates) > 0 and side / um2(gates) > worst[0]:
            worst = (side / um2(gates), m)
    summary.append((name, um2(gates), worst))
open(out, "w").write("# antenna.py: %s, from %s\n%s\n" % (cell, gds.split("/")[-1], "\n".join(lines)))
print("antenna %s: %d pins; largest side-area ratio inside the macro %s" % (
    cell, len(pins), ", ".join("%s %.0f (%s)" % (n, w[0], w[1]) for n, g, w in sorted(summary, key=lambda s: -s[2][0])[:4])))
