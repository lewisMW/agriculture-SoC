#!/usr/bin/env python3
"""sample_struct_check.py <gate netlist.v> [<gate netlist.v> ...]

The structure behind the two extra enables of an ADC macro with the zero on the input side
(a sar_macro_z kind: sar_macro_z, _zb, _zs, _zbs and their mirrors), in a synthesised or a
routed gate netlist (hierarchical or flat), text only.

The macro ends its sampling on three pins: sample, samplep and samplez. In the RTL each of
the two enables is "the converter's sample net AND a select flop", so that the three fall
from ONE edge of ONE net and an enable cannot move where `sample` does not. Synthesis kept
it so when it was looked at, but nothing binds a tool to keep it: an enable rebuilt from
the state flops behind `sample` would be the same function and could glitch where the
sample net does not. (run_adc_sample_edges.sh judges WHEN the three edges come; this
judges WHAT drives them.) For every such macro this requires, for samplep and for samplez:
  - the pin is driven by ONE two-input AND gate (sky130_fd_sc_hd__and2_*), through
    buffers only (buf, clkbuf, bufbuf, delay cells; an even number of inverters);
  - one input of that gate is the very net that is on this macro's `sample` pin: the two
    lead back, through buffers only, to the same output pin of the same cell;
  - the other input is a flip-flop's output Q, through buffers only.
Anything else between fails with the names. A netlist with no such macro passes with a
line saying so (SAMPLE_STRUCT: NONE). Prints the structure found per macro and
SAMPLE_STRUCT: PASS, NONE or FAIL; exit 0 unless FAIL.
"""
import re
import sys

sys.dont_write_bytecode = True
ZKIND = re.compile(r"^sar_macro_z\w*$")
SC = "sky130_fd_sc_hd__"
BUF = re.compile(r"^%s(buf|clkbuf|bufbuf|clkdlybuf4s\d+|dlygate4sd\d|dlymetal6s\ds|lpflow_clkbufkapwr)_\d+$" % SC)
INV = re.compile(r"^%s(inv|clkinv|clkinvlp|bufinv)_\d+$" % SC)
AND2 = re.compile(r"^%sand2_\d+$" % SC)
FLOP = re.compile(r"^%ss?e?df\w+_\d+$" % SC)
OUTPINS = ("X", "Y", "Q", "Q_N", "GCLK", "HI", "LO", "COUT", "SUM")
MOD = re.compile(r"^\s*module\s+(\S+?)\s*[(;].*?^\s*endmodule", re.M | re.S)
STMT = re.compile(r"^\s*(\S+)\s+(\\\S+|[A-Za-z_][\w$]*)\s*(?:\[\d+\]\s*)?\((.*)\)\s*$", re.S)
CONN = re.compile(r"\.(\w+)\s*\(\s*([^(){}]*?)\s*\)")
ASSIGN = re.compile(r"^\s*assign\s+(\S.*?)\s*=\s*(\S.*?)\s*$", re.S)


def norm(net):
    return re.sub(r"\s+", "", net).lstrip("\\")


class Module:
    def __init__(self, name, body):
        self.name = name
        self.inst = {}          # instance -> (cell, {pin: net})
        self.driver = {}        # net -> (instance, pin) of a standard cell's output
        self.other = {}         # net -> [(instance, cell, pin)] pins of cells that are not standard cells
        self.alias = {}
        self.ports = set()
        head = re.match(r"\s*module\s+\S+?\s*\((.*?)\)\s*;", body, re.S)
        if head:
            self.ports = set(norm(p) for p in head.group(1).split(","))
        for st in body.split(";"):
            if "(" not in st:
                m = ASSIGN.match(st)
                if m:
                    self.alias[norm(m.group(1))] = norm(m.group(2))
                continue
            m = ASSIGN.match(st)
            if m and not st.lstrip().startswith(SC):
                self.alias[norm(m.group(1))] = norm(m.group(2))
                continue
            m = STMT.match(st)
            if not m or m.group(1) in ("module", "input", "output", "inout", "wire", "assign"):
                continue
            cell, name = m.group(1), norm(m.group(2))
            pins = {p: norm(n) for p, n in CONN.findall(m.group(3))}
            self.inst[name] = (cell, pins)
            if cell.startswith(SC):
                for p in OUTPINS:
                    if pins.get(p):
                        self.driver[pins[p]] = (name, p)
            else:
                for p, n in pins.items():
                    if n:
                        self.other.setdefault(n, []).append((name, cell, p))

    def root(self, net):
        """follow a net back through buffers and inverters: (driver instance or None, its pin, inversions, cells passed, why it stopped)"""
        passed, inv, seen = [], 0, set()
        while True:
            n = net
            while n in self.alias and n not in seen:
                seen.add(n); n = self.alias[n]
            net = n
            d = self.driver.get(net)
            if d is None:
                why = "a port of module %s" % self.name if net in self.ports else "no standard cell drives it"
                o = [x for x in self.other.get(net, [])]
                if o:
                    why += " (on it: %s)" % ", ".join("%s pin %s of %s" % (c, p, i) for i, c, p in o[:3])
                return None, None, inv, passed, "net %s: %s" % (net, why)
            name, pin = d
            cell, pins = self.inst[name]
            if BUF.match(cell) or INV.match(cell):
                if name in seen:
                    return None, None, inv, passed, "a loop of buffers at %s" % name
                seen.add(name)
                inv += 1 if INV.match(cell) else 0
                passed.append("%s (%s)" % (name, cell[len(SC):]))
                net = pins.get("A", "")
                continue
            return name, pin, inv, passed, ""


def check(path):
    """(lines, failures, macros found) of one netlist"""
    text = open(path, errors="replace").read()
    lines, fails, nmac = [], [], 0
    if not re.search(r"^\s*sar_macro_z\w*\s", text, re.M):
        return ["  %s: no macro of a sar_macro_z kind" % path], [], 0
    for m in MOD.finditer(text):
        body = m.group(0)
        if not re.search(r"^\s*sar_macro_z\w*\s", body, re.M):
            continue
        mod = Module(m.group(1), body)
        for name, (cell, pins) in sorted(mod.inst.items()):
            if not ZKIND.match(cell):
                continue
            nmac += 1
            where = "%s %s (module %s)" % (cell, name, mod.name)
            s_net = pins.get("sample")
            if not s_net:
                fails.append("%s: no net on its sample pin" % where)
                lines.append("  %s: FAIL, no net on its sample pin" % where)
                continue
            s_drv, s_pin, s_inv, s_passed, s_why = mod.root(s_net)
            if s_drv is None:
                fails.append("%s: its sample net %s leads back to no cell (%s)" % (where, s_net, s_why))
                lines.append("  %s: FAIL, sample: %s" % (where, s_why))
                continue
            lines.append("  %s: sample <- net %s <- %s (%s)%s" % (where, s_net, s_drv, mod.inst[s_drv][0][len(SC):] if mod.inst[s_drv][0].startswith(SC) else mod.inst[s_drv][0],
                                                              ", through %d buffer(s)" % len(s_passed) if s_passed else ""))
            for pn in ("samplep", "samplez"):
                net = pins.get(pn)
                bad = None
                if not net:
                    bad = "no net on the pin"
                else:
                    g, gpin, ginv, gpassed, gwhy = mod.root(net)
                    if g is None:
                        bad = gwhy
                    elif ginv % 2:
                        bad = "an odd number of inverters between %s and the pin (%s)" % (g, ", ".join(gpassed))
                    elif not AND2.match(mod.inst[g][0]):
                        bad = "driven by %s, a %s, not a two-input AND gate" % (g, mod.inst[g][0])
                    else:
                        gp = mod.inst[g][1]
                        ins = []
                        for ip in ("A", "B"):
                            ins.append((ip,) + mod.root(gp.get(ip, "")))
                        same = [x for x in ins if x[1] == s_drv and x[2] == s_pin and (x[3] - s_inv) % 2 == 0]
                        if len(same) != 1:
                            bad = ("neither input of the AND gate %s is this macro's sample net (%s)" if not same else "both inputs of the AND gate %s are the sample net (%s)") % (
                                g, "; ".join("%s <- %s" % (x[0], ("%s pin %s (%s)" % (x[1], x[2], mod.inst[x[1]][0][len(SC):])) if x[1] else x[5]) for x in ins))
                        else:
                            o = [x for x in ins if x is not same[0]][0]
                            if o[1] is None:
                                bad = "the AND gate %s's other input %s: %s" % (g, o[0], o[5])
                            elif not FLOP.match(mod.inst[o[1]][0]) or o[2] != "Q" or o[3] % 2:
                                bad = "the AND gate %s's other input %s comes from %s pin %s (%s)%s, not from a flip-flop's Q through buffers" % (
                                    g, o[0], o[1], o[2], mod.inst[o[1]][0], ", inverted" if o[3] % 2 else "")
                            else:
                                nb = len(gpassed) + len(same[0][4]) + len(o[4])
                                lines.append("    %s <- %s (%s): %s = the sample net, %s <- flop %s (%s)%s: ok" % (
                                    pn, g, mod.inst[g][0][len(SC):], same[0][0], o[0], o[1], mod.inst[o[1]][0][len(SC):],
                                    "; %d buffer(s) on the way" % nb if nb else ""))
                if bad:
                    fails.append("%s, %s: %s" % (where, pn, bad))
                    lines.append("    %s: FAIL: %s" % (pn, bad))
    return lines, fails, nmac


def main(argv):
    if not argv:
        sys.exit(__doc__)
    allf, total = [], 0
    for path in argv:
        print("sample_struct_check.py: %s" % path)
        lines, fails, n = check(path)
        for line in lines:
            print(line)
        allf += fails
        total += n
    if allf:
        print("SAMPLE_STRUCT: FAIL (%d of the enables of %d macro(s) are not \"the macro's own sample net AND a flop\": %s)" % (len(allf), total, "; ".join(allf)[:900]))
        return 1
    if total == 0:
        print("SAMPLE_STRUCT: NONE (no macro of a sar_macro_z kind in %d netlist(s): nothing to judge)" % len(argv))
        return 0
    print("SAMPLE_STRUCT: PASS (%d macro(s) of a sar_macro_z kind in %d netlist(s): samplep and samplez each on one two-input AND gate of the macro's own sample net and a flop's output)" % (total, len(argv)))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
