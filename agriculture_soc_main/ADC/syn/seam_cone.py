#!/usr/bin/env python3
"""seam_cone.py: a structural check of the ADC macros' control pins.

For every control pin of every ADC macro in a flat gate-level netlist (the
block-level one seam_cone_genus.tcl writes, or any flat netlist that holds the
macros and the logic in front of them), walk the logic back from the pin to the
flops. The rule:

  sample, trima[4:0], trimb[4:0], lift[1:0]
      exactly ONE flop in the cone, and nothing between that flop and the pin
      but single-input cells (buffers, inverters, delay cells).
  samplep, samplez (the improved macros)
      ONE two-input gate, fed by the flop that drives the same macro's sample
      pin and by one other flop (the select, which moves only while the
      converter waits); buffers apart, nothing else. The macro's rule is that
      both enables fall AFTER sample and within 5 ns of it, which one gate
      behind sample's own flop gives by construction and a flop of their own
      would leave to clock skew and routing.

Two flops in one cone that change on the same edge can put a pulse on a line
that logically stands still, whatever the gates (a function hazard); a single
flop cannot. Not checked, on purpose: clk (the comparator clock, a gated clock)
and ctlp/ctln (flops behind one OR: driven bottom plates; sar_adc.v's header).

Usage: seam_cone.py [--expect-fail <pin>[,<pin>...]] <netlist.v> [<netlist.v> ...]
  exit 0 when every pin passes, 1 otherwise; the last line is
  "=== SEAM-CONE: <n> PASSED, <m> FAILED ===".
  --expect-fail sample,trima,trimb (a control: the netlist of the logic
  WITHOUT the pin registers): exit 0 only if every pin of the kinds named
  fails, and prints "=== SEAM-CONE-NEG: ... ===".
"""
import re
import sys

MACRO = re.compile(r"^sar_macro[a-z0-9_]*$")
PINS1 = ("sample", "trima", "trimb", "lift")       # one flop, buffers only
PINS2 = ("samplep", "samplez")                     # one gate behind sample's flop
FLOP = re.compile(r"__(s?df|s?edf|dl)[a-z]*_")     # dfrtp, dfstp, dfxtp, sdf..., latches
BUF = re.compile(r"__(buf|clkbuf|bufbuf|bufinv|inv|clkinv|clkinvlp|dlygate|dlymetal|clkdlybuf|lpflow_[a-z_]*buf)[a-z0-9]*_")
OUT_PINS = {"X", "Y", "Q", "Q_N", "HI", "LO", "COUT", "SUM", "GCLK", "Z"}
NOT_DATA = {"CLK", "CLK_N", "GATE", "GATE_N", "RESET_B", "SET_B", "SCD", "SCE", "DE",
            "VPWR", "VGND", "VPB", "VNB"}

TOK = re.compile(r"\\\S+|[A-Za-z_][A-Za-z0-9_$]*|\d+'[bhdBHD][0-9a-fA-FxXzZ_]+|\d+|[{}\[\]:,().;=]")


def strip_comments(t):
    t = re.sub(r"/\*.*?\*/", " ", t, flags=re.S)
    return re.sub(r"//[^\n]*", " ", t)


class Net:
    def __init__(self, text):
        self.width = {}        # bus name -> (msb, lsb)
        self.drv = {}          # bit -> (inst, cell, {pin: [bits]})
        self.alias = {}        # bit -> bit (assign)
        self.macros = []       # (inst, cell, {pin: [bits]})
        self.inputs = set()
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
            # an instance: <cell> <inst> ( .pin (expr), ... )
            if len(toks) < 3 or toks[2] != "(":
                continue
            cell, inst = toks[0], toks[1]
            conns, i = {}, 3
            while i < len(toks):
                if toks[i] == "." and False:
                    pass
                if toks[i] == "(" or toks[i] == "," or toks[i] == ")":
                    i += 1
                    continue
                # ".pin" arrives as tokens "." is not in TOK: pins come as bare names followed by "("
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
                for pin, b in conns.items():
                    if pin in OUT_PINS and b:
                        self.drv[b[0]] = (inst, cell, conns)

    def cone(self, bit):
        """(flops, gates, other sources) behind a net bit; single-input cells are walked through."""
        flops, gates, other, seen, todo = set(), set(), set(), set(), [bit]
        while todo:
            b = todo.pop()
            while b in self.alias:
                b = self.alias[b]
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
            inst, cell, conns = d
            if FLOP.search(cell):
                flops.add(inst)
                continue
            ins = [x for p, bs in conns.items() if p not in OUT_PINS and p not in NOT_DATA for x in bs]
            if not (BUF.search(cell) and len(ins) == 1):
                gates.add((inst, cell, len(ins)))
            todo += ins
        return flops, gates, other


def check(path, expect_fail):
    net = Net(open(path).read())
    np = nf = 0
    kinds_failed, kinds_seen = {}, {}
    if not net.macros:
        print("FAIL  %s: no ADC macro (sar_macro*) in the netlist" % path)
        return 0, 1, {}, {}
    for inst, cell, conns in sorted(net.macros):
        sflop = None
        for pin in PINS1 + PINS2:
            for k, bit in enumerate(conns.get(pin, [])):
                w = len(conns[pin])
                name = "%s (%s) %s%s" % (inst, cell, pin, "[%d]" % (w - 1 - k) if w > 1 else "")
                flops, gates, other = net.cone(bit)
                if pin in PINS1:
                    ok = len(flops) == 1 and not gates and not other
                    if pin == "sample" and ok:
                        sflop = next(iter(flops))
                else:
                    ok = (len(gates) == 1 and next(iter(gates))[2] == 2 and len(flops) == 2
                          and sflop in flops and not other)
                kinds_seen[pin] = kinds_seen.get(pin, 0) + 1
                if ok:
                    np += 1
                    print("PASS  %s: %s" % (name, ", ".join(sorted(flops)) +
                                             ("; one gate %s behind sample's flop" % next(iter(gates))[1] if gates else "")))
                else:
                    nf += 1
                    kinds_failed[pin] = kinds_failed.get(pin, 0) + 1
                    print("FAIL  %s: %d flop(s) %s; %d gate(s) %s%s" % (
                        name, len(flops), ",".join(sorted(flops))[:160], len(gates),
                        ",".join(sorted(g[1].replace("sky130_fd_sc_hd__", "") for g in gates))[:120],
                        ("; " + ", ".join(sorted(other))[:120]) if other else ""))
    return np, nf, kinds_failed, kinds_seen


def main():
    args, expect = sys.argv[1:], None
    if args[:1] == ["--expect-fail"]:
        expect, args = args[1].split(","), args[2:]
    if not args:
        sys.exit(__doc__)
    np = nf = 0
    failed, seen = {}, {}
    for p in args:
        a, b, kf, ks = check(p, expect)
        np += a
        nf += b
        for k, v in kf.items():
            failed[k] = failed.get(k, 0) + v
        for k, v in ks.items():
            seen[k] = seen.get(k, 0) + v
    if expect is None:
        print("=== SEAM-CONE: %d PASSED, %d FAILED ===" % (np, nf))
        sys.exit(1 if nf else 0)
    good = all(seen.get(k, 0) > 0 and failed.get(k, 0) == seen[k] for k in expect)
    print("=== SEAM-CONE-NEG: %s: %s ===" % (
        ", ".join("%s %d of %d pins fail" % (k, failed.get(k, 0), seen.get(k, 0)) for k in expect),
        "the netlist without the pin registers FAILS as it must" if good else "NOT DETECTED"))
    sys.exit(0 if good else 1)


if __name__ == "__main__":
    main()
