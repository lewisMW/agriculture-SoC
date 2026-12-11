#!/usr/bin/env python3
"""atpg_ffmem.py -- the flip-flop memories of a netlist in the whole-chip ATPG: what is set
apart from the fault model, counted and checked, and what is kept and reported apart.

  atpg_ffmem.py rules <netlist.v> <rules out> <groups out>
                [--records <outputs dir> | --no-records] [--bbox-out <netlist for the ATPG tool>]
                [--add <instance>] [--add-write <instance>] [--write-bound <cells a word>]
  atpg_ffmem.py report <groups> <Modus' fault listing> [<testmode faults> <testmode tested>]

A memory built from flip-flops (../rtl/sl_sram_dffram.v's OF_HARDEN_*_FF switches) is kept
off the scan chains: its storage flops are plain flops behind clock gates, which scan can
neither load nor observe. Left in the whole-chip ATPG they are tens of thousands of faults
no scan test can reach (8 Dec, the first netlist with the 256-word data memory: 399,566
static faults against 272,566 on the chip before it, and a coverage that stops near
67 %), although nothing the scan chains test got worse. A memory BLOCK is a black box to
the fault model: no fault is counted inside it. The arrays get the same treatment, openly:

SET APART (no fault counted; Modus' fault rule NOFAULT Instance "<name>" in CELL <module>,
one line a cell, in <rules out>):
  - the storage flops: a plain flop whose name holds <memory>u_sram_g_<size>.u_ff,
    .u_ff_lo or .u_ff_hi;
  - their clock gates (the gating cells of that name) and any buffer between a gate and
    its flops;
  - the read multiplexer: the cells between the storage flops' outputs and the memory's
    read data. Synthesis gives them no name of their own, so they are found by the
    wiring: every cell all of whose inputs come from storage flops, from cells already
    taken, or from the array's address register (directly, or buffered and decoded by
    cells that see nothing but address bits), at least one of them from the first two;
    to a fixed point. Their data inputs are unknown to every scan test.
KEPT in the fault model, and listed in <groups out> so that their coverage can be
reported apart (the "report" command, from Modus' report_faults listing of every fault).
The floor of the ATPG is judged on the tool's own test-mode figure, exactly as for a chip
with memory blocks: the tool holds the write paths' faults inactive, because only the
array could observe them, as it holds a block's write-side logic. With the test mode's
two numbers the report also prints, as a second line with no floor of its own, the
coverage WITH the write paths counted in (FFMEM_COVERAGE).
  - the write paths: the cells whose every path ends at the array (its data, enable or
    clock-gate inputs) and nowhere else: write data wiring, write-enable decode. Found by
    the wiring, to a fixed point, and VERIFIED after: a cell of the set with a load that
    is not of the array or of the set fails (--add-write <instance> is the control: an
    ordinary cell put into the set must fail). The size of the set is printed per stored
    bit and per word; the bound it must stay under is to be set from a routed netlist
    (whose buffers in the write-data wiring it must allow) and is not set yet;
  - the address register and the cells that buffer and decode it. The register's flops
    are scan-TYPE cells that are on no scan chain: the array's level is kept out of scan
    and synthesis used the cell's scan multiplexer as the register's enable (D is its own
    output, the scan-data pin the address, the scan-enable pin the enable). So no scan
    test loads or observes them, their faults and most of the decode's stay untested
    (15.5 % tested on the 8 Dec chip), and all of them ARE in the fault list the floor is
    judged on, as untested faults. (scan_membership.py expects exactly these cells off
    the chains, by name and width, from the build's records);
  - the read data: the pins that take the multiplexer's outputs.
CHECKED, so that the rule cannot take anything else out of the fault model (FAIL, exit 1):
  - per memory region the storage flops are exactly what the build's own records give
    (build_config.py: 32 a word; none where the records give no array). --records names
    the build's outputs directory (else OF_BUILD_OUTPUTS, else ../Cadence/outputs);
    --no-records skips this one comparison. (A netlist without any array passes
    without records; a netlist with one does not);
  - the clock gates are none or 4 to 8 a word (one a byte; a clock tree may double them),
    the read multiplexer at most one cell per stored bit;
  - the write paths (kept in the fault model, held inactive by the tool) are at most 10
    cells a word. By its shape the write side of an array is one enable cell per word and
    byte lane (4 a word) and the buffer trees of the 32 data bits and of the lane enables:
    5.0 cells a word in synthesis and after placement, 6.4 after the clock tree and 6.3
    after routing on the first chip with a 256-word array (8 Dec, set from that routed
    netlist). A set above the bound is no longer "the paths into the array" and fails, so
    that the group whose faults no scan test reaches cannot quietly grow
    (--write-bound <n> is the control of this bound);
  - every cell of the read multiplexer is verified again after the search: all of its
    inputs from the storage flops, the multiplexer or the address; and the multiplexer
    leaves through exactly 32 gates per array (the read data's bits; buffers after them
    not counted). --add <instance> is the control: it puts one more cell into the set
    before this verification, and an ordinary cell must then fail it.
The number of faults the rule stands for is printed as a prediction, 2 a connected pin;
run_atpg.sh compares it with what the tool really took out.
What tests the array, its write paths, the address decode beyond what scan reaches and
the read data is what tests the memory blocks: the boot ROM's read-back sum of the program
it loads (the instruction memory), the firmware memory test (sw/testcodes/of_mem_test)
and the gate-level runs of both. That is a functional test, not a scan test.
--bbox-out writes a copy of the netlist for the ATPG tool in which each storage flop is an
instance of an undefined module, of_ffmem_bit: a black box, so that the tool need not
carry thousands of unscanned flops through every test it generates (measured: the test
generation does not end within 15 min on the netlist as it is, and takes 5 min on the
copy). The fault rule names the same instances, so their faults are out either way; the
write paths stay in the fault model if build_faultmodel is told not to drop what only a
black box can observe (-ignoreblackbox no: run_atpg.sh does).
A netlist without a flip-flop memory gives two empty files and no copy (the tool then
takes the netlist itself). The simulation of the generated tests runs on the netlist as it is: the tests
expect an unknown wherever a memory's content shows, so a real value there is never
compared.
"""
import collections
import os
import re
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_config  # noqa: E402

ARRAY = re.compile(r"u_sram[_/]g_\w+?\.(u_ff(?:_lo|_hi)?)[_/.\[]")
OUTPINS = {"X", "Y", "Q", "Q_N", "GCLK", "COUT", "SUM", "HI", "LO", "Z"}
CELL = re.compile(r"^sky130_fd_sc_hd__(\w+?)_\d+$")
STMT = re.compile(r"^\s*(sky130_fd_sc_hd__\w+)\s+(\\\S+|[A-Za-z_][\w$]*(?:\[\d+\])*)\s*\((.*)\)\s*$", re.S)
CONN = re.compile(r"\.(\w+)\s*\(\s*([^()]*?)\s*\)")
CONST = re.compile(r"^1'b[01]$")
WORD = 32
WRITE_PATHS_PER_WORD = 10.0     # (see the header: 6.3 a word on the first routed netlist with an array)
OUTSIDE = "outside the four memory regions"


def kind(cell):
    m = CELL.match(cell)
    base = m.group(1) if m else cell
    if base.startswith("dlclk"):
        return "gate"
    if base.startswith("sdf") or base.startswith("sdl"):
        return "scan"
    if re.match(r"(df|dlx|dlr)", base):
        return "plain"
    return "comb"


def modules(text):
    return [(m.group(1), m.group(0)) for m in re.finditer(r"^\s*module\s+(\S+?)\s*[(;].*?^\s*endmodule", text, re.M | re.S)]


def region_of(names):
    return next((t for _, _, t in build_config.REGIONS if any(t in n for n in names)), OUTSIDE)


def rules(argv):
    if len(argv) < 3:
        sys.exit(__doc__)
    net, rules_out, groups_out = argv[:3]
    records, added, added_w, bbox, rest = "", [], [], None, list(argv[3:])
    wbound = WRITE_PATHS_PER_WORD
    while rest:
        a = rest.pop(0)
        if a == "--no-records":
            records = None
        elif a == "--records" and rest:
            records = rest.pop(0)
        elif a == "--add" and rest:
            added.append(rest.pop(0).lstrip("\\"))
        elif a == "--bbox-out" and rest:
            bbox = rest.pop(0)
        elif a == "--add-write" and rest:
            added_w.append(rest.pop(0).lstrip("\\"))
        elif a == "--write-bound" and rest:
            wbound = float(rest.pop(0))
        else:
            sys.exit(__doc__)
    text = open(net, errors="replace").read()
    fails, rule_lines, group_lines, stor_names = [], [], [], set()
    per = collections.defaultdict(collections.Counter)      # region tag -> counts
    pins_apart = 0
    if ".u_ff" in text:
        for mod, body in modules(text):
            if ".u_ff" not in body:
                continue
            insts = []                                      # (cell, name, {pin: net})
            for st in body.split(";"):
                m = STMT.match(st)
                if m:       # (a net's bit select may be on the next line: one spelling for a net)
                    insts.append((m.group(1), m.group(2).lstrip("\\"), {p: re.sub(r"\s+", " ", n) for p, n in CONN.findall(m.group(3))}))
            byname = {name: i for i, (_, name, _) in enumerate(insts)}
            K = [kind(c) for c, _, _ in insts]

            def outs(i):
                return [n for p, n in insts[i][2].items() if p in OUTPINS and n]

            def ins(i):
                return [n for p, n in insts[i][2].items() if p not in OUTPINS and n]

            stor = [i for i, (c, n, _) in enumerate(insts) if K[i] == "plain" and ARRAY.search(n)]
            if not stor:
                continue
            tag = region_of([insts[i][1] for i in stor])
            addr = [i for i, (c, n, _) in enumerate(insts) if K[i] == "scan" and ARRAY.search(n)]
            gates = [i for i, (c, n, _) in enumerate(insts) if K[i] == "gate" and ARRAY.search(n)]
            arrays = len(set(insts[i][1][:ARRAY.search(insts[i][1]).end(1)] for i in stor))
            loads = collections.defaultdict(list)           # net -> [(instance, pin)] that read it
            driver = {}                                     # net -> instance that drives it
            for i, (cell, name, pins) in enumerate(insts):
                for p, n in pins.items():
                    if not n:
                        continue
                    if p in OUTPINS:
                        driver[n] = i
                    else:
                        loads[n].append((i, p))
            stor_set, gate_set = set(stor), set(gates)
            # buffers between a clock gate and its flops: single-input cells on the gated clocks
            gbuf, work = set(), [n for i in gates for n in outs(i)]
            gnets = set(work)
            while work:
                n = work.pop()
                for i, p in loads.get(n, ()):
                    if K[i] == "comb" and i not in gbuf and len(ins(i)) == 1:
                        gbuf.add(i)
                        for o in outs(i):
                            if o not in gnets:
                                gnets.add(o)
                                work.append(o)
            # the address register's bits as the multiplexer sees them: buffered, inverted, decoded
            sel = set(n for i in addr for n in outs(i))
            work, seldrv = list(sel), set()
            while work:
                n = work.pop()
                for i, p in loads.get(n, ()):
                    if K[i] == "comb" and i not in seldrv and all(x in sel or CONST.match(x) for x in ins(i)):
                        seldrv.add(i)
                        for o in outs(i):
                            if o not in sel:
                                sel.add(o)
                                work.append(o)
            # the read multiplexer, to a fixed point
            data = set(n for i in stor for n in outs(i))
            cone, work = set(), list(data)
            while work:
                n = work.pop()
                for i, p in loads.get(n, ()):
                    if K[i] != "comb" or i in cone:
                        continue
                    nets = ins(i)
                    if all(x in data or x in sel or CONST.match(x) for x in nets) and any(x in data for x in nets):
                        cone.add(i)
                        for o in outs(i):
                            if o not in data:
                                data.add(o)
                                work.append(o)
            for a in added:                                 # the control: one more cell, unverified
                if a in byname:
                    cone.add(byname[a])
                else:
                    fails.append("--add: no instance %s in module %s" % (a, mod))
            # verification of the set as it now is
            data = set(n for i in stor for n in outs(i)) | set(n for i in cone for n in outs(i))
            for i in sorted(cone):
                nets = ins(i)
                if K[i] != "comb" or not (all(x in data or x in sel or CONST.match(x) for x in nets) and any(x in data for x in nets)):
                    fails.append("%s (%s) is in the set and is not of the read multiplexer: an input of it comes from elsewhere" % (insts[i][1], insts[i][0]))
            # where the multiplexer leaves: the pins that take its outputs, and its last gates
            recv, roots = [], set()
            for n in sorted(data):
                takers = [(i, p) for i, p in loads.get(n, ()) if i not in cone and i not in stor_set]
                if not takers:
                    continue
                recv += takers
                d = driver.get(n)                           # walk back through buffers to the last gate
                while d is not None and d in cone and len(ins(d)) == 1 and driver.get(ins(d)[0]) in cone:
                    d = driver.get(ins(d)[0])
                roots.add(d if d is not None else n)
            if len(roots) != WORD * arrays:
                fails.append("module %s: the read multiplexer leaves through %d gates for %d array(s), not %d each (the read data's bits)" % (mod, len(roots), arrays, WORD))
            # the write paths: cells whose outputs reach nothing but the array
            apart = stor_set | gate_set | gbuf
            wcone, changed = set(), True
            cand = [i for i in range(len(insts)) if K[i] == "comb" and i not in cone and i not in gbuf and i not in seldrv]
            while changed:
                changed = False
                for i in cand:
                    if i in wcone:
                        continue
                    o = outs(i)
                    if o and all(loads.get(n) and all((j in apart or j in wcone) for j, _ in loads[n]) for n in o):
                        wcone.add(i)
                        changed = True
            for a in added_w:                               # the control: one more cell, unverified
                if a in byname:
                    wcone.add(byname[a])
                else:
                    fails.append("--add-write: no instance %s in module %s" % (a, mod))
            # verification: nothing of the set may reach anything but the array or the set
            for i in sorted(wcone):
                o = outs(i)
                if K[i] != "comb" or not o or not all(loads.get(n) and all((j in apart or j in wcone) for j, _ in loads[n]) for n in o):
                    fails.append("%s (%s) is in the write paths' set and has a path to something that is not the array" % (insts[i][1], insts[i][0]))
            c = per[tag]
            c["storage flops"] += len(stor)
            c["clock gates"] += len(gates)
            c["buffers on the gated clocks"] += len(gbuf)
            c["cells of the read multiplexer"] += len(cone)
            c["arrays"] += arrays
            c["kept: cells of the write paths"] += len(wcone)
            c["kept: address register flops (scan cells)"] += len(addr)
            c["kept: cells that buffer or decode the address"] += len(seldrv)
            c["kept: pins that take the read data"] += len(set(recv))
            stor_names.update(insts[i][1] for i in stor)
            for i in sorted(stor_set | gate_set | gbuf | cone):
                rule_lines.append('NOFAULT Instance "%s" in CELL %s' % (insts[i][1], mod))
                pins_apart += len(insts[i][2])
            for grp, members in (("write paths", wcone), ("address register and decode", set(addr) | seldrv)):
                group_lines += ["%s\t%s\t%s\t*" % (grp, mod, insts[i][1]) for i in sorted(members)]
            group_lines += ["read data taken\t%s\t%s\t%s" % (mod, insts[i][1], p) for i, p in sorted(set(recv))]
    print("atpg_ffmem.py: %s" % net)
    on_chains = False
    if records is not None:
        try:
            aw, sw, src = build_config.memory_records(build_config.outputs_dir(records or None))
            plan = build_config.memory_plan(aw, sw)
        except build_config.Bad as e:
            plan = []
            if per:
                fails.append("the build's memory records: %s" % e)
            else:       # (a design without the records and without an array: nothing to compare)
                print("  no flip-flop array in the netlist and no memory records of a build to compare with (%s)" % e)
        on_scan = bool(plan) and sw.get("OF_HARDEN_FF_SCAN", 0)
        on_chains = bool(on_scan) and any(ffw for _, _, _, ffw in plan)
        for region, tag, _, ffw in plan:
            n = per.get(tag, {}).get("storage flops", 0)
            # (with the build's OF_HARDEN_FF_SCAN the arrays are on the scan chains: their flops are scan
            # cells, scan tests them, and nothing may be set apart)
            want = 0 if on_scan else WORD * ffw
            ok = n == want
            if ffw or n:
                print("  %-18s the records give %s%s; plain storage flops in the netlist: %d: %s" % (
                    region + ":", "flip-flops for %d words (%d bits)" % (ffw, WORD * ffw) if ffw else "no flip-flop array",
                    ", ON the scan chains (OF_HARDEN_FF_SCAN): none to set apart" if on_scan and ffw else "", n, "ok" if ok else "FAIL"))
            if not ok:
                fails.append("%s: %d plain storage flops of a flip-flop array, the build's records give %s" % (
                    region, n, ("none: the array is on the scan chains" if on_scan else WORD * ffw) if ffw else "no array"))
    if OUTSIDE in per:
        fails.append("storage flops of a flip-flop array outside the four memory regions")
    tot = collections.Counter()
    for tag, c in sorted(per.items()):
        bits = c["storage flops"]
        g = c["clock gates"]
        if not (g == 0 or bits // 8 <= g <= bits // 4):
            fails.append("%s: %d clock gates for %d stored bits (none, or one a byte up to two a byte)" % (tag, g, bits))
        if c["kept: cells of the write paths"] > wbound * bits / WORD:
            fails.append("%s: %d cells in the write paths of %d words: %.1f a word, over the bound of %.1f a word (the group no scan test reaches must stay the paths into the array)" % (
                tag, c["kept: cells of the write paths"], bits // WORD, c["kept: cells of the write paths"] * float(WORD) / bits, wbound))
        if c["cells of the read multiplexer"] > bits:
            fails.append("%s: %d cells in the read multiplexer for %d stored bits (more than one a bit)" % (tag, c["cells of the read multiplexer"], bits))
        print("  %s (%d array(s)): SET APART %d storage flops, %d clock gates, %d buffers on the gated clocks, %d cells of the read multiplexer; "
              "KEPT and reported apart: %d cells of the write paths (%.2f per stored bit, %.1f per word; bound %.1f per word), "
              "%d address register flops (scan-type cells on no chain: untestable by scan, counted as such) and %d cells that buffer or decode the address, %d pins that take the read data" % (
                  tag, c["arrays"], bits, g, c["buffers on the gated clocks"], c["cells of the read multiplexer"], c["kept: cells of the write paths"],
                  c["kept: cells of the write paths"] / float(bits), c["kept: cells of the write paths"] * float(WORD) / bits, wbound,
                  c["kept: address register flops (scan cells)"], c["kept: cells that buffer or decode the address"], c["kept: pins that take the read data"]))
        tot.update(c)
    if bbox and stor_names:
        nbb = 0

        def repl(m):
            nonlocal nbb
            if m.group(3).lstrip("\\") in stor_names and kind(m.group(1)) == "plain":
                nbb += 1
                return "of_ffmem_bit" + m.group(2) + m.group(3)
            return m.group(0)
        copy = re.sub(r"\b(sky130_fd_sc_hd__\w+)(\s+)(\\\S+|[A-Za-z_][\w$]*(?:\[\d+\])*)(?=\s*\()", repl, text)
        if nbb != len(stor_names):
            fails.append("%d storage flops found, %d made black boxes in the tool's copy" % (len(stor_names), nbb))
        open(bbox, "w").write(copy)
        print("  the ATPG tool's copy of the netlist: %d storage flop(s) are black boxes (module of_ffmem_bit, undefined) in %s" % (nbb, bbox))
    open(rules_out, "w").write("".join(l + "\n" for l in rule_lines))
    open(groups_out, "w").write("".join(l + "\n" for l in group_lines))
    if rule_lines:
        print("FFMEM: %d cell(s) set apart from the fault model (%d storage flops, %d clock gates and gated-clock buffers, %d cells of read multiplexers); "
              "predicted: about %d faults (2 a connected pin, %d pins). No fault is counted in them, as in a memory block. What tests the array, its write "
              "paths, the address decode beyond what scan reaches and the read data: the boot ROM's read-back sum of the program it loads (the instruction "
              "memory), the firmware memory test (of_mem_test) and the gate-level runs: a functional test, not a scan test" % (
                  len(rule_lines), tot["storage flops"], tot["clock gates"] + tot["buffers on the gated clocks"], tot["cells of the read multiplexer"], 2 * pins_apart, pins_apart))
    else:
        print("FFMEM: %s: nothing set apart" % ("the flip-flop memories are ON the scan chains (OF_HARDEN_FF_SCAN): their faults are in the fault model, tested by scan"
                                                 if on_chains else "no flip-flop memory in this netlist"))
    for f in fails[:12]:
        print("FAIL: %s" % f)
    if len(fails) > 12:
        print("FAIL: ... and %d more" % (len(fails) - 12))
    return 1 if fails else 0


def report(argv):
    if len(argv) not in (2, 4):
        sys.exit(__doc__)
    groups, listing = argv[:2]
    whole, pin = {}, {}                                     # instance -> group; (instance, pin) -> group
    for line in open(groups):
        g, mod, inst, p = line.rstrip("\n").split("\t")
        if p == "*":
            whole[inst] = g
        else:
            pin[(inst, p)] = g
    if not whole and not pin:
        print("FFMEM_KEPT: no flip-flop memory: nothing to report apart")
        return 0
    stat = collections.defaultdict(collections.Counter)
    for line in open(listing, errors="replace"):
        m = re.match(r"^\s*(\d+)\s+(\S+)\s+([IO]SA[01])\s+(\S+)\s+(\S.*\S)\s*$", line)
        if not m:
            continue
        path = m.group(5).replace("\\", "")
        if "." not in path:
            continue
        inst, p = path.rsplit(".", 1)
        # the listing names a cell by its path from the top; the groups by its name in its module:
        # drop leading path components until the name is known (names hold dots themselves)
        g, cand = None, inst
        while True:
            g = whole.get(cand) or pin.get((cand, p))
            if g or "." not in cand:
                break
            cand = cand.split(".", 1)[1]
        if g:
            st = m.group(2)
            st = st[1:] if st[:1] == "c" else st            # (c: a fault collapsed into another)
            stat[g]["faults"] += 1
            stat[g]["tested" if st[:1] == "T" else "redundant" if st[:1] == "R" else "inactive" if st[:1] == "i" else "untested"] += 1
    inactive = 0
    for g in ("write paths", "address register and decode", "read data taken"):
        c = stat.get(g, {})
        n = c.get("faults", 0)
        inactive += c.get("inactive", 0)
        print("FFMEM_KEPT: %-28s %6d faults in the fault model: %d tested by scan (%s), %d untested, %d redundant, %d held inactive by the tool (only the array could observe them)" % (
            g + ":", n, c.get("tested", 0), "%.1f %%" % (100.0 * c.get("tested", 0) / n) if n else "none listed",
            c.get("untested", 0), c.get("redundant", 0), c.get("inactive", 0)))
    if len(argv) == 4:
        faults, tested = int(argv[2]), int(argv[3])
        print("FFMEM_COVERAGE: with the write paths counted in (no floor of its own): %.2f %% = %d tested of %d (the test mode's %d faults and the %d kept faults the tool "
              "holds inactive); the tool's own test-mode figure, which the floor is judged on: %.2f %%" % (
                  100.0 * tested / (faults + inactive), tested, faults + inactive, faults, inactive, 100.0 * tested / faults))
    return 0


if __name__ == "__main__":
    if len(sys.argv) < 2 or sys.argv[1] not in ("rules", "report"):
        sys.exit(__doc__)
    sys.exit(rules(sys.argv[2:]) if sys.argv[1] == "rules" else report(sys.argv[2:]))
