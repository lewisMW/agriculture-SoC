#!/usr/bin/env python3
"""cf_blackbox.py -- the port-only Verilog module of an ADC macro, from its LEF, for the
shuttle's LVS (verilog/gl/macros_blackbox.v of the project directory).

  cf_blackbox.py module <macro>                       print the module
  cf_blackbox.py complete <in.v> <out.v> <macro> ...  copy <in.v> to <out.v>, appending the
                                                      module of every <macro> it lacks
  cf_blackbox.py check <file.v> <macro> ...           every <macro> has a module in <file.v>
                                                      whose ports are its LEF's pins: the same
                                                      names, bus ranges and directions

../cf/macros_blackbox.v holds the modules of the macros known when it was written. A
macro kind added later (config.tcl's adc_macros may name any cell whose views are under
ASIC_ours/macros/*/) needs no edit there: make_cf_project.sh completes the project's copy
from the LEF and then checks every ADC macro the netlist instantiates against its LEF, so
a stale or hand-edited module stops the project being made, not the shuttle's LVS an hour
into its run.

The module, as the ones written by hand: ports in alphabetical order; a bus is one port
[msb:0] (the LEF has its bits as pins name[i], which must be 0..msb without a gap);
supply pins (LEF USE POWER or GROUND) and the analog inputs (adc_macros.py: vp/vn, or
vinp/vinn) are inout; the others input or output as the LEF's DIRECTION says.
Exit 0, or 1 with the differences (check), or 2 on a usage or LEF error.
"""
import collections
import os
import re
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import adc_macros  # noqa: E402


def lef_ports(macro):
    """OrderedDict port -> (direction, msb or None), alphabetical"""
    lef = adc_macros.view(macro, ".lef")
    t = open(lef, errors="replace").read()
    m = re.search(r"^\s*MACRO\s+%s\s*$(.*?)^\s*END\s+%s\s*$" % (re.escape(macro), re.escape(macro)), t, re.M | re.S)
    if not m:
        sys.exit("cf_blackbox.py: no MACRO %s in %s" % (macro, lef))
    analog = set(adc_macros.signal_pins(macro)["inputs"])
    bits, dirs = collections.defaultdict(set), {}
    for p in re.finditer(r"^\s*PIN\s+(\S+)\s*$(.*?)^\s*END\s+\1\s*$", m.group(1), re.M | re.S):
        name = p.group(1).replace("<", "[").replace(">", "]")
        d = re.search(r"^\s*DIRECTION\s+(\w+)", p.group(2), re.M)
        u = re.search(r"^\s*USE\s+(\w+)", p.group(2), re.M)
        b = re.match(r"^(.*)\[(\d+)\]$", name)
        base = b.group(1) if b else name
        if b:
            bits[base].add(int(b.group(2)))
        if (u and u.group(1).upper() in ("POWER", "GROUND")) or base in analog or (d and d.group(1).upper() == "INOUT"):
            way = "inout"
        elif d and d.group(1).upper() == "OUTPUT":
            way = "output"
        else:
            way = "input"
        if dirs.setdefault(base, way) != way:
            sys.exit("cf_blackbox.py: %s: the bits of %s differ in direction in %s" % (macro, base, lef))
    out = collections.OrderedDict()
    for base in sorted(dirs):
        msb = None
        if base in bits:
            if sorted(bits[base]) != list(range(len(bits[base]))):
                sys.exit("cf_blackbox.py: %s: the bits of %s are %s in %s" % (macro, base, sorted(bits[base]), lef))
            msb = len(bits[base]) - 1
        out[base] = (dirs[base], msb)
    return out


def module_text(macro):
    ports = lef_ports(macro)
    lines = ["module %s (%s);" % (macro, ", ".join(ports))]
    for name, (way, msb) in ports.items():
        lines.append("  %s %s%s;" % (way, "[%d:0] " % msb if msb is not None else "", name))
    lines.append("endmodule")
    return "\n".join(lines) + "\n"


def file_ports(text, macro):
    """port -> (direction, msb or None) of module <macro> in a port-only Verilog text, or None"""
    text = re.sub(r"//[^\n]*", "", text)
    m = re.search(r"\bmodule\s+%s\s*\(([^)]*)\)\s*;(.*?)\bendmodule\b" % re.escape(macro), text, re.S)
    if not m:
        return None
    out = collections.OrderedDict((p.strip(), (None, None)) for p in m.group(1).split(",") if p.strip())
    for d in re.finditer(r"\b(input|output|inout)\s*(?:\[\s*(\d+)\s*:\s*(\d+)\s*\])?\s*([^;]+);", m.group(2)):
        for n in d.group(4).split(","):
            n = n.strip()
            if n:
                out[n] = (d.group(1), int(d.group(2)) if d.group(2) is not None else None)
    return out


def main(argv):
    if len(argv) == 2 and argv[0] == "module":
        sys.stdout.write(module_text(argv[1]))
        return 0
    if len(argv) >= 3 and argv[0] == "complete":
        text = open(argv[1]).read()
        added = []
        for macro in argv[3:]:
            if file_ports(text, macro) is None:
                text += "\n// %s: written by signoff/cf_blackbox.py from the macro's LEF\n%s" % (macro, module_text(macro))
                added.append(macro)
        open(argv[2], "w").write(text)
        print("cf_blackbox.py: %s: %s" % (argv[2], ("modules added from the LEF: " + " ".join(added)) if added else "every macro had its module"))
        return 0
    if len(argv) >= 2 and argv[0] == "check":
        text = open(argv[1]).read()
        bad = 0
        for macro in argv[2:]:
            have, want = file_ports(text, macro), dict(lef_ports(macro))
            if have is None:
                print("cf_blackbox.py: FAIL, no module %s in %s" % (macro, argv[1])); bad += 1
            elif dict(have) != want:
                diff = sorted(set(have) ^ set(want)) or sorted(p for p in want if have.get(p) != want[p])
                print("cf_blackbox.py: FAIL, module %s in %s is not its LEF's pin list (differs at: %s)" % (macro, argv[1], " ".join(diff))); bad += 1
            else:
                print("cf_blackbox.py: %s: module %s has the LEF's %d ports (names, ranges, directions)" % (os.path.basename(argv[1]), macro, len(want)))
        return 1 if bad else 0
    sys.stderr.write(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
