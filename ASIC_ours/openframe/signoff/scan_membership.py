#!/usr/bin/env python3
"""scan_membership.py -- the scan chains of a routed gate netlist, traced through
its scan-data connections, against the chains synthesis built.

Usage: scan_membership.py <netlist.v> [<synthesis scan-chain report>] [--only CHAIN=PATTERN]...
                          [--def <scan DEF>] [--order <file>]

Each scan flop (sky130 sdf* cell) is followed back from its SCD pin, through
buffers, delay cells and inverters, to the flop whose Q or Q_N drives it: that is
the flop before it in its chain. A flop whose SCD comes from anything else heads
a chain. With the report (Genus report_scan_chains), each of its chains must be
found in the netlist with exactly the same flops; this catches flops moved
between chains by place and route. --only CHAIN=PATTERN also requires every flop
of that chain to have PATTERN in its name (e.g. chain_ACCEL=u_ss_accelerator).
--order <file> also writes every chain's flops in shift order with the polarity of
each relative to the chain's head (for a bench that loads chosen flops).
--off-chain ITEM[,ITEM...]: the scan flops that are on NO chain of the report must each be
of exactly one item, and each item must hold exactly its count. An item is PATTERN=N (N
cells whose name contains PATTERN), re:REGEX=N (N cells whose name matches), or a bare
PATTERN (any number, the older form). E.g. u_nanosoc_chip_cfg/=16 (the mode-capture
block's self-looped cells) and, on a chip with a flip-flop memory kept off the chains,
its address register by name and width (build_config.py offchain writes the items from
the build's records; run_scan_check.sh passes them). Any other scan flop left off the
chains fails by name (synthesis mapped it to a scan cell and stitched it nowhere: no
pattern can load or observe it), and so does an item with another count than its own.
Without the option they are counted and not judged.
The summary line states the chip's scan flops, those on the report's chains and those off.
Prints one line per chain and SCAN_MEMBERSHIP: PASS or FAIL; exit 0 only on PASS.
"""
import re
import sys

SFF = re.compile(r"sky130_fd_sc_hd__sdf\w*$")
PG = {"VPWR", "VGND", "VPB", "VNB"}


def name(s):
    return s.strip().lstrip("\\").strip()


def read_netlist(path):
    txt = open(path, errors="replace").read()
    inst = {}
    for m in re.finditer(r"^\s*(sky130_fd_sc_hd__\w+)\s+(\\\S+|\S+)\s*\((.*?)\);", txt, re.M | re.S):
        pins = {p: name(n) for p, n in re.findall(r"\.(\w+)\(\s*([^()]*?)\s*\)", m.group(3))}
        inst[name(m.group(2))] = (m.group(1), pins)
    return inst


INV = re.compile(r"sky130_fd_sc_hd__(inv|clkinv|clkinvlp|bufinv)_")


def trace(inst, inv_out=None):
    """The chains, head (nearest the scan input) first. With inv_out, a dict, it also
    gets inv_out[flop] = 1 if the link from the flop before it inverts (Q_N, or an
    odd number of inverters on the way), else 0."""
    driver = {}  # net -> (instance, kind, inverts)
    for i, (cell, pins) in inst.items():
        sig = set(pins) - PG
        if not SFF.match(cell) and sig in ({"A", "X"}, {"A", "Y"}):
            # one input, one output: a buffer, inverter, bufinv or delay cell
            driver[pins["X" if "X" in sig else "Y"]] = (i, "pass", 1 if INV.match(cell) else 0)
        elif SFF.match(cell):
            for q in ("Q", "Q_N"):
                if q in pins:
                    driver[pins[q]] = (i, "ff", 1 if q == "Q_N" else 0)
    flops = [i for i, (c, _) in inst.items() if SFF.match(c)]
    pred = {}
    for f in flops:
        net, seen, par = inst[f][1].get("SCD"), set(), 0
        while net in driver and net not in seen:
            seen.add(net)
            d, kind, inv = driver[net]
            par ^= inv
            if kind == "ff":
                if d != f:
                    pred[f] = d
                    if inv_out is not None:
                        inv_out[f] = par
                break
            net = inst[d][1].get("A")
    succ = {}
    for f, p in pred.items():
        succ.setdefault(p, []).append(f)
    chains = []
    for h in flops:
        if h in pred or h not in succ:
            continue  # not a head, or a lone flop (not stitched)
        ch, f = [h], h
        while len(succ.get(f, [])) == 1:
            f = succ[f][0]
            ch.append(f)
            if len(ch) > len(flops):
                break
        if len(succ.get(f, [])) > 1:
            ch.append("<branch>")
        chains.append(ch)
    return chains


def read_partitions(path):
    """chain name -> partition names, from the scan DEF (chain_X_segN_... -> chain_X)"""
    out = {}
    for seg, part in re.findall(r"-\s+(\S+)\s+\+\s+PARTITION\s+(\S+)", open(path).read()):
        out.setdefault(re.sub(r"_seg\d+_.*$", "", seg), set()).add(part)
    return out


def read_report(path):
    rep = open(path).read()
    out = []
    for c in re.split(r"(?m)^Chain \d+: ", rep)[1:]:
        cname = c.split()[0]
        bits = re.findall(r"(?m)^\s*bit\s+\d+\s+(\S+)", c)
        out.append((cname, bits))
    return out


def main():
    args = sys.argv[1:]
    only, rest, defpath, orderpath, offchain = [], [], None, None, None
    i = 0
    while i < len(args):
        if args[i] == "--only":
            only.append(args[i + 1].split("=", 1)); i += 2
        elif args[i] == "--off-chain":
            offchain = [x for x in args[i + 1].split(",") if x]; i += 2
        elif args[i] == "--def":
            defpath = args[i + 1]; i += 2
        elif args[i] == "--order":
            orderpath = args[i + 1]; i += 2
        else:
            rest.append(args[i]); i += 1
    inst = read_netlist(rest[0])
    link_inv = {}
    chains = trace(inst, link_inv)
    if orderpath:
        # every traced chain in shift order: "<chain> <position> <flop> <parity>", position
        # 0 at the head (the flop nearest the scan input), parity the number of inverting
        # links between the head and the flop, mod 2. The chain is named by synthesis's
        # report when given (the chain whose first flop heads it), else chain<k>.
        names = {}
        if len(rest) >= 2:
            for cname, bits in read_report(rest[1]):
                if bits:
                    names[bits[0]] = cname
        with open(orderpath, "w") as fh:
            for k, ch in enumerate(chains):
                cname, par = names.get(ch[0], "chain%d" % k), 0
                for pos, f in enumerate(ch):
                    if f == "<branch>":
                        break
                    if pos:
                        par ^= link_inv.get(f, 0)
                    fh.write("%s %d %s %d\n" % (cname, pos, f, par))
    print("SCAN_MEMBERSHIP: %d scan flops in the netlist, %d chains traced (lengths %s)"
          % (sum(1 for c, _ in inst.values() if SFF.match(c)), len(chains), sorted(len(c) for c in chains)))
    if len(rest) < 2:
        return 0
    fails = 0
    by_flop = {}
    for k, ch in enumerate(chains):
        for f in ch:
            by_flop[f] = k
    report = read_report(rest[1])
    # chains that share a scan partition may trade flops in place and route; they are
    # compared as a group (the union of their flops), a chain alone in its partitions
    # flop for flop
    parts = read_partitions(defpath) if defpath else {}
    group = {c: {c} for c, _ in report}
    for c1, _ in report:
        for c2, _ in report:
            if c1 != c2 and parts.get(c1, set()) & parts.get(c2, set()):
                group[c1].add(c2)
    traced = {}
    for cname, bits in report:
        k = by_flop.get(bits[0]) if bits else None
        if k is None:
            print("SCAN_MEMBERSHIP: %s: FAIL, its first flop %s heads no traced chain" % (cname, bits[0] if bits else "-"))
            fails += 1
            continue
        traced[cname] = chains[k]
    synth = dict(report)
    done = set()
    for cname, bits in report:
        if cname not in traced or cname in done:
            continue
        g = sorted(c for c in group[cname] if c in traced)
        done.update(g)
        want = set().union(*(set(synth[c]) for c in g))
        got = set().union(*(set(traced[c]) for c in g))
        miss, extra = sorted(want - got), sorted(got - want)
        what = cname if len(g) == 1 else "+".join(g) + " (one partition)"
        line = "SCAN_MEMBERSHIP: %s: %d flops in synthesis, %d traced" % (what, len(want), len(got))
        if miss or extra or "<branch>" in got:
            fails += 1
            print("%s: FAIL, %d missing (e.g. %s), %d extra (e.g. %s)" % (line, len(miss), miss[:2], len(extra), extra[:2]))
        else:
            print("%s: PASS, same flops" % line)
    for cname, bits in report:
        k = by_flop.get(bits[0]) if bits else None
        if k is None:
            continue
        for c, pat in only:
            if c == cname:
                bad = [f for f in chains[k] if pat not in f]
                if bad:
                    fails += 1
                    print("SCAN_MEMBERSHIP: %s: FAIL, %d flops outside %s (e.g. %s)" % (cname, len(bad), pat, bad[:2]))
                else:
                    print("SCAN_MEMBERSHIP: %s: PASS, all %d flops in %s" % (cname, len(chains[k]), pat))
    # the scan flops on no chain of the report
    on = set()
    for cname, _ in report:
        on.update(traced.get(cname, ()))
    nsff = sum(1 for c, _ in inst.values() if SFF.match(c))
    off = sorted(i for i, (c, _) in inst.items() if SFF.match(c) and i not in on)
    line = "SCAN_MEMBERSHIP: %d scan flops in the netlist = %d on the report's %d chain(s) (synthesis: %d) + %d on none" % (
        nsff, len(on - {"<branch>"}), len(report), sum(len(b) for _, b in report), len(off))
    if offchain is None:
        print(line + " (not judged: no --off-chain)")
    else:
        items = []                                  # (text, test, wanted count or None)
        for it in offchain:
            pat, _, cnt = it.rpartition("=") if re.search(r"=\d+$", it) else (it, "", "")
            want = int(cnt) if cnt else None
            if pat.startswith("re:"):
                rx = re.compile(pat[3:])
                items.append((it, (lambda f, rx=rx: bool(rx.search(f))), want))
            else:
                items.append((it, (lambda f, pat=pat: pat in f), want))
        counts, stray = [0] * len(items), []
        for f in off:
            hit = [k for k, (_, test, _) in enumerate(items) if test(f)]
            if len(hit) == 1:
                counts[hit[0]] += 1
            else:
                stray.append(f)
        wrong = ["%s holds %d" % (it, n) for (it, _, want), n in zip(items, counts) if want is not None and n != want]
        if stray or wrong:
            fails += 1
            print("%s: FAIL%s%s" % (line, (", %d of them in no item of the build's list (%s)" % (len(stray), ", ".join(stray[:4]))) if stray else "",
                                    (", " + "; ".join(wrong)) if wrong else ""))
        else:
            print("%s: PASS, exactly the build's list: %s" % (line, "; ".join("%s (%d)" % (it, n) for (it, _, _), n in zip(items, counts))))
    print("SCAN_MEMBERSHIP: %s" % ("PASS" if fails == 0 else "FAIL (%d)" % fails))
    return 0 if fails == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
