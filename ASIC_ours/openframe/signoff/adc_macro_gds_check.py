# =====================================================================
# adc_macro_gds_check.py -- the ADC macros as they are placed in a merged chip GDS:
#
#   klayout -b -r adc_macro_gds_check.py -rd gds=<chip GDS> [-rd top=<cell>] [-rd out=<report>]
#           [-rd min_gap=<um>]
#
# For every ADC macro cell (sar_macro..., sar_afe...; not a <macro>__<cell> subcell):
#   1. fill blocks: GDS 65/98 to 72/98 (diffusion, poly, li1, met1 to met5) each present
#      in the cell, with its area. A fill tool that honours those layers keeps its fill
#      off the capacitor arrays and the comparator; a missing one lets it in (8 Dec: the
#      new macros lacked the poly block, 66/98, until the macro branch's 248c561).
#      The older obstruction layers (22/24, 33/24, 62/24, 105/52, 107/24, 112/4, 117/4)
#      are listed, not required.
#   2. names: every cell under it is named <macro>__<name>, and no cell under one macro
#      kind is under another, so the kinds share no definition in the merged GDS.
#   3. placements: every placement's box, and the gap between any two macros at least
#      min_gap um (default 1): two macros must not abut, or their facing edge pins touch
#      (the two-macro LVS rule, analog/cadence/pv/README.md).
# Exit status 0 only if all three hold for every macro (ADC_MACRO_GDS: PASS).
# =====================================================================
import re
import sys

import pya

ADC = re.compile(r"^(sar_afe|sar_macro)\w*$")
BLOCKS = [(65, 98, "diff"), (66, 98, "poly"), (67, 98, "li1"), (68, 98, "met1"), (69, 98, "met2"),
          (70, 98, "met3"), (71, 98, "met4"), (72, 98, "met5")]
OLD = [(22, 24), (33, 24), (62, 24), (105, 52), (107, 24), (112, 4), (117, 4)]
GDS_IN = globals().get("gds")
OUT = globals().get("out")
TOPNAME = globals().get("top")
MIN_GAP = float(globals().get("min_gap", 1.0))
lines = []


def say(s=""):
    lines.append(s)
    print(s)


def main():
    if not GDS_IN:
        sys.exit("adc_macro_gds_check.py: -rd gds=<file> needed")
    ly = pya.Layout()
    ly.read(GDS_IN)
    dbu = ly.dbu
    top = ly.cell(TOPNAME) if TOPNAME else ly.top_cell()
    say("adc_macro_gds_check.py: %s, top %s" % (GDS_IN, top.name))
    fails = 0
    cells = [c for c in ly.each_cell() if ADC.match(c.name) and "__" not in c.name]
    if not cells:
        say("ADC_MACRO_GDS: FAIL -- no ADC macro cell in the GDS")
        return 1
    owner = {}
    for c in cells:
        say("%s:" % c.name)
        # 1. fill blocks
        have = []
        for gl, gd, what in BLOCKS:
            li = ly.find_layer(gl, gd)
            a = pya.Region(c.begin_shapes_rec(li)).area() * dbu * dbu if li is not None else 0.0
            have.append("%d/%d %s %.0f um2" % (gl, gd, what, a))
            if a <= 0:
                say("  FAIL fill block %d/%d (%s) missing" % (gl, gd, what)); fails += 1
        old = []
        for gl, gd in OLD:
            li = ly.find_layer(gl, gd)
            a = pya.Region(c.begin_shapes_rec(li)).area() * dbu * dbu if li is not None else 0.0
            old.append("%d/%d %.0f" % (gl, gd, a))
        say("  fill blocks: " + ", ".join(have))
        say("  older obstruction layers (listed): " + ", ".join(old))
        # 2. names
        bad = []
        for ci in c.called_cells():
            sub = ly.cell(ci)
            if not sub.name.startswith(c.name + "__"):
                bad.append(sub.name)
            owner.setdefault(sub.name, set()).add(c.name)
        if bad:
            say("  FAIL %d cell(s) under it not named %s__...: %s" % (len(bad), c.name, " ".join(sorted(bad)[:8]))); fails += 1
        else:
            say("  names: all %d cells under it are %s__..." % (len(list(c.called_cells())), c.name))
    shared = sorted(n for n, o in owner.items() if len(o) > 1)
    if shared:
        say("FAIL cells under more than one macro kind: %s" % " ".join(shared[:8])); fails += 1
    # 3. placements
    boxes = []
    it = top.begin_instances_rec()
    while not it.at_end():
        c = ly.cell(it.inst_cell().cell_index())
        if ADC.match(c.name) and "__" not in c.name:
            t = it.trans() * it.inst_trans()
            boxes.append((c.name, c.bbox().transformed(t)))
        it.next()
    boxes.sort(key=lambda b: (b[1].left, b[1].bottom))
    say("placements: %d" % len(boxes))
    for n, b in boxes:
        say("  %-16s (%.3f, %.3f)-(%.3f, %.3f) um" % (n, b.left * dbu, b.bottom * dbu, b.right * dbu, b.top * dbu))
    for i in range(len(boxes)):
        for j in range(i + 1, len(boxes)):
            a, b = boxes[i][1], boxes[j][1]
            dx = max(b.left - a.right, a.left - b.right, 0) * dbu
            dy = max(b.bottom - a.top, a.bottom - b.top, 0) * dbu
            gap = (dx * dx + dy * dy) ** 0.5
            if gap < MIN_GAP:
                say("  FAIL %s and %s are %.3f um apart (at least %.1f um)" % (boxes[i][0], boxes[j][0], gap, MIN_GAP)); fails += 1
    if len(boxes) > 1:
        gaps = []
        for i in range(len(boxes) - 1):
            a, b = boxes[i][1], boxes[i + 1][1]
            gaps.append("%.1f" % (max(b.left - a.right, 0) * dbu))
        say("  horizontal gaps between neighbours (um): %s" % ", ".join(gaps))
    say("ADC_MACRO_GDS: %s (%d failure(s); %d macro cell(s), %d placement(s))" % (
        "PASS" if fails == 0 else "FAIL", fails, len(cells), len(boxes)))
    return 0 if fails == 0 else 1


rc = 1
try:
    rc = main()
finally:
    if OUT:
        open(OUT, "w").write("\n".join(lines) + "\n")
if rc:
    sys.exit(rc)
