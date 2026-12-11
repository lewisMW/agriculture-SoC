# =====================================================================
# macro_xor_check.py -- is every hard macro in a merged chip GDS, shape for
# shape, the macro that was delivered?
#
#   klayout -b -r macro_xor_check.py -rd gds=<chip GDS> -rd macros=<dir or .gds>[,<dir or .gds>...]
#           [-rd require=<cell>[,<cell>...]] [-rd ref=<dir>[,<dir>...]] [-rd ref_expect=<json>]
#           [-rd out=<report>] [-rd selftest=1]
#
# The chain's macro check (adc_macro_gds_check.py) compares names, fill-block
# layers and placements, no geometry: a stale or edited macro GDS passed it.
# This step compares geometry:
#   1. every cell of the chip GDS that has a delivered GDS (a file <cell>.gds
#      in one of the `macros` directories, searched two levels deep, or a
#      .gds named there) is flattened and compared with the delivered file's
#      top cell, layer by layer, on every layer either of them has: polygons
#      and area only in the chip, and only in the delivered file. Labels
#      (layer, text, position) are compared the same way. Any difference fails.
#   2. every chip cell named like an ADC macro (sar_macro..., sar_afe...,
#      not a <macro>__<cell> subcell) and every cell named in `require`
#      must have a delivered GDS and be placed at least once; otherwise fails.
#   3. with `ref` (the macro directories of an earlier build): each delivered
#      macro is also compared with the earlier build's file of the same name
#      and the difference is printed by layer (count, area), so a build's
#      record says exactly what changed in each macro. With `ref_expect`, a
#      JSON file {"<cell>": {"<layer>/<datatype>": [polygons, area_um2], ...}},
#      the difference must be exactly that (and nothing removed), or it fails;
#      a cell absent from the file must be unchanged.
#
# -rd selftest=1 is the control: it plants a 1 x 1 um box on met1 inside the
# first compared macro of the chip layout (in memory; no file is written),
# repeats the comparison and passes only if exactly that box is reported.
# Exit status 0 only on MACRO_XOR: PASS (or SELFTEST: PASS).
# =====================================================================
import json
import os
import re
import sys

import pya

ADC = re.compile(r"^(sar_afe|sar_macro)\w*$")
G = globals()
GDS_IN = G.get("gds"); MACROS = G.get("macros")
if not GDS_IN or not MACROS:
    print("usage: klayout -b -r macro_xor_check.py -rd gds=<chip GDS> -rd macros=<dir or .gds>[,...] "
          "[-rd require=<cells>] [-rd ref=<dirs>] [-rd ref_expect=<json>] [-rd out=<report>] [-rd selftest=1]")
    sys.exit(2)
REQUIRE = [c for c in str(G.get("require", "")).split(",") if c]
SELFTEST = str(G.get("selftest", "0")) not in ("0", "", "false")
# the options are read here, once: the script's own variables live in the same table
OUT = G.get("out"); TOP = G.get("top"); REF = G.get("ref"); REF_EXPECT = G.get("ref_expect")
lines = []


def say(s):
    print(s)
    lines.append(s)


def find_gds(spec):
    """{cell name: path} for every <cell>.gds named in, or up to two levels below, the listed places."""
    found = {}
    for place in [p for p in str(spec).split(",") if p]:
        if os.path.isfile(place):
            found.setdefault(os.path.basename(place)[:-4], place)
            continue
        for sub in [""] + sorted(os.listdir(place)) if os.path.isdir(place) else []:
            d = os.path.join(place, sub)
            if not os.path.isdir(d):
                continue
            for f in sorted(os.listdir(d)):
                if f.endswith(".gds"):
                    found.setdefault(f[:-4], os.path.join(d, f))
    return found


def flat(layout, cell):
    """{(layer, datatype): merged flat region} and the set of labels of a cell with everything below it."""
    reg = {}
    labels = set()
    for li in layout.layer_indexes():
        info = layout.get_info(li)
        it = cell.begin_shapes_rec(li)
        r = pya.Region(it)
        if not r.is_empty():
            reg[(info.layer, info.datatype)] = r.merged()
        it = cell.begin_shapes_rec(li)
        it.shape_flags = pya.Shapes.STexts
        while not it.at_end():
            t = it.shape().text.transformed(it.trans())
            labels.add((info.layer, info.datatype, t.string, t.x, t.y))
            it.next()
    return reg, labels


def compare(name_a, a, name_b, b, um):
    """Per-layer difference of two (regions, labels); returns (list of lines, {layer: (n_only_a, area, n_only_b, area)})."""
    out = []
    diff = {}
    for ld in sorted(set(a[0]) | set(b[0])):
        ra = a[0].get(ld, pya.Region()); rb = b[0].get(ld, pya.Region())
        oa = ra - rb; ob = rb - ra
        if oa.is_empty() and ob.is_empty():
            continue
        diff["%d/%d" % ld] = (oa.count(), oa.area() * um * um, ob.count(), ob.area() * um * um)
        out.append("    %d/%d: only in %s %d polygons %.6f um2; only in %s %d polygons %.6f um2"
                   % (ld[0], ld[1], name_a, oa.count(), oa.area() * um * um, name_b, ob.count(), ob.area() * um * um))
        for nm, r in ((name_a, oa), (name_b, ob)):
            for p in list(r.each())[:5]:
                out.append("        %s: %s" % (nm, p.bbox().to_dtype(um)))
    la = a[1] - b[1]; lb = b[1] - a[1]
    if la or lb:
        diff["labels"] = (len(la), 0.0, len(lb), 0.0)
        out.append("    labels: only in %s %d; only in %s %d" % (name_a, len(la), name_b, len(lb)))
        for nm, s in ((name_a, la), (name_b, lb)):
            for t in sorted(s)[:5]:
                out.append("        %s: %d/%d \"%s\" at (%.3f, %.3f)" % (nm, t[0], t[1], t[2], t[3] * um, t[4] * um))
    return out, diff


def placements(layout, top, cell):
    """How many times a cell is placed under top (through the hierarchy)."""
    cache = {}

    def count(ci):
        if ci == cell.cell_index():
            return 1
        if ci not in cache:
            n = 0
            for inst in layout.cell(ci).each_inst():
                n += inst.size() * count(inst.cell_index)
            cache[ci] = n
        return cache[ci]
    return count(top.cell_index())


def run(chip, top, delivered, plant=None):
    """Compares every chip cell that has a delivered GDS. Returns (failures, per-cell differences, compared names)."""
    um = chip.dbu
    fails = 0
    diffs = {}
    names = sorted(n for n in delivered if chip.cell(n) is not None)
    wanted = sorted(set([c.name for c in chip.each_cell() if ADC.match(c.name) and "__" not in c.name] + REQUIRE))
    for n in wanted:
        if n not in delivered:
            say("  %s: in the chip (or required) but NO delivered GDS was found: FAIL" % n); fails += 1
        elif chip.cell(n) is None:
            say("  %s: required but not in the chip GDS: FAIL" % n); fails += 1
    for n in names:
        cell = chip.cell(n)
        npl = 1 if cell.cell_index() == top.cell_index() else placements(chip, top, cell)
        ref = pya.Layout(); ref.read(delivered[n])
        rc = ref.cell(n)
        if rc is None:
            say("  %s: %s has no cell of that name: FAIL" % (n, delivered[n])); fails += 1
            continue
        if abs(ref.dbu - um) > 1e-12:
            say("  %s: database unit %g in the chip, %g delivered: FAIL" % (n, um, ref.dbu)); fails += 1
            continue
        a = flat(chip, cell); b = flat(ref, rc)
        if plant and plant[0] == n:
            a[0][plant[1]] = (a[0].get(plant[1], pya.Region()) + pya.Region(plant[2])).merged()
        out, d = compare("chip", a, "delivered", b, um)
        diffs[n] = d
        nlay = len(set(a[0]) | set(b[0]))
        if npl < 1:
            say("  %s: defined in the chip GDS but placed 0 times: FAIL" % n); fails += 1
        if d:
            say("  %s: %d placement(s), %d layers, %d labels: DIFFERS from %s on %d layer(s): FAIL"
                % (n, npl, nlay, len(b[1]), delivered[n], len(d)))
            for s in out:
                say(s)
            fails += 1
        else:
            say("  %s: %d placement(s), %d layers, %d labels: identical to %s" % (n, npl, nlay, len(b[1]), delivered[n]))
    if not names:
        say("  no cell of the chip GDS has a delivered GDS: FAIL"); fails += 1
    return fails, diffs, names


delivered = find_gds(MACROS)
chip = pya.Layout(); chip.read(GDS_IN)
tops = chip.top_cells()
top = chip.cell(TOP) if TOP else max(tops, key=lambda c: c.bbox().area())
say("MACRO_XOR: %s (top %s) against %d delivered GDS under %s" % (GDS_IN, top.name, len(delivered), MACROS))
fails, diffs, names = run(chip, top, delivered)

if SELFTEST:
    if fails or not names:
        say("SELFTEST: needs a chip that passes first: FAIL"); sys.exit(1)
    n = names[0]
    bb = chip.cell(n).bbox()
    side = int(round(1.0 / chip.dbu))
    met1 = (68, 20)
    mreg = flat(chip, chip.cell(n))[0].get(met1, pya.Region())
    box = None
    y = bb.bottom + side
    while box is None and y + side < bb.top:          # a spot of the macro without met1
        x = bb.left + side
        while x + side < bb.right:
            cand = pya.Box(x, y, x + side, y + side)
            if (mreg & pya.Region(cand.enlarged(side, side))).is_empty():
                box = cand
                break
            x += 7 * side
        y += 7 * side
    if box is None:
        say("SELFTEST: no met1-free 3 x 3 um spot in %s: FAIL" % n); sys.exit(1)
    say("SELFTEST: a %s box planted on %d/%d in %s (in memory)" % (box.to_dtype(chip.dbu), met1[0], met1[1], n))
    f2, d2, _ = run(chip, top, delivered, plant=(n, met1, box))
    got = d2.get(n, {})
    ok = f2 == 1 and list(got) == ["68/20"] and got["68/20"][0] == 1 and abs(got["68/20"][1] - 1.0) < 1e-9 and got["68/20"][2] == 0
    say("SELFTEST: %s (the planted box %s)" % ("PASS" if ok else "FAIL", "was reported, alone" if ok else "was NOT reported as the one difference"))
    if OUT:
        open(OUT, "w").write("\n".join(lines) + "\n")
    sys.exit(0 if ok else 1)

if REF:
    earlier = find_gds(REF)
    expect = json.load(open(REF_EXPECT)) if REF_EXPECT else None
    say("CHANGE against the earlier build's macros (%s):" % REF)
    for n in names:
        if n not in earlier:
            say("  %s: no earlier GDS (a new macro)" % n)
            if expect is not None and n not in expect:
                say("  %s: not in the expected-change table: FAIL" % n); fails += 1
            continue
        new = pya.Layout(); new.read(delivered[n]); old = pya.Layout(); old.read(earlier[n])
        out, d = compare("delivered", flat(new, new.cell(n)), "earlier", flat(old, old.cell(n)), new.dbu)
        say("  %s: %s" % (n, "unchanged" if not d else "changed on %d layer(s)" % len(d)))
        for s in out:
            say(s)
        if expect is not None:
            want = expect.get(n, {})
            good = set(d) == set(want) and all(d[k][0] == want[k][0] and abs(d[k][1] - want[k][1]) < 1e-6 and d[k][2] == 0 for k in d)
            say("  %s: the change %s the expected one%s" % (n, "IS" if good else "is NOT", "" if good else ": FAIL"))
            fails += 0 if good else 1

say("MACRO_XOR: %s" % ("PASS" if not fails else "FAIL (%d)" % fails))
if OUT:
    open(OUT, "w").write("\n".join(lines) + "\n")
sys.exit(0 if not fails else 1)
