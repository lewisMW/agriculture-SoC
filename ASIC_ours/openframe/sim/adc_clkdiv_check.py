#!/usr/bin/env python3
"""adc_clkdiv_check.py <run log> <clock period ns>: the ADC clock divider at the settings of_adc_clkdiv wrote.

Reads the program's lines "clkdiv <c> samplediv <s>" (and "clkdiv <c> samplediv <s>, second <c2> <s2>") in order,
and the glitch monitor's per-conversion lines (+glitch_conv_log: "GLITCH_MON: adc<i> CONV <1st|2nd> <n> ...: sample
high <w> ns; clk <k> high pulses <a>..<b> ns, low <c>..<d> ns"). For every converter of each peripheral the
conversions are grouped by their clock's high width, in order; the groups must be the settings in the order
written, each conversion's comparator clock high for exactly c clock periods at every pulse (within TOL_NS, 0.5 by
default: the delays of a routed netlist move the two edges of a pulse by different amounts) and its sampling
2 x (s, or c when s is 0) clock periods long (within one clock period). Prints one line per setting and converter
with what was measured, and "ADC_CLKDIV: PASS" or "ADC_CLKDIV: FAIL (...)"; exit 0 only on PASS.
"""
import os
import re
import sys

log, per = sys.argv[1], float(sys.argv[2])
TOL = float(os.environ.get("TOL_NS", "0.5"))
first, second = [], []
conv = {}
pat_set = re.compile(r"^clkdiv (\d+) samplediv (\d+)(?:, second (\d+) (\d+))?")
pat_conv = re.compile(r"GLITCH_MON: (adc\d) CONV (1st|2nd) (\d+) from ([\d.]+) ns: sample high ([\d.-]+) ns; "
                      r"clk (\d+) high pulses ([\d.-]+)\.\.([\d.-]+) ns, low ([\d.-]+)\.\.([\d.-]+) ns")
for line in open(log, errors="replace"):
    m = pat_set.match(line)
    if m:
        first.append((int(m.group(1)), int(m.group(2))))
        if m.group(3):
            second.append((int(m.group(3)), int(m.group(4))))
        continue
    m = pat_conv.search(line)
    if m:
        f = lambda v: None if v == "-" else float(v)
        conv.setdefault((m.group(2), m.group(1)), []).append(
            dict(n=int(m.group(3)), t=float(m.group(4)), sw=f(m.group(5)), k=int(m.group(6)),
                 hmin=f(m.group(7)), hmax=f(m.group(8)), lmin=f(m.group(9)), lmax=f(m.group(10))))
fails = []
if not first:
    fails.append("the program printed no setting")
if not conv:
    fails.append("no per-conversion line from the glitch monitor (+glitch_conv_log)")
for (p, adc), recs in sorted(conv.items()):
    want = first if p == "1st" else second
    groups = []                                   # consecutive conversions with one clock high width
    for r in recs:
        if r["hmin"] is None:
            continue
        c = round(r["hmin"] / per)
        if groups and groups[-1][0] == c:
            groups[-1][1].append(r)
        else:
            groups.append((c, [r]))
    got = [g[0] for g in groups]
    exp = [c for c, s in want]
    if got != exp:
        fails.append("%s %s: clock half periods %s clock periods in order, settings %s" % (p, adc, got, exp))
        continue
    for (c, rs), (cw, sw) in zip(groups, want):
        hmin = min(r["hmin"] for r in rs); hmax = max(r["hmax"] for r in rs)
        lmin = min(r["lmin"] for r in rs if r["lmin"] is not None); lmax = max(r["lmax"] for r in rs if r["lmax"] is not None)
        sws = [r["sw"] for r in rs if r["sw"] is not None]
        se = 2 * (sw if sw else cw) * per
        ok = abs(hmin - cw * per) <= TOL and abs(hmax - cw * per) <= TOL and all(abs(x - se) <= per for x in sws)
        print("ADC_CLKDIV: %s %s adc_clkdiv %3d adc_samplediv %3d: %d conversion(s), clk high %.3f..%.3f ns (%g x %g ns = %.1f), "
              "low %.3f..%.3f ns, sampling %s ns (%.1f expected) %s"
              % (p, adc, cw, sw, len(rs), hmin, hmax, cw, per, cw * per, lmin, lmax,
                 ",".join("%.1f" % x for x in sorted(set(sws))), se, "ok" if ok else "WRONG"))
        if not ok:
            fails.append("%s %s at (%d, %d)" % (p, adc, cw, sw))
if second and not any(p == "2nd" for p, _ in conv):
    fails.append("the second peripheral was set but no conversion of it was seen")
print("ADC_CLKDIV: %s" % ("PASS (%d converter(s), %d setting(s) of the first peripheral%s)"
                         % (len(conv), len(first), ", %d of the second" % len(second) if second else "")
                         if not fails else "FAIL (%s)" % "; ".join(fails)))
sys.exit(1 if fails else 0)
