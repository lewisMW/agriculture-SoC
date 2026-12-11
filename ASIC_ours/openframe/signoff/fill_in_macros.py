# =====================================================================
# fill_in_macros.py -- the fill that lies inside the ADC macros' boxes in a FILLED chip GDS:
#
#   klayout -b -r fill_in_macros.py -rd gds=<top>.filled.gds [-rd top=<cell>] [-rd out=<report>]
#           [-rd expect=<macro>:<n>,...|none]
#
# The DRC of the filled layout says whether the fill broke a rule. It cannot say whether fill
# lies where a macro's builder forbade it, or whether fill made a device, as long as no rule
# is broken; and the chip's LVS runs on the layout BEFORE fill. So, for every placement of an
# ADC macro (sar_macro..., sar_afe...) under the top cell, with the fill tool's shapes (GDS
# 65/99 to 72/99: diffusion, poly, li1, met1 to met5; the poly/diffusion fill cells are on
# the same layers) and the macro's fill blocks (65/98 to 72/98):
#   1. NO fill shape under a fill block of its own layer. A fill tool that honours the
#      blocks leaves none; one there means the block was not read (a missing layer in the
#      fill's control file, a macro streamed without its block layers).
#   2. NO NEW DEVICE: no fill poly over drawn diffusion (65/20) and no drawn poly (66/20)
#      over fill diffusion inside the macro's box. (Fill poly over FILL diffusion is the
#      foundry's own poly/diffusion fill cell and is not counted.)
#   3. reported, not judged: per layer, the fill shapes inside the macro's box that lie
#      under no block (a macro blocks its sensitive part, not its whole outline), and the
#      part of the box that is blocked on met4 and not on met5 with the met5 fill over it
#      (sar_macro_z's three sampling switches: its builder decided that met5 fill may lie
#      over them). A macro whose blocks leave gates uncovered (sar_macro_g's lift row) shows
#      here as diffusion and poly fill beside them; 2. is what must hold there. A place a
#      macro's builder has named (PLACES, below: sar_macro_g's lift row, the window of its
#      thin-oxide gates under no fill block) gets a line of its own: where it is on the
#      chip, the drawn gates in it, the fill in it by layer and the new devices in it.
#   4. the count: the placements per macro kind are those the configuration names
#      (adc_macros.py, as adc_macro_gds_check.py; -rd expect=none states no expectation):
#      a macro the check did not find was not checked.
# Only the layers named above are read, so that a filled chip (1 to 2 GB) fits in a few GB.
# Exit status 0 only if 1., 2. and 4. hold for every placement (FILL_IN_MACROS: PASS).
# =====================================================================
import os
import re
import sys

import pya

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(globals().get("__file__", "fill_in_macros.py"))))
import adc_macros  # noqa: E402  (config.tcl's ADC macros, one place)

ADC = re.compile(r"^(sar_afe|sar_macro)\w*$")
LAYERS = [(65, "diff"), (66, "poly"), (67, "li1"), (68, "met1"), (69, "met2"), (70, "met3"), (71, "met4"), (72, "met5")]
BLOCK, FILL, DRAWN = 98, 99, 20
# places named by a macro's builder, in um from the macro cell's own origin: (what, x1, y1, x2, y2)
PLACES = {"sar_macro_g": ("the lift row: thin-oxide gates under no fill block", 213.9, 143.6, 279.0, 425.7),
          "sar_macro_g_r": ("the lift row: thin-oxide gates under no fill block", 14.8, 143.6, 79.9, 425.7),
          # (sar_macro_zg: the zero on the lift's core: the same row at the same place)
          "sar_macro_zg": ("the lift row: thin-oxide gates under no fill block", 213.9, 143.6, 279.0, 425.7),
          "sar_macro_zg_r": ("the lift row: thin-oxide gates under no fill block", 14.8, 143.6, 79.9, 425.7),
          # (sar_macro_zg2: sar_macro_zg's revision, the lift row at the same place in the same outline; every
          # other gate of it under the block of diffusion to met5: its builder's blocks report)
          "sar_macro_zg2": ("the lift row: thin-oxide gates under no fill block", 213.9, 143.6, 279.0, 425.7),
          "sar_macro_zg2_r": ("the lift row: thin-oxide gates under no fill block", 14.8, 143.6, 79.9, 425.7),
          # (sar_macro_zg4: sar_macro_zg2 with the comparator's pair grown inside the comparator's own
          # row, which is under the blocks; the lift row and the outline unchanged: its builder names
          # zg2's windows)
          "sar_macro_zg4": ("the lift row: thin-oxide gates under no fill block", 213.9, 143.6, 279.0, 425.7),
          "sar_macro_zg4_r": ("the lift row: thin-oxide gates under no fill block", 14.8, 143.6, 79.9, 425.7)}
GDS_IN = globals().get("gds")
OUT = globals().get("out")
TOPNAME = globals().get("top")
EXPECT = globals().get("expect")
lines = []


def say(s=""):
    lines.append(s)
    print(s)


def main():
    if not GDS_IN:
        sys.exit("fill_in_macros.py: -rd gds=<file> needed")
    ly = pya.Layout()
    opt = pya.LoadLayoutOptions()
    lm = pya.LayerMap()
    for gl, _ in LAYERS:
        for gd in (BLOCK, FILL):
            lm.map(pya.LayerInfo(gl, gd), ly.layer(gl, gd))
    for gl in (65, 66):
        lm.map(pya.LayerInfo(gl, DRAWN), ly.layer(gl, DRAWN))
    opt.layer_map = lm
    opt.create_other_layers = False
    ly.read(GDS_IN, opt)
    dbu = ly.dbu
    top = ly.cell(TOPNAME) if TOPNAME else ly.top_cell()
    say("fill_in_macros.py: %s, top %s" % (GDS_IN, top.name))
    um2 = dbu * dbu

    def region(gl, gd, box):
        li = ly.find_layer(gl, gd)
        if li is None:
            return pya.Region()
        r = pya.Region(top.begin_shapes_rec_overlapping(li, box))
        r.merged_semantics = True
        return (r & pya.Region(box)).merged()

    nfill = 0
    for gl, _ in LAYERS:
        li = ly.find_layer(gl, FILL)
        if li is not None:
            it = top.begin_shapes_rec(li)
            if not it.at_end():
                nfill += 1
    if nfill == 0:
        say("FILL_IN_MACROS: FAIL -- no fill shape on any of %s in this GDS: it is not a filled layout" % ", ".join("%d/%d" % (gl, FILL) for gl, _ in LAYERS))
        return 1
    boxes = []
    it = top.begin_instances_rec()
    while not it.at_end():
        c = ly.cell(it.inst_cell().cell_index())
        # (the fill deck mirrors the chip's hierarchy in cells named <cell>_FILL: those are fill, not macros)
        if ADC.match(c.name) and "__" not in c.name and not c.name.endswith("_FILL"):
            tr = it.trans() * it.inst_trans()
            boxes.append((c.name, c.bbox().transformed(tr), tr))
        it.next()
    boxes.sort(key=lambda b: (b[1].left, b[1].bottom))
    if not boxes:
        say("FILL_IN_MACROS: FAIL -- no ADC macro placed under %s" % top.name)
        return 1
    fails = 0
    tot_under = tot_gate = 0
    for k, (name, box, tr) in enumerate(boxes):
        say("macro %d: %s, the box of its diffusion, poly and fill blocks (%.3f, %.3f)-(%.3f, %.3f) um" % (k, name, box.left * dbu, box.bottom * dbu, box.right * dbu, box.top * dbu))
        blk, fil = {}, {}
        for gl, what in LAYERS:
            blk[what] = region(gl, BLOCK, box)
            fil[what] = region(gl, FILL, box)
            if blk[what].is_empty():
                say("  FAIL no fill block %d/%d (%s) in this placement's box" % (gl, BLOCK, what)); fails += 1
        row = []
        for gl, what in LAYERS:
            under = fil[what] & blk[what]
            free = fil[what] - blk[what]
            n_under = under.count()
            row.append("%s %d (%.1f um2)" % (what, free.count(), free.area() * um2))
            if n_under:
                tot_under += n_under
                fails += 1
                b = under.bbox()
                say("  FAIL %s: %d piece(s) of fill, %.2f um2, UNDER the macro's %d/%d fill block (within (%.3f, %.3f)-(%.3f, %.3f) um)" % (
                    what, n_under, under.area() * um2, gl, BLOCK, b.left * dbu, b.bottom * dbu, b.right * dbu, b.top * dbu))
        say("  blocked (um2): " + ", ".join("%s %.0f" % (what, blk[what].area() * um2) for _, what in LAYERS))
        say("  fill under a block of its own layer: %s" % ("none" if not any((fil[w] & blk[w]).count() for _, w in LAYERS) else "see FAIL above"))
        say("  fill in the box under no block, pieces (area): " + ", ".join(row))
        # 2. no new device
        ddiff, dpoly = region(65, DRAWN, box), region(66, DRAWN, box)
        g1 = fil["poly"] & ddiff
        g2 = dpoly & fil["diff"]
        for what, g in (("fill poly over the layout's diffusion", g1), ("the layout's poly over fill diffusion", g2)):
            if g.count():
                tot_gate += g.count()
                fails += 1
                b = g.bbox()
                say("  FAIL a NEW DEVICE: %s in %d place(s), %.3f um2 (within (%.3f, %.3f)-(%.3f, %.3f) um)" % (
                    what, g.count(), g.area() * um2, b.left * dbu, b.bottom * dbu, b.right * dbu, b.top * dbu))
        say("  new devices (fill poly over drawn diffusion, drawn poly over fill diffusion): %d, %d; drawn diffusion %.0f um2, drawn poly %.0f um2 in the box" % (
            g1.count(), g2.count(), ddiff.area() * um2, dpoly.area() * um2))
        # 3. blocked on met4 and not on met5, and the met5 fill there
        z = (blk["met4"] - blk["met5"]).merged()
        if not z.is_empty():
            f5 = fil["met5"] & z
            say("  blocked on met4 and NOT on met5: %.0f um2 in %d piece(s); met5 fill over it: %d piece(s), %.1f um2 (reported: the macro's builder leaves met5 free there)" % (
                z.area() * um2, z.count(), f5.count(), f5.area() * um2))
        # the part of the box with drawn gates under no diffusion or poly block
        gates = (dpoly & ddiff)
        open_gates = gates - (blk["diff"] & blk["poly"])
        say("  drawn gates under no diffusion-and-poly block: %d of %d (diffusion and poly fill may lie beside those: the two counts of new devices are what must be 0 there)" % (
            open_gates.count(), gates.count()))
        if name in PLACES:
            what, x1, y1, x2, y2 = PLACES[name]
            wb = pya.Box(int(round(x1 / dbu)), int(round(y1 / dbu)), int(round(x2 / dbu)), int(round(y2 / dbu))).transformed(tr)
            wr = pya.Region(wb)
            say("  named place, %s (x %.1f to %.1f, y %.1f to %.1f um from the macro's origin = chip (%.1f, %.1f)-(%.1f, %.1f) um): %d drawn gate(s) in it; fill in it, pieces: %s; new devices in it: %d" % (
                what, x1, x2, y1, y2, wb.left * dbu, wb.bottom * dbu, wb.right * dbu, wb.top * dbu, (gates & wr).count(),
                ", ".join("%s %d" % (w, (fil[w] & wr).count()) for _, w in LAYERS), ((g1 + g2) & wr).count()))
    # 4. the count per kind against the configuration
    found = {}
    for n, _, _ in boxes:
        found[n] = found.get(n, 0) + 1
    ftxt = ", ".join("%s x%d" % kv for kv in sorted(found.items())) or "none"
    if EXPECT == "none":
        etxt = "no expectation"
        say("count: no expectation (expect=none); found %s" % ftxt)
    else:
        want = adc_macros.parse_expect(EXPECT) if EXPECT else dict(adc_macros.kinds())
        etxt = "%d expected: %s, from %s" % (sum(want.values()), ", ".join("%s x%d" % kv for kv in sorted(want.items())),
                                             "-rd expect" if EXPECT else adc_macros.source())
        if found != want:
            say("FAIL count: found %s; %s" % (ftxt, etxt)); fails += 1
        else:
            say("count: %s; found the same" % etxt)
    say("FILL_IN_MACROS: %s (%d failure(s); %d placement(s); %d piece(s) of fill under a fill block of their layer; %d new device(s); %s)" % (
        "PASS" if fails == 0 else "FAIL", fails, len(boxes), tot_under, tot_gate, etxt))
    return 0 if fails == 0 else 1


rc = 1
try:
    rc = main()
except SystemExit as _e:
    # KLayout ends with status 0 on sys.exit("text") (also adc_macros.py's): a message is a failure
    if _e.code is None or isinstance(_e.code, int):
        rc = _e.code or 0
    else:
        say(str(_e.code))
        say("FILL_IN_MACROS: FAIL (stopped: see the line above)")
        rc = 1
finally:
    if OUT:
        open(OUT, "w").write("\n".join(lines) + "\n")
if rc:
    sys.exit(rc)
