# klayout -b -r lvs_isolate_macros.py -rd gds=<in.gds> -rd out=<out.gds> [-rd top=<cell>]
#
# A copy of a chip GDS for our own LVS with the ADC macros at transistor level
# (run_lvs.sh --full adc), with the PDK's substrate-isolation marker, areaid.st
# (GDS 81/53, "localSub" in the Pegasus deck), drawn over each placed ADC macro
# (sar_macro..., sar_afe...; its placed outline). Nothing else changes.
#
# Why: the chip has two grounds on one p-substrate: vssd1 under the standard cells
# and vssd2 (the macros' vssa) under the macros, each with its own taps. The deck
# stamps the whole substrate from every tap, so both ground nets stamp one substrate
# net ("Stamping conflict in SCONNECT"); Pegasus gives the substrate to one of them,
# and every cell of the macros gets an extra pin (its devices' bulk) that the source
# has on vssa: a pin-count mismatch in every macro cell (build 2 of 8 Dec, both macro
# kinds). The deck cuts the substrate along the edge of areaid.st (a 5 nm donut), so
# with the marker over each macro the substrate under it is a region of its own,
# stamped by the macro's taps alone: what the macro's own LVS sees, and what the
# design intends (two grounds, joined only through the substrate's resistance).
#
# This copy is for LVS only: the marker is an identification layer, not a mask, and
# the GDS that is submitted does not get it. The macros found must be those the
# configuration names (../Cadence/scripts/config.tcl's adc_macros, per kind; or
# -rd expect=<macro>:<n>,... ; -rd expect=none for no expectation): a macro left
# without the marker would compare with the chip's other ground on its substrate.
# -rd control_skip=<k> is a CONTROL, not a use: the k-th macro found (0 first) is left
# WITHOUT the marker, so that its ground and the core's stamp one substrate; the LVS
# of that copy must show a stamping conflict and lvs_stamping.py must fail on it.
import os
import re
import sys
import pya

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(globals().get("__file__", "lvs_isolate_macros.py"))))
import adc_macros  # noqa: E402

ADC = re.compile(r"^(sar_afe|sar_macro)\w*$")
ly = pya.Layout()
ly.read(gds)
top = ly.cell(globals()["top"]) if "top" in globals() else ly.top_cell()
def die(msg):
    # (KLayout ends with status 0 on SystemExit("text"): print, then a number)
    print(msg)
    sys.stdout.flush()
    sys.exit(1)


if top is None:
    die("lvs_isolate_macros.py: no top cell")
li = ly.layer(81, 53)
n = 0
boxes = []
kinds = {}
it = top.begin_instances_rec()
while not it.at_end():
    c = ly.cell(it.inst_cell().cell_index())
    if ADC.match(c.name) and "__" not in c.name:
        b = c.bbox().transformed(it.trans() * it.inst_trans())
        if str(globals().get("control_skip", "")) == str(n):
            print("lvs_isolate_macros.py: CONTROL (control_skip=%d): %s at (%.3f, %.3f) is left WITHOUT the marker" % (n, c.name, b.left * ly.dbu, b.bottom * ly.dbu))
        else:
            top.shapes(li).insert(b)
        boxes.append("%s (%.3f, %.3f)-(%.3f, %.3f)" % (c.name, b.left * ly.dbu, b.bottom * ly.dbu, b.right * ly.dbu, b.top * ly.dbu))
        n += 1
        kinds[c.name] = kinds.get(c.name, 0) + 1
    it.next()
if n == 0:
    die("lvs_isolate_macros.py: no ADC macro (sar_macro*, sar_afe*) under %s" % top.name)
_e = globals().get("expect")
if _e != "none":
    try:
        want = adc_macros.parse_expect(_e) if _e else dict(adc_macros.kinds())
    except SystemExit as _x:
        die("lvs_isolate_macros.py: FAIL, no expectation: %s" % _x.code)
    if kinds != want:
        die("lvs_isolate_macros.py: FAIL, macros under %s: %s; expected %s (%s)" % (
            top.name, ", ".join("%s x%d" % kv for kv in sorted(kinds.items())),
            ", ".join("%s x%d" % kv for kv in sorted(want.items())), "-rd expect" if _e else adc_macros.source()))
opt = pya.SaveLayoutOptions()
opt.format = "GDS2"
opt.gds2_write_timestamps = False
ly.write(out, opt)
print("lvs_isolate_macros.py: areaid.st (81/53) over %d ADC macro(s) (%s): %s; written %s" % (
    n, "no expectation asked" if _e == "none" else ", ".join("%s x%d" % kv for kv in sorted(kinds.items())) + ", as expected",
    "; ".join(boxes), out))
