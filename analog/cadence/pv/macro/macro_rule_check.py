# macro_rule_check.py -- measures, on a macro GDS (flat), the two thick-oxide
# enclosure rules that macro_rule_shapes.py's rectangles are there for, and
# fails if either is broken:
#   - a thick-oxide p+ diffusion (diff under psdm and the thick-oxide marker,
#     in an n-well) lies at least 0.33 um inside its n-well on every side;
#   - a p+ tap under the thick-oxide marker lies at least 0.18 um inside it.
#
#   klayout -b -r macro_rule_check.py -rd gds=CELL.gds [-rd cell=CELL]
#
# Prints one line per rule with the count of shapes that break it and their
# boxes; exit status 1 if any does. Control: the GDS of sar_macro_hv as built
# before the rectangles existed gives 4 and 10.
import pya, sys
ly = pya.Layout(); ly.read(gds); um = ly.dbu
tc = ly.cell(cell) if 'cell' in globals() else ly.top_cells()[0]
U = lambda v: int(round(v / um))
def R(l, d):
    i = ly.find_layer(l, d)
    return pya.Region(tc.begin_shapes_rec(i)).merged() if i is not None else pya.Region()
NW = R(64, 20); DIFF = R(65, 20); TAP = R(65, 44); PSDM = R(94, 20); HVI = R(75, 20)
bad = 0
for name, shapes, cover, enc in (
        ("thick-oxide p+ diffusion inside its n-well by 0.33 um", (DIFF & PSDM & HVI & NW).merged(), NW, 0.33),
        ("p+ tap inside the thick-oxide marker by 0.18 um", ((TAP & PSDM) & HVI).merged(), HVI, 0.18)):
    fail = pya.Region()
    for p in shapes.each():
        if not (pya.Region(p).sized(U(enc), U(enc), 2) - cover).is_empty():
            fail.insert(p)
    print("RULE CHECK %s: %s: %d shapes, %d break it" % (tc.name, name, shapes.count(), fail.count()))
    for p in fail.each():
        print("   %s" % p.bbox().to_dtype(um))
    bad += fail.count()
print("RULE CHECK %s: %s" % (tc.name, "FAIL (%d)" % bad if bad else "PASS"))
sys.exit(1 if bad else 0)
