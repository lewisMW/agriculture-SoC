# =====================================================================
# tap_distance_check.py -- the open design kit's latch-up tap-distance rules,
# measured on a macro GDS or on named cells of a chip GDS:
#
#   klayout -b -r tap_distance_check.py -rd gds=<GDS> [-rd cells=<regexp>] [-rd limit=<um>]
#           [-rd known=<cell>:<n>[,<cell>:<n>...]] [-rd out=<report>] [-rd selftest=1]
#
#   LU.2  every n+ diffusion outside an n-well lies within `limit` (15 um)
#         of a contacted p+ substrate tap;
#   LU.3  every p+ diffusion in an n-well lies within `limit` of a contacted
#         n+ tap of the SAME well.
#
# No rule deck of the sign-off chain or of the shuttle codes these; the open
# layout tool's full rule set does (its check is an optional step that was
# never run), but it leaves diode diffusions out. This script counts them:
# a diffusion is n+ or p+ by its implant, whatever device it belongs to.
#
# Each cell matching `cells` (default: the GDS's top cell) is checked flat,
# by itself. Distance is measured as the layout tool does: the tap grown by
# `limit` with square corners must cover the diffusion. Reported per cell:
# the source/drain pieces (diffusion without the gates) with a part beyond the
# limit, their area beyond it, the whole diffusions they belong to, the worst
# distance (found by growing the taps until everything is covered, to 0.005 um)
# and the first boxes.
#
# `known` states the pieces a cell is known to have (the team's two ADC
# macros: 504 decoupling-finger ends each, at 15.85 um); the cell then passes
# only with EXACTLY that count, so both a new far diffusion and a silent
# change of the known ones fail. Exit status 0 only on TAP_DISTANCE: PASS.
#
# -rd selftest=1 is the control (no file needed): an n+ diffusion reaching
# 20 um from its tap must be reported and one reaching 14 um must not; the
# same for a p+ diffusion in a well; a tap without a contact does not count;
# a tap in another well does not count.
# =====================================================================
import re
import sys

import pya

G = globals()
LIMIT = float(G.get("limit", 15.0))
# the options are read here, once: the script's own variables live in the same table
GDS_IN = G.get("gds"); CELLS = G.get("cells"); KNOWN = str(G.get("known", "")); OUT = G.get("out")
SELFTEST = str(G.get("selftest", "0")) not in ("0", "", "false")
lines = []


def say(s):
    print(s)
    lines.append(s)


def check(layout, cell, limit):
    """Returns (LU.2 far pieces, LU.3 far pieces) as lists of (region beyond, whole count, worst distance)."""
    um = layout.dbu
    U = lambda v: int(round(v / um))

    def R(l, d):
        i = layout.find_layer(l, d)
        return pya.Region(cell.begin_shapes_rec(i)).merged() if i is not None else pya.Region()
    nw = R(64, 20); diff = R(65, 20); tap = R(65, 44); poly = R(66, 20); licon = R(66, 44)
    nsdm = R(93, 44); psdm = R(94, 20)
    ctap = tap.interacting(licon)                        # only a contacted tap ties anything
    res = {}
    # LU.2: n+ diffusion outside wells against p+ taps outside wells
    nd = ((diff & nsdm) - nw).merged(); ptap = ((ctap & psdm) - nw).merged()
    res["LU.2"] = far(nd, poly, [(nd, ptap)], limit, um)
    # LU.3: p+ diffusion in a well against the n+ taps of that well
    pd = ((diff & psdm) & nw).merged(); ntap = ((ctap & nsdm) & nw).merged()
    pairs = []
    if not pd.is_empty():
        for w in nw.interacting(pd).each():
            wr = pya.Region(w)
            pairs.append((pd & wr, ntap & wr))
    res["LU.3"] = far(pd, poly, pairs, limit, um)
    return res, (nd.count(), ptap.count(), pd.count(), ntap.count())


def far(alld, poly, pairs, limit, um):
    U = lambda v: int(round(v / um))
    beyond = pya.Region()
    for d, t in pairs:
        beyond += d - t.sized(U(limit), U(limit), 2)
    beyond = beyond.merged()
    pieces = (beyond - poly).merged()                    # source/drain pieces, as the layout tool counts them
    whole = alld.interacting(beyond) if not beyond.is_empty() else pya.Region()
    worst = None
    if not beyond.is_empty():                            # grow the taps until all is covered
        lo, hi = limit, limit
        def left(v):
            r = pya.Region()
            for d, t in pairs:
                r += d - t.sized(U(v), U(v), 2)
            return not r.is_empty()
        untapped = any(t.is_empty() and not d.is_empty() for d, t in pairs)
        if untapped:
            worst = float("inf")
        else:
            while left(hi) and hi < 4000:
                hi *= 2
            while hi - lo > 0.005:
                mid = (lo + hi) / 2.0
                if left(mid): lo = mid
                else: hi = mid
            worst = round(hi / 0.005) * 0.005
    return pieces, beyond, whole, worst


def report(name, res, counts, limit, um, known):
    bad = 0
    say("%s: n+ diffusions outside wells %d, contacted substrate taps %d; p+ diffusions in wells %d, contacted well taps %d"
        % (name, counts[0], counts[1], counts[2], counts[3]))
    total = 0
    for rule in ("LU.2", "LU.3"):
        pieces, beyond, whole, worst = res[rule]
        n = pieces.count(); total += n
        if n == 0 and beyond.is_empty():
            say("  %s: every diffusion within %.2f um of a tap" % (rule, limit))
            continue
        say("  %s: %d source/drain pieces beyond %.2f um (%.3f um2 of diffusion beyond it, gates included) in %d diffusions; worst distance %s um"
            % (rule, n, limit, beyond.area() * um * um, whole.count(), "no tap at all" if worst == float("inf") else "%.3f" % worst))
        for p in list(beyond.each())[:8]:
            say("      %s" % p.bbox().to_dtype(um))
    if known is None:
        ok = total == 0
        say("  %s: %s" % (name, "PASS" if ok else "FAIL (%d pieces)" % total))
    else:
        ok = total == known
        say("  %s: %s (%d pieces, known %d)" % (name, "PASS: exactly the known pieces" if ok else "FAIL", total, known))
    return ok


def run_controls():
    ly = pya.Layout(); ly.dbu = 0.001
    c = ly.create_cell("CTL")
    L = lambda l, d: ly.layer(l, d)
    def box(l, d, x1, y1, x2, y2):
        c.shapes(L(l, d)).insert(pya.DBox(x1, y1, x2, y2))
    def tapat(x, y, n, contact=True):                    # 0.5 x 0.5 um tap, licon in the middle
        box(65, 44, x, y, x + 0.5, y + 0.5); box(94 if not n else 93, 20 if not n else 44, x - 0.2, y - 0.2, x + 0.7, y + 0.7)
        if contact: box(66, 44, x + 0.165, y + 0.165, x + 0.335, y + 0.335)
    def diffat(x1, y1, x2, y2, n):
        box(65, 20, x1, y1, x2, y2); box(93 if n else 94, 44 if n else 20, x1 - 0.2, y1 - 0.2, x2 + 0.2, y2 + 0.2)
    cases = []
    # A: n+ strip from 1 um to 20 um right of a contacted p-tap: must fail LU.2 (worst 20)
    tapat(0, 0, False); diffat(1.5, 0, 20.5, 0.5, True); cases.append(("n+ reaching 20 um", pya.DBox(1.5, 0, 20.5, 0.5), "LU.2", True))
    # B: n+ strip reaching 14 um: must pass
    tapat(0, 100, False); diffat(1.5, 100, 14.5, 100.5, True); cases.append(("n+ reaching 14 um", pya.DBox(1.5, 100, 14.5, 100.5), "LU.2", False))
    # C: n+ 5 um from a tap WITHOUT a contact (nearest contacted tap is 100 um away): must fail
    tapat(0, 200, False, contact=False); diffat(1.5, 200, 5.5, 200.5, True); cases.append(("n+ beside an uncontacted tap", pya.DBox(1.5, 200, 5.5, 200.5), "LU.2", True))
    # D: p+ in a well reaching 20 um from the well's contacted n-tap: must fail LU.3
    box(64, 20, -1, 299, 22, 302); tapat(0, 300, True); diffat(1.5, 300, 20.5, 300.5, False); cases.append(("p+ reaching 20 um in its well", pya.DBox(1.5, 300, 20.5, 300.5), "LU.3", True))
    # E: p+ in a well reaching 14 um: must pass
    box(64, 20, -1, 399, 22, 402); tapat(0, 400, True); diffat(1.5, 400, 14.5, 400.5, False); cases.append(("p+ reaching 14 um in its well", pya.DBox(1.5, 400, 14.5, 400.5), "LU.3", False))
    # F: p+ in a well with NO tap of its own, 2 um from another well's tap: must fail LU.3
    box(64, 20, -1, 499, 3, 502); tapat(0, 500, True); box(64, 20, 5, 499, 9, 502); diffat(6, 500, 8, 500.5, False)
    cases.append(("p+ in a well without its own tap", pya.DBox(6, 500, 8, 500.5), "LU.3", True))
    res, counts = check(ly, c, LIMIT)
    ok = True
    for name, b, rule, must in cases:
        hit = not (res[rule][1] & pya.Region(b.to_itype(ly.dbu))).is_empty()
        good = hit == must
        ok = ok and good
        say("  control %-36s %s: %s (%s)" % (name, rule, "reported" if hit else "not reported", "as it must" if good else "WRONG"))
    w = res["LU.2"][3]
    say("  worst LU.2 distance over the controls: %s (C's nearest contacted tap is 100 um away)" % w)
    say("SELFTEST: %s" % ("PASS" if ok else "FAIL"))
    return ok


if SELFTEST:
    sys.exit(0 if run_controls() else 1)
if not GDS_IN:
    print("usage: klayout -b -r tap_distance_check.py -rd gds=<GDS> [-rd cells=<regexp>] [-rd limit=<um>] "
          "[-rd known=<cell>:<n>,...] [-rd out=<report>] [-rd selftest=1]")
    sys.exit(2)
ly = pya.Layout(); ly.read(GDS_IN)
known = dict((k, int(v)) for k, v in (kv.split(":") for kv in KNOWN.split(",") if kv))
if CELLS:
    rx = re.compile(CELLS)
    todo = sorted((c for c in ly.each_cell() if rx.match(c.name)), key=lambda c: c.name)
else:
    todo = [max(ly.top_cells(), key=lambda c: c.bbox().area())]
say("TAP_DISTANCE: %s, limit %.2f um, %d cell(s)" % (GDS_IN, LIMIT, len(todo)))
allok = bool(todo)
for c in todo:
    res, counts = check(ly, c, LIMIT)
    allok = report(c.name, res, counts, LIMIT, ly.dbu, known.get(c.name)) and allok
say("TAP_DISTANCE: %s" % ("PASS" if allok else "FAIL"))
if OUT:
    open(OUT, "w").write("\n".join(lines) + "\n")
sys.exit(0 if allok else 1)
