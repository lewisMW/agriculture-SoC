# =====================================================================
# antenna_adc.py -- process-antenna ratios in and round the ADC macros, from the
# layout (GDS), with the sky130 rules of the open PDK's Magic technology file.
#
#   klayout -b -r antenna_adc.py -rd gds=<chip or macro GDS> -rd out=<report.txt>
#           [-rd top=<cell>] [-rd margin=<um>] [-rd region=x1,y1,x2,y2] [-rd selftest=1]
#           [-rd expect=<macro>:<n>,...|none]
#
# Why: no check of the shuttle's sees inside a macro. Innovus' check_process_antenna
# judges a macro pin by the LEF's antenna areas, ChipFoundry's precheck has no
# antenna rule for sky130, and a whole-chip Magic antenna check did not finish in
# 9 hours. So a ratio of 23,604 on the old macro's comparator inputs went unseen
# until a check of the macro alone. This script looks at the real layout of the
# routed chip, macros included, but only where the ADC is.
#
# What it reports, per ADC macro (any cell named sar_macro..., sar_afe..., not a
# <macro>__<cell> subcell) found under the top cell:
#   1. every net that reaches a pin of the macro (its pin nets: the chip's routes into
#      the macro with the macro's own metal and gates on them), at every metal layer
#      from the pin's layer up; and below the pin's layer the pieces of those nets
#      outside the macros (the chip's side, which at that point of the process is
#      not yet connected to the macro);
#   2. every net inside the macro (the comparator inputs, the capacitor arrays' top
#      plates ...): the worst ones per macro cell, and how many are over the limit.
# For each: the worst partial side-area ratio, at which layer, its limit, the gate
# and diffusion area. Exit status of klayout: 0 only if no net of 1. or 2. is over
# its limit (ANTENNA_ADC: PASS), 1 otherwise (FAIL).
#
# The model is Magic's for sky130A ("model partial", sky130A.tech):
#   at each routing layer L (li1, met1 .. met5), with the layout connected up to L only
#   (diffusion, poly, licon, li1, mcon, met1, via1, ..., L; the MIM top plate capm from
#   met4 on, capm2 from met5 on, as they are joined by via3 / via4), each net's
#       ratio = (perimeter of its L shapes * thickness of L) / (gate area on the net)
#   gate = poly over diffusion. A net with thin-oxide gates AND thick-oxide ones (poly
#   over diffusion under hvi, GDS 75/20) is judged by its THIN-OXIDE gate area alone:
#   Magic's model counts every gate alike, which on such a net understates the ratio the
#   thin gates see (sar_macro_g's `sample` pin: 1.0 of its 2.7455 um2 is one thick-oxide
#   gate, the first delay stage: counted whole, its ratio is 1.57 times too low). The
#   area left out is listed at the end. A net with thick-oxide gates only is judged on
#   those, by the same limits. Limit without diffusion on the net: 75 (li1), 400
#   (met1-met5); with diffusion (a source/drain, a tap or a diode) of area A um^2:
#   450 A (li1), 2200 + 400 A (met1-met5), as the tech file's "antenna li sidewall
#   75 0 450" and "antenna m1,m2,m3 sidewall 400 2200 400" lines. Thicknesses: li1
#   0.10, met1/met2 0.36, met3/met4 0.845, met5 1.26 um (its "height" lines). Contact
#   and via (surface) ratios are not checked.
#
# Supply pins (vdda, vssa, vref): listed, not judged. Their nets leave the user area
# for the frame's pads, whose clamps and diodes are not in this GDS; within the macro
# a supply is judged like any other net (2.).
#
# Region: by default the macros' bounding boxes grown by `margin` (800 um) and cut
# at the top cell's edge. A net that leaves the region is cut there: its row
# says "cut" (its ratio may then be higher in the whole chip, or lower if a gate or
# diode beyond the region was lost). region=x1,y1,x2,y2 (um, top-cell coordinates)
# or region=all instead.
#
# The macros found under a chip's top cell must be those the configuration names, per
# kind: ../Cadence/scripts/config.tcl's adc_macros (adc_macros.py), or -rd expect=... ;
# expect=none, or a macro's own GDS as the top, states no expectation. A macro the check
# did not find was not checked, so a difference fails.
#
# Self-test (selftest=1, also run before every check): an inverter-like gate of known
# area with 1000 um of met1 on it must give the ratio worked out by hand, a 1.5 um one
# must pass, and the same 1000 um with a source/drain diffusion joined must pass.
# =====================================================================
import os
import re
import sys
import time

import pya

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(globals().get("__file__", "antenna_adc.py"))))
import adc_macros  # noqa: E402  (config.tcl's ADC macros, one place)

T0 = time.time()
GDS_IN = globals().get("gds")
OUT = globals().get("out")
TOPNAME = globals().get("top")
MARGIN = float(globals().get("margin", 800.0))
REGION = globals().get("region")
SELFTEST_ONLY = globals().get("selftest") == "1"
EXPECT = globals().get("expect")

ADC = re.compile(r"^(sar_afe|sar_macro)\w*$")
SUPPLY_PINS = {"vdda", "vssa", "vref", "vdd", "vss"}
# Known items: nets over their limit that are judged acceptable (by us, 8 Dec; see
# ../TODO.md). Each matches one kind of net exactly: the macro kind and the circuit the
# whole net lives in, the layers, its gate and diffusion area, and a ratio within the
# recorded band. Anything else over its limit fails; so does a known net whose ratio
# leaves its band, and so does a known item found a different number of times than the
# count recorded for its macro kind (internal nets are counted once per cell definition,
# so a chip with any number of instances of two kinds has 2 x 4 = 8; a macro fixed, or a
# matcher that no longer finds the net, both show here).
# An item is known PER MACRO KIND (`kinds`: the kind's cell name -> how often per layer).
# A macro kind that is not in an item's table has no known item: every net of it over a
# limit fails, until the kind is measured on its own GDS and entered here. The report
# says, for every kind in the layout, what it expects of it.
_XI9 = {"met2": 2, "met3": 2}                   # the two arrays of a macro
KNOWN = [
    dict(what="the termination-capacitor driver XI9 of each cdac_8b array (its gate tied to "
              "a ground-plane fragment of met2 before met4 joins it to vssa)",
         reason="the plane has substrate taps; a damaged oxide cannot disturb a conversion (the "
                "dummy plate is static), at worst it loads the reference",
         # the net lives in <macro>__sar (macros up to 76dde1d) or, since the macros of
         # 994ffbc tie a grounded met1 square under each unit capacitor to the plane with
         # via1 cuts drawn in the macro's top cell, in the macro's top cell itself. Same
         # gate (0.1455 um2), same met2 plane (9,452 / 9,439 um2), same ratios: the met1
         # squares reach the gate only through met2, so they add nothing to any stage.
         # (sar_macro_z and sar_macro_g, 8 Dec: sar_macro_hv's arrays with, for z, three more
         # switches on the input side and, for g, the lift on the control lines; nothing
         # added on the arrays' termination, so the same item with the same numbers)
         # NOT sar_macro / sar_macro_hv (and their _r layouts) since 9 Dec: each array of theirs now carries
         # the p-tap of sar_macro_zg2 on the plate's net (a cell <kind>__xi9_tap placed twice in the top cell),
         # which cures this item (each macro alone: no XI9 row over the limit). Unlisted, an XI9 row of theirs
         # fails: the check passes only with the tapped layouts.
         kinds={"sar_macro_z": _XI9, "sar_macro_z_r": _XI9, "sar_macro_g": _XI9, "sar_macro_g_r": _XI9,
                "sar_macro_zb": _XI9, "sar_macro_zb_r": _XI9,       # (zb: sar_macro_z with a boosted comparator clock)
                # (zs, zbs: sar_macro_z and sar_macro_zb with substrate tie strips inside the left and right edges)
                "sar_macro_zs": _XI9, "sar_macro_zs_r": _XI9, "sar_macro_zbs": _XI9, "sar_macro_zbs_r": _XI9,
                # (zg: sar_macro_z's zero on sar_macro_g's core; the item is in the macro's top cell, as theirs)
                "sar_macro_zg": _XI9, "sar_macro_zg_r": _XI9},
                # NOT sar_macro_zg2 / _zg2_r: its array copy has a p-tap on the plate's net, which cures this
                # item (measured on each cell alone: no XI9 row over the limit; the bare ctln<4:1> pins only, which
                # the chip's drivers close as on every macro). Listed, the check would expect four items it
                # cannot find; unlisted, an XI9 row of it would fail (no known item for the kind).
                # NOT sar_macro_zg4 / _zg4_r either (sar_macro_zg2 with the comparator's input pair at low threshold
                # and W 2 um; the same tapped array): measured on each cell alone, 9 Dec, as zg2: 267 net-layer pairs,
                # 4 over the limit (the bare ctln<4:1> pins, met3, 946.7), 0 known, no XI9 row.
         circuits=("", "__sar"),                 # <kind> or <kind>__sar
         ratio={"met2": (35900.0, 35973.4), "met3": (34300.0, 34368.9)},
         # diffusion on the plane: 3.87 um2 with the 1.8 V switch, 5.76 with the thick-oxide one
         gate=(0.140, 0.152), diff=((3.70, 4.05), (5.50, 6.05))),
]


def known_item(kind, circuit, stage, ratio, gate, diff):
    """the KNOWN entry this over-limit net of macro kind <kind> is, or None"""
    for k in KNOWN:
        if (kind in k["kinds"] and circuit in [kind + s for s in k["circuits"]] and stage in k["ratio"]
                and k["ratio"][stage][0] <= ratio <= k["ratio"][stage][1]
                and k["gate"][0] <= gate <= k["gate"][1] and any(lo <= diff <= hi for lo, hi in k["diff"])):
            return k
    return None
# (gds layer, datatype)
L = dict(diff=(65, 20), tap=(65, 44), poly=(66, 20), licon=(66, 44), li1=(67, 20), mcon=(67, 44),
         met1=(68, 20), via1=(68, 44), met2=(69, 20), via2=(69, 44), met3=(70, 20), via3=(70, 44),
         met4=(71, 20), via4=(71, 44), met5=(72, 20), capm=(89, 44), capm2=(97, 44), hvi=(75, 20))
TEXTS = dict(met1=[(68, 5), (68, 16)], met2=[(69, 5), (69, 16)], met3=[(70, 5), (70, 16)],
             met4=[(71, 5), (71, 16)], met5=[(72, 5), (72, 16)], li1=[(67, 5), (67, 16)])
STAGES = ["li1", "met1", "met2", "met3", "met4", "met5"]
THICK = dict(li1=0.10, met1=0.36, met2=0.36, met3=0.845, met4=0.845, met5=1.26)
RULE = dict(li1=(75.0, 0.0, 450.0))           # (no diode, with diode: a + b * A)
for _m in ("met1", "met2", "met3", "met4", "met5"):
    RULE[_m] = (400.0, 2200.0, 400.0)
VIA_BELOW = dict(met1="mcon", met2="via1", met3="via2", met4="via3", met5="via4")
LOWER = dict(met1="li1", met2="met1", met3="met2", met4="met3", met5="met4")

out_lines = []


def say(s=""):
    out_lines.append(s)
    print(s)


def limit(stage, diode_um2):
    base, a, b = RULE[stage]
    return base if diode_um2 <= 0 else max(base, a + b * diode_um2)


def extract(ly, top, stage):
    """LayoutToNetlist of the layout connected up to <stage>; returns (l2n, layers)"""
    l2n = pya.LayoutToNetlist(pya.RecursiveShapeIterator(ly, top, []))
    lay = {}
    def mk(name):
        li = ly.find_layer(*L[name])
        lay[name] = l2n.make_layer(li, name) if li is not None else l2n.make_layer(name)
    for n in ("diff", "tap", "poly", "licon", "li1", "hvi"):
        mk(n)
    upto = STAGES.index(stage)
    for s in STAGES[1:upto + 1]:
        mk(VIA_BELOW[s]); mk(s)
    if upto >= STAGES.index("met4"):
        mk("capm")
    if upto >= STAGES.index("met5"):
        mk("capm2")
    gate = lay["diff"] & lay["poly"]
    sd = lay["diff"] - lay["poly"]
    gthick = gate & lay["hvi"]                  # the thick-oxide gates, a part of "gate"
    l2n.register(gate, "gate"); l2n.register(sd, "sd"); l2n.register(gthick, "gate_thick")
    lay["gate"], lay["sd"], lay["gate_thick"] = gate, sd, gthick
    # texts name the nets (the macros' pins)
    for s in STAGES[:upto + 1]:
        for k, (gl, gd) in enumerate(TEXTS.get(s, [])):
            li = ly.find_layer(gl, gd)
            if li is not None:
                t = l2n.make_text_layer(li, "lbl_%s_%d" % (s, k))
                l2n.connect(lay[s], t)
    for n in ("poly", "gate", "sd", "tap", "li1"):
        l2n.connect(lay[n])
    l2n.connect(lay["poly"], lay["gate"])
    l2n.connect(lay["gate"], lay["gate_thick"])     # (each thick gate lies on its own gate: no net is joined by this)
    l2n.connect(lay["licon"], lay["poly"]); l2n.connect(lay["licon"], lay["sd"]); l2n.connect(lay["licon"], lay["tap"])
    l2n.connect(lay["licon"], lay["li1"])
    for s in STAGES[1:upto + 1]:
        v = VIA_BELOW[s]
        l2n.connect(lay[s]); l2n.connect(lay[v])
        if s == "met4" and "capm" in lay:
            # via3 lands either on met3 or on a MIM top plate (capm), never both
            on = lay[v] & lay["capm"]; off = lay[v] - lay["capm"]
            l2n.register(on, "via3_capm"); l2n.register(off, "via3_m3")
            l2n.connect(lay["capm"]); l2n.connect(on, lay["capm"]); l2n.connect(on, lay[s])
            l2n.connect(off, lay["met3"]); l2n.connect(off, lay[s])
        elif s == "met5" and "capm2" in lay:
            on = lay[v] & lay["capm2"]; off = lay[v] - lay["capm2"]
            l2n.register(on, "via4_capm2"); l2n.register(off, "via4_m4")
            l2n.connect(lay["capm2"]); l2n.connect(on, lay["capm2"]); l2n.connect(on, lay[s])
            l2n.connect(off, lay["met4"]); l2n.connect(off, lay[s])
        else:
            l2n.connect(lay[v], lay[LOWER[s]]); l2n.connect(lay[v], lay[s])
    l2n.extract_netlist()
    return l2n, lay


MIXED = {}      # (circuit, net) -> (thin-oxide gate um2, thick-oxide gate um2 left out)


def measure(l2n, lay, net, stage, dbu):
    """(ratio, gate um2, diode um2, side um2, limit) of a net at <stage>; the gate area is the
    thin-oxide gates' when the net has both kinds (the thick-oxide area is noted in MIXED)"""
    g = l2n.shapes_of_net(net, lay["gate"], True).merged()
    ga = g.area() * dbu * dbu
    if ga <= 0:
        return None
    gt = l2n.shapes_of_net(net, lay["gate_thick"], True).merged().area() * dbu * dbu
    if gt > 1e-6 and ga - gt > 1e-6:
        MIXED[(net.circuit().name, net.expanded_name())] = (ga - gt, gt)
        ga -= gt
    m = l2n.shapes_of_net(net, lay[stage], True).merged()
    side = m.perimeter() * dbu * THICK[stage]
    if side <= 0:
        return None
    d = (l2n.shapes_of_net(net, lay["sd"], True) + l2n.shapes_of_net(net, lay["tap"], True)).merged()
    da = d.area() * dbu * dbu
    return side / ga, ga, da, side, limit(stage, da)


def selftest():
    """known geometry: gate 0.65 x 0.15 um, licon on poly, li1, mcon, met1 of a given length"""
    ly = pya.Layout(); ly.dbu = 0.001
    res = {}
    for name, length, with_sd in (("long", 1000.0, False), ("short", 1.5, False), ("diode", 1000.0, True)):
        c = ly.create_cell("st_" + name)
        def box(layer, x1, y1, x2, y2):
            c.shapes(ly.layer(*L[layer])).insert(pya.DBox(x1, y1, x2, y2))
        box("diff", 0.0, 0.0, 0.65, 1.0)            # device diffusion
        box("poly", -0.2, 0.4, 1.2, 0.55)           # gate 0.65 x 0.15 = 0.0975 um2
        box("licon", 0.9, 0.39, 1.07, 0.56)          # poly contact, off the diffusion
        box("li1", 0.8, 0.3, 1.3, 0.7)
        box("mcon", 0.95, 0.4, 1.12, 0.57)
        box("met1", 0.85, 0.33, 0.85 + length, 0.64)  # 0.31 um wide
        if with_sd:                                  # a far 4 x 4 um source/drain diffusion joined by met1
            box("diff", 10.0, -3.0, 14.0, 1.0)
            box("licon", 10.4, 0.4, 10.57, 0.57)
            box("li1", 10.3, 0.3, 10.7, 0.7)
            box("mcon", 10.4, 0.4, 10.57, 0.57)
        l2n, lay = extract(ly, c, "met1")
        best = None
        for ci in l2n.netlist().each_circuit():
            for n in ci.each_net():
                r = measure(l2n, lay, n, "met1", ly.dbu)
                if r and (best is None or r[0] > best[0]):
                    best = r
        res[name] = best
    ga = 0.65 * 0.15
    want = 2 * (1000.0 + 0.31) * 0.36 / ga        # the met1 rectangle's perimeter
    lg, sh, dd = res["long"], res["short"], res["diode"]
    ok = (lg is not None and abs(lg[0] / want - 1) < 0.02 and lg[0] > lg[4]
          and sh is not None and sh[0] < sh[4]
          and dd is not None and dd[2] > 0 and dd[0] < dd[4])
    say("antenna self-test: %s (1000 um met1 on a 0.0975 um2 gate: ratio %s, by hand %.0f, limit %s; "
        "1.5 um: %s; 1000 um with a 16 um2 diffusion joined: ratio %s, limit %s)" % (
            "PASS" if ok else "FAIL", "%.0f" % lg[0] if lg else "none", want, "%.0f" % lg[4] if lg else "-",
            "%.1f" % sh[0] if sh else "none", "%.0f" % dd[0] if dd else "none", "%.0f" % dd[4] if dd else "-"))
    return ok


def main():
    if not OUT:
        sys.exit("antenna_adc.py: -rd out=<report> needed")
    ok_self = selftest()
    if SELFTEST_ONLY:
        return 0 if ok_self else 1
    if not GDS_IN:
        sys.exit("antenna_adc.py: -rd gds=<file> needed")
    ly = pya.Layout()
    ly.read(GDS_IN)
    dbu = ly.dbu
    top = ly.cell(TOPNAME) if TOPNAME else ly.top_cell()
    if top is None:
        sys.exit("antenna_adc.py: no top cell %s" % TOPNAME)
    say("antenna_adc.py: %s, top %s, dbu %g" % (GDS_IN, top.name, dbu))
    # the ADC macros under the top: (cell name, placement box, transformation)
    macros = []
    if ADC.match(top.name) and "__" not in top.name:
        macros.append((top.name, top.bbox(), pya.ICplxTrans()))
    else:
        it = top.begin_instances_rec()
        while not it.at_end():
            c = ly.cell(it.inst_cell().cell_index())
            if ADC.match(c.name) and "__" not in c.name:
                t = it.trans() * it.inst_trans()
                macros.append((c.name, c.bbox().transformed(t), t))
            it.next()
    if not macros:
        say("ANTENNA_ADC: FAIL -- no ADC macro (sar_macro*, sar_afe*) under %s" % top.name)
        return 1
    macros.sort(key=lambda m: (-m[1].top, m[1].left))
    for k, (cn, bb, _) in enumerate(macros):
        say("  macro %d: %s at (%.3f, %.3f)-(%.3f, %.3f) um" % (k, cn, bb.left * dbu, bb.bottom * dbu, bb.right * dbu, bb.top * dbu))
    # the macros expected: the configuration's, per kind
    found_kinds = {}
    for cn, _, _ in macros:
        found_kinds[cn] = found_kinds.get(cn, 0) + 1
    count_bad = 0
    if EXPECT == "none" or (ADC.match(top.name) and "__" not in top.name):
        count_txt = "no expectation of the macros (%s)" % ("expect=none" if EXPECT == "none" else "the top cell is a macro")
    else:
        want_kinds = adc_macros.parse_expect(EXPECT) if EXPECT else dict(adc_macros.kinds())
        count_txt = "%d macro(s) expected, %s, from %s" % (
            sum(want_kinds.values()), ", ".join("%s x%d" % kv for kv in sorted(want_kinds.items())),
            "-rd expect" if EXPECT else adc_macros.source())
        if found_kinds != want_kinds:
            count_bad = 1
            count_txt += ": FAIL, found " + ", ".join("%s x%d" % kv for kv in sorted(found_kinds.items()))
        else:
            count_txt += ": found the same"
    say("  " + count_txt)
    for cn in sorted(found_kinds):
        ks = ["%s per macro kind" % ", ".join("%s %d" % kv for kv in sorted(k["kinds"][cn].items())) for k in KNOWN if cn in k["kinds"]]
        say("  kind %s: %s" % (cn, ("known item(s) expected: " + "; ".join(ks)) if ks
                               else "no known item recorded for this kind: every net of it over a limit fails"))
    if REGION == "all":
        box = None
    elif REGION:
        x1, y1, x2, y2 = [float(v) / dbu for v in REGION.split(",")]
        box = pya.Box(int(x1), int(y1), int(x2), int(y2))
    else:
        box = pya.Box()
        for _, bb, _ in macros:
            box += bb
        box = box.enlarged(int(MARGIN / dbu), int(MARGIN / dbu))
        if not ADC.match(top.name):
            box = box & top.bbox()
    say("  region: %s" % ("the whole top cell" if box is None else "(%.1f, %.1f)-(%.1f, %.1f) um" % (
        box.left * dbu, box.bottom * dbu, box.right * dbu, box.top * dbu)))
    # the extraction works on whole cells: a region smaller than the top cell becomes a
    # clip of it (shapes cut at the edge; cells wholly inside, the macros among them, kept)
    if box is not None and box.contains(top.bbox().p1) and box.contains(top.bbox().p2):
        box = None
    xtop = top if box is None else ly.cell(ly.clip(top.cell_index(), box))
    inner = None if box is None else box.enlarged(-int(1.0 / dbu), -int(1.0 / dbu))
    mboxes = [bb for _, bb, _ in macros]

    def inside_macro(b):
        return any(mb.contains(b.p1) and mb.contains(b.p2) for mb in mboxes)

    pin_rows = {}       # (macro k, pin) -> worst (ratio/limit, stage, ratio, limit, ga, da, cut)
    internal = {}       # macro cell -> [(ratio/limit, stage, net, ratio, limit, ga, da)]
    chip_side = {}      # (macro k, pin) -> worst below the pin layer, outside the macros
    pin_layer = {}
    final_pin_shapes = {}
    is_top_macro = ADC.match(top.name) is not None
    for stage in STAGES:
        t1 = time.time()
        l2n, lay = extract(ly, xtop, stage)
        nl = l2n.netlist()
        topc = nl.circuit_by_name(xtop.name)
        n_eval = 0
        # 2. nets inside the macros: complete nets (no pin) of the macro circuits and
        # their subcells (<macro>__<cell>)
        for ci in nl.each_circuit():
            owner = ci.name.split("__")[0]
            if not ADC.match(owner):
                continue
            if ci is topc and not is_top_macro:
                continue
            for n in ci.each_net():
                if n.pin_count() > 0 and not (is_top_macro and ci is topc):
                    continue
                r = measure(l2n, lay, n, stage, dbu)
                n_eval += 1
                if r is None:
                    continue
                internal.setdefault(owner, []).append((r[0] / r[4], stage, "%s/%s" % (ci.name, n.expanded_name()), r[0], r[4], r[1], r[2]))
        # 1. the pin nets: top-level nets attached to a macro (from the pin's layer up)
        if not is_top_macro and topc is not None:
            for sc in topc.each_subcircuit():
                cn = sc.circuit_ref().name
                if not (ADC.match(cn) and "__" not in cn):
                    continue
                org = sc.trans.disp
                k = min(range(len(macros)), key=lambda j: abs(macros[j][2].disp.x * dbu - org.x) + abs(macros[j][2].disp.y * dbu - org.y))
                for p in sc.circuit_ref().each_pin():
                    inner_net = sc.circuit_ref().net_for_pin(p)
                    pname = inner_net.name if inner_net and inner_net.name else p.expanded_name()
                    n = sc.net_for_pin(p.id())
                    if n is None:
                        continue
                    pin_layer.setdefault((k, pname), stage)
                    if stage == "met5":
                        # the whole net's shapes below the pins' layer, for the chip side (1b.)
                        final_pin_shapes[(k, pname)] = {s: l2n.shapes_of_net(n, lay[s], True) for s in ("li1", "met1", "met2")}
                    r = measure(l2n, lay, n, stage, dbu)
                    n_eval += 1
                    if r is None:
                        pin_rows.setdefault((k, pname), None)
                        continue
                    nb = pya.Region()
                    for s in STAGES[:STAGES.index(stage) + 1]:
                        nb += l2n.shapes_of_net(n, lay[s], True)
                    cut = inner is not None and not inner.contains(nb.bbox().p1) or (inner is not None and not inner.contains(nb.bbox().p2))
                    row = (r[0] / r[4], stage, r[0], r[4], r[1], r[2], cut)
                    if pin_rows.get((k, pname)) is None or row[0] > pin_rows[(k, pname)][0]:
                        pin_rows[(k, pname)] = row
        say("  stage %-4s: %d nets measured (%.0f s)" % (stage, n_eval, time.time() - t1))
        # keep the extraction of the stages below the pins for the chip side (below)
        if stage in ("li1", "met1", "met2"):
            globals().setdefault("_low", {})[stage] = (l2n, lay)

    # 1b. the chip side of each pin net below the pin's layer: the pieces of the net's
    # shapes outside every macro, each probed in that stage's extraction
    low = globals().get("_low", {})
    for (k, pname), shapes in final_pin_shapes.items():
        for stage in ("li1", "met1", "met2"):
            if STAGES.index(stage) >= STAGES.index(pin_layer.get((k, pname), "met3")) or stage not in low:
                continue
            l2n, lay = low[stage]
            chip = pya.Region([p for p in shapes[stage].each_merged() if not inside_macro(p.bbox())])
            seen = set()
            for poly in chip.decompose_trapezoids_to_region().each():
                pt = poly.bbox().center()
                n = l2n.probe_net(lay[stage], pt)
                if n is None or n.cluster_id in seen:
                    continue
                seen.add(n.cluster_id)
                r = measure(l2n, lay, n, stage, dbu)
                if r is None:
                    continue
                row = (r[0] / r[4], stage, r[0], r[4], r[1], r[2], False)
                if (k, pname) not in chip_side or row[0] > chip_side[(k, pname)][0]:
                    chip_side[(k, pname)] = row

    fails = 0
    say("")
    say("1. pin nets, the chip's routes into the macros (worst stage; ratio, limit, gate and diffusion area in um2)")
    supplies = []
    for (k, pname) in sorted(pin_rows, key=lambda x: (x[0], x[1])):
        if pin_rows[(k, pname)] is None:
            say("  macro %d %-10s %-12s no gate on the net at any layer (diffusion only): no ratio" % (k, macros[k][0][:10], pname))
            continue
        q, stage, r, lim, ga, da, cut = pin_rows[(k, pname)]
        if pname in SUPPLY_PINS:
            supplies.append((k, pname, q, stage, r, lim, ga, da, cut))
            continue
        bad = q > 1.0
        fails += bad
        cs = chip_side.get((k, pname))
        cstxt = "" if not cs else "   chip side below the pin layer: %s %.1f / %.0f" % (cs[1], cs[2], cs[3])
        if cs and cs[0] > 1.0:
            fails += 1
        say("  macro %d %-10s %-12s %-4s ratio %9.1f limit %7.0f gate %8.3f diff %7.3f%s%s%s" % (
            k, macros[k][0][:10], pname, stage, r, lim, ga, da, "  OVER" if bad else "", "  cut" if cut else "", cstxt))
    if not pin_rows and not is_top_macro:
        say("  (none found: no top-level net reaches a macro pin)")
    if supplies:
        say("  supply pins, listed and not judged (the frame's pad clamps and diodes, on these nets, are not in this GDS):")
        for k, pname, q, stage, r, lim, ga, da, cut in supplies:
            say("  macro %d %-10s %-12s %-4s ratio %9.1f limit %7.0f gate %8.3f diff %7.3f%s%s" % (
                k, macros[k][0][:10], pname, stage, r, lim, ga, da, "  (over within the user area)" if q > 1 else "", "  cut" if cut else ""))
    say("")
    say("2. nets inside the macros (worst 8 per macro cell; KNOWN: judged acceptable, see the end)")
    known_seen = {}
    for owner in sorted(internal):
        rows = sorted(internal[owner], reverse=True)
        tags = []
        for q, stage, name, r, lim, ga, da in rows:
            k = known_item(owner, name.split("/")[0], stage, r, ga, da) if q > 1 else None
            if k is not None:
                known_seen.setdefault(KNOWN.index(k), []).append((owner, stage, name, r))
            tags.append("" if q <= 1 else "  KNOWN" if k is not None else "  OVER")
        over = sum(1 for tg in tags if tg == "  OVER")
        nk = sum(1 for tg in tags if tg == "  KNOWN")
        fails += over
        say("  %s: %d net-layer pairs measured, %d over the limit, %d of them known" % (owner, len(rows), over + nk, nk))
        for (q, stage, name, r, lim, ga, da), tg in list(zip(rows, tags))[:8]:
            say("    %-4s ratio %9.1f limit %7.0f gate %8.3f diff %7.3f  %s%s" % (stage, r, lim, ga, da, name, tg))
    if MIXED:
        say("")
        say("thick-oxide gates left out: %d net(s) have thin-oxide and thick-oxide gates and are judged by the thin ones alone (net: thin um2 + thick um2 left out): %s%s" % (
            len(MIXED), "; ".join("%s/%s: %.4f + %.4f" % (c, n, a, b) for (c, n), (a, b) in sorted(MIXED.items())[:12]), " ..." if len(MIXED) > 12 else ""))
    for i, k in enumerate(KNOWN):
        seen = known_seen.get(i, [])
        if seen:
            say("")
            say("KNOWN (not counted): %s -- %d net-layer pair(s), ratio bands %s; reason: %s" % (
                k["what"], len(seen), ", ".join("%s %.1f-%.1f" % (s, lo, hi) for s, (lo, hi) in sorted(k["ratio"].items())), k["reason"]))
        # how often: the count recorded for each macro kind of the layout that carries it
        kinds = sorted(set(cn for cn, _, _ in macros if cn in k["kinds"]))
        want = sum(sum(k["kinds"][cn].values()) for cn in kinds)
        bad = []
        for cn in kinds:
            for s, n in sorted(k["kinds"][cn].items()):
                got = sum(1 for o, st, _, _ in seen if o == cn and st == s)
                if got != n:
                    bad.append("%s %s found %d, expected %d" % (cn, s, got, n))
        if kinds or seen:
            say("KNOWN COUNT: %s (%d found, %d expected: %s)%s" % (
                "FAIL" if bad else "PASS", len(seen), want,
                "; ".join("%s %s" % (cn, ", ".join("%s %d" % kv for kv in sorted(k["kinds"][cn].items()))) for cn in kinds) or "no kind of this layout carries it",
                "; " + "; ".join(bad) if bad else ""))
        fails += len(bad) + (len(seen) != want and not bad)
    say("")
    say("MACROS: %s" % count_txt)
    fails += count_bad
    say("ANTENNA_ADC: %s (%d over the limit or not as expected; %d macro(s); self-test %s; %.0f s)" % (
        "PASS" if fails == 0 and ok_self else "FAIL", fails, len(macros), "PASS" if ok_self else "FAIL", time.time() - T0))
    return 0 if fails == 0 and ok_self else 1


rc = 1
try:
    rc = main()
except SystemExit as _e:
    # KLayout ends with status 0 on sys.exit("text") (also adc_macros.py's): a message is a failure
    if _e.code is None or isinstance(_e.code, int):
        rc = _e.code or 0
    else:
        say(str(_e.code))
        say("ANTENNA_ADC: FAIL (stopped: see the line above)")
        rc = 1
finally:
    if OUT:
        open(OUT, "w").write("\n".join(out_lines) + "\n")
if rc:
    sys.exit(rc)
