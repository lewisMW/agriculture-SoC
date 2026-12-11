#!/usr/bin/env python3
"""block_census.py -- which hard blocks does this build's netlist hold, and are they the
ones the configuration names? A statement of what was built, at the head of the chain.

  block_census.py <netlist.v> [--records <outputs dir> | --no-records] [<cell>=<n> ...]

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
  - the memories to be the ones the BUILD'S OWN RECORDS give (build_config.py: the address
    widths of of_mem_config.vh in the build's outputs directory and the switches of the
    build tree's sl_sram_dffram.v), region by region: the instruction memory, the data
    memory and the two expansion RAMs each hold exactly the blocks of their arrangement
    and, for a memory or part of one built from flip-flops, 32 flops per word in its
    array (up to 64 more: its address register) and none otherwise; no memory block
    outside the four regions. So a memory that fell back to a block, to flip-flops or to
    its other arrangement fails. The outputs directory is --records <dir>, else
    OF_BUILD_OUTPUTS (run_chain.sh sets it), else ../Cadence/outputs. --no-records: not
    judged against records (a netlist that is no build's, e.g. a stand-in);
  - the round's two switched blocks of logic to be there exactly when the build's tree
    switches them on: flops named g_xip.* (the flash read block: "localparam
    OF_HARDEN_XIP = 1;" in the build tree's wrapper) and flops named g_adc2nd.* (the
    second sensing peripheral: `define OF_HARDEN_ADC2ND in of_mem_config.vh);
  - every <cell>=<n> given as well: exactly n instances of that cell (n = 0: none);
  - the sensing peripherals found to hold the converters the configuration gives each
    (adc_macros.py groups: four in the first; with six converters two in the second).
  - every flop that is NOT a scan cell to be one of those known to be off scan by design:
    the wrapper's reset hold register (nrst_hold_reg[*], 64 on the 8 Dec chip), the chip
    configuration block (u_nanosoc_chip_cfg/: the test-mode capture flops and their reset
    synchroniser, 6) and the cells of a flip-flop memory's array. Any other plain flop
    fails: logic that the scan set-up was to bring onto a chain and did not (the scan
    check itself only follows scan cells, so it cannot see a flop that never became one).
  - at every ADC macro with the zero on the input side (a sar_macro_z kind) the two extra
    enables, samplep and samplez, each to be driven by one two-input AND gate of the
    macro's own sample net and a flop's output, through buffers only
    (sample_struct_check.py: an enable rebuilt from other nets could move where `sample`
    does not). Judged in this netlist and, with the build's records, in its synthesis
    netlist too (<outputs>/openframe_project_wrapper_gate.v); a netlist without such a
    macro has nothing to judge.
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
import build_config  # noqa: E402
import sample_struct_check  # noqa: E402

# flops that are not scan cells by design (name of the flop in the flat netlist)
NONSCAN_OK = (("the wrapper's reset hold register", re.compile(r"^nrst_hold_reg\[")),
              ("the chip configuration block", re.compile(r"^u_nanosoc_chip_cfg/")))
MEM = re.compile(r"^(DFFRAM(\d+)x(\d+)\w*|RAM(\d+))$")
ADC = re.compile(r"^(sar_macro|sar_afe)\w*$")


def main(argv):
    if not argv:
        sys.exit(__doc__)
    net = argv[0]
    want, records, rest = {}, "", list(argv[1:])
    while rest:
        a = rest.pop(0)
        if a == "--no-records":
            records = None
        elif a == "--records" and rest:
            records = rest.pop(0)
            os.environ["OF_BUILD_OUTPUTS"] = records    # (adc_macros.py: the same build's macro list)
        else:
            c, n = a.split("=", 1)
            want[c] = int(n)
    blocks = collections.OrderedDict()      # cell -> [instance names]
    nsff = nff = 0
    feat = collections.Counter()            # feature -> flops
    ffmem = collections.Counter()           # memory instance -> flops of its flip-flop array
    fftag = collections.Counter()           # memory region (build_config.REGIONS' tag) -> those flops
    plain = collections.Counter()           # flops that are not scan cells, by the known group
    stray_plain = []                        # ... and those of no known group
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
                    if not m.group(1):
                        bare = name.lstrip("\\")
                        if ffm.search(name) and re.search(r"[_/.]en_q_reg$", bare):
                            plain["a flip-flop memory's enable flop"] += 1
                        elif ffm.search(name):
                            plain["a flip-flop memory's array"] += 1
                        else:
                            for what, rx in NONSCAN_OK:
                                if rx.search(bare):
                                    plain[what] += 1
                                    break
                            else:
                                stray_plain.append(bare)
                    if "g_adc2nd." in name:
                        feat["second sensing peripheral (g_adc2nd.*)"] += 1
                    if "g_xip." in name:
                        feat["flash read block (g_xip.*)"] += 1
                    fm = ffm.search(name)
                    if fm:
                        ffmem["%s.%s" % (fm.group(1), fm.group(2))] += 1
                        for _, _, tag in build_config.REGIONS:
                            if tag in name:
                                fftag[tag] += 1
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
    print("flops that are not scan cells: %d: %s; %d elsewhere%s" % (
        nff, "; ".join("%d in %s" % (n, w) for w, n in sorted(plain.items())) or "none in a known group", len(stray_plain),
        ": ok" if not stray_plain else ": FAIL"))
    if stray_plain:
        groups = collections.Counter(re.sub(r"(\[\d+\])+$", "", re.sub(r"\[\d+\]", "[*]", s)) for s in stray_plain)
        for g, n in groups.most_common(8):
            print("  not a scan cell: %d x %s" % (n, g))
        fails.append("%d flop(s) that are not scan cells outside the known groups (the reset hold register, the configuration block, a flip-flop memory's array): logic the scan set-up did not bring onto a chain" % len(stray_plain))
    print("features in the netlist: %s" % ("; ".join(
        ["%s: %d flops" % kv for kv in sorted(feat.items())] +
        ["flip-flop memory %s: %d flops" % kv for kv in sorted(ffmem.items())]) or "none of the round's (no second peripheral, no flash read block, no flip-flop memory)"))
    for cell, n in sorted(want.items()):
        have = len(blocks.get(cell, ()))
        ok = have == n
        print("expected %s x%d: found %d: %s" % (cell, n, have, "ok" if ok else "FAIL"))
        if not ok:
            fails.append("%s: %d instance(s), %d expected" % (cell, have, n))
    # the memories against the build's own records, region by region
    if records is None:
        print("memories: not judged against a build's records (--no-records)%s" % ("" if want else ": listed, not judged"))
    else:
        outs = build_config.outputs_dir(records or None)
        try:
            aw, sw, src = build_config.memory_records(outs)
            plan = build_config.memory_plan(aw, sw)
        except build_config.Bad as e:
            plan = None
            fails.append("the build's memory records: %s" % e)
        if plan is not None:
            print("memories expected, from the build's records (%s):" % "; ".join(src))
            seen = set()
            for region, tag, blk, ffw in plan:
                found = collections.Counter()
                for cell, insts in blocks.items():
                    if MEM.match(cell):
                        for i in insts:
                            if tag in i:
                                found[cell] += 1
                                seen.add(i)
                nff_r = fftag.get(tag, 0)
                okb = dict(found) == blk
                okf = (nff_r == 0) if ffw == 0 else (32 * ffw <= nff_r <= 32 * ffw + build_config.FF_SLACK)
                exp = " + ".join(["%s x%d" % kv for kv in sorted(blk.items())] + (["flip-flops for %d words" % ffw] if ffw else [])) or "nothing"
                got = " + ".join(["%s x%d" % kv for kv in sorted(found.items())] + (["%d flops in a flip-flop array" % nff_r] if nff_r else [])) or "nothing"
                print("  %-18s expected %s; found %s: %s" % (region + ":", exp, got, "ok" if okb and okf else "FAIL"))
                if not okb:
                    fails.append("%s: its blocks are %s, the build's records give %s" % (region, " + ".join("%s x%d" % kv for kv in sorted(found.items())) or "none", " + ".join("%s x%d" % kv for kv in sorted(blk.items())) or "none"))
                if not okf:
                    fails.append("%s: %d flops in a flip-flop array, %s expected" % (region, nff_r, "none" if ffw == 0 else "%d to %d (%d words)" % (32 * ffw, 32 * ffw + build_config.FF_SLACK, ffw)))
            # are the flip-flop memories on the scan chains, as the build's switch says?
            words = sum(ffw for _, _, _, ffw in plan)
            nplain, nall = plain.get("a flip-flop memory's array", 0), sum(fftag.values())
            if words:
                on = sw.get("OF_HARDEN_FF_SCAN", 0)
                # an expansion RAM's array has one enable flop (no enable of its own: a plain flop when the array is off the chains)
                nen, wen = plain.get("a flip-flop memory's enable flop", 0), sum(1 for a in build_config.ff_arrays(aw, sw) if a[4])
                ok = (nplain == 0 and nen == 0 and nall >= 32 * words) if on else (nplain == 32 * words and nen == wen)
                print("  flip-flop memories %s the scan chains (OF_HARDEN_FF_SCAN %d): %d of their %d flops are plain storage flops, %d plain enable flop(s) (%d expected), %d scan cells: %s" % (
                    "ON" if on else "off", on, nplain, nall, nen, 0 if on else wen, nall - nplain - nen, "ok" if ok else "FAIL"))
                if not ok:
                    fails.append("the flip-flop memories' flops: %d plain storage flops, %d plain enable flops and %d scan cells; with OF_HARDEN_FF_SCAN %d the storage flops (%d) must be %s" % (
                        nplain, nen, nall - nplain - nen, on, 32 * words, "scan cells, none plain" if on else "plain flops, off the chains, and the plain enable flops exactly %d (one for each expansion RAM's array)" % wen))
            stray = [i for cell, insts in blocks.items() if MEM.match(cell) for i in insts if i not in seen]
            if stray:
                fails.append("memory block(s) outside the four memory regions: %s" % "; ".join(stray))
            print("  in all: %s" % " ".join("%s=%d" % kv for kv in build_config.totals(plan).items()))
        # the round's two switched blocks of logic, as the build's tree has their switches
        try:
            ft = build_config.features(outs)
        except build_config.Bad as e:
            ft = None
            fails.append("the build's feature switches: %s" % e)
        if ft is not None:
            nx = feat.get("flash read block (g_xip.*)", 0)
            n2 = feat.get("second sensing peripheral (g_adc2nd.*)", 0)
            okx = (nx > 0) if ft["xip"] else (nx == 0)
            ok2 = (n2 > 0) if ft["adc2nd"] else (n2 == 0)
            print("features expected, from the build's records: %s" % "; ".join(ft["src"]))
            print("  flash read block: %s; %d flops named g_xip.* in the netlist%s: %s" % (
                "expected" if ft["xip"] else "not expected", nx,
                (" (the RTL has %d)" % build_config.XIP_FLOPS) if ft["xip"] and nx != build_config.XIP_FLOPS else "", "ok" if okx else "FAIL"))
            print("  second sensing peripheral: %s; %d flops named g_adc2nd.* in the netlist: %s" % (
                "expected" if ft["adc2nd"] else "not expected", n2, "ok" if ok2 else "FAIL"))
            if not okx:
                fails.append("the flash read block: %d flops named g_xip.*, the build's switch OF_HARDEN_XIP is %d" % (nx, ft["xip"]))
            if not ok2:
                fails.append("the second sensing peripheral: %d flops named g_adc2nd.*, the build's of_mem_config.vh %s OF_HARDEN_ADC2ND" % (n2, "defines" if ft["adc2nd"] else "does not define"))
    # the two extra enables of a macro with the zero on the input side: what drives them
    znets = [("this netlist", net)]
    if records is not None:
        gate = os.path.join(build_config.outputs_dir(records or None), "openframe_project_wrapper_gate.v")
        if os.path.isfile(gate) and os.path.abspath(gate) != os.path.abspath(net):
            znets.append(("the build's synthesis netlist", gate))
    nz = sum(1 for k in conv if sample_struct_check.ZKIND.match(k))
    ztot = 0
    for what, path in znets:
        zl, zf, zn = sample_struct_check.check(path)
        ztot += zn
        if zn or zf:
            print("the enables of the macros with the zero on the input side, %s (%s): %d macro(s)" % (what, path, zn))
            for line in zl:
                print(line)
        fails += ["samplep / samplez in %s: %s" % (what, f) for f in zf]
        if what == "this netlist" and zn != nz:
            fails.append("sample_struct_check.py judged %d macro(s) of a sar_macro_z kind in this netlist; the census counts %d" % (zn, nz))
    if not ztot:
        print("the enables of the macros with the zero on the input side: no such macro in %s: nothing to judge" % " or ".join(w for w, _ in znets))
    for f in fails:
        print("FAIL: %s" % f)
    print("CENSUS: %s (%d ADC macro(s), %d memory block(s), %d failure(s))" % (
        "FAIL" if fails else "PASS", len(conv), sum(len(v) for c, v in blocks.items() if MEM.match(c)), len(fails)))
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
