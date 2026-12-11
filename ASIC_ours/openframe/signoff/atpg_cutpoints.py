#!/usr/bin/env python3
"""atpg_cutpoints.py -- the comparators' stand-ins for run_atpg.sh's adc part: in a copy of
the hierarchical routed netlist every ADC macro's decision gets a force point, and the
Modus cut points are written per sensing peripheral.

  atpg_cutpoints.py <hier netlist> <edited copy> <top module> [<block path>]

ATPG cannot use a black box's output, so each comparator's decision is mocked: one
pseudo-input per converter, ATPG picks the decision of each pattern.
  sar_macro* (the latch is inside): a cut point on the net of the macro's latch_out pin.
     Modus applies a pseudo-input by forcing the output pin of the cell that drives the cut
     net, and a net driven only by a black box has none (write_vectors: TVE-999 "No force
     point defined"), so in the edited copy the macro drives a new net and an added sky130
     buffer drives the cut net from it: atpg_comp_mock_<i>, whose output is the force point.
  sar_afe (the earlier macro, latched outside by sar_comp_latch): cut points on the
     latch's two outputs, q true and qn complemented, so that never q = qn.
The macros sit in the sar_adc module of a sensing peripheral: converter 0 is its u_afe,
converter i its g_adc[i].u_afe. A chip may hold several peripherals (several sar_adc
instances, each uniquified into a module of its own): each is a BLOCK, tested by an ATPG
run of its own with -hierblock at its instance path. The paths are found here, from the
module that holds the macros up to <top module>; the blocks are ordered as adc_macros.py
orders the peripherals (shortest path first, then by name), so that block 0 is the first
peripheral. <block path> (run_atpg.sh's OF_ATPG_ADC) names block 0's path instead, for a
netlist with one block whose path cannot be found this way.

Prints, for run_atpg.sh:
  BLOCK <k> <instance path, dots between levels> <module> <converters>
  CUT <k> CUTPOINTS "<path>.<net>" = +<pseudo-input>[, ...];      one line per converter
The pseudo-inputs of block 0 are comp_mock, comp_mock_1, ... (as before there were
blocks); of block k > 0 comp_mock_b<k>, comp_mock_b<k>_1, ...; the buffers likewise
(atpg_comp_mock_<i>, atpg_comp_mock_b<k>_<i>). Escaped names are written with their
backslash and without the trailing space, as Modus has them.
Exit 1 with a message if a block's converters are not 0..n-1, a macro's latch_out is not
connected, or a block's path cannot be found.
"""
import re
import sys

MACRO = re.compile(r"^\s*((?:sar_afe|sar_macro)\w*)\s+(\\\S+|[A-Za-z_][\w\[\].]*)\s*\((.*?)\);", re.M | re.S)


def main(argv):
    if len(argv) not in (3, 4):
        sys.exit(__doc__)
    net, edited, top = argv[:3]
    given = argv[3] if len(argv) == 4 else None
    t = open(net, errors="replace").read()
    mods = [(m.start(), m.group(1)) for m in re.finditer(r"^module\s+(\\\S+|[A-Za-z_]\w*)", t, re.M)]

    def module_at(pos):
        name = None
        for s, n in mods:
            if s > pos:
                break
            name = n
        return name

    inst = list(MACRO.finditer(t))
    if not inst:
        sys.exit("no ADC macro (sar_macro*, sar_afe*) in the netlist")

    def idx(name):
        m = re.search(r"g_adc\[(\d+)\]", name)
        return int(m.group(1)) if m else 0

    by_mod = {}
    for m in inst:
        by_mod.setdefault(module_at(m.start()), []).append(m)

    # the instance path(s) of a module, from the top module down
    def paths(mod, depth=0):
        if mod == top:
            return [""]
        if depth > 40:
            return []
        out = []
        for m in re.finditer(r"^\s*%s\s+(\\\S+|[A-Za-z_][\w\[\].]*)\s*\(" % re.escape(mod), t, re.M):
            parent = module_at(m.start())
            for p in paths(parent, depth + 1):
                out.append((p + "." if p else "") + m.group(1))
        return out

    blocks = []
    for mod, ms in by_mod.items():
        ps = paths(mod)
        if given is not None and len(by_mod) == 1:
            ps = [given]
        if len(ps) != 1:
            sys.exit("the module %s that holds %d ADC macro(s) has %d instance paths from %s (one expected)" % (mod, len(ms), len(ps), top))
        ids = sorted(idx(m.group(2)) for m in ms)
        if ids != list(range(len(ms))):
            sys.exit("the ADC macros of %s are converters %s, not 0..%d (u_afe, g_adc[i].u_afe)" % (ps[0], ids, len(ms) - 1))
        blocks.append((ps[0], mod, sorted(ms, key=lambda m: idx(m.group(2)))))
    blocks.sort(key=lambda b: (len(b[0]), b[0]))

    out, edits, added = [], [], {}
    for k, (path, mod, ms) in enumerate(blocks):
        out.append("BLOCK %d %s %s %d" % (k, path, mod, len(ms)))
        for m in ms:
            cell, name, body = m.groups()
            i = idx(name)
            tag = ("" if k == 0 else "b%d" % k)
            suf = (("_" + tag) if tag else "") + ("" if i == 0 else "_%d" % i)       # pseudo-input suffix
            wtag = (tag + "_" if tag else "") + "%d" % i                              # buffer and net tag
            if cell.startswith("sar_macro"):
                lo = re.search(r"\.latch_out\s*\(\s*(\\\S+|[A-Za-z_][\w\[\]]*)\s*\)", body)
                if not lo:
                    sys.exit("%s %s: latch_out not connected" % (cell, name))
                cn = lo.group(1)
                # the macro now drives a new net; an added buffer drives the cut net from it
                # (the buffer's output is the force point Modus needs)
                s = m.start(3) + lo.start(1)
                edits.append((s, s + len(cn), "atpg_latch_out_%s" % wtag))
                # (the new net declared before its first use, the instance)
                edits.append((m.start(), m.start(), "   wire atpg_latch_out_%s;\n" % wtag))
                em = t.find("endmodule", m.end())
                if em < 0:
                    sys.exit("%s %s: no endmodule after it" % (cell, name))
                added.setdefault(em, []).append(
                    "   sky130_fd_sc_hd__buf_1 atpg_comp_mock_%s (.A(atpg_latch_out_%s), .X(%s%s));\n"
                    % (wtag, wtag, cn, " " if cn.startswith("\\") else ""))
                out.append('CUT %d CUTPOINTS "%s.%s" = +comp_mock%s;' % (k, path, cn, suf))
            else:
                pat = r"sar_comp_latch\w* (?:\\g_adc\[%d\]\.)?u_latch" % i if i else r"sar_comp_latch\w* u_latch"
                if not re.search(pat, t):
                    sys.exit("no comparator latch (sar_comp_latch u_latch) for converter %d of %s" % (i, path))
                base = "comp" if i == 0 else "\\g_adc[%d].comp" % i
                out.append('CUT %d CUTPOINTS "%s.%s" = +comp_mock%s, "%s.%s_n" = -comp_mock%s;' % (k, path, base, suf, path, base, suf))
    for pos in sorted(added):
        edits.append((pos, pos, "".join(added[pos])))
    for s, e, new in sorted(edits, reverse=True):
        t = t[:s] + new + t[e:]
    open(edited, "w").write(t)
    print("\n".join(out))


if __name__ == "__main__":
    main(sys.argv[1:])
