# dffram_antenna_lef.py -- antenna data of the memory blocks' pins, measured from their
# layout, as a LEF of our own that the flow reads after the blocks' own LEFs.
#
#   klayout -b -r dffram_antenna_lef.py -rd dffram=<OL-DFFRAM directory> \
#       -rd tlef=<technology LEF (THICKNESS per metal)> -rd out=<LEF to write> \
#       [-rd macros=DFFRAM512x32,DFFRAM256x32,DFFRAM128x32] [-rd report=<text file>]
#       [-rd dffram512=<directory of the RELEASED 512-word block>]
# With dffram512 the LEF and GDS of DFFRAM512x32 are taken from that directory (the
# release, tag DFFRAM512x32-v1.0.1, as ../../fetch_dffram.sh puts it beside the
# repository's copy; config.tcl's of_dffram512 release) and the file says so; the
# flow then reads ../inputs/antenna/dffram_antenna_release512.lef, written this way,
# in place of dffram_antenna.lef.
#
# Why: the pre-hardened DFFRAM blocks' LEFs give each pin a gate (and some a diffusion)
# area but no partial metal areas, so the router and check_process_antenna count only
# our routing on a net into a block. The block's own metal from its pin to its gate is
# part of the same net at the same etch step. On build 6 two of our routes into
# DFFRAM128x32 data pins were at 531 and 593 against 400 (no diffusion) by the layout,
# and three into the instruction memory over our limit, while Innovus saw them clean.
#
# What: for every signal pin of each block, at each metal etch step from the pin's
# layer up (the block's lower layers join our route only through the pin, so they do not
# add to it), the block's own metal of that layer on the pin's net, as connected at
# that step (layers up to it, with the cut above it): its side area (perimeter x the
# technology LEF's THICKNESS, as Innovus measures our routing) and its top area, less
# the pin's own shape (the router's wire lands on it and Innovus counts that), and
# the area of the cut layer above it. Written as ANTENNAPARTIALMETALSIDEAREA,
# ANTENNAPARTIALMETALAREA and ANTENNAPARTIALCUTAREA lines in a copy of each block's
# LEF, after the pin's own antenna lines. The LEF's gate and diffusion areas are totals
# over every layer; where less is connected at the pin's own layer, the smaller value
# is written (safe at every layer). Both are reported beside the LEF's values.
# Layout model as Magic's "model partial": gate = poly over diff; diffusion = diff
# outside poly, and tap.
import os, re, sys, time
import pya

T0 = time.time()
DFF = globals()["dffram"]
TLEF = globals()["tlef"]
OUT = globals()["out"]
MACROS = globals().get("macros", "DFFRAM512x32,DFFRAM256x32,DFFRAM128x32").split(",")
DFF512 = globals().get("dffram512", "")
REPORT = globals().get("report", "")
GDSL = dict(diff=(65, 20), tap=(65, 44), poly=(66, 20), licon=(66, 44), li1=(67, 20), mcon=(67, 44),
            met1=(68, 20), via1=(68, 44), met2=(69, 20), via2=(69, 44), met3=(70, 20), via3=(70, 44),
            met4=(71, 20), via4=(71, 44), met5=(72, 20))
METALS = ["met1", "met2", "met3", "met4", "met5"]
CUT_BELOW = dict(met1="mcon", met2="via1", met3="via2", met4="via3", met5="via4")
CUT_ABOVE = dict(met1="via1", met2="via2", met3="via3", met4="via4")
LEF_CUT = dict(via1="via", via2="via2", via3="via3", via4="via4")   # the tlef's cut layer names
rep = []
def say(s):
    rep.append(s); print(s); sys.stdout.flush()

# metal thickness per layer, from the technology LEF
thick = {}
cur = None
for line in open(TLEF):
    m = re.match(r"\s*LAYER\s+(\S+)\s*$", line)
    if m: cur = m.group(1); continue
    m = re.match(r"\s*THICKNESS\s+([0-9.]+)\s*;", line)
    if m and cur in METALS: thick[cur] = float(m.group(1))
for mt in METALS:
    if mt not in thick: raise SystemExit("dffram_antenna_lef.py: no THICKNESS for %s in %s" % (mt, TLEF))
say("dffram_antenna_lef.py: thickness from %s: %s" % (TLEF, ", ".join("%s %g" % (k, thick[k]) for k in METALS)))

def parse_lef(text, macro):
    """pins of <macro>: name -> dict(use, dir, ports [(layer, [x1,y1,x2,y2])], span (start, end) of the PIN block)"""
    pins = {}
    mb = re.search(r"^MACRO %s\s*$" % re.escape(macro), text, re.M)
    if not mb: raise SystemExit("no MACRO %s" % macro)
    me = re.search(r"^END %s\s*$" % re.escape(macro), text[mb.end():], re.M)
    body0 = mb.end(); body1 = mb.end() + me.start()
    for pm in re.finditer(r"^(\s*)PIN (\S+)\s*$", text[body0:body1], re.M):
        name = pm.group(2)
        start = body0 + pm.start()
        em = re.search(r"^\s*END %s\s*$" % re.escape(name), text[start:body1], re.M)
        end = start + em.end()
        blk = text[start:end]
        use = (re.search(r"USE (\S+)", blk) or [None, "SIGNAL"])[1]
        dr = (re.search(r"DIRECTION (\S+)", blk) or [None, "?"])[1]
        ports = []; lay = None
        for l in blk.splitlines():
            m = re.match(r"\s*LAYER (\S+)", l)
            if m: lay = m.group(1); continue
            m = re.match(r"\s*RECT ([-0-9.]+) ([-0-9.]+) ([-0-9.]+) ([-0-9.]+)", l)
            if m and lay: ports.append((lay, [float(v) for v in m.groups()]))
        gate = re.search(r"ANTENNAGATEAREA ([0-9.]+)", blk); diff = re.search(r"ANTENNADIFFAREA ([0-9.]+)", blk)
        pins[name] = dict(use=use, dir=dr, ports=ports, span=(start, end),
                          gate=float(gate.group(1)) if gate else None, diff=float(diff.group(1)) if diff else None)
    return pins

def extract(ly, top, stage):
    """flat connectivity of the block up to metal <stage> and the cut above it"""
    l2n = pya.LayoutToNetlist(pya.RecursiveShapeIterator(ly, top, []))
    lay = {}
    def mk(n):
        li = ly.find_layer(*GDSL[n])
        lay[n] = l2n.make_layer(li, n) if li is not None else l2n.make_layer(n)
    for n in ("diff", "tap", "poly", "licon", "li1", "mcon"): mk(n)
    k = METALS.index(stage)
    for mt in METALS[:k + 1]:
        mk(mt)
        if mt != "met1": mk(CUT_BELOW[mt])
    above = CUT_ABOVE.get(stage)
    if above: mk(above)
    gate = lay["diff"] & lay["poly"]; sd = (lay["diff"] - lay["poly"]) + lay["tap"]
    l2n.register(gate, "gate"); l2n.register(sd, "sd"); lay["gate"] = gate; lay["sd"] = sd
    for n in ("poly", "gate", "sd", "licon", "li1", "mcon"): l2n.connect(lay[n])
    l2n.connect(lay["poly"], gate); l2n.connect(lay["licon"], lay["poly"]); l2n.connect(lay["licon"], sd)
    l2n.connect(lay["licon"], lay["li1"]); l2n.connect(lay["mcon"], lay["li1"])
    lower = "li1"
    for mt in METALS[:k + 1]:
        cut = "mcon" if mt == "met1" else CUT_BELOW[mt]
        l2n.connect(lay[mt]); l2n.connect(lay[cut]); l2n.connect(lay[cut], lay[lower]); l2n.connect(lay[cut], lay[mt])
        lower = mt
    if above: l2n.connect(lay[above]); l2n.connect(lay[above], lay[stage])
    l2n.extract_netlist()
    return l2n, lay, above

out_lef = []
changed = []
for macro in MACROS:
    src = DFF512 if (DFF512 and macro == "DFFRAM512x32") else DFF
    lef_path = os.path.join(src, "layout", "lef", macro + ".lef")
    gds_path = os.path.join(src, "layout", "gds", macro + ".gds")
    text = open(lef_path).read()
    pins = parse_lef(text, macro)
    sig = [p for p in sorted(pins) if pins[p]["use"] == "SIGNAL" and pins[p]["ports"]]
    ly = pya.Layout(); ly.read(gds_path)
    top = ly.cell(macro)
    if top is None: raise SystemExit("no cell %s in %s" % (macro, gds_path))
    dbu = ly.dbu
    say("%s: %s, %d signal pins (%.0f s)" % (macro, gds_path, len(sig), time.time() - T0))
    player = {p: min((METALS.index(l) for l, r in pins[p]["ports"] if l in METALS), default=None) for p in sig}
    meas = {p: {} for p in sig}
    first = min(v for v in player.values() if v is not None)
    for k in range(first, len(METALS)):
        stage = METALS[k]
        l2n, lay, above = extract(ly, top, stage)
        n_some = 0
        for p in sig:
            if player[p] is None or player[p] > k: continue
            # probe the pin's net on its own layer at the middle of its first rect there
            lname = METALS[player[p]]
            r = [rr for l, rr in pins[p]["ports"] if l == lname][0]
            pt = pya.DPoint((r[0] + r[2]) / 2, (r[1] + r[3]) / 2)
            net = l2n.probe_net(lay[lname], pt)
            if net is None:
                say("  %s %s: no net found on %s at (%.3f, %.3f)" % (macro, p, lname, pt.x, pt.y)); continue
            m = l2n.shapes_of_net(net, lay[stage], True).merged()
            side = m.perimeter() * dbu * thick[stage]; area = m.area() * dbu * dbu
            # the pin's own shape is left out: the router's wire lands on it and Innovus
            # counts that wire as ours, so the shape would be counted twice
            pr = pya.Region()
            for l, rr in pins[p]["ports"]:
                if l == stage: pr.insert(pya.Box(int(round(rr[0] / dbu)), int(round(rr[1] / dbu)), int(round(rr[2] / dbu)), int(round(rr[3] / dbu))))
            pr.merge()
            if not pr.is_empty():
                side = max(0.0, side - pr.perimeter() * dbu * thick[stage]); area = max(0.0, area - pr.area() * dbu * dbu)
            ga = l2n.shapes_of_net(net, lay["gate"], True).merged().area() * dbu * dbu
            da = l2n.shapes_of_net(net, lay["sd"], True).merged().area() * dbu * dbu
            ca = l2n.shapes_of_net(net, lay[above], True).merged().area() * dbu * dbu if above else 0.0
            meas[p][stage] = dict(side=side, area=area, gate=ga, diff=da, cut=ca, cutname=above)
            if side > 0 or ca > 0: n_some += 1
        say("  stage %s: %d pins with metal or cuts of the block on their net (%.0f s)" % (stage, n_some, time.time() - T0))
        del l2n
    # the LEF copy with the measured lines added to each signal pin
    new = text
    for p in sorted(sig, key=lambda q: -pins[q]["span"][0]):
        s0, s1 = pins[p]["span"]
        blk = text[s0:s1]
        add = []
        for stage in METALS:
            d = meas[p].get(stage)
            if not d: continue
            if d["side"] > 0:
                add.append("    ANTENNAPARTIALMETALAREA %.4f LAYER %s ;" % (d["area"], stage))
                add.append("    ANTENNAPARTIALMETALSIDEAREA %.4f LAYER %s ;" % (d["side"], stage))
            if d["cut"] > 0:
                add.append("    ANTENNAPARTIALCUTAREA %.4f LAYER %s ;" % (d["cut"], LEF_CUT[d["cutname"]]))
        # gate and diffusion: the LEF's are totals over every layer; on some pins less is
        # connected at the pin's own layer, so the smaller of the two is written (safe at
        # every layer: less gate or less diffusion only makes the limit stricter). A
        # measured gate of 0 (none connected yet at that layer) keeps the LEF's.
        lname = METALS[player[p]] if player[p] is not None else None
        d0 = meas[p].get(lname, {})
        lines = blk.splitlines()
        for key, kind in (("gate", "ANTENNAGATEAREA"), ("diff", "ANTENNADIFFAREA")):
            lv = pins[p][key]; mv = d0.get(key)
            if lv is None or mv is None or mv >= lv - 1e-6: continue
            if key == "gate" and mv <= 0: continue
            for i, l in enumerate(lines):
                if re.match(r"\s*%s " % kind, l):
                    new_l = ["    # was: %s %.6f ; (the LEF's total; %.4f is connected at the pin's layer, %s)" % (kind, lv, mv, lname)]
                    if mv > 0: new_l.append("    %s %.6f ;" % (kind, mv))
                    lines[i:i + 1] = new_l
                    changed.append("%s %s %s %.4f -> %.4f" % (macro, p, kind, lv, mv))
                    break
        if not add and lines == blk.splitlines():
            continue
        if add:
            add.insert(0, "    # added (measured from the block's GDS, dffram_antenna_lef.py):")
        # after the pin's last ANTENNA line, else after USE/DIRECTION
        idx = max([i for i, l in enumerate(lines) if "ANTENNA" in l] or [i for i, l in enumerate(lines) if re.match(r"\s*(USE|DIRECTION) ", l)])
        lines[idx + 1:idx + 1] = add
        new = new[:s0] + "\n".join(lines) + new[s1:]
    mb = re.search(r"^MACRO %s\s*$" % re.escape(macro), new, re.M)
    me = re.search(r"^END %s\s*$" % re.escape(macro), new, re.M)
    out_lef.append(new[mb.start():me.end()])
    # report: per pin, the worst stage by the block's side area alone, and gate/diff vs the LEF
    say("  %-12s %-6s %-5s %10s %10s %8s %8s %8s %8s" % ("pin", "dir", "stage", "side", "cut", "gate", "gateLEF", "diff", "diffLEF"))
    for p in sig:
        lname = METALS[player[p]] if player[p] is not None else None
        d0 = meas[p].get(lname, {})
        for stage in METALS:
            d = meas[p].get(stage)
            if not d or (d["side"] <= 0 and d["cut"] <= 0): continue
            say("  %-12s %-6s %-5s %10.3f %10.4f %8.4f %8s %8.4f %8s" % (
                p, pins[p]["dir"], stage, d["side"], d["cut"], d0.get("gate", 0.0),
                "%.4f" % pins[p]["gate"] if pins[p]["gate"] is not None else "-", d0.get("diff", 0.0),
                "%.4f" % pins[p]["diff"] if pins[p]["diff"] is not None else "-"))

HEADER = """# =====================================================================
# Antenna data of the pre-hardened DFFRAM blocks' pins (DFFRAM512x32, DFFRAM256x32,
# DFFRAM128x32), for the OpenFrame chip's place and route. Read AFTER the blocks' own
# LEFs (ASIC_ours/openframe/Cadence/scripts/config.tcl, when OF_ANTENNA_RULES is magic,
# the default): Innovus then takes this file's PIN ANTENNA* data for each block and
# ignores the rest of the macro (IMPLF-58), as for the diode file beside it.
#
# Derived from the blocks' LEF and GDS (OL-DFFRAM, layout/lef and layout/gds):
#   Copyright 2024-2025 ChipFoundry, a DBA of Umbralogic Technologies LLC.
#   Original Copyright 2024 Efabless Corp.
#   Licensed under the Apache License, Version 2.0 (the "License"); you may not use
#   this file except in compliance with the License. You may obtain a copy of the
#   License at https://www.apache.org/licenses/LICENSE-2.0. Unless required by
#   applicable law or agreed to in writing, software distributed under the License
#   is distributed on an "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY
#   KIND, either express or implied. See the License for the specific language
#   governing permissions and limitations under the License.
#   SPDX-License-Identifier: Apache-2.0
# Changed here: each signal pin gets ANTENNAPARTIALMETALAREA,
# ANTENNAPARTIALMETALSIDEAREA and ANTENNAPARTIALCUTAREA lines (marked "added"); where
# less gate or diffusion is connected at the pin's own layer than the LEF's total,
# ANTENNAGATEAREA / ANTENNADIFFAREA are lowered to that (marked "was:"); everything
# else is the blocks' LEF as it is.
#
# What differs and why: the blocks' LEFs give each pin a gate (and some a diffusion)
# area but no partial metal areas, so the router and check_process_antenna counted
# only our routing on a net into a block, not the block's own metal between its pin
# and its gate, which is part of the same net at the same etch step. On build 6 two
# of our routes into DFFRAM128x32 data pins were at 531 and 593 against 400 by the
# layout (no diffusion), and three into the instruction memory over our limit, while
# Innovus judged them clean. The added numbers are the block's metal on the pin's net
# at each etch step from the pin's layer up (side area = perimeter x this flow's
# technology LEF THICKNESS, as Innovus measures our routing; the pin's own shape left
# out, since the router's wire that lands on it is counted as ours), measured from the GDS
# by Cadence/scripts/dffram_antenna_lef.py, which writes this file:
#   klayout -b -r dffram_antenna_lef.py -rd dffram=<OL-DFFRAM> \\
#     -rd tlef=../inputs/antenna/sky130_fd_sc_hd__nom_antenna.tlef -rd out=<this file>
# =====================================================================
"""
if DFF512:
    HEADER = HEADER.replace("""#   klayout -b -r dffram_antenna_lef.py -rd dffram=<OL-DFFRAM> \\
""", """#   klayout -b -r dffram_antenna_lef.py -rd dffram=<OL-DFFRAM> -rd dffram512=<release> \\
""")
    assert "-rd dffram512=<release>" in HEADER
    HEADER = HEADER[:HEADER.rstrip("\n").rindex("\n") + 1]      # without the closing rule; it follows the note
    HEADER += """# DFFRAM512x32 in THIS file is the RELEASED block (tag DFFRAM512x32-v1.0.1 of the same
# repository, commit 02f2636: 1186.960 x 1021.295 um, address and data-out pins on its
# top edge), for config.tcl's of_dffram512 release; the two smaller blocks are as in
# dffram_antenna.lef, which has the repository's main-branch 512-word block.
# =====================================================================
"""
with open(OUT, "w") as f:
    f.write(HEADER)
    f.write('VERSION 5.7 ;\n  NOWIREEXTENSIONATPIN ON ;\n  DIVIDERCHAR "/" ;\n  BUSBITCHARS "[]" ;\n')
    for m in out_lef: f.write(m + "\n")
    f.write("END LIBRARY\n")
for c in changed: say("gate/diffusion set to what the pin's own layer connects: " + c)
say("dffram_antenna_lef.py: wrote %s (%.0f s)" % (OUT, time.time() - T0))
if REPORT: open(REPORT, "w").write("\n".join(rep) + "\n")
