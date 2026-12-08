# check_views.py -- do the hand-off views of a sar_afe macro variant agree
# with each other and with the supply table of export_macro.py?
#
#   klayout -b -r check_views.py -rd dir=<views dir> [-rd cells="sar_afe sar_afe_r sar_afe_b"]
#
# For each cell it reads CELL.lef, every CELL__<corner>.lib, CELL.v, CELL.cdl
# and CELL.gds and compares:
#   - the pin names of all five (bus bits expanded);
#   - the directions (LEF DIRECTION, liberty direction, the stub's port
#     declarations, the CDL's *.PININFO);
#   - the supplies: LEF USE POWER/GROUND, liberty pg_pin and voltage_map, the
#     stub's USE_POWER_PINS ports and the CDL's bidirectional pins must all be
#     the SUPPLIES of export_macro.py, and no other pin may be bidirectional;
#   - liberty related_power_pin / related_ground_pin of every signal pin:
#     as RELATED_POWER / RELATED_GROUND of export_macro.py say;
#   - the GDS: top cell name, its outline against the LEF's SIZE, and the
#     labels of the top cell: every label names a pin and sits inside a LEF
#     port of that pin on the same layer, and every LEF port has its label.
# Prints one line per cell and every disagreement; exit status 1 if any.
import os
import re
import sys

import pya

sys.dont_write_bytecode = True     # no __pycache__ next to the scripts
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import export_macro as em    # noqa: E402  (the supply table)

GDS_METAL = {67: "li1", 68: "met1", 69: "met2", 70: "met3", 71: "met4", 72: "met5"}
PIN_DATATYPES = (16, 5)      # pin and label purposes of the metal layers


def bits(name, hi, lo=0):
    return ["%s<%d>" % (name, i) for i in range(lo, hi + 1)]


def read_lef(path):
    pins, size, cur, layer = {}, None, None, None
    for line in open(path):
        w = line.split()
        if not w:
            continue
        if w[0] == "SIZE":
            size = (float(w[1]), float(w[3]))
        elif w[0] == "PIN":
            cur = re.sub(r"\[(\d+)\]$", r"<\1>", w[1])
            pins[cur] = {"dir": None, "use": None, "ports": []}
        elif w[0] == "OBS":
            cur = None
        elif cur and w[0] == "DIRECTION":
            pins[cur]["dir"] = {"INPUT": "input", "OUTPUT": "output", "INOUT": "inout"}[w[1]]
        elif cur and w[0] == "USE":
            pins[cur]["use"] = w[1]
        elif cur and w[0] == "LAYER":
            layer = w[1]
        elif cur and w[0] == "RECT":
            pins[cur]["ports"].append((layer, tuple(float(v) for v in w[1:5])))
    return size, pins


def read_lib(path):
    text = open(path).read()
    pg = dict(re.findall(r"pg_pin \((\w+)\) \{ pg_type : primary_(\w+) ;", text))
    vmap = {n: float(v) for n, v in re.findall(r"voltage_map \((\w+), ([0-9.]+)\)", text)}
    pins = {}
    for name, body in re.findall(r"pin \(([\w\[\]]+)\) \{\n(.*?)\n", text):
        d = re.search(r"direction : (\w+) ;", body)
        rp = re.search(r"related_power_pin : (\w+) ;", body)
        rg = re.search(r"related_ground_pin : (\w+) ;", body)
        pins[re.sub(r"\[(\d+)\]$", r"<\1>", name)] = {
            "dir": d.group(1) if d else None, "power": rp.group(1) if rp else None,
            "ground": rg.group(1) if rg else None}
    return pg, vmap, pins


def read_v(path, cell):
    text = re.sub(r"//[^\n]*", "", open(path).read())
    m = re.search(r"module\s+%s\s*\((.*?)\);" % re.escape(cell), text, re.S)
    if not m:
        return None, None
    body = m.group(1)
    pw = re.search(r"`ifdef USE_POWER_PINS(.*?)`endif", body, re.S)
    supplies = re.findall(r"inout\s+(\w+)", pw.group(1)) if pw else []
    rest = body.replace(pw.group(0), "") if pw else body
    pins = {}
    for d, hi, name in re.findall(r"(input|output|inout)\s+(?:\[(\d+):0\]\s+)?(\w+)", rest):
        for n in (bits(name, int(hi)) if hi else [name]):
            pins[n] = d
    return supplies, pins


def read_cdl(path, cell):
    ports = em.cdl_ports(path, cell)
    info, on = {}, False
    for line in open(path):
        w = line.split()
        if len(w) > 1 and w[0].lower() == ".subckt":
            on = w[1] == cell
        elif on and w and w[0] == "*.PININFO":
            for t in w[1:]:
                n, d = t.rsplit(":", 1)
                info[n] = {"I": "input", "O": "output", "B": "inout"}.get(d, d)
        elif on and w and w[0].lower() == ".ends":
            on = False
    return ports, info


def read_gds(path):
    ly = pya.Layout()
    ly.read(path)
    tops = ly.top_cells()
    top = tops[0]
    dbu = ly.dbu
    labels = []
    for li in ly.layer_indexes():
        info = ly.get_info(li)
        for s in top.shapes(li).each(pya.Shapes.STexts):
            labels.append((s.text.string, info.layer, info.datatype, s.text.x * dbu, s.text.y * dbu))
    b = top.bbox()
    return [c.name for c in tops], (b.left * dbu, b.bottom * dbu, b.right * dbu, b.top * dbu), labels


def check(d, cell):
    err = []
    want_sup = {n: k for n, k, _ in em.SUPPLIES}
    size, lef = read_lef(os.path.join(d, cell + ".lef"))
    names = set(lef)
    signals = names - set(want_sup)

    # LEF against the supply table
    for n, k in want_sup.items():
        if n not in lef:
            err.append("LEF: no supply pin %s" % n)
        elif lef[n]["use"] != k.upper() or lef[n]["dir"] != "inout":
            err.append("LEF: %s is %s/%s, not INOUT/%s" % (n, lef[n]["dir"], lef[n]["use"], k.upper()))
    for n in sorted(signals):
        if lef[n]["use"] != "SIGNAL" or lef[n]["dir"] not in ("input", "output"):
            err.append("LEF: %s is %s/%s: a signal pin must be INPUT or OUTPUT, USE SIGNAL"
                       % (n, lef[n]["dir"], lef[n]["use"]))

    # liberty, every corner
    libs = sorted(f for f in os.listdir(d) if f.startswith(cell + "__") and f.endswith(".lib"))
    if not libs:
        err.append("no %s__<corner>.lib" % cell)
    for f in libs:
        pg, vmap, pins = read_lib(os.path.join(d, f))
        if pg != want_sup:
            err.append("%s: pg_pins %s, not %s" % (f, pg, want_sup))
        if set(vmap) != set(want_sup) or any((vmap[n] > 0) != (want_sup[n] == "power") for n in vmap if n in want_sup):
            err.append("%s: voltage_map %s does not fit the supplies" % (f, vmap))
        if set(pins) != signals:
            err.append("%s: pins differ from the LEF's signal pins: %s" % (f, sorted(set(pins) ^ signals)))
        for n in sorted(set(pins) & signals):
            p = pins[n]
            if p["dir"] != lef[n]["dir"]:
                err.append("%s: %s is %s, LEF says %s" % (f, n, p["dir"], lef[n]["dir"]))
            # by bus, unless export_macro.py names the pin itself for this macro (RELATED_POWER_PIN)
            want_pw = em.RELATED_POWER_PIN.get(re.sub(r"_r$", "", cell), {}).get(n, em.RELATED_POWER.get(em.busof(n)[0]))
            if p["power"] != want_pw or p["ground"] != em.RELATED_GROUND:
                err.append("%s: %s has related pins %s/%s, expected %s/%s" % (
                    f, n, p["power"], p["ground"], want_pw, em.RELATED_GROUND))

    # Verilog stub
    vsup, vpins = read_v(os.path.join(d, cell + ".v"), cell)
    if vpins is None:
        err.append("%s.v: no module %s" % (cell, cell))
    else:
        if vsup != list(want_sup):
            err.append("%s.v: USE_POWER_PINS ports %s, not %s" % (cell, vsup, list(want_sup)))
        if set(vpins) != signals:
            err.append("%s.v: ports differ from the LEF's signal pins: %s" % (cell, sorted(set(vpins) ^ signals)))
        for n in sorted(set(vpins) & signals):
            if vpins[n] != lef[n]["dir"]:
                err.append("%s.v: %s is %s, LEF says %s" % (cell, n, vpins[n], lef[n]["dir"]))

    # CDL
    ports, info = read_cdl(os.path.join(d, cell + ".cdl"), cell)
    if set(ports) != names:
        err.append("%s.cdl: ports differ from the LEF's pins: %s" % (cell, sorted(set(ports) ^ names)))
    for n in sorted(set(info) & names):
        if info[n] != lef[n]["dir"]:
            err.append("%s.cdl: %s is %s, LEF says %s" % (cell, n, info[n], lef[n]["dir"]))
    if set(info) != set(ports):
        err.append("%s.cdl: *.PININFO does not cover the ports: %s" % (cell, sorted(set(info) ^ set(ports))))

    # GDS
    tops, bbox, labels = read_gds(os.path.join(d, cell + ".gds"))
    if tops != [cell]:
        err.append("%s.gds: top cells %s" % (cell, tops))
    if size is None or any(abs(a - b) > 1e-6 for a, b in zip(bbox, (0.0, 0.0) + size)):
        err.append("%s.gds: bbox %s, LEF SIZE %s" % (cell, bbox, size))
    seen = set()
    for text, layer, dt, x, y in labels:
        lname = GDS_METAL.get(layer)
        if lname is None or dt not in PIN_DATATYPES:
            err.append("%s.gds: label %s on %d/%d, not a metal pin layer" % (cell, text, layer, dt))
            continue
        if text not in lef:
            err.append("%s.gds: label %s (%s at %.3f, %.3f) is not a LEF pin" % (cell, text, lname, x, y))
            continue
        hit = [i for i, (l, r) in enumerate(lef[text]["ports"])
               if l == lname and r[0] <= x <= r[2] and r[1] <= y <= r[3]]
        if not hit:
            err.append("%s.gds: label %s (%s at %.3f, %.3f) is not inside a LEF port of that pin"
                       % (cell, text, lname, x, y))
        seen.update((text, i) for i in hit)
    for n in sorted(names):
        for i, (l, r) in enumerate(lef[n]["ports"]):
            if (n, i) not in seen:
                err.append("%s.gds: no label %s in the LEF port %s %s" % (cell, n, l, r))

    nports = sum(len(p["ports"]) for p in lef.values())
    print("%-10s %s: %d pins (%d signal, supplies %s), %d ports, %d libs, %d GDS labels%s" % (
        cell, "AGREE" if not err else "DISAGREE", len(names), len(signals),
        " ".join(n for n in want_sup if n in lef), nports, len(libs), len(labels),
        "" if not err else ", %d problems" % len(err)))
    for e in err:
        print("    " + e)
    return not err


d = globals().get("dir", ".")
cells = globals().get("cells", "sar_afe sar_afe_r sar_afe_b").split()
ok = [check(d, c) for c in cells]
sys.exit(0 if all(ok) else 1)
