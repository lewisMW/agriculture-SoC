#!/usr/bin/env python3
"""Expand the open SoC's file lists (rtl/opensoc.f format) into simulator
arguments, one per line, with absolute paths.

usage: flist.py <tool> <list.f> [<list.f> ...]
  tool: verilator | iverilog | xrun
Paths in a list are relative to ASIC_ours/opensoc/ (the parent of this
script's directory), or start with $HAZARD3/ (environment variable HAZARD3,
default ip/hazard3 beside the lists' root).
"""
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def expand(path):
    hz = os.environ.get("HAZARD3", os.path.join(ROOT, "ip", "hazard3"))
    if path.startswith("$HAZARD3/"):
        return os.path.join(hz, path[len("$HAZARD3/"):])
    if path.startswith("${HAZARD3}/"):
        return os.path.join(hz, path[len("${HAZARD3}/"):])
    if path.startswith("$"):
        sys.exit("flist.py: unknown variable in %s" % path)
    return os.path.normpath(os.path.join(ROOT, path))


def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    tool = sys.argv[1]
    out = []
    for fl in sys.argv[2:]:
        with open(fl) as f:
            for raw in f:
                line = raw.split("#", 1)[0].strip()
                if not line:
                    continue
                if line.startswith("+incdir+"):
                    d = expand(line[len("+incdir+"):])
                    out.append(("-I" + d) if tool == "iverilog" else ("+incdir+" + d))
                elif line.startswith("+define+"):
                    d = line[len("+define+"):]
                    out.append(("-D" + d) if tool == "iverilog" else ("+define+" + d))
                else:
                    p = expand(line)
                    if not os.path.isfile(p):
                        sys.exit("flist.py: missing file %s (from %s)" % (p, fl))
                    out.append(p)
    print("\n".join(out))


if __name__ == "__main__":
    main()
