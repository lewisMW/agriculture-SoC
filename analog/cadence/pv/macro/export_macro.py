#!/usr/bin/env python3
"""export_macro.py -- abstract views of an ADC macro (sar_afe*, sar_macro*) for the digital flow.

  export_macro.py --cell sar_afe --pins sar_afe.pins --sch sar_afe.sch.scs
                  --ant sar_afe.ant
                  [--sch-top sar_afe] [--pex sar_afe.pex.scs] [--pex-top sar_afe]
                  [--cdl sar_afe.cdl --prefix sar_afe__] --out DIR

Writes, into DIR (CELL = --cell: sar_afe, sar_afe_r or sar_afe_b):
  CELL.lef     CLASS BLOCK; pins as drawn in the layout (afe_pins.il dump);
               OBS on li1..met5 over the whole outline except the pin shapes
               (met5 only over the region the macro uses it);
               per signal pin the antenna data: gate and diffusion areas from
               the schematic netlist, checked against the layout's, and the
               partial metal and cut areas per layer traced from the layout
               (--ant, the output of antenna.py)
  CELL__<corner>.lib  one per corner in CORNERS: pin capacitances and
               the comparator's clk -> outp/outn arcs (estimates, see below)
  CELL.v       port declaration only (black box)
  CELL.cdl     (with --cdl) the LVS source netlist, subcells renamed with
               --prefix to match the GDS written by gds_prefix.py
The variants share one circuit, so --sch-top/--pex-top can name sar_afe's
netlists for all three (the variants are sar_afe mirrored or rotated).

Pin capacitance = gate capacitance (W*L*COX + 2*W*COV over the gates the
pin reaches, schematic netlist) + wire capacitance (every extracted
capacitor with one end on the pin's net, --pex). Python 3.6.
"""
import argparse
import datetime
import os
import re
import sys

CELL = "sar_afe"  # set from --cell
LAYERS = ["li1", "met1", "met2", "met3", "met4", "met5"]
COX = 8.3e-3     # pF/um2, sky130 1.8 V gate oxide (tox ~4.1 nm)
COV = 0.25e-3    # pF/um per side, gate-source/drain overlap (estimate)
CMIM = 2.0e-3    # pF/um2, cap_mim_m3_1 area capacitance
OBS_MARGIN = 2.0  # um around a partially used layer's shapes (met5 space 1.6)
# comparator timing (estimates for the earlier macro, pending the comparator's characterisation):
# clk rises -> one output falls (decision); clk falls -> both rise (reset)
T_DECIDE, T_RESET, T_SLEW, C_MAX = 1.0, 0.3, 0.3, 0.03   # ns, ns, ns, pF
# sar_macro*: clk rising -> latch_out (comparator decision, the buffers
# behind it, the core's SR latch and its output driver), rise / fall in ns per
# corner: Spectre delays of the core's schematic at an input common mode of
# 0.9 V, 5 mV, 20 fF on latch_out, times 1.6 for the wiring an extraction adds
# (8 Dec 2026, the buffered core). Below a common mode of about 0.8 V the
# decision takes tens of ns, which these single numbers cannot express.
T_LATCH = {"ss_100C_1v60": (5.1, 4.7), "tt_025C_1v80": (3.1, 2.9),
           "tt_100C_1v80": (3.0, 2.8), "ff_100C_1v95": (2.0, 1.8)}
# one Liberty file per corner of the digital flow's MMMC (ASIC_ours/Cadence/
# scripts/nanosoc_chip_pads.mmmc); delays scaled from typical (estimate)
CORNERS = [("ss_100C_1v60", 1, 100.0, 1.60, 1.6),
           ("tt_025C_1v80", 1, 25.0, 1.80, 1.0),
           ("tt_100C_1v80", 1, 100.0, 1.80, 1.15),
           ("ff_100C_1v95", 1, 100.0, 1.95, 0.75)]

# The macro's supply pins. Every view is written from this one table: the
# LEF's USE, the liberty files' voltage_map and pg_pins, the stub's
# USE_POWER_PINS ports. The export stops at a layout pin of direction
# inputOutput that is not listed here (it would otherwise become a SIGNAL pin
# in the LEF and a logic input in the liberty files, and nothing would fail),
# and at a listed supply the layout does not have.
#            name    kind      what it supplies (the stub's comment)
SUPPLIES = [("vdda", "power", "1.8 V: sampling switches and comparator"),
            ("vref", "power", "CDAC reference (bit-driver inverters)"),
            ("vssa", "ground", "the only ground, and the substrate")]
# the supply each signal pin's devices run from (related_power_pin in the
# liberty files), by pin or bus name; a signal pin without an entry stops
# the export too
RELATED_POWER = {"vinp": "vdda", "vinn": "vdda", "sample": "vdda",   # the switches (sar_afe)
                 "samplep": "vdda", "samplez": "vdda",                # the input-side switches (sar_macro_z)
                 "vp": "vdda", "vn": "vdda",                          # the switches (sar_macro*)
                 "latch_out": "vdda",                                 # the core's SR latch (sar_macro*)
                 "ctlp": "vref", "ctln": "vref",                     # the bit drivers
                 "clk": "vdda", "trima": "vdda", "trimb": "vdda",    # the comparator
                 "outp": "vdda", "outn": "vdda",
                 "lift": "vdda"}                                      # the lift's gates (sar_macro_g)
# single pins whose devices are not their bus's: in sar_macro_g the control lines that the lift gates take
# end on gates that run from vdda, not on the bit drivers
RELATED_POWER_PIN = {"sar_macro_g": dict([("ctlp<%d>" % i, "vdda") for i in range(7)] +
                                         [("ctln<%d>" % i, "vdda") for i in (7, 6, 0)]),
                     # sar_macro_s (the single-ended modes) gates every ctln line as well
                     "sar_macro_s": dict([("ctlp<%d>" % i, "vdda") for i in range(7)] +
                                         [("ctln<%d>" % i, "vdda") for i in range(8)])}
RELATED_POWER_PIN["sar_macro_zg"] = RELATED_POWER_PIN["sar_macro_g"]      # the same core (sar_g) behind the zero's switches
RELATED_POWER_PIN["sar_macro_zg2"] = RELATED_POWER_PIN["sar_macro_g"]     # sar_macro_zg on the core sar_zg2: the same gates
RELATED_POWER_PIN["sar_macro_zg3"] = RELATED_POWER_PIN["sar_macro_g"]     # sar_macro_zg2 with the lvt comparator pair: the same gates
RELATED_POWER_PIN["sar_macro_zg4"] = RELATED_POWER_PIN["sar_macro_g"]     # sar_macro_zg2 with the lvt comparator pair at W 2 um: the same gates
RELATED_GROUND = "vssa"
SUPPLY_NAMES = [s[0] for s in SUPPLIES]
SUPPLY_KIND = {s[0]: s[1] for s in SUPPLIES}

SI = {"a": 1e-18, "f": 1e-15, "p": 1e-12, "n": 1e-9, "u": 1e-6, "m": 1e-3,
      "k": 1e3, "M": 1e6, "G": 1e9}


def num(s):
    """a Spectre number, or a product of them: 300n, (1u), (1)*(8)"""
    v = 1.0
    for f in s.strip().split("*"):
        m = re.match(r"^([-+]?[0-9]*\.?[0-9]+(?:[eE][-+]?[0-9]+)?)([afpnumkMG]?)$", f.strip().strip("()"))
        if not m:
            raise ValueError("not a number: %r" % s)
        v *= float(m.group(1)) * SI.get(m.group(2), 1.0)
    return v


# ------------------------------------------------------------ Spectre parse --
def read_spectre(path):
    """{subckt: {"ports": [...], "insts": [(name, nodes, model, params)]}}"""
    text, cur = [], ""
    for line in open(path):
        line = line.rstrip("\n")
        if line.lstrip().startswith("//"):
            continue
        if re.search(r"\s\\$", line):
            cur += line[:-1] + " "
            continue
        text.append(cur + line)
        cur = ""
    subs, sub = {}, None
    for line in text:
        t = line.strip()
        if not t:
            continue
        if t.startswith("subckt "):
            w = t.split()
            sub = {"ports": [unesc(p) for p in w[2:]], "insts": []}
            subs[unesc(w[1])] = sub
            continue
        if t.startswith("ends"):
            sub = None
            continue
        if sub is None:
            continue
        m = re.match(r"^(\S+)\s*\(([^)]*)\)\s*(\S+)\s*(.*)$", t)
        if not m:
            continue
        # a value is a token or a parenthesised one, or a product of them: the
        # netlister writes a multiplier as m=(1)*(8)
        params = {k: v for k, v in re.findall(
            r"(\w+)=((?:\([^)]*\)|[^\s()*]+)(?:\*(?:\([^)]*\)|[^\s()*]+))*)", m.group(4))}
        sub["insts"].append((unesc(m.group(1)), [unesc(n) for n in m.group(2).split()],
                             unesc(m.group(3)), params))
    return subs


def unesc(s):
    return s.replace("\\", "")


def flatten(subs, top):
    """primitive instances of `top`, nodes mapped to top-level net names"""
    out = []

    def walk(name, netmap, path):
        for iname, nodes, model, params in subs[name]["insts"]:
            g = [netmap.get(n, path + n) for n in nodes]
            if model in subs:
                walk(model, dict(zip(subs[model]["ports"], g)), path + iname + "/")
            else:
                out.append((path + iname, g, model, params))

    walk(top, {p: p for p in subs[top]["ports"]}, "")
    return out


def areas(subs, top):
    """per top-level net: gate area (um2), gate width (um), diffusion area (um2)"""
    ga, gw, da, cmim = {}, {}, {}, {}
    for _, nodes, model, p in flatten(subs, top):
        if re.match(r"^[np]fet_", model):
            d, g, s = nodes[0], nodes[1], nodes[2]
            mult = num(p.get("m", "1"))
            w, l = num(p["w"]) * 1e6 * mult, num(p["l"]) * 1e6
            ga[g] = ga.get(g, 0.0) + w * l
            gw[g] = gw.get(g, 0.0) + w
            if "ad" in p:
                da[d] = da.get(d, 0.0) + num(p["ad"]) * 1e12 * mult
            if "as" in p:
                da[s] = da.get(s, 0.0) + num(p["as"]) * 1e12 * mult
        elif model in ("diode_pw2nd_05v5", "diode_pd2nw_05v5"):
            # a junction diode's own diffusion is on its n+ cathode (pw2nd: anode = the substrate) or its p+ anode
            # (pd2nw: cathode = the n-well); `area` in um2 as the netlister writes it (in m2 if given that way)
            a = num(p["area"]) * num(p.get("m", "1"))
            a = a * 1e12 if a < 1e-6 else a
            n = nodes[1] if model == "diode_pw2nd_05v5" else nodes[0]
            da[n] = da.get(n, 0.0) + a
        elif model.startswith("cap_mim"):
            c = num(p["l"]) * num(p["w"]) * 1e12 * CMIM * num(p.get("m", "1"))
            for n in nodes[:2]:
                cmim[n] = cmim.get(n, 0.0) + c
    return ga, gw, da, cmim


def wire_caps(subs, top):
    """per net: sum of extracted capacitors with exactly one end on it (pF)"""
    cw = {}
    net = lambda n: re.sub(r"^\d+:", "", n)
    for _, nodes, model, p in subs[top]["insts"]:
        if model != "capacitor":
            continue
        a, b = net(nodes[0]), net(nodes[1])
        if a != b:
            c = num(p["c"]) * 1e12
            cw[a] = cw.get(a, 0.0) + c
            cw[b] = cw.get(b, 0.0) + c
    return cw


# ------------------------------------------------------------------ pins --
def read_pins(path):
    size, pins, extent = None, {}, {}
    for line in open(path):
        w = line.split()
        if not w:
            continue
        if w[0] == "SIZE":
            size = [float(x) for x in w[1:5]]
        elif w[0] == "PIN":
            name, direction, layer = w[1], w[2], w[3]
            r = [float(x) for x in w[4:8]]
            pins.setdefault(name, {"dir": direction, "shapes": []})["shapes"].append((layer, r))
        elif w[0] == "EXTENT":
            extent[w[1]] = [float(x) for x in w[2:6]]
    if size is None or size[0] != 0 or size[1] != 0:
        sys.exit("pin dump: missing SIZE or PR boundary not at the origin")
    return size[2], size[3], pins, extent


def lefname(n):        # ctlp<3> -> ctlp[3]
    return re.sub(r"<(\d+)>$", r"[\1]", n)


def busof(n):
    m = re.match(r"^(\w+)<(\d+)>$", n)
    return (m.group(1), int(m.group(2))) if m else (n, None)


def check_pins(pins):
    """stop unless the layout's pins are exactly the supplies of SUPPLIES plus
    input and output pins that RELATED_POWER knows"""
    err = []
    for n in SUPPLY_NAMES:
        if n not in pins:
            err.append("supply pin %s (SUPPLIES) is not in the layout" % n)
        elif pins[n]["dir"] != "inputOutput":
            err.append("supply pin %s has direction %s in the layout, not inputOutput" % (n, pins[n]["dir"]))
    for n in sorted(pins, key=sortkey):
        if n in SUPPLY_NAMES:
            continue
        if pins[n]["dir"] not in ("input", "output"):
            err.append("pin %s has direction %s and is not in SUPPLIES: a supply this script does not "
                       "know (add it to SUPPLIES), or a wrong direction in the layout" % (n, pins[n]["dir"]))
        elif busof(n)[0] not in RELATED_POWER:
            err.append("signal pin %s has no supply in RELATED_POWER" % n)
    for b, sup in sorted(RELATED_POWER.items()):
        if SUPPLY_KIND.get(sup) != "power":
            err.append("RELATED_POWER[%s] = %s is not a power pin in SUPPLIES" % (b, sup))
    if SUPPLY_KIND.get(RELATED_GROUND) != "ground":
        err.append("RELATED_GROUND = %s is not a ground pin in SUPPLIES" % RELATED_GROUND)
    if err:
        sys.exit("export_macro.py: %s: the pins do not fit the supply table:\n  %s" % (CELL, "\n  ".join(err)))


def check_ports(what, ports, pins):
    """stop unless a netlist's top-level ports are the layout's pins"""
    a, b = set(ports), set(pins)
    if a != b:
        sys.exit("export_macro.py: %s: the ports of %s are not the layout's pins "
                 "(only in the netlist: %s; only in the layout: %s). Is the netlist stale?"
                 % (CELL, what, " ".join(sorted(a - b)) or "-", " ".join(sorted(b - a)) or "-"))


def cdl_ports(path, top):
    """ports of .SUBCKT top in a CDL netlist"""
    out, on = None, False
    for line in open(path):
        w = line.split()
        if on and w and w[0] == "+":
            out += w[1:]
            continue
        on = False
        if len(w) > 1 and w[0].lower() == ".subckt" and w[1] == top:
            out, on = w[2:], True
    if out is None:
        sys.exit("export_macro.py: no .SUBCKT %s in %s" % (top, path))
    return out


def subtract(full, holes):
    """full rect minus holes, as non-overlapping rects (horizontal bands,
    then vertically adjacent equal spans merged)"""
    x0, y0, x1, y1 = full
    hs = [(max(h[0], x0), max(h[1], y0), min(h[2], x1), min(h[3], y1)) for h in holes]
    hs = [h for h in hs if h[0] < h[2] and h[1] < h[3]]
    ys = sorted(set([y0, y1] + [h[1] for h in hs] + [h[3] for h in hs]))
    bands = []
    for ya, yb in zip(ys, ys[1:]):
        iv = sorted((h[0], h[2]) for h in hs if h[1] < yb and h[3] > ya)
        cur, spans = x0, []
        for a, b in iv:
            if a > cur:
                spans.append((cur, a))
            cur = max(cur, b)
        if cur < x1:
            spans.append((cur, x1))
        bands.append((ya, yb, spans))
    rects, open_ = [], {}
    for ya, yb, spans in bands:
        nxt = {}
        for s in spans:
            if s in open_ and open_[s][1] == ya:
                nxt[s] = (open_[s][0], yb)
            else:
                nxt[s] = (ya, yb)
        for s, (a, b) in open_.items():
            if s not in nxt or nxt[s][0] != a:
                rects.append((s[0], a, s[1], b))
        open_ = nxt
    rects += [(s[0], a, s[1], b) for s, (a, b) in open_.items()]
    return sorted(rects, key=lambda r: (r[1], r[0]))


# --------------------------------------------------------------- antenna --
ANT_TOL = 0.01    # the layout's gate and diffusion areas against the netlist's


def read_ant(path):
    """antenna.py output: {pin: {"gate": um2, "diff": um2, "metal": [(layer, area, side)],
    "cut": [(layer, area)]}}"""
    ant = {}
    for line in open(path):
        w = line.split()
        if not w or w[0].startswith("#"):
            continue
        a = ant.setdefault(w[1], {"gate": 0.0, "diff": 0.0, "metal": [], "cut": []})
        if w[0] == "GATE":
            a["gate"], a["diff"] = float(w[2]), float(w[3])
        elif w[0] == "METAL":
            a["metal"].append((w[2], float(w[3]), float(w[4])))
        elif w[0] == "CUT":
            a["cut"].append((w[2], float(w[3])))
    return ant


def check_ant(ant, pins, ga, da):
    """stop unless the trace covers every signal pin and finds the gate and
    diffusion area the schematic netlist gives for it"""
    err = []
    for n in sorted(pins, key=sortkey):
        if n in SUPPLY_NAMES:
            continue
        if n not in ant:
            err.append("%s: not in the antenna trace" % n)
            continue
        for what, lay, sch in (("gate", ant[n]["gate"], ga.get(n, 0.0)), ("diffusion", ant[n]["diff"], da.get(n, 0.0))):
            if abs(lay - sch) > ANT_TOL * max(lay, sch) + 1e-4:
                err.append("%s: %s area %.4f um2 in the layout, %.4f um2 in the schematic netlist" % (n, what, lay, sch))
    if err:
        sys.exit("export_macro.py: %s: antenna trace and schematic netlist disagree:\n  %s" % (CELL, "\n  ".join(err)))


# ---------------------------------------------------------------- writers --
def f3(v):
    return "%.3f" % v


def obs_region(layer, W, H, extent):
    """area to obstruct on a layer: the whole outline, or for a layer with an
    EXTENT in the pin dump, that extent grown by OBS_MARGIN (snapped to the
    outline edge when within the margin)"""
    if layer not in extent:
        return (0.0, 0.0, W, H)
    x0, y0, x1, y1 = extent[layer]
    m = OBS_MARGIN
    r = [max(0.0, x0 - m), max(0.0, y0 - m), min(W, x1 + m), min(H, y1 + m)]
    r = [0.0 if r[0] < m else r[0], 0.0 if r[1] < m else r[1],
         W if W - r[2] < m else r[2], H if H - r[3] < m else r[3]]
    return tuple(round(v, 3) for v in r)


def write_lef(path, W, H, pins, ga, da, ant, stamp, extent):
    o = open(path, "w")
    o.write("# %s.lef -- ADC analog front end hard macro (%s)\n" % (CELL, stamp))
    o.write("# Generated by analog/cadence/pv/macro/export_macro.sh; do not edit.\n")
    o.write("VERSION 5.8 ;\nBUSBITCHARS \"[]\" ;\nDIVIDERCHAR \"/\" ;\n\n")
    o.write("MACRO %s\n  CLASS BLOCK ;\n  FOREIGN %s 0 0 ;\n  ORIGIN 0 0 ;\n" % (CELL, CELL))
    o.write("  SIZE %s BY %s ;\n  SYMMETRY X Y ;\n" % (f3(W), f3(H)))
    for name in sorted(pins, key=sortkey):
        p = pins[name]
        use = {"power": "POWER", "ground": "GROUND"}.get(SUPPLY_KIND.get(name), "SIGNAL")
        d = {"input": "INPUT", "output": "OUTPUT"}.get(p["dir"], "INOUT")
        o.write("  PIN %s\n    DIRECTION %s ;\n    USE %s ;\n" % (lefname(name), d, use))
        if use == "SIGNAL":
            # what hangs on the pin inside the macro when each layer is etched
            # (antenna.py); the router adds its own wire and repairs the sum
            for layer, area, side in ant[name]["metal"]:
                o.write("    ANTENNAPARTIALMETALAREA %.4f LAYER %s ;\n" % (area, layer))
                o.write("    ANTENNAPARTIALMETALSIDEAREA %.4f LAYER %s ;\n" % (side, layer))
            for layer, area in ant[name]["cut"]:
                o.write("    ANTENNAPARTIALCUTAREA %.4f LAYER %s ;\n" % (area, layer))
            if ga.get(name, 0) > 0:
                o.write("    ANTENNAGATEAREA %.4f ;\n" % ga[name])
            if da.get(name, 0) > 0:
                o.write("    ANTENNADIFFAREA %.4f ;\n" % da[name])
        for layer, r in p["shapes"]:       # each shape its own PORT (strongly connected)
            o.write("    PORT\n      LAYER %s ;\n        RECT %s ;\n    END\n"
                    % (layer, " ".join(f3(v) for v in r)))
        o.write("  END %s\n" % lefname(name))
    o.write("  OBS\n")
    nobs = 0
    for layer in LAYERS:
        holes = [r for p in pins.values() for (l, r) in p["shapes"] if l == layer]
        o.write("    LAYER %s ;\n" % layer)
        for r in subtract(obs_region(layer, W, H, extent), holes):
            o.write("      RECT %s ;\n" % " ".join(f3(v) for v in r))
            nobs += 1
    o.write("  END\nEND %s\n\nEND LIBRARY\n" % CELL)
    o.close()
    return nobs


def sortkey(n):
    b, i = busof(n)
    return (b, -1 if i is None else i)


def write_lib(path, W, H, pins, cpin, stamp, corner):
    cname, proc, temp, volt, k = corner
    o = open(path, "w")
    w = o.write
    w("/* %s__%s.lib -- ADC analog front end hard macro (%s).\n" % (CELL, cname, stamp))
    w("   Generated by analog/cadence/pv/macro/export_macro.sh; do not edit.\n")
    w("   Pin capacitance = gate (schematic) + wire (Quantus RC extraction).\n")
    if "outp" in pins:
        w("   clk -> outp/outn: the comparator latch. clk rising starts the decision\n")
        w("   and pulls ONE output low; clk falling resets both high. The delays are\n")
        w("   conservative estimates (typical: decision %.1f ns, reset %.1f ns; this\n" % (T_DECIDE, T_RESET))
        w("   corner x%.2f) pending the comparator characterisation; the SAR samples\n" % k)
        w("   the decision half a clock period later.\n")
    w("   The analog inputs (vinp/vinn, vp/vn): their capacitance is the switch\n")
    w("   and wiring only; the CDAC sampling capacitance is in the README.\n")
    if "latch_out" in pins:
        w("   clk -> latch_out (sar_macro*): %.1f / %.1f ns (rise / fall): Spectre on the\n" % T_LATCH[cname])
        w("   core's schematic at this corner with the inputs at a 0.9 V common mode,\n")
        w("   times 1.6 for extraction; not a sign-off characterisation. BELOW AN INPUT\n")
        w("   COMMON MODE OF ABOUT 0.8 V THE DECISION TAKES TENS OF NS, which this\n")
        w("   library cannot express: keep the inputs' common mode at 0.8 V or above.\n")
        if "lift<0>" in pins and re.sub(r"_r$", "", CELL) == "sar_macro_s":
            w("   LIFT (sar_macro_s): lift = 10 raises both top plates by vref/2 after `sample` falls;\n")
            w("   lift = 01 and 11 are the single-ended modes: the N plate is raised by vref/2 and\n")
            w("   stands still, the P array alone searches (in 11 from a quarter of vref higher), so\n")
            w("   the comparator works at vn + vref/2 and the code is 256 (vp - vn) / vref (plus 64\n")
            w("   in mode 11). lift is static while a conversion runs; it has no timing arc.\n")
        elif "lift<0>" in pins:
            w("   LIFT (%s): with lift = 01 or 1x both top plates are raised by vref/4 or\n" % re.sub(r"_r$", "", CELL))
            w("   vref/2 after `sample` falls, so the comparator works at the inputs' common mode\n")
            w("   plus that step: the 0.8 V above is then asked of the sum. lift is static while a\n")
            w("   conversion runs; it has no timing arc.\n")
        w("   Trim: the core's trima lowers the threshold on vp - vn (the opposite of\n")
        w("   sar_afe); with the tape-out branch's sarlogic connect .trima(trimb),\n")
        w("   .trimb(trima) at the macro. */\n")
    else:
        w("   */\n")
    w("library (%s__%s) {\n" % (CELL, cname))
    for a in ['technology (cmos) ;', 'delay_model : table_lookup ;', 'time_unit : "1ns" ;',
              'voltage_unit : "1V" ;', 'current_unit : "1mA" ;',
              'pulling_resistance_unit : "1kohm" ;', 'leakage_power_unit : "1nW" ;',
              'capacitive_load_unit (1, pf) ;', 'nom_process : %.1f ;' % proc,
              'nom_temperature : %.1f ;' % temp, 'nom_voltage : %.2f ;' % volt,
              'operating_conditions (%s) { process : %.1f ; temperature : %.1f ; voltage : %.2f ; }'
              % (cname, proc, temp, volt),
              'default_operating_conditions : %s ;' % cname,
              ] + ['voltage_map (%s, %.2f) ;' % (n, volt if SUPPLY_KIND[n] == "power" else 0.0)
                   for n in SUPPLY_NAMES] + [
              'input_threshold_pct_rise : 50 ;', 'input_threshold_pct_fall : 50 ;',
              'output_threshold_pct_rise : 50 ;', 'output_threshold_pct_fall : 50 ;',
              'slew_lower_threshold_pct_rise : 20 ;', 'slew_upper_threshold_pct_rise : 80 ;',
              'slew_lower_threshold_pct_fall : 20 ;', 'slew_upper_threshold_pct_fall : 80 ;',
              'slew_derate_from_library : 1.0 ;', 'default_max_transition : 1.5 ;']:
        w("  %s\n" % a)
    buses = {}
    for n in pins:
        b, i = busof(n)
        if i is not None:
            buses.setdefault(b, []).append(i)
    for b, idx in sorted(buses.items()):
        w("  type (%s_t) { base_type : array ; data_type : bit ; bit_width : %d ; "
          "bit_from : %d ; bit_to : 0 ; downto : true ; }\n" % (b, len(idx), max(idx)))
    w("  cell (%s) {\n    area : %.3f ;\n    is_macro_cell : true ;\n" % (CELL, W * H))
    w("    dont_touch : true ;\n    dont_use : true ;\n")
    for n in SUPPLY_NAMES:
        w("    pg_pin (%s) { pg_type : primary_%s ; voltage_name : %s ; }\n" % (n, SUPPLY_KIND[n], n))

    def pinbody(n, ind):
        p = pins[n]
        s = ""
        rel = "related_power_pin : %s ; related_ground_pin : %s ;" % (
            RELATED_POWER_PIN.get(re.sub(r"_r$", "", CELL), {}).get(n, RELATED_POWER[busof(n)[0]]), RELATED_GROUND)
        if p["dir"] == "output" and n == "latch_out":
            # the core's SR latch behind the comparator: latch_out takes the decision
            # (1 when vp > vn) after clk rises, and holds it while clk is low.
            # delays: T_LATCH (schematic-level, see its comment).
            s += "%sdirection : output ; max_capacitance : %.4f ; %s\n" % (ind, C_MAX, rel)
            s += ("%stiming () {\n%s  related_pin : \"clk\" ; timing_sense : non_unate ; "
                  "timing_type : rising_edge ;\n" % (ind, ind))
            for e, t in zip(("cell_rise", "cell_fall"), T_LATCH[cname]):
                s += "%s  %s (scalar) { values (\"%.3f\") ; }\n" % (ind, e, t)
            for e in ("rise_transition", "fall_transition"):
                s += "%s  %s (scalar) { values (\"%.3f\") ; }\n" % (ind, e, T_SLEW * k)
            s += "%s}\n" % ind
        elif p["dir"] == "output":
            s += "%sdirection : output ; max_capacitance : %.4f ; %s\n" % (ind, C_MAX, rel)
            s += ("%stiming () {\n%s  related_pin : \"clk\" ; timing_sense : negative_unate ; "
                  "timing_type : combinational ;\n" % (ind, ind))
            s += "%s  cell_fall (scalar) { values (\"%.3f\") ; }\n" % (ind, T_DECIDE * k)
            s += "%s  fall_transition (scalar) { values (\"%.3f\") ; }\n" % (ind, T_SLEW * k)
            s += "%s  cell_rise (scalar) { values (\"%.3f\") ; }\n" % (ind, T_RESET * k)
            s += "%s  rise_transition (scalar) { values (\"%.3f\") ; }\n%s}\n" % (ind, T_SLEW * k, ind)
        else:
            s += "%sdirection : input ; capacitance : %.5f ; %s\n" % (ind, cpin.get(n, 0.0), rel)
            if n == "clk":
                s += "%sclock : true ;\n" % ind
        return s

    for n in sorted(pins, key=sortkey):
        b, i = busof(n)
        if n in SUPPLY_NAMES or i is not None:
            continue
        w("    pin (%s) {\n%s    }\n" % (n, pinbody(n, "      ")))
    for b, idx in sorted(buses.items()):
        w("    bus (%s) {\n      bus_type : %s_t ;\n" % (b, b))
        for i in sorted(idx):
            n = "%s<%d>" % (b, i)
            w("      pin (%s[%d]) {\n%s      }\n" % (b, i, pinbody(n, "        ")))
        w("    }\n")
    w("  }\n}\n")
    o.close()


def write_v(path, pins, stamp):
    buses, scalars = {}, []
    for n in pins:
        b, i = busof(n)
        if i is None:
            scalars.append(n)
        else:
            buses.setdefault(b, []).append(i)
    order = ["vinp", "vinn", "vp", "vn", "sample", "clk", "ctlp", "ctln", "trima", "trimb", "outp", "outn",
             "latch_out"]
    names = [n for n in order if n in scalars or n in buses]
    names += sorted(n for n in list(scalars) + list(buses)
                    if n not in names and n not in SUPPLY_NAMES)
    o = open(path, "w")
    o.write("// %s.v -- port declaration of the %s hard macro (%s).\n" % (CELL, CELL, stamp))
    o.write("// Generated by analog/cadence/pv/macro/export_macro.sh; do not edit.\n")
    o.write("// Black box: no behaviour. Synthesis takes the cell from %s__<corner>.lib\n" % CELL)
    o.write("// (do not read this file into Genus: it would become an empty module). Behavioural\n")
    if "latch_out" in pins:
        o.write("// model: agriculture_soc_main/ADC/sim/sar_macro_model.v.\n")
        o.write("// TRIM SENSE: the core's trima loads its vn side, so raising trima LOWERS the\n")
        o.write("// threshold on vp - vn (the opposite of sar_afe). With the tape-out branch's\n")
        o.write("// sarlogic, connect .trima(<sarlogic trimb>), .trimb(<sarlogic trima>) here.\n")
    else:
        o.write("// model for AMS simulation: analog/cadence/sar_adc/sar_afe/verilogams.\n")
    o.write("(* blackbox *)\nmodule %s (\n" % CELL)
    o.write("`ifdef USE_POWER_PINS\n")
    for n, _, what in SUPPLIES:
        o.write("  inout  %-6s// %s\n" % (n + ",", what))
    o.write("`endif\n")
    lines = []
    for n in names:
        d = pins[n]["dir"] if n in pins else pins["%s<%d>" % (n, buses[n][0])]["dir"]
        kw = {"input": "input ", "output": "output"}.get(d, "inout ")
        rng = "[%d:0] " % max(buses[n]) if n in buses else ""
        lines.append("  %s %s%s" % (kw, rng, n))
    o.write(",\n".join(lines) + "\n);\nendmodule\n")
    o.close()


def write_cdl(src, dst, prefix):
    # continuation lines joined first: a subckt reference can sit alone on a
    # "+" line after a "/" that ends the line before
    text = re.sub(r"\n\+", " ", open(src).read())
    names = set(re.findall(r"^\.subckt\s+(\S+)", text, re.M | re.I)) - {CELL}
    for n in sorted(names, key=len, reverse=True):
        q = re.escape(n)
        text = re.sub(r"^(\.subckt\s+)%s(?=\s)" % q, r"\g<1>%s%s" % (prefix, n), text, flags=re.M | re.I)
        text = re.sub(r"^(\.ends\s+)%s(?=\s|$)" % q, r"\g<1>%s%s" % (prefix, n), text, flags=re.M | re.I)
        text = re.sub(r"(/\s*)%s(?=\s*$)" % q, r"\g<1>%s%s" % (prefix, n), text, flags=re.M)
    open(dst, "w").write(text)
    return len(names)


def main():
    global CELL
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--cell", default="sar_afe")
    ap.add_argument("--pins", required=True)
    ap.add_argument("--sch", required=True)
    ap.add_argument("--ant", required=True)
    ap.add_argument("--sch-top")
    ap.add_argument("--pex")
    ap.add_argument("--pex-top")
    ap.add_argument("--cdl")
    ap.add_argument("--prefix")
    ap.add_argument("--out", required=True)
    a = ap.parse_args()
    CELL = a.cell
    stamp = "generated %s" % datetime.date.today().isoformat()
    W, H, pins, extent = read_pins(a.pins)
    check_pins(pins)
    sch = read_spectre(a.sch)
    check_ports("the schematic netlist %s" % a.sch, sch[a.sch_top or CELL]["ports"], pins)
    ga, gw, da, cmim = areas(sch, a.sch_top or CELL)
    cw = {}
    if a.pex:
        pex = read_spectre(a.pex)
        check_ports("the extracted netlist %s" % a.pex, pex[a.pex_top or CELL]["ports"], pins)
        cw = wire_caps(pex, a.pex_top or CELL)
    if a.cdl:
        check_ports("the CDL netlist %s" % a.cdl, cdl_ports(a.cdl, CELL), pins)
    cpin = {n: ga.get(n, 0.0) * COX + 2 * gw.get(n, 0.0) * COV + cw.get(n, 0.0) for n in pins}
    ant = read_ant(a.ant)
    check_ant(ant, pins, ga, da)
    os.makedirs(a.out, exist_ok=True)
    nobs = write_lef(os.path.join(a.out, CELL + ".lef"), W, H, pins, ga, da, ant, stamp, extent)
    for layer in sorted(extent):
        print("OBS %s limited to %s (shapes %s)" % (layer, obs_region(layer, W, H, extent), extent[layer]))
    for corner in CORNERS:
        write_lib(os.path.join(a.out, "%s__%s.lib" % (CELL, corner[0])), W, H, pins, cpin, stamp, corner)
    write_v(os.path.join(a.out, CELL + ".v"), pins, stamp)
    if a.cdl:
        prefix = a.prefix or CELL + "__"
        n = write_cdl(a.cdl, os.path.join(a.out, CELL + ".cdl"), prefix)
        print("cdl: %d subckts prefixed %s" % (n, prefix))
    print("macro %s: %.3f x %.3f um, %d pins (%d shapes), %d OBS rects"
          % (CELL, W, H, len(pins), sum(len(p["shapes"]) for p in pins.values()), nobs))
    print("%-12s %-6s %-5s %10s %10s %10s %10s" % ("pin", "dir", "layer", "gate_um2", "diff_um2",
                                                   "wire_fF", "pin_fF"))
    for n in sorted(pins, key=sortkey):
        p = pins[n]
        print("%-12s %-6s %-5s %10.4f %10.4f %10.2f %10.2f" % (
            n, p["dir"][:6], p["shapes"][0][0], ga.get(n, 0.0), da.get(n, 0.0),
            cw.get(n, 0.0) * 1e3, cpin.get(n, 0.0) * 1e3))
    # side-area ratio of the macro's own metal on each gate, per layer (the
    # rule without diffusion on the net: 400, li1 75); a pin over the limit
    # needs the router's repair even before any wire is added
    print("%-12s %s" % ("pin", "side area / gate area inside the macro, per layer"))
    for n in sorted(pins, key=sortkey):
        if n in SUPPLY_NAMES or ant[n]["gate"] <= 0:
            continue
        r = [(layer, side / ant[n]["gate"]) for layer, _, side in ant[n]["metal"]]
        over = [layer for layer, v in r if v > (75.0 if layer == "li1" else 400.0) and ant[n]["diff"] <= 0]
        print("%-12s %s%s" % (n, "  ".join("%s %.0f" % x for x in r),
                              "   OVER THE LIMIT on %s without a diode" % ", ".join(over) if over else ""))
    for n in sorted(k for k in cmim if k.startswith("vtop")):
        print("CDAC top plate %s: %.3f pF of MIM capacitance (sampled through vin%s)"
              % (n, cmim[n], n[-1]))


if __name__ == "__main__":
    main()
