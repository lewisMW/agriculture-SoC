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
# the GDS that is submitted does not get it. At least one macro must be found.
import re
import pya

ADC = re.compile(r"^(sar_afe|sar_macro)\w*$")
ly = pya.Layout()
ly.read(gds)
top = ly.cell(globals()["top"]) if "top" in globals() else ly.top_cell()
if top is None:
    raise SystemExit("lvs_isolate_macros.py: no top cell")
li = ly.layer(81, 53)
n = 0
boxes = []
it = top.begin_instances_rec()
while not it.at_end():
    c = ly.cell(it.inst_cell().cell_index())
    if ADC.match(c.name) and "__" not in c.name:
        b = c.bbox().transformed(it.trans() * it.inst_trans())
        top.shapes(li).insert(b)
        boxes.append("%s (%.3f, %.3f)-(%.3f, %.3f)" % (c.name, b.left * ly.dbu, b.bottom * ly.dbu, b.right * ly.dbu, b.top * ly.dbu))
        n += 1
    it.next()
if n == 0:
    raise SystemExit("lvs_isolate_macros.py: no ADC macro (sar_macro*, sar_afe*) under %s" % top.name)
opt = pya.SaveLayoutOptions()
opt.format = "GDS2"
opt.gds2_write_timestamps = False
ly.write(out, opt)
print("lvs_isolate_macros.py: areaid.st (81/53) over %d ADC macro(s): %s; written %s" % (n, "; ".join(boxes), out))
