#!/usr/bin/env python3
"""adc_macros.py -- the ADC macros of this build, as ../Cadence/scripts/config.tcl
names them, for the sign-off scripts (one place, so that no script assumes one
macro, one instance or one set of pin names).

config.tcl's `set adc_macros {...}` names the macro of each ADC instance (converter),
converter 0 first. A macro's views are found by name under ASIC_ours/macros/*/ (as
config.tcl's adc_macro_file does): <macro>.lef, .gds, .cdl, .v, <macro>__<corner>.lib.

Which converters a build has (instances(), resolved as config.tcl resolves it):
  1. ADC_MACROS (environment), a space-separated list, if set: for a database built from
     another configuration;
  2. else the build's own record, of_adc_macros.txt in the build's outputs directory
     (OF_BUILD_OUTPUTS in the environment, which run_chain.sh sets to the outputs of the
     build under check; else ../Cadence/outputs), when it is there (config.tcl writes its
     resolved list there in every flow stage: one line, converter 0 first). So a build
     made with OF_ADC_INSTANCES in the environment, or another build than this tree's, is
     checked against what it was built as, not against this file's default;
  3. else config.tcl alone, as config.tcl resolves it: the first sensing peripheral's
     converters are the first `set adc_instances` names of adc_macros (1 to 4); with
     `set adc_2nd 1` (OF_ADC2ND in the environment) the second peripheral's two follow,
     their macro cells read from its source, agriculture_soc_main/ADC/sar_adc_2nd.v (the
     `<cell> u_afe (` lines, the mirrored _r alternatives left out; else adc_macros' fifth
     and sixth names; OF_ADC_MACRO_4 / OF_ADC_MACRO_5 in the environment override). A tree
     whose RTL has no second peripheral (no sar_adc_2nd.v, or a wrapper that does not
     know OF_HARDEN_ADC2ND) is built without it whatever the switch says.

Where a converter is in the netlist: under a sensing peripheral's sar_adc instance,
<peripheral>u_adc/u_afe (its converter 0) and <peripheral>u_adc/g_adc[i].u_afe (i > 0;
"u_adc_" for "u_adc/" where synthesis flattened that level). A chip may hold more than
one peripheral instance (the second one's two converters are the chip's converters 4
and 5): peripherals() groups macro instance names by peripheral and numbers the chip's
converters, the first peripheral's first (the first peripheral is the one with the
shortest instance path, then by name).

Two generations of macro are known by their pins:
  sar_afe*    analog inputs vinp/vinn; the comparator's two outputs outp/outn,
              latched outside the macro by sar_comp_latch (u_latch, two NAND cells)
  sar_macro*  analog inputs vp/vn; one output latch_out (the latch is inside)
Each macro's GDS and CDL name its subcells <macro>__<cell>, so macros of several
kinds share one chip without a cell-name clash.

Used as a module (import adc_macros) and from the shell:
  adc_macros.py list          one line per instance: <i> <macro> <view directory>
  adc_macros.py kinds         one line per distinct macro: <macro> <instances>
  adc_macros.py dirs          the distinct view directories, colon-separated
  adc_macros.py files <ext>   the view files <macro><ext> of the distinct macros,
                              colon-separated (e.g. .lef, .cdl, .gds, .v)
  adc_macros.py pins <macro>  inputs=<vp vn> output=<latch_out> (from its LEF)
  adc_macros.py vref          per converter, converter 0 first: the port its reference is on
                              (vref_nets() below: pad 15's pin, and with config.tcl's adc_vref2
                              pad 14's for the second sensing peripheral's converters)
  adc_macros.py vrefgroups    each reference net with its converters: <net>:<i>,<j>,...
  adc_macros.py pad14 [<wrapper.v>]  "yes <why>" or "no <why>": does the wrapper (default this
                              tree's) make pad 14 an analog pad with OF_HARDEN_ADC2ND (the
                              guard config.tcl's adc_vref2 has: wrapper_pad14_why below)
  adc_macros.py count         the number of ADC instances (converters)
  adc_macros.py groups        the converters per sensing peripheral instance, the first
                              peripheral first (e.g. "4", or "4 2" with six converters)
  adc_macros.py pads          per converter, converter 0 first: <plus pad>,<minus pad> (the
                              analog_io pads its inputs must be on: INPUT_PADS below, the
                              board's contract; ADC_INPUT_PADS (environment) overrides)
  adc_macros.py expect        <macro>:<instances>,... (what a layout or netlist of this
                              configuration must hold; the checks' -rd expect= value)
  adc_macros.py source        where the list came from (1, 2 or 3 above)
"""
import glob
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
CONFIG = os.path.join(HERE, "..", "Cadence", "scripts", "config.tcl")
MACROS_ROOT = os.path.normpath(os.path.join(HERE, "..", "..", "macros"))
# a cell name that is an ADC macro (either generation, any variant)
CELL_RE = re.compile(r"^(sar_afe|sar_macro)\w*$")


def _config_text():
    if not os.path.exists(CONFIG):
        sys.exit("adc_macros.py: no %s" % CONFIG)
    return open(CONFIG).read()


PERIPHERAL_MAX = 4      # converters the first sensing peripheral holds at most (see groups())
SECOND = 2              # converters of the second sensing peripheral


def resolved_file():
    """the build's record of its macro list: of_adc_macros.txt in the outputs directory of the
    build under check (OF_BUILD_OUTPUTS in the environment, else this tree's Cadence/outputs)"""
    return os.path.join(os.environ.get("OF_BUILD_OUTPUTS") or os.path.join(HERE, "..", "Cadence", "outputs"), "of_adc_macros.txt")


SECOND_RTL = os.path.join(HERE, "..", "..", "..", "agriculture_soc_main", "ADC", "sar_adc_2nd.v")
WRAPPER_RTL = os.path.join(HERE, "..", "rtl", "openframe_project_wrapper.v")
_resolved = None


def _first_count(cfg):
    """the first peripheral's converters: config.tcl's adc_instances (1 to 4)"""
    mn = re.search(r"^set adc_instances\s+(\d+)", cfg, re.M)
    return int(mn.group(1)) if mn else PERIPHERAL_MAX


def _resolve():
    """([macro of converter 0, ...], where from, [converters per peripheral])"""
    global _resolved
    if _resolved is not None:
        return _resolved
    cfg = _config_text()
    n1 = _first_count(cfg)

    def grp(n):
        return [min(n, n1)] + ([n - n1] if n > n1 else [])

    env = os.environ.get("ADC_MACROS", "").split()
    if env:
        _resolved = (env, "ADC_MACROS (environment)", grp(len(env)))
        return _resolved
    if os.path.exists(resolved_file()):
        names = open(resolved_file()).read().split()
        if names:
            _resolved = (names, "the build's of_adc_macros.txt (config.tcl's resolved list%s)" % (
                ", in OF_BUILD_OUTPUTS" if os.environ.get("OF_BUILD_OUTPUTS") else ""), grp(len(names)))
            return _resolved
    m = re.search(r"^set adc_macros\s+\{([^}]*)\}", cfg, re.M)
    if not m:
        sys.exit("adc_macros.py: no 'set adc_macros {...}' in %s" % CONFIG)
    names = m.group(1).split()
    if n1 > len(names):
        sys.exit("adc_macros.py: adc_instances is %d, config.tcl's adc_macros names %d" % (n1, len(names)))
    src = "config.tcl's adc_macros"
    # the second sensing peripheral: config.tcl's adc_2nd (OF_ADC2ND in the environment), and
    # only if this tree's RTL has it (its ADC source, and a wrapper that knows the define)
    m2 = re.search(r"^set adc_2nd\s+(\d+)", cfg, re.M)
    second = (os.environ.get("OF_ADC2ND") or (m2.group(1) if m2 else "0")) == "1"
    out = names[:n1]
    if second:
        has = os.path.exists(SECOND_RTL) and os.path.exists(WRAPPER_RTL) and "OF_HARDEN_ADC2ND" in open(WRAPPER_RTL, errors="replace").read()
        if not has:
            src += " (adc_2nd is 1, but this tree's RTL has no second peripheral: built without it)"
        else:
            kinds = [c for c in re.findall(r"^\s*(sar_macro\w*)\s+u_afe\s*\(", open(SECOND_RTL).read(), re.M) if not c.endswith("_r")]
            two = kinds[:SECOND] if len(kinds) >= SECOND else names[PERIPHERAL_MAX:PERIPHERAL_MAX + SECOND]
            if len(two) != SECOND:
                sys.exit("adc_macros.py: the second peripheral's %d macros are named neither in sar_adc_2nd.v nor in config.tcl's adc_macros" % SECOND)
            # (config.tcl lets OF_ADC_MACRO_4 / OF_ADC_MACRO_5 in the environment name them outright)
            two = [os.environ.get("OF_ADC_MACRO_%d" % (PERIPHERAL_MAX + k)) or c for k, c in enumerate(two)]
            out = out + two
            src += " and the second peripheral's macro cells (adc_2nd; sar_adc_2nd.v)"
    _resolved = (out, src, grp(len(out)))
    return _resolved


def instances():
    """[macro of converter 0, of converter 1, ...] of this build"""
    return list(_resolve()[0])


# How the converters are spread over sensing peripheral instances: the first peripheral
# holds config.tcl's adc_instances converters (sar_adc's NUM_ADC_INSTANCES, 1 to 4: the
# 2 x 2 arrangement); a chip with the second peripheral (g_adc2nd.sensor2_wrapper, module
# sar_adc_2nd: config.tcl's adc_2nd) has two more, each on a pad pair of its own, with that
# peripheral's own ADC clock divider and FIFO (decided 8 Dec).
def groups():
    """[converters in the first sensing peripheral, in the second, ...] for this build:
    config.tcl's adc_instances in the first, the others in the second.
    ADC_GROUPS (environment, e.g. "4 2") overrides, for a database built otherwise."""
    env = os.environ.get("ADC_GROUPS", "").split()
    n = len(instances())
    g = [int(x) for x in env] if env else list(_resolve()[2])
    if sum(g) != n or any(x < 1 for x in g):
        sys.exit("adc_macros.py: peripherals of %s converters for %d configured (ADC_GROUPS)" % (" + ".join(map(str, g)), n))
    return g


def peripherals(names):
    """Group ADC macro instance names (flat-netlist or database names, with or without a
    leading backslash) by the sensing peripheral they are under. Returns
    [(peripheral prefix, [instance name of its converter 0, 1, ...])], the first peripheral
    first (shortest prefix, then by name); the chip's converters are numbered through that
    list. Exits if a name is not <prefix>u_afe or <prefix>g_adc[i].u_afe, or if a
    peripheral's converters are not 0..n-1."""
    groups = {}
    for name in names:
        s = name.lstrip("\\").strip()
        m = re.match(r"^(.*?)(?:g_adc\[(\d+)\]\.)?u_afe$", s)
        if not m:
            sys.exit("adc_macros.py: the ADC macro instance %s is not <sar_adc>u_afe or <sar_adc>g_adc[i].u_afe" % s)
        k = int(m.group(2) or 0)
        g = groups.setdefault(m.group(1), {})
        if k in g:
            sys.exit("adc_macros.py: two ADC macros are converter %d of %s" % (k, m.group(1)))
        g[k] = name
    out = []
    for pre in sorted(groups, key=lambda p: (len(p), p)):
        g = groups[pre]
        if sorted(g) != list(range(len(g))):
            sys.exit("adc_macros.py: the converters of %s are %s, not 0..%d" % (pre, sorted(g), len(g) - 1))
        out.append((pre, [g[k] for k in range(len(g))]))
    return out


def source():
    """where instances() came from, for the checks' messages"""
    return _resolve()[1]


def kinds():
    """{macro: number of instances}, in order of first use"""
    out = {}
    for m in instances():
        out[m] = out.get(m, 0) + 1
    return out


# The analog input pads, per converter (plus, minus): the board's contract (../BOARD.md and
# the pad map at the head of ../rtl/openframe_project_wrapper.v). Converters 0 and 1 share
# pads 16/17, converters 2 and 3 pads 12/13 (the 2 x 2 arrangement); converters 4 and 5,
# when the chip has them, have a pad pair each. A layout whose macro inputs are on other
# pads than these is not the chip the board is drawn for, whatever LVS says (LVS compares
# the layout with the netlist of the same database).
INPUT_PADS = [(16, 17), (16, 17), (12, 13), (12, 13), (22, 23), (10, 11)]


def input_pads():
    """[(plus pad, minus pad) of converter 0, 1, ...] for this configuration"""
    n = len(instances())
    env = os.environ.get("ADC_INPUT_PADS", "").split()
    if env:
        pads = [tuple(int(x) for x in e.split(",")) for e in env]
    else:
        # the first peripheral's converters on its pads, then the second peripheral's two
        g = groups()
        pads = INPUT_PADS[:g[0]] + [p for k in g[1:] for p in INPUT_PADS[PERIPHERAL_MAX:PERIPHERAL_MAX + k]]
    if len(pads) != n or any(len(p) != 2 for p in pads):
        sys.exit("adc_macros.py: input pads for %d converter(s), %d configured (ADC_INPUT_PADS: <plus>,<minus> per converter)" % (len(pads), n))
    return pads


def expect_text():
    """'<macro>:<n>,...' in order of first use: the checks' statement of what they expect"""
    return ",".join("%s:%d" % kv for kv in kinds().items())


def parse_expect(text):
    """{macro: n} from '<macro>:<n>,...' (the form expect_text() writes)"""
    out = {}
    for part in text.replace(" ", ",").split(","):
        if part:
            m, n = part.rsplit(":", 1)
            out[m] = out.get(m, 0) + int(n)
    return out


def view(macro, ext):
    """The one file <macro><ext> under ASIC_ours/macros/*/ (or exit)."""
    f = glob.glob(os.path.join(MACROS_ROOT, "*", macro + ext))
    if len(f) != 1:
        sys.exit("adc_macros.py: %d files %s%s under %s (one expected)" % (len(f), macro, ext, MACROS_ROOT))
    return f[0]


def view_dir(macro):
    return os.path.dirname(view(macro, ".lef"))


def lef_pins(macro, lef=None):
    """[pin names] of MACRO <macro> in its LEF, in file order."""
    lef = lef or view(macro, ".lef")
    t = open(lef, errors="replace").read()
    m = re.search(r"^\s*MACRO\s+%s\s*$(.*?)^\s*END\s+%s\s*$" % (re.escape(macro), re.escape(macro)), t, re.M | re.S)
    if not m:
        sys.exit("adc_macros.py: no MACRO %s in %s" % (macro, lef))
    return re.findall(r"^\s*PIN\s+(\S+)", m.group(1), re.M)


def signal_pins(macro, lef=None):
    """{'inputs': (plus, minus), 'outputs': (decision pins...)} from the LEF's pin names"""
    pins = {re.sub(r"\[\d+\]$", "", p) for p in lef_pins(macro, lef)}
    if {"vp", "vn", "latch_out"} <= pins:
        return {"inputs": ("vp", "vn"), "outputs": ("latch_out",)}
    if {"vinp", "vinn", "outp", "outn"} <= pins:
        return {"inputs": ("vinp", "vinn"), "outputs": ("outp", "outn")}
    sys.exit("adc_macros.py: %s has neither vp/vn/latch_out nor vinp/vinn/outp/outn" % macro)


def _vref_pin_kind():
    m = re.search(r"^set adc_vref_pin\s+(\w+)", _config_text(), re.M)
    if not m:
        sys.exit("adc_macros.py: no 'set adc_vref_pin' in %s" % CONFIG)
    if m.group(1) not in ("noesd", "esd"):
        sys.exit("adc_macros.py: adc_vref_pin is %s in %s; noesd or esd" % (m.group(1), CONFIG))
    return m.group(1)


def _vref_port(pad):
    """the port of a pad's pin of the kind config.tcl's adc_vref_pin names"""
    return ("analog_noesd_io[%d]" if _vref_pin_kind() == "noesd" else "analog_io[%d]") % pad


def vref_net():
    """pad 15's port the reference is on, as config.tcl's adc_vref_pin says (converter 0's;
    the first sensing peripheral's converters are all on it)"""
    return _vref_port(15)


# The reference's pads (9 Dec): pad 15 for the first sensing peripheral's converters; with
# config.tcl's adc_vref2 (env OF_ADC_VREF2) pad 14 for the second peripheral's, on a tree whose
# wrapper makes pad 14 an analog pad with the second peripheral, decided as config.tcl's
# of_wrapper_pad14_analog decides it (the two must agree): comments out; among the lines that
# hold with OF_HARDEN_ADC2ND defined exactly one names pad 14, and it is
# `OF_GPIO(14, 3'd0, <out>, , <oeb>) (mode 0, nothing on its input); a pad-14 line under any
# other condition makes it no. (Until 9 Dec the word OF_ADC_VREF2_PAD14 anywhere in the file
# also made it yes, a comment included; that is gone.)


def strip_comments(text):
    """the text's lines with // ... and /* ... */ taken out (line count kept)"""
    out, inb = [], False
    for line in text.split("\n"):
        o = ""
        while line:
            if inb:
                e = line.find("*/")
                if e < 0:
                    line = ""
                    break
                line, inb = line[e + 2:], False
                continue
            a, b = line.find("//"), line.find("/*")
            if a < 0 and b < 0:
                o += line
                break
            if b < 0 or (0 <= a < b):
                o += line[:a]
                break
            o += line[:b] + " "
            line, inb = line[b + 2:], True
        out.append(o)
    return out


def wrapper_pad14_why(path=None):
    """(True, why) if the wrapper configures pad 14 as an analog pad whenever OF_HARDEN_ADC2ND is
    defined, else (False, why)"""
    path = path or WRAPPER_RTL
    if not os.path.exists(path):
        return False, "no %s" % path
    stack, hold, unsure = [], [], []
    for n, line in enumerate(strip_comments(open(path, errors="replace").read()), 1):
        m = re.match(r"^\s*`(ifdef|ifndef)\s+(\w+)", line)
        if m:
            stack.append([m.group(1), m.group(2), "then"])
            continue
        if re.match(r"^\s*`elsif\b", line):
            if stack:
                stack[-1][1] = "(elsif)"
            continue
        if re.match(r"^\s*`else\b", line):
            if stack:
                stack[-1][2] = "else"
            continue
        if re.match(r"^\s*`endif\b", line):
            stack = stack[:-1]
            continue
        if not re.search(r"`\w+\s*\(\s*14\s*,|\bgpio_\w+\s*\[\s*14\s*\]", line):
            continue
        st = "hold"
        for kind, name, br in stack:
            if name == "OF_HARDEN_ADC2ND":
                if (kind == "ifdef") != (br == "then"):
                    st = "off"
                    break
            else:
                st = "unsure"
        if st == "hold":
            hold.append((n, line.strip()))
        elif st == "unsure":
            unsure.append((n, line.strip()))
    if unsure:
        return False, "pad 14 is named under a condition other than OF_HARDEN_ADC2ND (line %d: %s)" % unsure[0]
    if len(hold) != 1:
        return False, "%d lines name pad 14 with OF_HARDEN_ADC2ND defined (%s); exactly one expected" % (
            len(hold), ", ".join(str(n) for n, _ in hold))
    n, line = hold[0]
    if not re.match(r"^`OF_GPIO\(\s*14\s*,\s*3'd0\s*,[^,]*,\s*,[^,]*\)$", line):
        return False, "pad 14's line with OF_HARDEN_ADC2ND (line %d: %s) is not `OF_GPIO(14, 3'd0, <out>, , <oeb>): not mode 0 with nothing on its input" % (n, line)
    return True, "line %d: %s" % (n, line)


def wrapper_pad14_analog(path=None):
    """does the wrapper make pad 14 an analog pad with the second peripheral?"""
    return wrapper_pad14_why(path)[0]


def vref_record():
    """the build's record of its references: of_adc_vref.txt beside of_adc_macros.txt"""
    return os.path.join(os.path.dirname(resolved_file()), "of_adc_vref.txt")


def vref_nets():
    """[the port converter 0's vref is on, converter 1's, ...] of this build, resolved as the
    macro list is: ADC_VREFS (environment, space-separated) > the build's of_adc_vref.txt (one line,
    config.tcl writes it in every flow stage) > config.tcl (adc_vref_pin, adc_vref2, adc_2nd, the
    wrapper's pad-14 line). Exits if the list is not one net per converter."""
    n = len(instances())
    env = os.environ.get("ADC_VREFS", "").split()
    if env:
        nets, src = env, "ADC_VREFS (environment)"
    elif os.path.exists(vref_record()) and open(vref_record()).read().split():
        nets, src = open(vref_record()).read().split(), "the build's of_adc_vref.txt"
    else:
        cfg = _config_text()
        m = re.search(r"^set adc_vref2\s+(\d+)", cfg, re.M)
        two = (os.environ.get("OF_ADC_VREF2") or (m.group(1) if m else "0")) == "1"
        g = groups()
        if two and len(g) > 1:
            two = wrapper_pad14_analog()
        else:
            two = False
        nets = [vref_net()] * g[0] + [(_vref_port(14) if two else vref_net())] * (n - g[0])
        src = "config.tcl (adc_vref_pin, adc_vref2%s)" % ("" if two else ": one reference")
    if len(nets) != n:
        sys.exit("adc_macros.py: %d reference nets (%s) for %d converters" % (len(nets), src, n))
    return nets


def vref_groups():
    """[(net, [converters on it])], in order of first use"""
    out = {}
    for c, v in enumerate(vref_nets()):
        out.setdefault(v, []).append(c)
    return list(out.items())


def main(argv):
    if not argv:
        sys.exit(__doc__)
    cmd = argv[0]
    if cmd == "list":
        for i, m in enumerate(instances()):
            print(i, m, view_dir(m))
    elif cmd == "kinds":
        for m, n in kinds().items():
            print(m, n)
    elif cmd == "dirs":
        print(":".join(dict.fromkeys(view_dir(m) for m in kinds())))
    elif cmd == "files" and len(argv) == 2:
        print(":".join(view(m, argv[1]) for m in kinds()))
    elif cmd == "pins" and len(argv) == 2:
        p = signal_pins(argv[1])
        print("inputs=%s output=%s" % (" ".join(p["inputs"]), " ".join(p["outputs"])))
    elif cmd == "vref":
        print(" ".join(vref_nets()))
    elif cmd == "pad14" and len(argv) <= 2:
        ok, why = wrapper_pad14_why(argv[1] if len(argv) == 2 else None)
        print("%s %s" % ("yes" if ok else "no", why))
    elif cmd == "vrefgroups":
        print(" ".join("%s:%s" % (v, ",".join(map(str, cs))) for v, cs in vref_groups()))
    elif cmd == "pads":
        print(" ".join("%d,%d" % p for p in input_pads()))
    elif cmd == "source":
        print(source())
    elif cmd == "groups":
        print(" ".join(map(str, groups())))
    elif cmd == "count":
        print(len(instances()))
    elif cmd == "expect":
        print(expect_text())
    else:
        sys.exit(__doc__)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
