#!/usr/bin/env python3
"""ams_chip_net.py <netlist dir> <out dir> [--pex 1,2] [--pin-delays fast|slow|typical] [--sdf <file>]

A copy of a layout's simulation netlist (write_sim_netlist.tcl's openframe_project_wrapper.sim.v and .sim.sdf)
for the mixed-signal chip runs (run_ams_chip.sh), with two changes a run may need:

  --pex 1,2       the listed converters' macro instances get their own cell name, <cell>_pex, so that the binding
                  can give them the EXTRACTED netlist while the other instances of the same cell stay schematic
                  (ams_chip_prep.py binds <cell>_pex to the extraction renamed so);
  --pin-delays C  the SDF's interconnect delays INTO the macros' digital pins (clk, sample, ctlp, ctln, trima,
                  trimb), which xmelab cannot annotate onto a SPICE cell's ports (SDFANDA / SDFAND), put back as
                  a continuous assignment with that rise and fall delay in front of each pin, at corner C (fast:
                  the SDF's first value, typical: the second, slow: the third).

The rest of the netlist and the SDF are copied unchanged. Prints what it did: the instances renamed, the number
of pins delayed and the largest delay of each pin kind.
"""
import os
import re
import shutil
import sys

PINS = ("clk", "sample", "ctlp", "ctln", "trima", "trimb")


def die(m):
    sys.exit("ams_chip_net.py: " + m)


def main():
    a = sys.argv[1:]
    if len(a) < 2:
        sys.exit(__doc__)
    src, out = a[0], a[1]
    opt = lambda k, d: a[a.index(k) + 1] if k in a else d
    pex = [int(x) for x in opt("--pex", "").split(",") if x != ""]
    corner = opt("--pin-delays", None)
    sdf = opt("--sdf", os.path.join(src, "openframe_project_wrapper.sim.sdf"))
    os.makedirs(out, exist_ok=True)
    text = open(os.path.join(src, "openframe_project_wrapper.sim.v")).read()
    insts = {}
    for m in re.finditer(r"^( *)(sar_macro[a-z_]*) +(\\\S+) +\(", text, re.M):
        name = m.group(3)
        g = re.search(r"u_adc/g_adc\[(\d)\]\.u_afe", name)
        i = int(g.group(1)) if g else (0 if "u_adc/u_afe" in name else None)
        if i is None:
            die("which converter is %s?" % name)
        insts[i] = (m.start(2), m.end(2), m.group(2), name)
    if sorted(insts) != [0, 1, 2, 3]:
        die("converters found: %s" % sorted(insts))
    # pin delays from the SDF: destination <instance>/<pin>[\[bit\]] -> (rise, fall)
    dly = {}
    if corner:
        col = {"fast": 0, "typical": 1, "slow": 2}[corner]
        pat = re.compile(r"\(INTERCONNECT\s+(\S+)\s+(\S*u_afe)/(\w+)(?:\\?\[(\d+)\\?\])?\s+(\([^)]*\))\s*(\([^)]*\))?")
        for line in open(sdf, errors="replace"):
            if "INTERCONNECT" not in line or "u_afe/" not in line:
                continue
            m = pat.search(line)
            if not m or m.group(3) not in PINS:
                continue
            g = re.search(r"g_adc\\?\[(\d)\\?\]", m.group(2))
            i = int(g.group(1)) if g else 0
            tri = [re.findall(r"([0-9.]+):([0-9.]+):([0-9.]+)", x) for x in (m.group(5), m.group(6)) if x]
            v = [float(t[0][col]) for t in tri if t]
            if not v:
                continue
            rise, fall = v[0], v[-1]
            dly[(i, m.group(3), None if m.group(4) is None else int(m.group(4)))] = (rise, fall)
    # rewrite the instances, last first so that the offsets stay valid
    pre = {}
    largest = {}
    nd = 0
    for i in sorted(insts, key=lambda k: -insts[k][0]):
        s0, s1, cell, name = insts[i]
        end = text.index(");", s1) + 2
        blk = text[s1:end]
        if corner:
            decl = []
            for pin in PINS:
                m = re.search(r"\.%s\((.*?)\)\s*([,)])" % pin, blk, re.S)
                if not m:
                    die("no .%s( in %s" % (pin, name))
                e = m.group(1)
                if e.lstrip().startswith("{"):
                    nets = re.findall(r"(\\\S+ |[\w\[\]]+)", e.strip()[1:-1])
                    bits = list(range(len(nets) - 1, -1, -1))
                else:
                    nets, bits = [e.strip() + (" " if e.strip().startswith("\\") else "")], [None]
                new = []
                for net, b in zip(nets, bits):
                    d = dly.get((i, pin, b))
                    if d is None and b is None:
                        d = dly.get((i, pin, 0))
                    if d is None:
                        new.append(net.strip() + (" " if net.strip().startswith("\\") else ""))
                        continue
                    w = "\\ams_d%d_%s_%s " % (i, pin, "x" if b is None else b)
                    decl.append("   wire %s;\n   assign #(%.4f, %.4f) %s = %s;\n" % (w, d[0], d[1], w, net.strip() + (" " if net.strip().startswith("\\") else "")))
                    new.append(w)
                    nd += 1
                    largest[pin] = max(largest.get(pin, 0.0), d[0], d[1])
                rep = "{ " + " , ".join(new) + " }" if len(new) > 1 else new[0]
                blk = blk[:m.start(1)] + rep + blk[m.end(1):]
            pre[i] = "".join(decl)
        ncell = cell + "_pex" if i in pex else cell
        text = text[:s0] + (pre.get(i, "")) + ncell + text[s1:s1] + blk + text[end:]
        if i in pex:
            print("ams_chip_net: converter %d (%s) is now cell %s" % (i, name.split("/")[-1], ncell))
    with open(os.path.join(out, "openframe_project_wrapper.sim.v"), "w") as f:
        f.write(text)
    if os.path.isfile(sdf):
        shutil.copyfile(sdf, os.path.join(out, "openframe_project_wrapper.sim.sdf"))
    ok = os.path.join(src, "SIM_NETLIST_OK")
    if os.path.isfile(ok):
        shutil.copyfile(ok, os.path.join(out, "SIM_NETLIST_OK"))
    if corner:
        print("ams_chip_net: %d macro pins given the SDF's interconnect delay (%s corner); largest: %s"
              % (nd, corner, ", ".join("%s %.3f ns" % (k, largest[k]) for k in sorted(largest))))
    return 0


if __name__ == "__main__":
    sys.exit(main())
