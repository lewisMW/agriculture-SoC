#!/usr/bin/env python3
"""prefix_subckts.py <in.scs> <out.scs> <top> [alias ...]

Spectre netlist of one macro (analog/cadence/pv/netlist_spectre.sh): every
subckt below the top cell gets the top's name as a prefix, <top>__<name>, the
way the exported GDS and CDL name the macros' cells, so that the netlists of
several macros (sar_macro and sar_macro_hv share cell names such as
bootstrap_sw with different contents) can be included in one simulation.
Each alias (e.g. sar_macro_r) is added as a subckt with the top's ports that
instantiates the top: a mirrored cell is the same circuit.

Continued lines are joined; device models are not renamed.
"""
import re
import sys

src, dst, top = sys.argv[1], sys.argv[2], sys.argv[3]
aliases = sys.argv[4:]
lines, cur = [], ""
for raw in open(src):
    s = raw.rstrip("\n")
    if s.endswith("\\"):
        cur += s[:-1] + " "
        continue
    lines.append(cur + s)
    cur = ""
if cur:
    lines.append(cur)

names = set()
for l in lines:
    m = re.match(r"\s*subckt\s+(\S+)", l)
    if m and m.group(1) != top:
        names.add(m.group(1))

def ren(n):
    return top + "__" + n if n in names else n

out, top_ports = [], None
for l in lines:
    m = re.match(r"(\s*)(subckt|ends)\s+(\S+)(.*)$", l)
    if m:
        if m.group(2) == "subckt" and m.group(3) == top:
            top_ports = m.group(4).strip()
        out.append("%s%s %s%s" % (m.group(1), m.group(2), ren(m.group(3)), m.group(4)))
        continue
    m = re.match(r"(\s*)(\S+)\s*\((.*?)\)\s*(\S+)(.*)$", l)
    if m and not l.lstrip().startswith("//"):
        out.append("%s%s (%s) %s%s" % (m.group(1), m.group(2), m.group(3), ren(m.group(4)), m.group(5)))
        continue
    out.append(l)

with open(dst, "w") as f:
    f.write("// %s, every subckt below %s prefixed %s__ (AMS/prefix_subckts.py)\n" % (src.split("/")[-1], top, top))
    for l in out:
        f.write(l + "\n")
    for a in aliases:
        f.write("// %s: the same circuit as %s (a mirrored cell)\n" % (a, top))
        f.write("subckt %s %s\n    XCORE (%s) %s\nends %s\n" % (a, top_ports, top_ports, top, a))
print("%s: %d subckts prefixed, %d aliases" % (dst, len(names), len(aliases)))
