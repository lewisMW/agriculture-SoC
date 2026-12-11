#!/usr/bin/env python3
"""seam_cone.py: a structural check of the ADC macros' control pins.

For every control pin of every ADC macro in a flat gate-level netlist (the
block-level one seam_cone_genus.tcl writes, or any flat netlist that holds the
macros and the logic in front of them, the routed chip's included), walk the
logic back from the pin to the flops. The rule for a REGISTERED pin:

  sample, trima[4:0], trimb[4:0], lift[1:0]
      exactly ONE flop in the cone, and nothing between that flop and the pin
      but single-input cells (buffers, inverters, delay cells). A latch or a
      clock gate behind the pin is a failure (a latch is open for half the
      clock and passes a pulse). For sample, trima and trimb the flop's clock,
      walked back through buffers, inverters and clock gates, must not come
      from another flop (a divided clock), must be on the rising edge when it
      reaches a port, and must be the same source and edge for all the pin
      registers of one macro. (lift's flops are on the ADC clock by design, in
      the submitted build too: their clock is printed, not judged.)
  samplep, samplez (the improved macros)
      ONE two-input AND / OR-type gate (not an XOR, not a mux), fed by the flop
      that drives the same macro's sample pin and by one other flop (the
      select, which moves only while the converter waits); buffers apart,
      nothing else.

Two flops in one cone that change on the same edge can put a pulse on a line
that logically stands still, whatever the gates (a function hazard); a single
flop cannot. Not checked, on purpose: clk (the comparator clock, a gated clock)
and ctlp/ctln (flops behind one OR: driven bottom plates; sar_adc.v's header).

Modes
  (default)     every pin above is held to the registered rule
                (PIN_REG_TRIM = 1 and PIN_REG_SAMPLE = 1).
  --trim-only   THE BUILD'S SETTING (PIN_REG_TRIM = 1, PIN_REG_SAMPLE = 0):
                trima, trimb and lift are held to the registered rule; sample,
                samplep and samplez must be as BEFORE the registers: sample
                decoded from two or more flops (a single flop there is a
                failure: the sample register is in), samplep / samplez from
                sample's flops and exactly one more; no latch, clock gate,
                port, constant or open net in them.
  --ref <netlist.v>   with --trim-only: a reference netlist of the same kind
                (the base's block synthesis for a block synthesis; the
                submitted build's routed netlist for a routed one). Each
                sample / samplep / samplez pin must then have the SAME flops
                (by name) and the SAME logic function of them as the pin of
                the same macro in the reference (compared by truth table over
                the flops; drive strengths and buffers do not matter). A cell
                whose function this script does not know is a failure.
  --pins <n>    the number of control pins that must be found in all the
                netlists together (the chip: 74 = 4 x 11 + 2 x 15; a block
                synthesis of the first peripheral 44, of the second 30). Any
                other count is a failure, so a macro or a pin that has gone
                missing cannot pass silently.
  --expect-fail <kind>[,<kind>...]   a control (a netlist WITHOUT the pin
                registers of those kinds): exit 0 only if every pin of the
                kinds named fails (and --pins, if given, is met); prints
                "=== SEAM-CONE-NEG: ... ===".
  --quiet       print the kinds' counts and the summary only, not a line a
                pin (for a whole-chip netlist).

A pin of a macro that is connected to nothing (".trima()"), or that the
instance does not list at all, is a FAILURE, not a skip.

Usage: seam_cone.py [--trim-only] [--ref <netlist.v>] [--pins <n>]
                    [--expect-fail <kinds>] [--quiet] <netlist.v> [<netlist.v> ...]
  exit 0 when every pin passes (and the count is right), 1 otherwise; the
  summary line is "=== SEAM-CONE: <n> PASSED, <m> FAILED ===" (with
  "[trim-only]" after the name in that mode).
"""
import itertools
import re
import sys

MACRO = re.compile(r"^sar_macro[a-z0-9_]*$")
PINS1 = ("sample", "trima", "trimb", "lift")       # one flop, buffers only
PINS2 = ("samplep", "samplez")                     # one gate behind sample's flop
SAMPLE_KIND = ("sample", "samplep", "samplez")     # as before the registers in --trim-only


def expected_pins(cell):
    """The control pins a macro kind has (a pin the instance does not list is a failure)."""
    return PINS1 + PINS2 if "_zg" in cell else ("sample", "trima", "trimb")


FLOP = re.compile(r"__s?e?df[a-z]*_")              # dfrtp, dfstp, dfxtp, dfrtn, sdf..., edf..., sedf...
LATCH = re.compile(r"__(dl[xr][tb][pn]|s?dlclkp|[a-z_]*latch[a-z_]*)_")   # transparent latches, clock gates
CKGATE = re.compile(r"__s?dlclkp_")
BUF = re.compile(r"__(buf|clkbuf|bufbuf|bufinv|inv|clkinv|clkinvlp|dlygate|dlymetal|clkdlybuf|lpflow_[a-z_]*buf)[a-z0-9]*_")
INV = re.compile(r"__(inv|clkinv|clkinvlp|bufinv)[a-z0-9]*_")
AND_OR_2 = re.compile(r"__(and2b?|nand2b?|or2b?|nor2b?)_")     # the one gate allowed behind samplep / samplez
OUT_PINS = {"X", "Y", "Q", "Q_N", "HI", "LO", "COUT", "SUM", "GCLK", "Z"}
NOT_DATA = {"CLK", "CLK_N", "GATE", "GATE_N", "RESET_B", "SET_B", "SCD", "SCE", "DE",
            "VPWR", "VGND", "VPB", "VNB"}

TOK = re.compile(r"\\\S+|[A-Za-z_][A-Za-z0-9_$]*|\d+'[bhdBHD][0-9a-fA-FxXzZ_]+|\d+|[{}\[\]:,().;=]")


class Unknown(Exception):
    pass


def strip_comments(t):
    t = re.sub(r"/\*.*?\*/", " ", t, flags=re.S)
    return re.sub(r"//[^\n]*", " ", t)


def cell_function(cell, ins, opin):
    """The output value of a standard cell from its data inputs ({pin: 0/1}); Unknown when not known here."""
    m = re.search(r"__([a-z0-9_]+?)_[0-9a-z]+$", cell)
    if not m:
        raise Unknown(cell)
    base = m.group(1)
    v = {p: (x ^ 1 if p.endswith("_N") else x) for p, x in ins.items()}     # inverted inputs (A_N, B1_N, ...)
    vals = list(v.values())
    if BUF.search(cell) and len(vals) == 1:
        return vals[0] ^ (1 if INV.search(cell) else 0)
    m = re.fullmatch(r"(and|or|nand|nor)\d(b{0,2})", base)
    if m:
        r = int(all(vals)) if m.group(1) in ("and", "nand") else int(any(vals))
        return r ^ (1 if m.group(1) in ("nand", "nor") else 0)
    if re.fullmatch(r"xn?or\d", base):
        return (sum(vals) & 1) ^ (1 if base.startswith("xn") else 0)
    if base in ("mux2", "mux2i") and set(v) == {"A0", "A1", "S"}:
        return (v["A1"] if v["S"] else v["A0"]) ^ (1 if base == "mux2i" else 0)
    if base == "maj3" and len(vals) == 3:
        return int(sum(vals) >= 2)
    if base == "conb":
        return 1 if opin == "HI" else 0
    m = re.fullmatch(r"([ao])\d+b{0,2}\d*([oa])(i?)", base)
    if m and m.group(1) != m.group(2):
        groups = {}
        for p, x in v.items():
            groups.setdefault(p[0], []).append(x)
        if m.group(1) == "a":      # AND inside a group, OR across the groups
            r = int(any(all(g) for g in groups.values()))
        else:                      # OR inside a group, AND across the groups
            r = int(all(any(g) for g in groups.values()))
        return r ^ (1 if m.group(3) else 0)
    raise Unknown(cell)


class Net:
    def __init__(self, text):
        self.width = {}        # bus name -> (msb, lsb)
        self.drv = {}          # bit -> (inst, cell, {pin: [bits]}, output pin)
        self.alias = {}        # bit -> bit (assign)
        self.macros = []       # (inst, cell, {pin: [bits]})
        self.inputs = set()
        self.by_inst = {}      # flop instance -> (cell, {pin: [bits]})
        self.parse(strip_comments(text))

    def bits(self, toks):
        """A connection expression's bits, MSB first."""
        out, i = [], 0
        while i < len(toks):
            t = toks[i]
            if t in "{},":
                i += 1
                continue
            if re.match(r"\d+'", t):
                n, v = t.split("'")
                base, digs = v[0].lower(), v[1:].replace("_", "")
                val = int(digs.replace("x", "0").replace("z", "0"), {"b": 2, "h": 16, "d": 10}[base])
                out += ["1'b%d" % ((val >> k) & 1) for k in range(int(n) - 1, -1, -1)]
                i += 1
                continue
            name = t
            i += 1
            if i < len(toks) and toks[i] == "[":
                j = toks.index("]", i)
                sel = toks[i + 1:j]
                i = j + 1
                if ":" in sel:
                    m, l = int(sel[0]), int(sel[2])
                    step = -1 if m >= l else 1
                    out += ["%s[%d]" % (name, k) for k in range(m, l + step, step)]
                else:
                    out.append("%s[%s]" % (name, sel[0]))
            elif name in self.width:
                m, l = self.width[name]
                step = -1 if m >= l else 1
                out += ["%s[%d]" % (name, k) for k in range(m, l + step, step)]
            else:
                out.append(name)
        return out

    def parse(self, text):
        for st in text.split(";"):
            toks = TOK.findall(st)
            if not toks:
                continue
            if toks[0] == "endmodule":
                toks = toks[1:]
                if not toks:
                    continue
            k = toks[0]
            if k == "module":
                continue
            if k in ("input", "output", "inout", "wire"):
                rest, rng = toks[1:], None
                if rest and rest[0] == "[":
                    j = rest.index("]")
                    rng = (int(rest[1]), int(rest[3]))
                    rest = rest[j + 1:]
                for n in rest:
                    if n == ",":
                        continue
                    if rng:
                        self.width[n] = rng
                    if k == "input":
                        self.inputs.add(n)
                continue
            if k == "assign":
                eq = toks.index("=")
                lhs, rhs = self.bits(toks[1:eq]), self.bits(toks[eq + 1:])
                for a, b in zip(lhs, rhs):
                    self.alias[a] = b
                continue
            # an instance: <cell> <inst> ( .pin (expr), ... ); "." is not a token: pins come as bare names before "("
            if len(toks) < 3 or toks[2] != "(":
                continue
            cell, inst = toks[0], toks[1]
            conns, i = {}, 3
            while i < len(toks):
                if toks[i] == "(" or toks[i] == "," or toks[i] == ")":
                    i += 1
                    continue
                pin = toks[i]
                if i + 1 < len(toks) and toks[i + 1] == "(":
                    depth, j = 1, i + 2
                    while depth:
                        if toks[j] == "(":
                            depth += 1
                        elif toks[j] == ")":
                            depth -= 1
                        j += 1
                    conns[pin] = self.bits(toks[i + 2:j - 1])
                    i = j
                else:
                    i += 1
            if MACRO.match(cell):
                self.macros.append((inst, cell, conns))
            else:
                if FLOP.search(cell):
                    self.by_inst[inst] = (cell, conns)
                for pin, b in conns.items():
                    if pin in OUT_PINS and b:
                        self.drv[b[0]] = (inst, cell, conns, pin)

    def resolve(self, b):
        while b in self.alias:
            b = self.alias[b]
        return b

    def cone(self, bit):
        """(flops, gates, other sources, latches / clock gates) behind a net bit; single-input cells are walked through."""
        flops, gates, other, latches, seen, todo = set(), set(), set(), set(), set(), [bit]
        while todo:
            b = self.resolve(todo.pop())
            if b in seen:
                continue
            seen.add(b)
            if b.startswith("1'b"):
                other.add("constant " + b)
                continue
            d = self.drv.get(b)
            if d is None:
                other.add(("port " if b.split("[")[0] in self.inputs else "undriven ") + b)
                continue
            inst, cell, conns, _ = d
            if LATCH.search(cell):
                latches.add((inst, cell))
                continue
            if FLOP.search(cell):
                flops.add(inst)
                continue
            ins = [x for p, bs in conns.items() if p not in OUT_PINS and p not in NOT_DATA for x in bs]
            if not (BUF.search(cell) and len(ins) == 1):
                gates.add((inst, cell, len(ins)))
            todo += ins
        return flops, gates, other, latches

    def clock_of(self, inst):
        """(source, rising?, problem or None) of a flop's clock, walked back through buffers, inverters, clock gates."""
        cell, conns = self.by_inst[inst]
        pin = "CLK_N" if "CLK_N" in conns else "CLK"
        if not conns.get(pin):
            return "none", True, "the flop has no clock connection"
        rising, b, seen = pin == "CLK", conns[pin][0], set()
        while True:
            b = self.resolve(b)
            if b in seen:
                return "loop " + b, rising, "a loop in the clock"
            seen.add(b)
            d = self.drv.get(b)
            if d is None:
                port = b.split("[")[0] in self.inputs
                return ("port " if port else "undriven ") + b, rising, None if port else "the clock is not driven"
            i2, c2, k2, _ = d
            if FLOP.search(c2):
                return "flop " + i2, rising, "the clock comes from a flop (%s): a divided clock" % i2
            if CKGATE.search(c2) and k2.get("CLK"):
                b = k2["CLK"][0]
                continue
            ins = [x for p, bs in k2.items() if p not in OUT_PINS and p not in NOT_DATA for x in bs]
            if BUF.search(c2) and len(ins) == 1:
                if INV.search(c2):
                    rising = not rising
                b = ins[0]
                continue
            return "cell " + i2, rising, None

    def value(self, bit, env, memo):
        """The logic value of a net bit for flop values env ({flop instance: 0/1}); Unknown for a cell not known."""
        b = self.resolve(bit)
        if b in memo:
            return memo[b]
        if b.startswith("1'b"):
            return int(b[3])
        d = self.drv.get(b)
        if d is None:
            raise Unknown("no driver: " + b)
        inst, cell, conns, opin = d
        if FLOP.search(cell):
            r = env[inst] ^ (1 if opin == "Q_N" else 0)
        elif LATCH.search(cell):
            raise Unknown(cell)
        else:
            ins = {p: self.value(bs[0], env, memo) for p, bs in conns.items()
                   if p not in OUT_PINS and p not in NOT_DATA and bs}
            r = cell_function(cell, ins, opin)
        memo[b] = r
        return r

    def table(self, bit, flops):
        """The truth table of a net bit over an ordered list of flops."""
        if len(flops) > 16:
            raise Unknown("more than 16 flops in the cone")
        return tuple(self.value(bit, dict(zip(flops, vals)), {})
                     for vals in itertools.product((0, 1), repeat=len(flops)))


def short(cells):
    return ",".join(sorted(c.replace("sky130_fd_sc_hd__", "") for c in cells))[:120]


def check(path, trim_only, ref, quiet):
    """One netlist. Returns (passed, failed, {kind: failed}, {kind: seen}, {kind: passed 'as before the registers'})."""
    net = Net(open(path).read())
    count = [0, 0]
    kinds_failed, kinds_seen, kinds_base = {}, {}, {}
    if not net.macros:
        print("FAIL  %s: no ADC macro (sar_macro*) in the netlist" % path)
        return 0, 1, {}, {}, {}
    refmac = {inst: (cell, conns) for inst, cell, conns in ref.macros} if ref else {}

    def result(ok, pin, name, text, base=False):
        kinds_seen[pin] = kinds_seen.get(pin, 0) + 1
        if ok:
            count[0] += 1
            if base:
                kinds_base[pin] = kinds_base.get(pin, 0) + 1
        else:
            count[1] += 1
            kinds_failed[pin] = kinds_failed.get(pin, 0) + 1
        if not quiet:
            print("%s  %s: %s" % ("PASS" if ok else "FAIL", name, text))

    for inst, cell, conns in sorted(net.macros):
        sflop, sflops = None, None
        regs = []               # (pin kind, name, flop) of this macro's pin registers, for the clock rule
        for pin in expected_pins(cell):
            if pin not in conns:
                result(False, pin, "%s (%s) %s" % (inst, cell, pin), "the instance does not list this pin")
                continue
            if not conns[pin]:
                result(False, pin, "%s (%s) %s" % (inst, cell, pin), "the pin is connected to nothing")
                continue
            for k, bit in enumerate(conns[pin]):
                w = len(conns[pin])
                name = "%s (%s) %s%s" % (inst, cell, pin, "[%d]" % (w - 1 - k) if w > 1 else "")
                flops, gates, other, latches = net.cone(bit)
                what = "%d flop(s) %s; %d gate(s) %s%s%s" % (
                    len(flops), ",".join(sorted(flops))[:160], len(gates), short(g[1] for g in gates),
                    ("; " + ", ".join(sorted(other))[:120]) if other else "",
                    ("; LATCH / CLOCK GATE behind the pin: " + short(l[1] for l in latches)) if latches else "")
                clean = not other and not latches
                if trim_only and pin in SAMPLE_KIND:
                    # as before the registers
                    if pin == "sample":
                        ok = clean and len(flops) >= 2
                        sflops = set(flops) if ok else None
                        why = "" if ok else (" (ONE flop: the sample register is in, not the build's setting)"
                                             if clean and len(flops) == 1 and not gates else "")
                    else:
                        ok = clean and sflops is not None and sflops < flops and len(flops - sflops) == 1
                        why = "" if ok else " (not sample's flops and one more)"
                    if ok and ref is not None:
                        rc = refmac.get(inst)
                        rbits = rc[1].get(pin, []) if rc else []
                        if not rc or len(rbits) != len(conns[pin]):
                            ok, why = False, " (the reference has no such macro pin)"
                        else:
                            rflops = ref.cone(rbits[k])[0]
                            if rflops != flops:
                                ok, why = False, " (NOT the reference's flops: %s)" % ",".join(sorted(rflops))[:160]
                            else:
                                order = sorted(flops)
                                try:
                                    if net.table(bit, order) != ref.table(rbits[k], order):
                                        ok, why = False, " (the reference's flops, ANOTHER function of them)"
                                    else:
                                        why = " = the reference's flops and function (%d rows)" % (1 << len(order))
                                except Unknown as e:
                                    ok, why = False, " (cannot compare the function: %s)" % e
                    result(ok, pin, name, ("as before the registers: " if ok else "") + what + why, base=ok)
                    continue
                if pin in PINS1:
                    if len(flops) == 1 and not gates and clean:
                        f = next(iter(flops))
                        regs.append((pin, name, f))     # judged with the clock rule below
                        if pin == "sample":
                            sflop = f
                    else:
                        result(False, pin, name, what)
                else:
                    ok = (len(gates) == 1 and next(iter(gates))[2] == 2 and len(flops) == 2
                          and sflop in flops and clean)
                    g = next(iter(gates))[1] if gates else ""
                    if ok and not AND_OR_2.search(g):
                        result(False, pin, name, what + " (the gate is not an AND / OR type)")
                    elif ok:
                        result(True, pin, name, ", ".join(sorted(flops)) + "; one gate %s behind sample's flop" % g)
                    else:
                        result(False, pin, name, what)
        # the clock rule for this macro's pin registers
        clocks = {f: net.clock_of(f) for _, _, f in regs}
        tally = {}
        for pin, _, f in regs:
            if pin != "lift":
                tally[clocks[f][:2]] = tally.get(clocks[f][:2], 0) + 1
        common = max(sorted(tally), key=lambda x: tally[x]) if tally else None
        for pin, name, f in regs:
            src, rising, problem = clocks[f]
            if pin == "lift":       # on the ADC clock by design: printed, not judged
                result(True, pin, name, "%s (clock %s, %s edge: not judged)" % (f, src, "rising" if rising else "falling"))
                continue
            if problem is None and src.startswith("port ") and not rising:
                problem = "the falling edge of %s" % src
            if problem is None and (src, rising) != common:
                problem = "another clock than this macro's other pin registers (%s, %s edge; theirs %s, %s edge)" % (
                    src, "rising" if rising else "falling", common[0], "rising" if common[1] else "falling")
            if problem:
                result(False, pin, name, "one flop %s, but its clock: %s" % (f, problem))
            else:
                result(True, pin, name, "%s (clock %s, %s edge)" % (f, src, "rising" if rising else "falling"))
    return count[0], count[1], kinds_failed, kinds_seen, kinds_base


def main():
    args = sys.argv[1:]
    expect, pins, trim_only, refpath, quiet = None, None, False, None, False
    while args and args[0].startswith("--"):
        a = args.pop(0)
        if a == "--expect-fail":
            expect = args.pop(0).split(",")
        elif a == "--pins":
            pins = int(args.pop(0))
        elif a == "--trim-only":
            trim_only = True
        elif a == "--ref":
            refpath = args.pop(0)
        elif a == "--quiet":
            quiet = True
        else:
            sys.exit("seam_cone.py: unknown option %s\n%s" % (a, __doc__))
    if not args:
        sys.exit(__doc__)
    if refpath and not trim_only:
        sys.exit("seam_cone.py: --ref goes with --trim-only")
    ref = Net(open(refpath).read()) if refpath else None
    np = nf = 0
    failed, seen, base = {}, {}, {}
    for p in args:
        a, b, kf, ks, kb = check(p, trim_only, ref, quiet)
        np += a
        nf += b
        for d, s in ((failed, kf), (seen, ks), (base, kb)):
            for k, v in s.items():
                d[k] = d.get(k, 0) + v
    print("kinds: " + "; ".join("%s %d of %d pass" % (k, seen[k] - failed.get(k, 0), seen[k])
                                 for k in PINS1 + PINS2 if k in seen))
    count_ok = True
    if pins is not None and np + nf != pins:
        count_ok = False
        print("FAIL  pin count: %d control pins found in the netlist(s), %d expected" % (np + nf, pins))
    extra = ""
    if trim_only:
        nb = sum(base.values())
        ns = sum(seen.get(k, 0) for k in SAMPLE_KIND)
        extra = " (%d of %d sample / samplep / samplez pins as before the registers%s; the others from one flop each)" % (
            nb, ns, ", each with the reference's flops and function" if ref is not None else "")
    print("=== SEAM-CONE%s: %d PASSED, %d FAILED%s%s ===" % (
        "[trim-only]" if trim_only else "", np, nf + (0 if count_ok else 1), extra,
        "" if pins is None else "; %d pins, %d expected" % (np + nf, pins)))
    if expect is None:
        sys.exit(1 if nf or not count_ok else 0)
    good = count_ok and all(seen.get(k, 0) > 0 and failed.get(k, 0) == seen[k] for k in expect)
    print("=== SEAM-CONE-NEG: %s: %s ===" % (
        ", ".join("%s %d of %d pins fail" % (k, failed.get(k, 0), seen.get(k, 0)) for k in expect),
        "the netlist without those pin registers FAILS as it must" if good else "NOT DETECTED"))
    sys.exit(0 if good else 1)


if __name__ == "__main__":
    main()
