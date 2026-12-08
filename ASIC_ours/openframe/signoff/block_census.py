#!/usr/bin/env python3
"""block_census.py -- which hard blocks does this build's netlist hold, and are they the
ones the configuration names? A statement of what was built, at the head of the chain.

  block_census.py <netlist.v> [<cell>=<n> ...]

<netlist.v>: the layout's netlist (run_stream_out.sh's <top>.pg.flat.v, or any flat or
top-level netlist that instantiates the blocks by their cell names).
Counts the instances of every memory block (DFFRAM<w>x<b>, RAM<n>) and ADC macro
(sar_macro*, sar_afe*) and requires:
  - the ADC macros, converter by converter, to be exactly the configuration's
    (adc_macros.py: ../Cadence/scripts/config.tcl's adc_macros as the build resolved it):
    the number of converters and the macro kind of each. Converters are numbered through
    the sensing peripheral instances found (adc_macros.py peripherals: <peripheral>u_adc/
    u_afe is its converter 0, g_adc[i].u_afe its converter i), the first peripheral's
    first; the peripherals and their converters are printed;
  - every <cell>=<n> given: exactly n instances of that cell (n = 0: none). For a build
    whose memory arrangement is known, e.g. DFFRAM128x32=4 DFFRAM256x32=0 for the data
    memory on two 128-word blocks. Without any, the memory blocks are listed, not judged
    (their words are added up, so that a memory that fell back to another arrangement
    shows in the line).
  - the sensing peripherals found to hold the converters the configuration gives each
    (adc_macros.py groups: four in the first; with six converters two in the second).
Prints the blocks, the standard-cell flops (scan and plain), and the round's features as
the netlist shows them (information, for the record of what a build holds): the second
sensing peripheral (flops named g_adc2nd.*), the flash read block (g_xip.*), the
flip-flop memories (<memory>.u_sram.g_*.u_ff*: the storage flops per memory), and
CENSUS: PASS or FAIL; exit 0 only on PASS.
"""
import collections
import os
import re
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import adc_macros  # noqa: E402

MEM = re.compile(r"^(DFFRAM(\d+)x(\d+)\w*|RAM(\d+))$")
ADC = re.compile(r"^(sar_macro|sar_afe)\w*$")


def main(argv):
    if not argv:
        sys.exit(__doc__)
    net = argv[0]
    want = {}
    for a in argv[1:]:
        c, n = a.split("=", 1)
        want[c] = int(n)
    blocks = collections.OrderedDict()      # cell -> [instance names]
    nsff = nff = 0
    feat = collections.Counter()            # feature -> flops
    ffmem = collections.Counter()           # memory instance -> flops of its flip-flop array
    flop = re.compile(r"^\s*sky130_fd_sc_hd__(s?)d(f|lx|lr|lclk)\w*\s+(\\\S+|\S+)")
    ffm = re.compile(r"u_region_(\w+?)_u_\w+?_u_sram[_/]g_\w+\.(u_ff(?:_lo|_hi)?)[_/.]")
    ncg = 0
    pat = re.compile(r"^\s*((?:DFFRAM|RAM\d|sar_macro|sar_afe)\w*)\s+(\\\S+|[A-Za-z_][\w\[\].]*)\s*\(")
    with open(net, errors="replace") as fh:
        for line in fh:
            if "sky130_fd_sc_hd__" in line:
                m = flop.match(line)
                if m and m.group(2) == "lclk":
                    ncg += 1            # an integrated clock gate (dlclkp): not a storage cell
                elif m:
                    if m.group(1):
                        nsff += 1
                    else:
                        nff += 1
                    name = m.group(3)
                    if "g_adc2nd." in name:
                        feat["second sensing peripheral (g_adc2nd.*)"] += 1
                    if "g_xip." in name:
                        feat["flash read block (g_xip.*)"] += 1
                    fm = ffm.search(name)
                    if fm:
                        ffmem["%s.%s" % (fm.group(1), fm.group(2))] += 1
                continue
            m = pat.match(line)
            if m and (MEM.match(m.group(1)) or ADC.match(m.group(1))):
                blocks.setdefault(m.group(1), []).append(m.group(2).lstrip("\\"))
    fails = []
    print("block_census.py: %s" % net)
    # the ADC macros, converter by converter, through the peripheral instances
    cell_of = {}
    for cell, insts in blocks.items():
        if ADC.match(cell):
            for i in insts:
                cell_of[i] = cell
    per = adc_macros.peripherals(list(cell_of)) if cell_of else []
    got, k = [], 0
    for pre, insts in per:
        print("sensing peripheral %s: %d converter(s), the chip's converters %d to %d: %s" % (
            re.sub(r"^.*u_region_exp_", "", pre), len(insts), k, k + len(insts) - 1, " ".join(cell_of[i] for i in insts)))
        got += [cell_of[i] for i in insts]
        k += len(insts)
    exp = adc_macros.instances()
    print("ADC macros, converter 0 first: %s" % (" ".join(got) or "none"))
    print("expected (%s): %s" % (adc_macros.source(), " ".join(exp)))
    if got != exp:
        fails.append("the ADC macros are not the configuration's (number or kind: the two lines above): %d found, %d expected" % (len(got), len(exp)))
    sizes, want_sizes = [len(i) for _, i in per], adc_macros.groups()
    if sizes != want_sizes:
        fails.append("the converters per sensing peripheral are %s, expected %s (adc_macros.py groups)" % (
            " + ".join(map(str, sizes)) or "none", " + ".join(map(str, want_sizes))))
    conv = got
    words = 0
    for cell, insts in sorted(blocks.items()):
        m = MEM.match(cell)
        if not m:
            continue
        w = int(m.group(2) or m.group(4))
        words += w * len(insts)
        print("memory block %-14s x%d (%d words each): %s" % (cell, len(insts), w, "; ".join(re.sub(r"^.*u_region_", "", i) for i in insts)))
    print("memory blocks: %d words in all (%d kbyte)" % (words, words * 4 // 1024))
    print("standard-cell flops and latches: %d scan cells, %d others; %d clock-gate cells" % (nsff, nff, ncg))
    print("features in the netlist: %s" % ("; ".join(
        ["%s: %d flops" % kv for kv in sorted(feat.items())] +
        ["flip-flop memory %s: %d flops" % kv for kv in sorted(ffmem.items())]) or "none of the round's (no second peripheral, no flash read block, no flip-flop memory)"))
    for cell, n in sorted(want.items()):
        have = len(blocks.get(cell, ()))
        ok = have == n
        print("expected %s x%d: found %d: %s" % (cell, n, have, "ok" if ok else "FAIL"))
        if not ok:
            fails.append("%s: %d instance(s), %d expected" % (cell, have, n))
    if not want:
        print("memory blocks: no expectation given (<cell>=<n>): listed, not judged")
    for f in fails:
        print("FAIL: %s" % f)
    print("CENSUS: %s (%d ADC macro(s), %d memory block(s), %d failure(s))" % (
        "FAIL" if fails else "PASS", len(conv), sum(len(v) for c, v in blocks.items() if MEM.match(c)), len(fails)))
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
