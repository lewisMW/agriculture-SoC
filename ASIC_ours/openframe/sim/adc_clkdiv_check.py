#!/usr/bin/env python3
"""adc_clkdiv_check.py <run log> <clock period ns>: the ADC clock divider at the settings of_adc_clkdiv wrote.

Reads the program's lines "clkdiv <c> samplediv <s>" (and "clkdiv <c> samplediv <s>, second <c2> <s2>") in order,
and the glitch monitor's per-conversion lines (+glitch_conv_log: "GLITCH_MON: adc<i> CONV <1st|2nd> <n> ...: sample
high <w> ns; sampling clk <k> pulses <a>..<b> ns; conversion clk <m> pulses <c>..<d> ns, the last <e> ns; low
<f>..<g> ns"). For every converter of each peripheral the conversions are grouped, in order, by their trials' clock
high width; the groups must be the settings in the order written (a last group at the reset pair, conversions after
the program put the reset values back, is allowed and reported), and for each conversion:
  - every trial's comparator clock high for exactly c clock periods (within TOL_NS, 0.5 by default: a routed
    netlist's delays move a pulse's two edges by different amounts), and every low between two trials too;
  - its sampling 2 x s' clock periods long (s' = s, or c when s is 0; within one clock period), and the comparator
    pulse the logic gives during the sampling s' periods high;
  - the LAST trial pulse no longer than c periods and at least RUNT_NS (5) long: reported when it is shorter (a
    setting written as soon as the converter reports idle can end it early);
  - from the monitor's further fields (when it prints them): the shortest clk high and low pulse of the conversion
    (sampling included) at least RUNT_NS, and no change of the control words (ctl: ctlp, ctln), of sample or of the
    trims while clk is high; their least distance after a clk fall and before the next clk rise is reported per
    setting (with delays that is the margin the layout leaves; at RTL and unit delay the edges coincide).
Prints one line per setting and converter with what was measured, and "ADC_CLKDIV: PASS" or "ADC_CLKDIV: FAIL
(...)"; exit 0 only on PASS.
"""
import os
import re
import sys

log, per = sys.argv[1], float(sys.argv[2])
TOL = float(os.environ.get("TOL_NS", "0.5"))
RUNT = float(os.environ.get("RUNT_NS", "5"))
first, second = [], []
conv = {}
pat_set = re.compile(r"^clkdiv (\d+) samplediv (\d+)(?:, second (\d+) (\d+))?")
pat_conv = re.compile(r"GLITCH_MON: (adc\d) CONV (1st|2nd) (\d+) from ([\d.]+) ns: sample high ([\d.-]+) ns; "
                      r"sampling clk (\d+) pulses ([\d.-]+)\.\.([\d.-]+) ns; conversion clk (\d+) pulses ([\d.-]+)\.\.([\d.-]+) ns, "
                      r"the last ([\d.-]+) ns; low ([\d.-]+)\.\.([\d.-]+) ns")
pat_dist = re.compile(r"shortest clk high ([\d.-]+) low ([\d.-]+) ns((?:; \w+ \d+ changes, after clk fall >= [\d.-]+ ns, "
                      r"before clk rise >= [\d.-]+ ns, while clk high \d+)+)")
pat_cls = re.compile(r"; (\w+) (\d+) changes, after clk fall >= ([\d.-]+) ns, before clk rise >= ([\d.-]+) ns, while clk high (\d+)")
f = lambda v: None if v == "-" else float(v)
for line in open(log, errors="replace"):
    m = pat_set.match(line)
    if m:
        first.append((int(m.group(1)), int(m.group(2))))
        if m.group(3):
            second.append((int(m.group(3)), int(m.group(4))))
        continue
    m = pat_conv.search(line)
    if m:
        conv.setdefault((m.group(2), m.group(1)), []).append(dict(
            n=int(m.group(3)), t=float(m.group(4)), sw=f(m.group(5)), sn=int(m.group(6)), smin=f(m.group(7)),
            smax=f(m.group(8)), cn=int(m.group(9)), cmin=f(m.group(10)), cmax=f(m.group(11)), last=f(m.group(12)),
            lmin=f(m.group(13)), lmax=f(m.group(14))))
        d = pat_dist.search(line)
        r = conv[(m.group(2), m.group(1))][-1]
        r["hmin"], r["lomin"], r["cls"] = (f(d.group(1)), f(d.group(2)),
                                           {c[0]: (int(c[1]), f(c[2]), f(c[3]), int(c[4])) for c in pat_cls.findall(d.group(3))}) \
            if d else (None, None, {})
fails, notes = [], []
if not first:
    fails.append("the program printed no setting")
if not conv:
    fails.append("no per-conversion line from the glitch monitor (+glitch_conv_log)")
near = lambda a, b, t: a is not None and abs(a - b) <= t
for (p, adc), recs in sorted(conv.items()):
    want = list(first if p == "1st" else second)
    groups = []
    for r in recs:
        w = r["cmin"] if r["cmin"] is not None else r["last"]
        if w is None:
            continue
        c = round(w / per)
        if groups and groups[-1][0] == c:
            groups[-1][1].append(r)
        else:
            groups.append((c, [r]))
    got = [g[0] for g in groups]
    exp = [c for c, s in want]
    if len(got) == len(exp) + 1 and got[:-1] == exp and got[-1] == 4:
        want.append((4, 8))
        notes.append("%s %s: %d conversion(s) at the reset pair after the program put it back" % (p, adc, len(groups[-1][1])))
    elif got != exp:
        fails.append("%s %s: trials' half periods %s clock periods in order, settings %s" % (p, adc, got, exp))
        continue
    for (c, rs), (cw, sw) in zip(groups, want):
        s2 = sw if sw else cw
        ok, why = True, []
        for r in rs:
            if r["cmin"] is not None and not (near(r["cmin"], cw * per, TOL) and near(r["cmax"], cw * per, TOL)):
                ok = False; why.append("trial high %s..%s" % (r["cmin"], r["cmax"]))
            if r["lmin"] is not None and not (near(r["lmin"], cw * per, TOL) and near(r["lmax"], cw * per, TOL)):
                ok = False; why.append("low %s..%s" % (r["lmin"], r["lmax"]))
            if r["sw"] is not None and not near(r["sw"], 2 * s2 * per, per):
                ok = False; why.append("sampling %s" % r["sw"])
            if r["sn"] and not (near(r["smin"], s2 * per, TOL) and near(r["smax"], s2 * per, TOL)):
                ok = False; why.append("sampling pulse %s..%s" % (r["smin"], r["smax"]))
            if r["last"] is not None and (r["last"] > cw * per + TOL or r["last"] < RUNT):
                ok = False; why.append("last pulse %s" % r["last"])
            for k in ("hmin", "lomin"):
                if r.get(k) is not None and r[k] < RUNT:
                    ok = False; why.append("shortest clk %s %s" % ("high" if k == "hmin" else "low", r[k]))
            for c, (n, af, br, hi) in r.get("cls", {}).items():
                if hi:
                    ok = False; why.append("%s changed %d time(s) while clk high" % (c, hi))
            if r["last"] is not None and r["last"] < cw * per - TOL:
                notes.append("%s %s at (%d, %d): conversion %d's last trial pulse %.3f ns (cut short by the next write)"
                             % (p, adc, cw, sw, r["n"], r["last"]))
        cv = lambda k: [r[k] for r in rs if r[k] is not None]
        print("ADC_CLKDIV: %s %s adc_clkdiv %3d adc_samplediv %3d: %d conversion(s); trials' clk high %s ns, low %s ns "
              "(%g x %g = %.1f); sampling %s ns (%.1f), its clk pulse %s ns (%.1f); %s"
              % (p, adc, cw, sw, len(rs),
                 "%.3f..%.3f" % (min(cv("cmin") or [0]), max(cv("cmax") or [0])),
                 "%.3f..%.3f" % (min(cv("lmin") or [0]), max(cv("lmax") or [0])), cw, per, cw * per,
                 ",".join("%.1f" % x for x in sorted(set(cv("sw")))), 2 * s2 * per,
                 ",".join("%.3f" % x for x in sorted(set(cv("smin") + cv("smax")))), s2 * per,
                 "ok" if ok else "WRONG: " + "; ".join(why[:3])))
        hm, lm = cv("hmin"), cv("lomin")
        if hm or lm:
            parts = []
            for c in ("ctl", "sample", "trim"):
                vals = [r["cls"][c] for r in rs if c in r.get("cls", {})]
                n = sum(v[0] for v in vals)
                af = [v[1] for v in vals if v[1] is not None]
                br = [v[2] for v in vals if v[2] is not None]
                parts.append("%s %d changes, after fall >= %s, before rise >= %s, while high %d"
                             % (c, n, "%.3f" % min(af) if af else "-", "%.3f" % min(br) if br else "-",
                                sum(v[3] for v in vals)))
            print("ADC_CLKDIV: %s %s adc_clkdiv %3d adc_samplediv %3d: shortest clk high %s low %s ns; %s (ns)"
                  % (p, adc, cw, sw, "%.3f" % min(hm) if hm else "-", "%.3f" % min(lm) if lm else "-", "; ".join(parts)))
        if not ok:
            fails.append("%s %s at (%d, %d)" % (p, adc, cw, sw))
if second and not any(p == "2nd" for p, _ in conv):
    fails.append("the second peripheral was set but no conversion of it was seen")
for n in notes:
    print("ADC_CLKDIV: note: " + n)
print("ADC_CLKDIV: %s" % ("PASS (%d converter(s), %d setting(s) of the first peripheral%s)"
                         % (len(conv), len(first), ", %d of the second" % len(second) if second else "")
                         if not fails else "FAIL (%s)" % "; ".join(fails)))
sys.exit(1 if fails else 0)
