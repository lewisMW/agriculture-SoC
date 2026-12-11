# klayout -b -r cf_relabel_gds.py -rd gds=<in.gds> -rd out=<out.gds> [-rd cell=<macro>]
#
# Copy of a GDS for ChipFoundry's Magic/netgen LVS with the bus texts of the ADC
# macros changed from <n> to [n]. The macros' pin texts are written "ctln<7>"
# (Virtuoso style); the Verilog netlist and Magic's abstract of a macro need
# "ctln[7]", or the macro's bus pins do not match by name. Only text strings in the
# macros' top cells change: no shape, instance or other cell is touched.
#
# Which cells: every cell whose name is an ADC macro's (sar_afe..., sar_macro...;
# the same pattern as adc_macros.py) and has no "__" in it (a macro's subcells are
# named <macro>__<cell>). -rd cell=<name> relabels that one cell only. At least one
# cell must be found.
import re
import sys
import pya

ly = pya.Layout()
ly.read(gds)
if "cell" in dir():
    targets = [ly.cell(cell)]
    if targets[0] is None:
        print("cf_relabel_gds.py: FAIL, cell %s not found in %s" % (cell, gds))
        sys.exit(1)        # (KLayout ends with status 0 on SystemExit("text"))
else:
    pat = re.compile(r"^(sar_afe|sar_macro)\w*$")
    targets = [c for c in ly.each_cell() if pat.match(c.name) and "__" not in c.name]
    if not targets:
        print("cf_relabel_gds.py: FAIL, no ADC macro cell (sar_afe*, sar_macro*) in %s" % gds)
        sys.exit(1)
done = []
for c in targets:
    n = 0
    for li in ly.layer_indices():
        for s in c.shapes(li).each(pya.Shapes.STexts):
            t = s.text
            new = t.string.replace("<", "[").replace(">", "]")
            if new != t.string:
                t.string = new
                s.text = t
                n += 1
    done.append("%s %d" % (c.name, n))
opt = pya.SaveLayoutOptions()
opt.format = "GDS2"
opt.gds2_write_timestamps = False
ly.write(out, opt)
print("%s: texts relabelled per cell: %s; %d cells, top cells: %s" % (
    out, ", ".join(done), ly.cells(), ", ".join(x.name for x in ly.top_cells())))
