#!/usr/bin/env python3
"""oeb_expect.py -- is the shuttle's output-enable report the one this chip must give?

  oeb_expect.py <cvc.oeb.report> [--total N] [--pad N=KINDS[/KINDS...]] ...

The precheck's OEB check (cf precheck: <project>/precheck_results/<run>/outputs/reports/
cvc.oeb.report) passes with warnings, and the chip has warnings by design; so "PASS" there
says little, and a pad whose configuration changed by accident shows only as one more
warning in a list nobody reads. This script states the list and compares.

Expected, from the configuration (adc_macros.py: config.tcl's adc_macros as the build
resolved it):
  - no error at all;
  - the ANALOG pads (configuration USER_STD_ANALOG) are exactly: pad 15 (the reference),
    the input pads of the converters configured (16/17 and 12/13; with six converters
    also 22/23 and 10/11), pad 22 (parked as an analog pad when no converter uses it)
    and, with a second sensing peripheral, pad 14 (its own reference: the wrapper of
    this tree makes pad 14 analog whenever OF_HARDEN_ADC2ND is set); each has exactly
    one warning, "missing analog connection" (the ADC macros are black boxes to the
    check);
  - the DIGITAL pads with warnings are exactly these, each with exactly these kinds
    (dm = "unrecognized dm configuration [11?]", drv = "output always drives input",
    low = "bidirectional oeb is always low"), as measured on the 8 Dec candidate:
        0: dm drv   3: dm drv   5: dm   7: low   8: dm drv   39: dm drv
    With six converters pads 10 and 11 are analog. In the builds before the host link's
    strap moved to pad 33 (with data 3 on pad 32) it was tied high inside the chip, pad 5's
    output enable a constant, and "5: dm drv" was predicted (the pad study of 8 Dec); with
    the strap on pad 33 pad 5 is as on the four-converter chip, "5: dm", and pads 32 (a
    bidirectional pad) and 33 (an input with the pull-up, as pad 11 was) have no warning.
    Both values of pad 5 are accepted; the line says which was found.
    With the timer tap (the wrapper's localparam OF_TIMER_TAP 1: port 1's inputs 8 and 9
    are taken from pads 30 and 31, and nothing in the chip reads the flash's select and
    clock pads back) the inputs of pads 39 and 40 have no connection, so the list is
        39: dm   40: noin
    (noin = "missing input connection to bidirectional gpio": pad 40 is the flash's
    clock, an output whose driver is released while nothing drives it; pad 39 loses
    "output always drives input" because no input is left to drive). The wrapper beside
    this script says which holds (rtl/openframe_project_wrapper.v), as config.tcl does
    for the converters; measured on the first build with the tap, 10 Dec.
    --pad N=KINDS[/KINDS...] replaces the expectation of digital pad N (e.g. --pad
    39=dm,drv/dm for a build whose flash pads behave differently; KINDS "none" = no
    warning), for a feature whose pads this table does not know yet.
  - --total N: the total number of warnings must be N (16 on the four-converter chip;
    20 predicted with six).
Prints the pads with warnings, what was expected of each, and OEB_EXPECT: PASS or FAIL;
exit 0 only on PASS.
"""
import os
import re
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import adc_macros  # noqa: E402

KINDS = [("dm", "unrecognized dm configuration"), ("drv", "output always drives input"),
         ("low", "bidirectional oeb is always low"), ("analog", "missing analog connection"),
         ("noin", "missing input connection to bidirectional gpio")]
DIGITAL = {0: [("dm", "drv")], 3: [("dm", "drv")], 5: [("dm",)], 7: [("low",)], 8: [("dm", "drv")], 39: [("dm", "drv")]}
TIMER_TAP = {39: [("dm",)], 40: [("noin",)]}       # replaces DIGITAL's entries when the wrapper has the tap
REFERENCE_PAD, PARKED_ANALOG, REFERENCE2_PAD = 15, 22, 14
WRAPPER = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "rtl", "openframe_project_wrapper.v")


def timer_tap():
    """The wrapper's localparam OF_TIMER_TAP (0 if the wrapper has none)."""
    try:
        m = re.search(r"^\s*localparam\s+OF_TIMER_TAP\s*=\s*(\d+)\s*;", open(WRAPPER, errors="replace").read(), re.M)
    except OSError:
        return 0
    return int(m.group(1)) if m else 0


def kind_of(text):
    for k, s in KINDS:
        if s in text:
            return k
    return "OTHER(%s)" % text.strip()


def main(argv):
    total, files, digital = None, [], {p: list(v) for p, v in DIGITAL.items()}
    tap = timer_tap()
    if tap:
        digital.update({p: list(v) for p, v in TIMER_TAP.items()})
    it = iter(argv)
    for a in it:
        if a == "--total":
            total = int(next(it))
        elif a == "--pad":
            p, v = next(it).split("=", 1)
            digital[int(p)] = [tuple(sorted(x for x in alt.split(",") if x and x != "none")) for alt in v.split("/")]
        else:
            files.append(a)
    if len(files) != 1:
        sys.exit(__doc__)
    try:
        t = open(files[0], errors="replace").read()
    except OSError as e:
        print("OEB_EXPECT: FAIL (no report: %s)" % e)
        return 1
    pads = adc_macros.input_pads()
    conv_pads = sorted({p for pr in pads for p in pr})
    analog_want = sorted(set(conv_pads) | {REFERENCE_PAD, PARKED_ANALOG})
    if len(adc_macros.groups()) > 1:
        analog_want = sorted(set(analog_want) | {REFERENCE2_PAD})   # the second peripheral's reference
    if len(pads) > 4:
        digital[5] = [("dm",), ("dm", "drv")]      # the strap on pad 33 first; then the tied strap of earlier builds
    print("oeb_expect.py: %s" % files[0])
    print("expected (%d converter(s), %s; timer tap %d): analog pads %s, one 'missing analog connection' each; digital pads %s; no error" % (
        len(pads), adc_macros.source(), tap, " ".join(map(str, analog_want)),
        "  ".join("%d: %s" % (p, " or ".join(" ".join(a) or "none" for a in alts)) for p, alts in sorted(digital.items()))))
    fails = []
    # the table: pad -> configuration name
    conf = {int(m.group(1)): m.group(2) for m in re.finditer(r"^\s*(\d+)\s*\|.*->\s*(\w+)", t, re.M)}
    if len(conf) < 44:
        fails.append("the report's table has %d pads, 44 expected" % len(conf))
    analog_got = sorted(p for p, c in conf.items() if c == "USER_STD_ANALOG")
    if analog_got != analog_want:
        fails.append("analog pads are %s, expected %s" % (" ".join(map(str, analog_got)) or "none", " ".join(map(str, analog_want))))
    found = {}
    for m in re.finditer(r"^GPIO\s+(\d+):\s*(Warning|Error)\s*:\s*(.*)$", t, re.M):
        p, sev, text = int(m.group(1)), m.group(2), m.group(3)
        if sev == "Error":
            fails.append("GPIO %d: Error: %s" % (p, text))
        else:
            found.setdefault(p, []).append(kind_of(text))
    if re.search(r"\bError\b", t) and not any(f.startswith("GPIO") for f in fails):
        fails.append("the report has an Error line")
    nwarn = sum(len(v) for v in found.values())
    for p in sorted(set(found) | set(digital) | set(analog_want)):
        got = tuple(sorted(found.get(p, [])))
        if p in analog_want:
            want = [("analog",)]
        else:
            want = [tuple(sorted(a)) for a in digital.get(p, [()])]
        ok = got in want
        if not ok:
            fails.append("GPIO %d: warnings %s, expected %s" % (p, " ".join(got) or "none", " or ".join(" ".join(w) or "none" for w in want)))
        print("  GPIO %2d (%s): %s: %s%s" % (p, conf.get(p, "?"), " ".join(got) or "none", "as expected" if ok else "FAIL",
              "" if not ok or len(want) == 1 else " (alternative %d of %d)" % (want.index(got) + 1, len(want))))
    if total is not None and nwarn != total:
        fails.append("%d warnings in all, %d expected (--total)" % (nwarn, total))
    for f in fails:
        print("FAIL: %s" % f)
    print("OEB_EXPECT: %s (%d warning(s) on %d pad(s), %d failure(s))" % ("FAIL" if fails else "PASS", nwarn, len(found), len(fails)))
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
