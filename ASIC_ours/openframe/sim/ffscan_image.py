#!/usr/bin/env python3
"""ffscan_image.py -- the contents of the flip-flop memories through the scan chains.

With the memory wrapper's switch OF_HARDEN_FF_SCAN at 1 (rtl/sl_sram_dffram.v) every
bit of a flip-flop memory is a scan flop on one of the chip's chains, so the scan
pins can LOAD a memory (shift a stream in) and DUMP it (shift the chain out). This
script turns a memory image into the stream to shift in, and a stream shifted out
back into an image. It needs the chains' order: the flops of each chain from the
scan input to the scan output, as the netlist that was built has them.

  ffscan_image.py order <netlist.v> <out.order> [<synthesis scan-chain report> | --by-port]
      traces the chains of a flat gate netlist (signoff/scan_membership.py's tracer)
      and writes "<chain> <position> <flop> <parity>" a line, position 0 nearest the
      scan input, parity 1 if an odd number of inverting links lies between the
      chain's head and the flop. Chains are named by the report when given (the
      chain whose first flop heads it), else chain0, chain1, ... in netlist order.
      With --by-port (a block's netlist whose scan inputs are ports) a chain is
      named after the net its head's scan input comes from, through buffers only,
      and the chains are written in the order of those names.

  ffscan_image.py load <order> <out.bits> [--si-inv <chain>=<0|1>]... <memory>=<image.hex>...
      <memory> is a regular expression that picks one memory's flops among the names
      ending RAM_reg[<word>][<bit>] (e.g. 'dmem_0.*u_ff'); <image.hex> has one 32-bit
      word a line ($readmemh form, word 0 first). Writes one line per shift clock,
      first clock first: one character per chain, the chains in the order file's
      order from the LEFT (so a line is a binary word whose most significant bit is
      the first chain): the bit to hold on that chain's scan input before the clock.
      Every chain is shifted as often as the LONGEST is long; a shorter chain's
      stream starts with zeros that fall out of its end. Flops of no image get 0.
      Prints the chains, their lengths and the number of clocks.

  ffscan_image.py dump <order> <in.bits> <memory> <words> <out.hex> [--so-inv <chain>=<0|1>]...
      <in.bits> has one line per shift clock, the same layout: what each chain's scan
      output showed BEFORE that clock (line 0: before any clock, with the scan enable
      high). Writes the memory's words; a bit that was x or z in the stream makes the
      whole word 'xxxxxxxx'. Exits 1 if a bit of the memory is on no chain.

A stream's bit meets an inverting link on its way (a flop's Q_N, an inverter): the
order file's parity says so for each flop, and --si-inv / --so-inv add an inversion
between the scan input and the chain's head or between its tail and the scan output
(none on this chip: its scan check requires each scan output to equal the scan input
delayed).
"""
import os
import re
import sys

BIT = re.compile(r"RAM_reg\[(\d+)\]\[(\d+)\]$")


def read_order(path):
    """[(chain name, [(flop, parity), ...])], chains in file order"""
    chains, idx = [], {}
    for line in open(path):
        p = line.split()
        if len(p) != 4:
            continue
        if p[0] not in idx:
            idx[p[0]] = len(chains)
            chains.append((p[0], []))
        ch = chains[idx[p[0]]][1]
        if int(p[1]) != len(ch):
            sys.exit("ffscan_image.py: %s: position %s of %s out of order" % (path, p[1], p[0]))
        ch.append((p[2], int(p[3])))
    if not chains:
        sys.exit("ffscan_image.py: no chain in %s" % path)
    return chains


def memory_bits(chains, regex, words=None):
    """{(word, bit): (chain index, position)} of the memory picked by regex"""
    rx, out = re.compile(regex), {}
    for c, (_, flops) in enumerate(chains):
        for j, (f, _) in enumerate(flops):
            m = BIT.search(f)
            if m and rx.search(f):
                key = (int(m.group(1)), int(m.group(2)))
                if key in out:
                    sys.exit("ffscan_image.py: '%s' picks bit %s twice (%s): not one memory" % (regex, key, f))
                out[key] = (c, j)
    if not out:
        sys.exit("ffscan_image.py: '%s' picks no flop ...RAM_reg[w][b] on the chains" % regex)
    nw = 1 + max(w for w, _ in out)
    if words is not None and nw != words:
        sys.exit("ffscan_image.py: '%s': words 0 to %d on the chains, %d expected" % (regex, nw - 1, words))
    miss = [(w, b) for w in range(nw) for b in range(32) if (w, b) not in out]
    if miss:
        sys.exit("ffscan_image.py: '%s': %d of %d bits are on no chain (e.g. word %d bit %d)"
                 % (regex, len(miss), nw * 32, miss[0][0], miss[0][1]))
    return out, nw


def inv_args(args, flag, chains):
    inv, rest, i = {n: 0 for n, _ in chains}, [], 0
    while i < len(args):
        if args[i] == flag:
            n, v = args[i + 1].split("=")
            if n not in inv:
                sys.exit("ffscan_image.py: %s names no chain of the order file: %s" % (flag, n))
            inv[n] = int(v)
            i += 2
        else:
            rest.append(args[i])
            i += 1
    return inv, rest


def cmd_order(args):
    if len(args) < 2:
        sys.exit(__doc__)
    sys.dont_write_bytecode = True
    sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "signoff"))
    import scan_membership as sm
    import ffscan_struct_check as fc
    inst = fc.read_netlist(args[0])
    link_inv = {}
    chains = sm.trace(inst, link_inv)
    names = {}
    if len(args) >= 3 and args[2] == "--by-port":
        out_of = {}                              # output net of a buffer -> its input net
        for i, (cell, pins) in inst.items():
            sig = set(pins) - sm.PG
            if sig == {"A", "X"} and not sm.INV.match(cell):
                out_of[pins["X"]] = pins["A"]
        for ch in chains:
            net, seen = inst[ch[0]][1].get("SCD"), set()
            while net in out_of and net not in seen:
                seen.add(net)
                net = out_of[net]
            names[ch[0]] = net
        if len(set(names.values())) != len(chains):
            sys.exit("ffscan_image.py: the chains' scan inputs are not distinct nets: %s" % sorted(names.values()))
        chains.sort(key=lambda ch: names[ch[0]])
    elif len(args) >= 3:
        for cname, bits in sm.read_report(args[2]):
            if bits:
                names[bits[0]] = cname
    with open(args[1], "w") as fh:
        for k, ch in enumerate(chains):
            cname, par = names.get(ch[0], "chain%d" % k), 0
            for pos, f in enumerate(ch):
                if f == "<branch>":
                    sys.exit("ffscan_image.py: chain %s branches after %d flops" % (cname, pos))
                if pos:
                    par ^= link_inv.get(f, 0)
                fh.write("%s %d %s %d\n" % (cname, pos, f, par))
    print("ffscan_image.py: %d chains traced: %s" % (len(chains), ", ".join(
        "%s %d" % (names.get(ch[0], "chain%d" % k), len(ch)) for k, ch in enumerate(chains))))


def cmd_load(args):
    if len(args) < 3:
        sys.exit(__doc__)
    chains = read_order(args[0])
    si_inv, rest = inv_args(args[2:], "--si-inv", chains)
    lmax = max(len(f) for _, f in chains)
    want = [[0] * len(f) for _, f in chains]          # the value each flop is to hold
    loaded = 0
    for spec in rest:
        regex, path = spec.rsplit("=", 1)
        bits, nw = memory_bits(chains, regex)
        img = [int(x, 16) for x in open(path).read().split() if not x.startswith("//")]
        if len(img) != nw:
            sys.exit("ffscan_image.py: %s has %d words, the memory '%s' %d" % (path, len(img), regex, nw))
        for (w, b), (c, j) in bits.items():
            want[c][j] = (img[w] >> b) & 1
        loaded += nw
    cols = []
    for c, (name, flops) in enumerate(chains):
        n = len(flops)
        col = [0] * lmax
        for j, (_, par) in enumerate(flops):
            # the flop at position j takes the bit held on the input before clock lmax-1-j
            col[lmax - 1 - j] = want[c][j] ^ par ^ si_inv[name]
        cols.append(col)
    with open(args[1], "w") as fh:
        for k in range(lmax):
            fh.write("".join(str(col[k]) for col in cols) + "\n")
    print("ffscan_image.py: %d words into %d chain(s) (%s): %d shift clocks"
          % (loaded, len(chains), ", ".join("%s %d" % (n, len(f)) for n, f in chains), lmax))


def cmd_dump(args):
    if len(args) < 5:
        sys.exit(__doc__)
    chains = read_order(args[0])
    so_inv, rest = inv_args(args[1:], "--so-inv", chains)
    stream, regex, words, out = rest[0], rest[1], int(rest[2]), rest[3]
    lines = [l.strip() for l in open(stream) if l.strip() and not l.startswith("//")]
    lmax = max(len(f) for _, f in chains)
    if len(lines) < lmax:
        sys.exit("ffscan_image.py: %s has %d lines, the longest chain %d flops" % (stream, len(lines), lmax))
    bits, nw = memory_bits(chains, regex, words)
    img, bad = [0] * nw, set()
    for (w, b), (c, j) in bits.items():
        name, flops = chains[c]
        n = len(flops)
        ch = lines[n - 1 - j][c]                 # the flop at position j shows before clock n-1-j
        if ch not in "01":
            bad.add(w)
            continue
        v = int(ch) ^ flops[n - 1][1] ^ flops[j][1] ^ so_inv[name]
        img[w] |= v << b
    with open(out, "w") as fh:
        for w in range(nw):
            fh.write(("xxxxxxxx" if w in bad else "%08x" % img[w]) + "\n")
    print("ffscan_image.py: %d words of '%s' read from %s%s" % (nw, regex, stream, ", %d with unknown bits" % len(bad) if bad else ""))
    return 1 if bad else 0


def main():
    if len(sys.argv) < 2 or sys.argv[1] not in ("order", "load", "dump"):
        sys.exit(__doc__)
    return {"order": cmd_order, "load": cmd_load, "dump": cmd_dump}[sys.argv[1]](sys.argv[2:])


if __name__ == "__main__":
    sys.exit(main())
