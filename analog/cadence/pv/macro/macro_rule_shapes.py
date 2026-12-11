#!/usr/bin/env python3
# macro_rule_shapes.py -- layout-rule shapes that a macro's OWN top cell adds over
# the cells below it. The cells below (the analog team's core and the design
# kit's generated device cells) stay exactly as they were drawn: this step only
# inserts rectangles into the top cell's structure of the GDS and leaves every
# other byte of the file as it was.
#
#   python3 macro_rule_shapes.py --cell CELL --src in.gds --dst out.gds
#   python3 macro_rule_shapes.py --cell CELL --src in.gds --list     (prints the rectangles)
#
# export_macro.sh runs it after gds_prefix.py for every cell in RULE_SHAPES; a
# cell without an entry is copied unchanged. macro_rule_check.py (KLayout)
# measures the two rules on the result and fails if either is still broken.
#
# Why (sar_macro_hv, the macro on the 5 V thick-oxide sampling switch): the
# design kit's 5 V device cells, as generated at their default settings, draw
#   - the p-FET's n-well 0.18 um beyond the p+ diffusion on the gate-end edge
#     (the foundry's rule for a thick-oxide p+ diffusion in its well: 0.33 um);
#   - the n-FET's p+ body tap with one edge on the thick-oxide marker's edge
#     (rule: the marker encloses the tap by 0.18 um).
# The rectangles below extend the well (64/20) by 0.15 um on that edge of each
# of the four p-FET wells and the thick-oxide marker (75/20) by 0.18 um past
# each of the ten taps. Mask geometry only: no gate, diffusion, contact or metal
# is added or covered anew, so no device and no net changes (LVS netlist, LEF,
# timing libraries and model are untouched).
#
# Coordinates: nm, frame of the UNMIRRORED macro (origin bottom-left), boxes
# (x1, y1, x2, y2). The mirrored cell CELL_r is the same layout reflected about
# the macro's vertical centre line: x -> W - x.
import argparse, struct, sys

W_NM = 293795                      # macro width (the LEF's SIZE x), for the mirrored cells
RULE_SHAPES = {
    "sar_macro_hv": {
        (64, 20): [                # n-well: 4 strips, 1.69 x 0.15 um
            (110335, 259425, 112025, 259575),
            (105795, 260005, 105945, 261695),
            (105795, 307705, 105945, 309395),
            (110335, 309825, 112025, 309975),
        ],
        (75, 20): [                # thick-oxide marker: 8 strips 0.18 x 1.69 um, 2 strips 3.16 x 0.18 um
            (93285, 264985, 94975, 265165),
            (104705, 266125, 104885, 267815),
            (91735, 266875, 91915, 268565),
            (104690, 268925, 104870, 270615),
            (89970, 272990, 93130, 273170),
            (89970, 296230, 93130, 296410),
            (104690, 298785, 104870, 300475),
            (91735, 300835, 91915, 302525),
            (104705, 301585, 104885, 303275),
            (93285, 304235, 94975, 304415),
        ],
    },
}

def shapes_for(cell):
    """{(layer, datatype): [boxes]} for a cell, or None if it has no entry."""
    if cell in RULE_SHAPES:
        return RULE_SHAPES[cell]
    if cell.endswith("_r") and cell[:-2] in RULE_SHAPES:
        return {ld: [(W_NM - x2, y1, W_NM - x1, y2) for (x1, y1, x2, y2) in bs]
                for ld, bs in RULE_SHAPES[cell[:-2]].items()}
    return None

BGNSTR, STRNAME, ENDSTR, UNITS = 0x05, 0x06, 0x07, 0x03
BOUNDARY, LAYER, DATATYPE, XY, ENDEL = 0x08, 0x0D, 0x0E, 0x10, 0x11

def records(buf):
    """Yields (offset, record type, payload) for every record of a GDS stream."""
    off = 0
    while off + 4 <= len(buf):
        n, rt = struct.unpack(">HB", buf[off:off + 3])
        if n < 4:
            break                  # padding after ENDLIB
        yield off, rt, buf[off + 4:off + n]
        off += n

def real8(b):
    """GDS 8-byte real."""
    m = int.from_bytes(b[1:], "big") / float(1 << 56)
    return (-1 if b[0] & 0x80 else 1) * m * 16.0 ** ((b[0] & 0x7F) - 64)

def boundary(layer, datatype, box, per_nm):
    x1, y1, x2, y2 = [int(round(v * per_nm)) for v in box]
    pts = [(x1, y1), (x1, y2), (x2, y2), (x2, y1), (x1, y1)]
    xy = b"".join(struct.pack(">ii", x, y) for x, y in pts)
    return (struct.pack(">HBB", 4, BOUNDARY, 0) + struct.pack(">HBBh", 6, LAYER, 2, layer)
            + struct.pack(">HBBh", 6, DATATYPE, 2, datatype) + struct.pack(">HBB", 4 + len(xy), XY, 3) + xy
            + struct.pack(">HBB", 4, ENDEL, 0))

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cell", required=True); ap.add_argument("--src", required=True)
    ap.add_argument("--dst"); ap.add_argument("--list", action="store_true")
    a = ap.parse_args()
    add = shapes_for(a.cell)
    buf = open(a.src, "rb").read()
    if a.list:
        for ld, bs in sorted((add or {}).items()):
            for b in bs:
                print("%s %d/%d (%.3f,%.3f;%.3f,%.3f)" % ((a.cell,) + ld + tuple(v / 1000.0 for v in b)))
        return 0
    if not a.dst:
        sys.exit("ERROR: --dst or --list")
    if add is None:
        open(a.dst, "wb").write(buf)
        print("RULE SHAPES %s: no entry, GDS copied unchanged" % a.cell)
        return 0
    per_nm = None; in_top = False; end_off = None; have = set(); cur = None; name = None
    for off, rt, pay in records(buf):
        if rt == UNITS:
            per_nm = 1e-9 / real8(pay[8:16])           # database units per nm
        elif rt == STRNAME:
            name = pay.rstrip(b"\0").decode(); in_top = (name == a.cell)
        elif rt == ENDSTR:
            if in_top:
                end_off = off
            in_top = False
        elif in_top:                                   # the top cell's own boundaries, to refuse a second run
            if rt == BOUNDARY: cur = {}
            elif cur is not None and rt == LAYER: cur["l"] = struct.unpack(">h", pay)[0]
            elif cur is not None and rt == DATATYPE: cur["d"] = struct.unpack(">h", pay)[0]
            elif cur is not None and rt == XY: cur["xy"] = pay
            elif rt == ENDEL:
                if cur and "xy" in cur: have.add((cur.get("l"), cur.get("d"), cur["xy"]))
                cur = None
    if per_nm is None or end_off is None:
        sys.exit("ERROR: %s: no structure %s (or no UNITS record)" % (a.src, a.cell))
    if abs(per_nm - round(per_nm)) > 1e-9 and abs(1 / per_nm - round(1 / per_nm)) > 1e-9:
        sys.exit("ERROR: %s: database unit is not a whole fraction or multiple of 1 nm" % a.src)
    new = b""; n = 0
    for ld, bs in sorted(add.items()):
        for b in bs:
            rec = boundary(ld[0], ld[1], b, per_nm)
            xy = rec[20:-4]
            if (ld[0], ld[1], xy) in have:
                sys.exit("ERROR: %s: the top cell already holds %d/%d %s: rule shapes are added once" % (a.src, ld[0], ld[1], b))
            new += rec; n += 1
    out = buf[:end_off] + new + buf[end_off:]
    open(a.dst, "wb").write(out)
    print("RULE SHAPES %s: %d rectangles (%s) inserted at the end of the top cell's structure, %d bytes; "
          "every other byte of the stream unchanged"
          % (a.cell, n, ", ".join("%d on %d/%d" % (len(bs), ld[0], ld[1]) for ld, bs in sorted(add.items())), len(new)))
    return 0

if __name__ == "__main__":
    sys.exit(main())
