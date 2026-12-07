#!/usr/bin/env python3
"""adc_macros.py -- the ADC macros of this build, as ../Cadence/scripts/config.tcl
names them, for the sign-off scripts (one place, so that no script assumes one
macro, one instance or one set of pin names).

config.tcl's `set adc_macros {...}` names the macro of each ADC instance, instance 0
first (instance 0 is u_adc/u_afe, instance i > 0 u_adc/g_adc[i].u_afe). A macro's
views are found by name under ASIC_ours/macros/*/ (as config.tcl's adc_macro_file
does): <macro>.lef, .gds, .cdl, .v, <macro>__<corner>.lib.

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
  adc_macros.py vref          pad 15's port the reference is on (config.tcl adc_vref_pin)
ADC_MACROS (environment), a space-separated list, overrides config.tcl's (for a
database built from another configuration).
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


def instances():
    """[macro of instance 0, of instance 1, ...]"""
    env = os.environ.get("ADC_MACROS", "").split()
    if env:
        return env
    m = re.search(r"^set adc_macros\s+\{([^}]*)\}", _config_text(), re.M)
    if not m:
        sys.exit("adc_macros.py: no 'set adc_macros {...}' in %s" % CONFIG)
    return m.group(1).split()


def kinds():
    """{macro: number of instances}, in order of first use"""
    out = {}
    for m in instances():
        out[m] = out.get(m, 0) + 1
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


def vref_net():
    """pad 15's port the reference is on, as config.tcl's adc_vref_pin says"""
    m = re.search(r"^set adc_vref_pin\s+(\w+)", _config_text(), re.M)
    if not m:
        sys.exit("adc_macros.py: no 'set adc_vref_pin' in %s" % CONFIG)
    return {"noesd": "analog_noesd_io[15]", "esd": "analog_io[15]"}[m.group(1)]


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
        print(vref_net())
    else:
        sys.exit(__doc__)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
