#!/usr/bin/env python3
"""strap_pad_check.py <netlist.v[.gz]> [--outputs <dir>]
strap_pad_check.py --print-strap [--outputs <dir>]

The flash-programming strap FLASH_PROG and the second reference's pad, checked in a gate
netlist against the build's own records (9 Dec). The strap is GPIO 14, or GPIO 35 on a
chip with the second sensing peripheral (`define OF_HARDEN_ADC2ND, config.tcl's adc_2nd):
the wrapper then makes pad 14 that peripheral's reference, an analog pad, and pad 35 the
strap. A reference on a pad that is still the strap (an input with the pad's pull-down)
would read high and hold the chip in reset; a strap left on the old pad would leave the
chip unprogrammable. config.tcl decides the reference's pad from the wrapper's RTL; this
closes the loop on what synthesis (or place and route) actually built.

Reads ONLY the top module openframe_project_wrapper of the netlist (the synthesis netlist
Cadence/outputs/openframe_project_wrapper_gate.v, or the flat netlist of a routed database
that sim/write_sim_netlist.tcl writes), and from <outputs> (default OF_BUILD_OUTPUTS, else
this tree's Cadence/outputs):
  of_mem_config.vh   `define OF_HARDEN_ADC2ND: the strap is gpio_in[35], else gpio_in[14]
  of_adc_vref.txt    the converters' reference nets (analog_io[14] or analog_noesd_io[14]
                     named: the second reference is on pad 14)
Requires:
  P1 the strap's pad has the configuration of an input with the pad's pull-down (CF_gpio_config
     MODE 2: drive mode 111 with output 0 and the driver on, input buffer on, every other
     configuration output 0), each output a constant; and its gpio_in has a load, every one a
     standard cell of the wrapper (none a port of a block below: the strap is not a port pin)
  P2 with OF_HARDEN_ADC2ND: pad 14 has the analog configuration (CF_gpio_config MODE 0: drive
     mode 000, input buffer off, output off, every other output 0), each output a constant, and
     gpio_in[14] has NO load (whether the reference is on pad 14 or, as a fallback, on pad 15)
  P3 the records agree: a reference on pad 14 only on a chip with OF_HARDEN_ADC2ND
Prints the lines "STRAP_PAD: ..." and "STRAP_PAD: PASS" or "STRAP_PAD: FAIL (<n>)"; exit 0
only on PASS. Cells are counted by type and pin; no instance name is printed.
--print-strap prints the strap's port for the build (gpio_in[14] or gpio_in[35]) and exits:
reset_struct_check.py --strap takes it.
"""
import gzip
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
TREE_OUTPUTS = os.path.join(HERE, "..", "Cadence", "outputs")
CFG_OUTS = ["gpio_dm2", "gpio_dm1", "gpio_dm0", "gpio_inp_dis", "gpio_oeb", "gpio_out", "gpio_analog_en",
            "gpio_analog_sel", "gpio_analog_pol", "gpio_ib_mode_sel", "gpio_vtrip_sel", "gpio_slow_sel",
            "gpio_holdover"]
ZERO = dict((o, 0) for o in CFG_OUTS)
# CF_gpio_config MODE 2 (INPUT_PD) and MODE 0 (ANALOG), as the frame's pads take them
INPUT_PD = dict(ZERO, gpio_dm2=1, gpio_dm1=1, gpio_dm0=1)
ANALOG = dict(ZERO, gpio_inp_dis=1, gpio_oeb=1)
STD = "sky130_"
OUT_PINS = {"X", "Y", "Q", "Q_N", "HI", "LO", "COUT", "SUM", "GCLK"}
BUF = re.compile(r"__(buf|clkbuf|dlygate|dlymetal|probe_p|lpflow_isobufsrc)")
INV = re.compile(r"__(inv|clkinv)")


def outputs_dir(argv):
    if "--outputs" in argv:
        return argv[argv.index("--outputs") + 1]
    return os.environ.get("OF_BUILD_OUTPUTS") or TREE_OUTPUTS


def records(outs):
    """(adc2nd, [reference nets], [lines saying where from])"""
    vh = os.path.join(outs, "of_mem_config.vh")
    if not os.path.exists(vh):
        sys.exit("strap_pad_check.py: no %s: the build's records are needed (OF_BUILD_OUTPUTS or --outputs)" % vh)
    text = re.sub(r"//[^\n]*", "", open(vh).read())
    adc2nd = re.search(r"^\s*`define\s+OF_HARDEN_ADC2ND\b", text, re.M) is not None
    vf = os.path.join(outs, "of_adc_vref.txt")
    vrefs = open(vf).read().split() if os.path.exists(vf) else []
    src = ["%s: %s`define OF_HARDEN_ADC2ND" % (vh, "" if adc2nd else "no "),
           "%s: %s" % (vf, " ".join(vrefs) if vrefs else "(none: a build from before that record)")]
    return adc2nd, vrefs, src


def strap_pad(adc2nd):
    return 35 if adc2nd else 14


def read_top(path):
    op = gzip.open if path.endswith(".gz") else open
    with op(path, "rt", errors="replace") as f:
        text = f.read()
    m = re.search(r"(?ms)^\s*module\s+openframe_project_wrapper\b.*?^\s*endmodule", text)
    if not m:
        sys.exit("strap_pad_check.py: no module openframe_project_wrapper in %s" % path)
    top = re.sub(r"/\*.*?\*/", " ", m.group(0), flags=re.S)
    return re.sub(r"//[^\n]*", "", top)


def norm(s):
    s = s.strip()
    return s[1:].strip() if s.startswith("\\") else s


def widths(top):
    w = {}
    for d in re.finditer(r"\b(?:input|output|inout|wire)\s+(\[(\d+):(\d+)\]\s*)?([^;]*);", top):
        for n in d.group(4).split(","):
            n = norm(n)
            if n:
                w[n] = (int(d.group(2)), int(d.group(3))) if d.group(1) else None
    return w


def bits(expr, w):
    """the single-bit nets an expression names, in order (concatenations, ranges, whole buses)"""
    e = expr.strip()
    if not e:
        return []
    if e.startswith("{") and e.endswith("}"):
        out = []
        for part in re.split(r",(?![^\[]*\])", e[1:-1]):
            out += bits(part, w)
        return out
    m = re.fullmatch(r"(\\\S+|[A-Za-z_][\w$]*)\s*\[(\d+):(\d+)\]", e)
    if m:
        hi, lo = int(m.group(2)), int(m.group(3))
        st = -1 if hi >= lo else 1
        return ["%s[%d]" % (norm(m.group(1)), b) for b in range(hi, lo + st, st)]
    m = re.fullmatch(r"(\\\S+|[A-Za-z_][\w$]*)\s*\[(\d+)\]", e)
    if m:
        return ["%s[%d]" % (norm(m.group(1)), int(m.group(2)))]
    n = norm(e)
    if n in w and w[n]:
        hi, lo = w[n]
        st = -1 if hi >= lo else 1
        return ["%s[%d]" % (n, b) for b in range(hi, lo + st, st)]
    return [n]


INST = re.compile(r"^\s*([A-Za-z_][\w$]*)\s+(?:#\s*\(.*?\)\s*)?(\\\S+|[A-Za-z_][\w$\[\]\.]*)\s*\((.*)\)\s*$", re.S)
PIN = re.compile(r"\.(\w+)\s*\(\s*(.*?)\s*\)(?=\s*,\s*\.|\s*$)", re.S)
KEYW = {"module", "input", "output", "inout", "wire", "reg", "assign", "supply0", "supply1", "endmodule", "tri"}


def parse(top):
    """(cells [(type, name, {pin: [bits]})], assigns {lhs bit: rhs bit or constant})"""
    w = widths(top)
    cells, assigns = [], {}
    for s in top.split(";"):
        a = re.match(r"^\s*assign\s+(.+?)\s*=\s*(.+?)\s*$", s, re.S)
        if a:
            lhs, rhs = bits(a.group(1), w), a.group(2).strip()
            cr = re.fullmatch(r"(\d+)'[bB]([01]+)", rhs)
            if cr:
                vals = [int(c) for c in cr.group(2).zfill(len(lhs))[-len(lhs):]] if lhs else []
                for l, v in zip(lhs, vals):
                    assigns[l] = v
            else:
                for l, r in zip(lhs, bits(rhs, w)):
                    assigns[l] = r
            continue
        m = INST.match(s)
        if not m or m.group(1) in KEYW:
            continue
        pins = {}
        for p, e in PIN.findall(m.group(3)):
            pins[p] = bits(e, w)
        cells.append((m.group(1), norm(m.group(2)), pins))
    return cells, assigns


def check(path, outs):
    adc2nd, vrefs, src = records(outs)
    sp = strap_pad(adc2nd)
    on14 = [v for v in vrefs if re.fullmatch(r"analog(_noesd)?_io\[14\]", v)]
    for s in src:
        print("STRAP_PAD: record %s" % s)
    print("STRAP_PAD: the build's strap FLASH_PROG: gpio_in[%d] (pad %d)%s" % (
        sp, sp, "; pad 14 the second peripheral's reference pad (analog)" if adc2nd else ""))
    top = read_top(path)
    cells, assigns = parse(top)
    del top
    driver = {}
    for typ, name, pins in cells:
        for p, bl in pins.items():
            if typ.startswith(STD) and p in OUT_PINS:
                for b in bl:
                    driver[b] = (typ, p, pins)
    fails = 0

    def value(net, depth=0):
        """the constant on a net, or None, and what it came from"""
        if depth > 20:
            return None, "a chain too long"
        if isinstance(net, int):
            return net, "a constant"
        if net in ("1'b0", "1'h0", "0"):
            return 0, "a constant"
        if net in ("1'b1", "1'h1", "1"):
            return 1, "a constant"
        m = re.fullmatch(r"gpio_loopback_(zero|one)\[\d+\]", net)
        if m:
            return (0 if m.group(1) == "zero" else 1), net
        if net in assigns:
            return value(assigns[net], depth + 1)
        if net in driver:
            typ, p, pins = driver[net]
            if typ.endswith("__conb_1"):
                return (1 if p == "HI" else 0), typ
            if BUF.search(typ) and "A" in pins and len(pins["A"]) == 1:
                return value(pins["A"][0], depth + 1)
            if INV.search(typ) and "A" in pins and len(pins["A"]) == 1:
                v, why = value(pins["A"][0], depth + 1)
                return (None if v is None else 1 - v), why
            return None, "%s .%s" % (typ, p)
        return None, "nothing found driving it"

    def word(pad, want, what):
        nonlocal fails
        got, bad = [], []
        for o in CFG_OUTS:
            v, why = value("%s[%d]" % (o, pad))
            got.append("%s %s" % (o.replace("gpio_", ""), "?" if v is None else v))
            if v is None:
                bad.append("%s[%d] is not a constant (%s)" % (o, pad, why))
            elif v != want[o]:
                bad.append("%s[%d] is %d, %d wanted" % (o, pad, v, want[o]))
        ok = not bad
        print("STRAP_PAD: pad %d (%s): %s: %s" % (pad, what, ", ".join(got), "ok" if ok else "FAIL: " + "; ".join(bad)))
        if not ok:
            fails += 1

    # every cell pin on a net, and the nets assigned from a net
    on_net, fwd = {}, {}
    for typ, name, pins in cells:
        for p, bl in pins.items():
            for b in bl:
                on_net.setdefault(b, []).append((typ, name, p, pins))
    for l, r in assigns.items():
        if isinstance(r, str):
            fwd.setdefault(r, []).append(l)

    def loads(pad):
        """([(cell type, pin, below)], buffers passed, antenna diodes): what gpio_in[pad] reaches in the top
        module, through assigns and through the buffers place and route inserts (a flat netlist's input
        buffer); a cell is 'below' when it is a block's port (synthesis netlist) or its name is a
        hierarchical one (a flat netlist: a cell inside a block)"""
        todo, seen, out, nbuf, ndio = ["gpio_in[%d]" % pad], set(), [], 0, 0
        while todo:
            n = todo.pop()
            if n in seen:
                continue
            seen.add(n)
            todo += fwd.get(n, [])
            if n != "gpio_in[%d]" % pad and n.split("[")[0] in CFG_OUTS:
                out.append(("assign", n.split("[")[0], False))       # passed straight to a pad output
            for typ, name, p, pins in on_net.get(n, []):
                if typ.startswith(STD) and p in OUT_PINS:
                    continue                                       # (a driver: not a load)
                if typ.startswith(STD) and "__diode" in typ:
                    ndio += 1
                    continue
                if typ.startswith(STD) and BUF.search(typ) and p == "A" and "/" not in name:
                    nbuf += 1
                    for q in ("X",):
                        todo += pins.get(q, [])
                    continue
                out.append((typ, p, (not typ.startswith(STD)) or ("/" in name)))
        return out, nbuf, ndio

    def summary(ld, nbuf, ndio):
        c = {}
        for typ, p, below in ld:
            # (a block below is not named: its module may hold the licensed processor)
            if typ == "assign":
                k = "assigned to %s" % p
            elif not typ.startswith(STD):
                k = "a port of a block below"
            else:
                k = "%s.%s%s" % (typ.replace("sky130_fd_sc_hd__", ""), p, " (a cell inside a block below)" if below else "")
            c[k] = c.get(k, 0) + 1
        s = ", ".join("%s x%d" % kv for kv in sorted(c.items())) or "none"
        extra = [x for x in ("%d buffer(s) passed" % nbuf if nbuf else "", "%d antenna diode(s) not counted" % ndio if ndio else "") if x]
        return s + (" (%s)" % "; ".join(extra) if extra else "")

    # P1 the strap
    word(sp, INPUT_PD, "the strap: an input with the pad's pull-down")
    ld, nb, nd = loads(sp)
    below = [x for x in ld if x[2]]
    ok = bool(ld) and not below
    print("STRAP_PAD: gpio_in[%d] (the strap): %d load(s): %s: %s" % (
        sp, len(ld), summary(ld, nb, nd),
        "ok" if ok else ("FAIL: the strap reaches nothing" if not ld else "FAIL: it reaches a block below (a port pin's way, not the wrapper's strap logic)")))
    if not ok:
        fails += 1
    # P2 pad 14 with the second peripheral
    if adc2nd:
        word(14, ANALOG, "the second reference's pad%s" % ("" if on14 else "; the reference itself is on pad 15 in this build"))
        ld14, nb14, nd14 = loads(14)
        bad14 = ld14 or nb14
        print("STRAP_PAD: gpio_in[14] (pad 14, analog): %d load(s): %s: %s" % (
            len(ld14), summary(ld14, nb14, nd14), "ok" if not bad14 else "FAIL: an analog reference pad's input must reach nothing"))
        if bad14:
            fails += 1
    # P3 the records
    if on14 and not adc2nd:
        print("STRAP_PAD: FAIL: of_adc_vref.txt puts a reference on pad 14 (%s), but the build has no OF_HARDEN_ADC2ND: pad 14 is the strap" % " ".join(on14))
        fails += 1
    elif on14:
        print("STRAP_PAD: the records agree: %d converter(s) referenced on pad 14 with OF_HARDEN_ADC2ND" % len(on14))
    print("STRAP_PAD: %s" % ("PASS" if not fails else "FAIL (%d)" % fails))
    return 0 if not fails else 1


def main(argv):
    if "--print-strap" in argv:
        print("gpio_in[%d]" % strap_pad(records(outputs_dir(argv))[0]))
        return 0
    args = [a for i, a in enumerate(argv) if not a.startswith("--") and (i == 0 or argv[i - 1] != "--outputs")]
    if len(args) != 1:
        sys.exit(__doc__)
    return check(args[0], outputs_dir(argv))


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
