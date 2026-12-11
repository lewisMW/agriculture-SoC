#!/usr/bin/env python3
"""check_macro_supplies.py -- is every supply pin of every ADC macro on the rail it
must be on, in the LAYOUT, and do each macro's own views agree on what its supply
pins are?

Why: chip-level LVS (our Pegasus run and ChipFoundry's Magic/netgen run) compares
the macro as a black box, by its pins. The netlist comes from the same database as
the layout, so a supply pin that the flow left open, put on a tie cell or put on
the wrong rail is wrong on both sides and LVS says MATCH. This script takes no
netlist's word for it: it reads which top-level net each pin of the macro
instance is on from the netlist EXTRACTED FROM THE LAYOUT, and compares that with
the expectation written here (or given with --expect).

  check_macro_supplies.py [options] LAYOUT_NETLIST [LAYOUT_NETLIST ...]
  check_macro_supplies.py [options] --views-only

LAYOUT_NETLIST  an extracted layout netlist of a finished build (SPICE/CDL, may
                be .gz), either or both of
                  <lvs_out>/openframe_project_wrapper.spi        run_lvs.sh (Pegasus)
                  <project>/precheck_results/<tag>/tmp/ext/openframe_project_wrapper.gds.spice
                                                                 cf precheck (Magic)
--views-only    check the views only (before a build exists)

Options (defaults in brackets; paths default relative to this script)
  --macro NAME        a macro cell to check; repeatable [every macro that
                      ../Cadence/scripts/config.tcl's adc_macros names, each with
                      as many placements as it names it: adc_macros.py]
  --expect PIN=NET    a supply pin and the top-level net it must be on; repeat for
                      every supply pin. Giving any replaces the whole default:
                      [vdda=vccd2 vssa=vssd2 vref=<per converter: pad 15's pin, from
                      config.tcl's adc_vref_pin; with config.tcl's adc_vref2 pad 14's for
                      the second sensing peripheral's converters (adc_macros.py vref)>]
                      With the default, a placement's vref is judged against ITS
                      converter's reference: the converter is found by the net of the
                      placement's plus input (vp, vinp): the pad it is on names the
                      converter(s) (adc_macros.py pads), and they must share one reference.
  --top NAME          top cell of the layout netlist [openframe_project_wrapper]
  --instances N       placements expected in the layout, with one --macro only
                      [as many as config.tcl's adc_macros names the macro]
  --macro-dir DIR     where the views are, with one --macro only [the directory
                      under ../../macros that holds <macro>.lef]
  --lef FILE          with one --macro only [<macro-dir>/<macro>.lef]
  --lib FILE          repeatable, with one --macro only [<macro-dir>/<macro>__*.lib]
  --verilog FILE      repeatable, with one --macro only; a Verilog file with a
                      module <macro> whose port list must be the LEF's pin list
                      [<macro-dir>/<macro>.v, ../cf/macros_blackbox.v, and the
                      behavioural model: agriculture_soc_main/ADC/sim/
                      sar_macro_model.v for sar_macro*, sar_afe_model.v for
                      sar_afe*]; "none" for none
  --cvc-power FILE    ChipFoundry CVC power file: a rail a supply pin is on must
                      be declared there at the voltage the macro's .lib gives the
                      pin [../cf/cvc.power.openframe_project_wrapper]; "none" skips

What fails the check
  views   - a LEF pin that the .lib does not describe as a signal pin and that is
            not USE POWER or USE GROUND (a supply pin with USE SIGNAL, or with no
            USE at all, is routed and tied off like a signal)
          - LEF POWER/GROUND pins, .lib pg_pins and the --expect pins are not the
            same set, or a pin is power in one and ground in the other
          - a .lib signal pin without related_power_pin / related_ground_pin, or
            naming one that is not a pg_pin of that kind; a pg_pin without a
            voltage_map entry
          - a Verilog port list that is not the LEF's pin list
          - a rail declared in the CVC power file at another voltage than the .lib's
  layout  - not exactly --instances placements of the macro
          - the layout's macro has other pins than the LEF
          - a supply pin on any net but its expected one; that net must also be a
            port of the top cell. The message says what the pin is on instead:
            another rail, a tie cell's output (conb HI/LO), a signal net, nothing
          - a tie cell's output on a net that a supply pin is on

What it cannot see: the netlist names a net by the text on it, and all texts of
one supply name are one net (the frame joins a supply's pins outside the wrapper).
A text placed on metal that does not reach a frame pin would be believed. The
stream-out's own check (check_gds.txt: every label on a pin shape, label count =
pin count) covers that. Nor can it see how many of a pin's straps are connected:
that is the power plan's check and the IR-drop run's.

Prints the macro instance's pin-to-net table and nothing else from the netlist.
Exit status: 0 pass, 1 fail, 2 usage or unreadable input.
"""
import argparse
import collections
import glob
import gzip
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.dont_write_bytecode = True   # no __pycache__ in the checkout
sys.path.insert(0, HERE)
import adc_macros  # noqa: E402  (config.tcl's ADC macros, one place)


def vref_pin():
    """pad 15's pin the reference is on, as ../Cadence/scripts/config.tcl's adc_vref_pin says"""
    return adc_macros.vref_net()


PER_CONVERTER = "per converter"   # the default expectation of vref: each placement its converter's


def placement_vref(m, describe, macro):
    """(the reference net this placement's vref must be on, how it was found) or (None, why):
    the converter(s) whose plus input is on the pad its plus input's net is (adc_macros.py pads),
    and their reference (adc_macros.py vref)"""
    plus = adc_macros.signal_pins(macro)["inputs"][0]
    if plus not in m:
        return None, "the placement has no %s pin, so its converter is not known" % plus
    name, is_port = describe(m[plus])
    mm = re.match(r"^analog_io\[(\d+)\]$", name)
    if not (is_port and mm):
        return None, "its %s is on %s, not on a pad's analog_io port, so its converter is not known" % (plus, name)
    pad = int(mm.group(1))
    convs = [c for c, (pp, _) in enumerate(adc_macros.input_pads()) if pp == pad]
    if not convs:
        return None, "its %s is on pad %d, which is no converter's plus input (adc_macros.py pads)" % (plus, pad)
    nets = sorted(set(adc_macros.vref_nets()[c] for c in convs))
    if len(nets) != 1:
        return None, "converters %s (plus input on pad %d) have references %s" % (convs, pad, nets)
    return nets[0], "converter%s %s by its %s on pad %d" % ("s" if len(convs) > 1 else "", ",".join(map(str, convs)), plus, pad)


def config_instances(macro):
    """how many ADC instances use <macro>: ../Cadence/scripts/config.tcl's adc_macros"""
    return adc_macros.instances().count(macro)


DEFAULT_EXPECT = ["vdda=vccd2", "vssa=vssd2", "vref=" + PER_CONVERTER]
TIE_MASTER = re.compile(r"conb", re.I)
TIE_PINS = {"HI", "LO"}

fails = []
notes = []


def fail(where, msg):
    fails.append((where, msg))
    print("  FAIL  %s" % msg)


def ok(msg):
    print("  ok    %s" % msg)


def note(msg):
    notes.append(msg)
    print("  note  %s" % msg)


def norm(name):
    """One spelling for bus bits and escapes: ctln<7>, ctln[7], \\ctln[7] ."""
    return name.replace("\\", "").replace("<", "[").replace(">", "]")


def base(name):
    return re.sub(r"\[\d+\]$", "", name)


def rel(path):
    """A short spelling of a path for the messages."""
    full = os.path.realpath(path)
    r = os.path.relpath(full)
    return r if r.count("../") <= 3 else full


# ----------------------------------------------------------------- the views
def lef_pins(path, macro):
    """{pin: (direction, use or None)} of MACRO <macro>, in file order."""
    text = open(path, errors="replace").read()
    m = re.search(r"^\s*MACRO\s+%s\s*$(.*?)^\s*END\s+%s\s*$" % (re.escape(macro), re.escape(macro)),
                  text, re.S | re.M)
    if not m:
        return None
    pins = collections.OrderedDict()
    for p in re.finditer(r"^\s*PIN\s+(\S+)\s*$(.*?)^\s*END\s+\1\s*$", m.group(1), re.S | re.M):
        body = p.group(2)
        d = re.search(r"^\s*DIRECTION\s+(\w+)", body, re.M)
        u = re.search(r"^\s*USE\s+(\w+)", body, re.M)
        pins[norm(p.group(1))] = (d.group(1).upper() if d else None, u.group(1).upper() if u else None)
    return pins


def lib_groups(text, start=0, end=None):
    """Yield (kind, name, body_start, body_end) for each group 'kind (name) { ... }'
    directly inside text[start:end]."""
    end = len(text) if end is None else end
    pat = re.compile(r"([A-Za-z_]\w*)\s*\(([^(){};]*)\)\s*\{")
    pos = start
    while True:
        m = pat.search(text, pos, end)
        if not m:
            return
        depth, i = 1, m.end()
        while depth and i < end:
            c = text[i]
            if c == "{":
                depth += 1
            elif c == "}":
                depth -= 1
            i += 1
        yield m.group(1), m.group(2).strip().strip('"'), m.end(), i - 1
        pos = i


def lib_attr(text, s, e, name):
    """Value of simple attribute 'name : value ;' directly inside the group body
    text[s:e] (not inside a nested group)."""
    depth = 0
    for m in re.finditer(r"[{}]|\b%s\s*:\s*([^;{}]+);" % re.escape(name), text[s:e]):
        t = m.group(0)
        if t == "{":
            depth += 1
        elif t == "}":
            depth -= 1
        elif depth == 0:
            return m.group(1).strip().strip('"')
    return None


def lib_cell(path, macro):
    """(pg, sig, vmap) of cell <macro>: pg {pin: (pg_type, voltage_name)},
    sig {pin: (related_power_pin, related_ground_pin)}, vmap {name: volts}."""
    text = re.sub(r"/\*.*?\*/", "", open(path, errors="replace").read(), flags=re.S)
    text = text.replace("\\\n", " ")
    vmap = {}
    for m in re.finditer(r"voltage_map\s*\(\s*\"?([^,\"\s]+)\"?\s*,\s*([-+0-9.eE]+)\s*\)", text):
        vmap[m.group(1)] = float(m.group(2))
    lib = next(lib_groups(text), None)
    if lib is None or lib[0] != "library":
        return None
    types = {}
    cell = None
    for kind, name, s, e in lib_groups(text, lib[2], lib[3]):
        if kind == "type":
            bf, bt = lib_attr(text, s, e, "bit_from"), lib_attr(text, s, e, "bit_to")
            if bf is not None and bt is not None:
                types[name] = (int(bf), int(bt))
        elif kind == "cell" and name == macro:
            cell = (s, e)
    if cell is None:
        return None
    pg, sig = collections.OrderedDict(), collections.OrderedDict()

    def expand(name):
        m = re.match(r"^(.*)\[(\d+):(\d+)\]$", name)
        if not m:
            return [norm(name)]
        a, b = int(m.group(2)), int(m.group(3))
        return ["%s[%d]" % (m.group(1), i) for i in range(min(a, b), max(a, b) + 1)]

    def pin_group(name, s, e, dflt=(None, None)):
        rp = lib_attr(text, s, e, "related_power_pin") or dflt[0]
        rg = lib_attr(text, s, e, "related_ground_pin") or dflt[1]
        for names in name.split(","):
            for n in expand(names.strip()):
                sig[n] = (rp, rg)

    for kind, name, s, e in lib_groups(text, cell[0], cell[1]):
        if kind == "pg_pin":
            pg[norm(name)] = (lib_attr(text, s, e, "pg_type"), lib_attr(text, s, e, "voltage_name"))
        elif kind == "pin":
            pin_group(name, s, e)
        elif kind in ("bus", "bundle"):
            dflt = (lib_attr(text, s, e, "related_power_pin"), lib_attr(text, s, e, "related_ground_pin"))
            inner = [g for g in lib_groups(text, s, e) if g[0] == "pin"]
            for _, pname, ps, pe in inner:
                pin_group(pname, ps, pe, dflt)
            if not inner:
                bt = types.get(lib_attr(text, s, e, "bus_type") or "")
                if bt:
                    for i in range(min(bt), max(bt) + 1):
                        sig["%s[%d]" % (name, i)] = dflt
                else:
                    sig[name] = dflt
    return pg, sig, vmap


VKEYWORDS = {"input", "output", "inout", "wire", "reg", "logic", "tri", "signed", "integer", "real",
             "supply0", "supply1", "var"}


def verilog_ports(path, macro):
    """Port base names of module <macro> (every `ifdef branch taken), or None."""
    text = open(path, errors="replace").read()
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    text = re.sub(r"//[^\n]*", "", text)
    text = re.sub(r"\(\*.*?\*\)", "", text, flags=re.S)
    text = re.sub(r"^\s*`\w+[^\n]*$", "", text, flags=re.M)
    m = re.search(r"\bmodule\s+%s\b" % re.escape(macro), text)
    if not m:
        return None
    i = m.end()

    def paren(j):                       # text[j] == "(" -> index after its ")"
        depth = 0
        while True:
            c = text[j]
            if c == "(":
                depth += 1
            elif c == ")":
                depth -= 1
                if depth == 0:
                    return j + 1
            j += 1

    j = re.compile(r"\s*").match(text, i).end()
    if text[j] == "#":                  # parameter list
        j = text.index("(", j)
        j = paren(j)
        j = re.compile(r"\s*").match(text, j).end()
    if text[j] != "(":
        return set()
    body = text[j + 1:paren(j) - 1]
    body = re.sub(r"\[[^\]]*\]", " ", body)
    return {t for t in re.findall(r"[A-Za-z_]\w*", body) if t not in VKEYWORDS}


def cvc_power(path):
    """{net: text after 'power'} of a CVC power file."""
    d = {}
    for line in open(path, errors="replace"):
        t = line.split()
        if len(t) >= 3 and t[1] == "power" and not t[0].startswith("#"):
            d[t[0]] = t[2]
    return d


def cvc_volts(d, net, seen=()):
    v = d.get(net)
    if v is None or net in seen:
        return None
    try:
        return float(v)
    except ValueError:
        return cvc_volts(d, v, seen + (net,))


def check_views(a, expect):
    print("VIEWS of %s" % a.macro)
    pins = lef_pins(a.lef, a.macro)
    if pins is None:
        fail("views", "no MACRO %s in %s" % (a.macro, rel(a.lef)))
        return None, None
    lef_sup = collections.OrderedDict((p, u) for p, (_, u) in pins.items() if u in ("POWER", "GROUND"))
    print("  LEF   %s: %d pins; POWER: %s; GROUND: %s" % (
        rel(a.lef), len(pins), " ".join(p for p, u in lef_sup.items() if u == "POWER") or "-",
        " ".join(p for p, u in lef_sup.items() if u == "GROUND") or "-"))

    # the expectation covers exactly the LEF's supply pins
    for p in lef_sup:
        if p not in expect:
            fail("views", "LEF pin %s is USE %s and has no expected rail (--expect %s=<net>)" % (p, lef_sup[p], p))
    for p in expect:
        if p not in pins:
            fail("views", "expected supply pin %s is not a pin of the LEF" % p)
        elif p not in lef_sup:
            fail("views", "expected supply pin %s is USE %s in the LEF, not POWER or GROUND" % (
                p, pins[p][1] or "(none: the LEF default is SIGNAL)"))

    volt = {}                            # supply pin -> [volts in each lib]
    if not a.lib:
        fail("views", "no .lib of %s found (--lib)" % a.macro)
    for lib in a.lib:
        c = lib_cell(lib, a.macro)
        if c is None:
            fail("views", "no cell %s in %s" % (a.macro, rel(lib)))
            continue
        pg, sig, vmap = c
        n0 = len(fails)
        nm = os.path.basename(lib)
        for p, (ptype, vname) in pg.items():
            kind = "GROUND" if "ground" in (ptype or "") else "POWER" if "power" in (ptype or "") else None
            if p not in pins:
                fail("views", "%s: pg_pin %s is not a pin of the LEF" % (nm, p))
            elif lef_sup.get(p) != kind:
                fail("views", "%s: pg_pin %s is %s; the LEF has it as USE %s" % (nm, p, ptype, pins[p][1] or "(none)"))
            if vname not in vmap:
                fail("views", "%s: pg_pin %s: no voltage_map for %s" % (nm, p, vname))
            else:
                volt.setdefault(p, []).append(vmap[vname])
                if (kind == "GROUND") != (vmap[vname] == 0.0):
                    fail("views", "%s: pg_pin %s is %s at %g V" % (nm, p, ptype, vmap[vname]))
        for p in lef_sup:
            if p not in pg:
                fail("views", "%s: LEF supply pin %s has no pg_pin" % (nm, p))
        for p, (_, use) in pins.items():
            if p not in sig and use not in ("POWER", "GROUND"):
                fail("views", "LEF pin %s is USE %s but %s has no signal pin of that name: "
                     "a supply pin must be USE POWER or USE GROUND" % (p, use or "(none: the LEF default is SIGNAL)", nm))
            if p in sig and use in ("POWER", "GROUND"):
                fail("views", "LEF pin %s is USE %s but %s describes it as a signal pin" % (p, use, nm))
        for p, (rp, rg) in sig.items():
            if p not in pins:
                fail("views", "%s: pin %s is not a pin of the LEF" % (nm, p))
            for what, r, want in (("related_power_pin", rp, "power"), ("related_ground_pin", rg, "ground")):
                if r is None:
                    fail("views", "%s: pin %s has no %s" % (nm, p, what))
                elif r not in pg:
                    fail("views", "%s: pin %s: %s %s is not a pg_pin" % (nm, p, what, r))
                elif want not in (pg[r][0] or ""):
                    fail("views", "%s: pin %s: %s %s is a %s pin" % (nm, p, what, r, pg[r][0]))
        if len(fails) == n0:
            rel_pw = collections.Counter(rp for rp, _ in sig.values())
            rel_gn = collections.Counter(rg for _, rg in sig.values())
            ok("%s: pg_pins %s; %d signal pins, related power %s, related ground %s" % (
                nm, " ".join("%s=%g" % (p, vmap[v]) for p, (_, v) in pg.items()), len(sig),
                " ".join("%s:%d" % kv for kv in sorted(rel_pw.items())),
                " ".join("%s:%d" % kv for kv in sorted(rel_gn.items()))))

    want_ports = {base(p) for p in pins}
    for v in a.verilog:
        ports = verilog_ports(v, a.macro)
        if ports is None and os.path.basename(v) == "macros_blackbox.v" and os.path.basename(os.path.dirname(os.path.abspath(v))) == "cf":
            # a macro kind added after ../cf/macros_blackbox.v was written: make_cf_project.sh
            # writes its module into the project's copy from this LEF and checks it (cf_blackbox.py)
            note("no module %s in %s: make_cf_project.sh adds it to the project's copy from the LEF (cf_blackbox.py)" % (a.macro, rel(v)))
        elif ports is None:
            fail("views", "no module %s in %s" % (a.macro, rel(v)))
        elif ports != want_ports:
            fail("views", "%s: module %s has ports the LEF has not: %s; lacks: %s" % (
                rel(v), a.macro, " ".join(sorted(ports - want_ports)) or "-",
                " ".join(sorted(want_ports - ports)) or "-"))
        else:
            ok("%s: module %s has the LEF's %d ports" % (rel(v), a.macro, len(ports)))

    if a.cvc_power:
        d = cvc_power(a.cvc_power)
        items = []
        for p, net in expect.items():
            if net == PER_CONVERTER:
                items += [(p, v) for v in sorted(set(adc_macros.vref_nets()))]
            else:
                items.append((p, net))
        for p, net in items:
            if p not in volt:
                continue
            v = cvc_volts(d, net)
            lo, hi = min(volt[p]), max(volt[p])
            if v is None:
                note("%s: %s (pin %s) is not declared as a power net there" % (os.path.basename(a.cvc_power), net, p))
            elif not (lo - 1e-9 <= v <= hi + 1e-9):
                fail("views", "%s declares %s at %g V; pin %s of the macro is a %s V pin in its .lib" % (
                    rel(a.cvc_power), net, v, p, ("%g" % lo) if lo == hi else "%g to %g" % (lo, hi)))
            else:
                ok("%s: %s is %g V, as pin %s needs" % (os.path.basename(a.cvc_power), net, v, p))
    return pins, lef_sup


# ---------------------------------------------------------------- the layout
def logical_lines(path):
    """Lines of a SPICE/CDL netlist with '+' continuations joined; comments dropped."""
    op = gzip.open if path.endswith(".gz") else open
    buf = None
    with op(path, "rt", errors="replace") as f:
        for raw in f:
            if raw.startswith("*"):
                continue
            if raw.startswith("+"):
                if buf is not None:
                    buf += " " + raw[1:].rstrip("\n")
                continue
            if buf:
                yield buf
            buf = raw.rstrip("\n")
    if buf:
        yield buf


def element(tokens):
    """(nets, master) of an element line's tokens: attributes ($X=..), parameters
    (w=..) and the CDL '/' before the master are dropped."""
    t = []
    for x in tokens[1:]:
        if x.startswith("$"):
            break
        if x == "/" or "=" in x:
            continue
        t.append(x)
    if not t:
        return [], None
    return t[:-1], t[-1]


def scan(path, wanted):
    """One pass over the netlist: subs {name: pins}; lines {subckt: [(inst, nets,
    master)]} for the instance lines whose master is in `wanted` (no other line
    is kept); masters {subckt: set of the masters it instantiates}."""
    subs, lines, masters = collections.OrderedDict(), collections.defaultdict(list), collections.defaultdict(set)
    cur = None
    for line in logical_lines(path):
        c = line[:1]
        if c == ".":
            t = line.split()
            k = t[0].lower()
            if k == ".subckt":
                cur = t[1]
                subs[cur] = [x for x in t[2:] if "=" not in x]
            elif k == ".ends":
                cur = None
        elif c in "Xx" and cur is not None:
            t = line.split()
            nets, master = element(t)
            masters[cur].add(master)
            if master in wanted:
                lines[cur].append((t[0], nets, master))
    return subs, lines, masters


def check_layout(a, path, expect, lef_all, lef_sup):
    print("LAYOUT %s" % rel(path))
    if not os.path.isfile(path):
        fail("layout", "no such file")
        return
    macro, top = a.macro, a.top
    subs, lines, masters = scan(path, {macro})
    if top not in subs:
        fail("layout", "no subckt %s in the netlist (--top)" % top)
        return
    if macro not in subs:
        fail("layout", "no subckt %s in the netlist: the macro is not a black box of this extraction, "
             "or is not in the layout" % macro)
        return
    # subckts on a path from the top to the macro
    parents = collections.defaultdict(set)
    for s, ms in masters.items():
        for m in ms:
            parents[m].add(s)
    anc, todo = set(), [macro]
    while todo:
        for p in parents.get(todo.pop(), ()):
            if p not in anc:
                anc.add(p)
                todo.append(p)
    if anc - {top}:
        _, lines, _ = scan(path, anc | {macro})
    top_pins = {norm(p) for p in subs[top]}

    found = []                           # (path, defs, {pin: net id}); net id = (scope path, local name)
    scope_def = {(): top}

    def walk(sub, netmap, where):
        for inst, nets, master in lines.get(sub, ()):
            pins = subs.get(master)
            if pins is None:
                continue
            if len(pins) != len(nets):
                fail("layout", "instance %s of %s has %d nets, the subckt %d pins" % (
                    "/".join(where + (inst,)), master, len(nets), len(pins)))
                continue
            m = collections.OrderedDict((norm(p), netmap.get(n, (where, n))) for p, n in zip(pins, nets))
            if master == macro:
                found.append((where + (inst,), m))
            elif master in anc and len(where) < 60:
                scope_def[where + (inst,)] = master
                walk(master, dict(zip(pins, m.values())), where + (inst,))

    walk(top, {p: ((), p) for p in subs[top]}, ())
    if len(found) != a.instances:
        fail("layout", "%d placement(s) of %s reachable from %s, expected %d" % (len(found), macro, top, a.instances))
    if not found:
        return

    # what else is on the nets the supply pins are on (and on the expected nets)
    interest = collections.defaultdict(lambda: collections.defaultdict(set))
    for where, m in found:
        for p in set(lef_sup) | set(expect):
            if p in m:
                scope, local = m[p]
                interest[scope_def[scope]][local].add(m[p])
    for net in set(n for v in expect.values() for n in (sorted(set(adc_macros.vref_nets())) if v == PER_CONVERTER else [v])):
        for p in subs[top]:
            if norm(p) == net:
                interest[top][p].add(((), p))
    users = None
    for _ in range(64):
        users = collections.defaultdict(collections.Counter)
        grew = False
        cur = None
        for line in logical_lines(path):
            c = line[:1]
            if c == ".":
                t = line.split()
                k = t[0].lower()
                cur = t[1] if k == ".subckt" else None if k == ".ends" else cur
                continue
            if cur is None or cur not in interest:
                continue
            mine = interest[cur]
            t = line.split()
            nets, master = element(t)
            hit = [i for i, n in enumerate(nets) if n in mine]
            if not hit:
                continue
            pins = subs.get(master) if c in "Xx" else None
            # a cell that only groups other cells is looked into, not counted
            group = bool(pins) and master != macro and any(x in subs for x in masters.get(master, ()))
            for i in hit:
                if group and i < len(pins):
                    before = len(interest[master][pins[i]])
                    interest[master][pins[i]] |= mine[nets[i]]
                    grew = grew or len(interest[master][pins[i]]) != before
                    continue
                pin = norm(pins[i]) if pins and i < len(pins) else "#%d" % (i + 1)
                for nid in mine[nets[i]]:
                    users[nid][(master if c in "Xx" else "device " + str(master), pin)] += 1
        if not grew:
            break

    def describe(nid):
        scope, local = nid
        if scope == () and norm(local) in top_pins:
            return norm(local), True
        return ("/".join(scope) + "/" if scope else "") + local, False

    def others(nid, pin):
        u = collections.Counter(users.get(nid, {}))
        u[(macro, pin)] -= 1
        return +u

    def summary(u, limit=4):
        if not u:
            return "nothing else"
        parts = ["%s %s%s" % (m, p, " x%d" % n if n > 1 else "") for (m, p), n in u.most_common(limit)]
        return "; ".join(parts) + (" ... (%d pins in all)" % sum(u.values()) if len(u) > limit else "")

    for where, m in found:
        print("  %s  %s  (%d pins)" % (macro, "/".join(where), len(m)))
        lay, lef = set(m), set(lef_all)
        if lay != lef:
            fail("layout", "the layout's %s has pins the LEF has not: %s; lacks: %s" % (
                macro, " ".join(sorted(lay - lef)) or "-", " ".join(sorted(lef - lay)) or "-"))
        for p in sorted(set(lef_sup) | set(expect)):
            if p not in m:
                fail("layout", "%-5s is not a pin of the layout's %s" % (p, macro))
                continue
            name, is_port = describe(m[p])
            u = others(m[p], p)
            ties = {k: n for k, n in u.items() if TIE_MASTER.search(k[0]) and k[1] in TIE_PINS}
            want = expect.get(p)
            line = "%-5s -> %-16s %s" % (p, name, "top-level port" if is_port else "NOT a top-level port")
            if want == PER_CONVERTER:
                want, how = placement_vref(m, describe, macro)
                if want is None:
                    fail("layout", "%s; its expected reference is not known: %s" % (line, how))
                    continue
                line += " (%s: %s)" % (how, want)
            if want is None:
                fail("layout", "%s; no expected rail for this pin (with it: %s)" % (line, summary(u)))
            elif name != want:
                if ties:
                    why = "it is on a tie cell: %s" % summary(collections.Counter(ties))
                elif not is_port and not u:
                    why = "it is unconnected: nothing else is on that net"
                elif is_port:
                    why = "another rail"
                else:
                    why = "a net with: %s" % summary(u)
                fail("layout", "%s; expected %s; %s" % (line, want, why))
            elif not is_port:
                fail("layout", "%s: the name is right but it is not a port of %s" % (line, top))
            elif ties:
                fail("layout", "%s; a tie cell's output is on it: %s" % (line, summary(collections.Counter(ties))))
            else:
                ok("%s, as expected (%d other pins on it, no tie cell)" % (line, sum(u.values())))


def model_file(macro):
    """the behavioural model that declares <macro> (simulation's view of the macro)"""
    name = "sar_afe_model.v" if macro.startswith("sar_afe") else "sar_macro_model.v"
    return os.path.join(HERE, "..", "..", "..", "agriculture_soc_main", "ADC", "sim", name)


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0], usage=__doc__.split("\n\n")[2])
    ap.add_argument("netlists", nargs="*")
    ap.add_argument("--views-only", action="store_true")
    ap.add_argument("--macro", action="append")
    ap.add_argument("--expect", action="append", metavar="PIN=NET")
    ap.add_argument("--top", default="openframe_project_wrapper")
    ap.add_argument("--instances", type=int, default=None)
    ap.add_argument("--macro-dir")
    ap.add_argument("--lef")
    ap.add_argument("--lib", action="append")
    ap.add_argument("--verilog", action="append")
    ap.add_argument("--cvc-power", default=os.path.join(HERE, "..", "cf", "cvc.power.openframe_project_wrapper"))
    a = ap.parse_args()
    if bool(a.netlists) == a.views_only:
        print(__doc__)
        return 2
    macros = a.macro or list(adc_macros.kinds())
    single = (a.instances, a.macro_dir, a.lef, a.lib, a.verilog)
    if len(macros) > 1 and any(x is not None for x in single):
        print("--instances, --macro-dir, --lef, --lib and --verilog go with one --macro only")
        return 2
    if a.cvc_power == "none":
        a.cvc_power = None
    expect = collections.OrderedDict()
    for e in a.expect or DEFAULT_EXPECT:
        if "=" not in e:
            print("--expect wants PIN=NET, not %s" % e)
            return 2
        p, n = e.split("=", 1)
        expect[norm(p)] = norm(n)
    print("EXPECTED  %s" % "  ".join("%s -> %s" % kv for kv in expect.items()))
    print("MACROS    %s" % "  ".join("%s x%d" % (m, a.instances if a.instances is not None else config_instances(m))
                                     for m in macros))

    for macro in macros:
        m = argparse.Namespace(**vars(a))
        m.macro = macro
        if m.instances is None:
            m.instances = config_instances(macro)
        m.macro_dir = m.macro_dir or adc_macros.view_dir(macro)
        m.lef = m.lef or os.path.join(m.macro_dir, macro + ".lef")
        m.lib = m.lib or sorted(glob.glob(os.path.join(m.macro_dir, macro + "__*.lib")))
        if m.verilog is None:
            m.verilog = [os.path.join(m.macro_dir, macro + ".v"), os.path.join(HERE, "..", "cf", "macros_blackbox.v"),
                         model_file(macro)]
        m.verilog = [v for v in m.verilog if v != "none"]
        for f in [m.lef] + m.lib + m.verilog + ([m.cvc_power] if m.cvc_power else []):
            if not os.path.isfile(f):
                print("no such file: %s" % f)
                return 2
        print("=== %s: %d placement(s) expected; views in %s" % (macro, m.instances, rel(m.macro_dir)))
        lef_all, lef_sup = check_views(m, expect)
        if lef_all is not None:
            for nl in a.netlists:
                check_layout(m, nl, expect, lef_all, lef_sup)
    nv = sum(1 for w, _ in fails if w == "views")
    nl = len(fails) - nv
    scope = "views only: NO LAYOUT WAS CHECKED" if a.views_only else "%d layout netlist(s)" % len(a.netlists)
    print("RESULT %s: %d view failure(s), %d layout failure(s), %d note(s)  (%s; macros %s)" % (
        "FAIL" if fails else "PASS", nv, nl, len(notes), scope, " ".join(macros)))
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
