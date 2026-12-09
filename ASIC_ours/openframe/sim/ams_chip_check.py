#!/usr/bin/env python3
"""ams_chip_check.py <lines> [--tol LSB] [--gain g] [--gain-conv <i>:<g>,...] [--vref-nom V] [--expect-n N] [--mono up|down:<convs>]
                     [--expect-trim <conv>:<code>,...] [--expect-fail]

The check of a mixed-signal chip run (run_ams_chip.sh): every code the program printed on UART2 against the
voltages its conversion sampled. <lines> holds only our own lines of the run log: the monitor's (AMSC ..., from
of_ams_chip_board.vams) and the board's serial port ([BOARD] UART2 ...).

How a printed code is tied to a conversion. The monitor prints every start of the state machine's conversions
(AMSC EN: adc_en rises; one trigger, one rise, two conversions), every completed conversion (AMSC VALID, sar_adc's
valid, with its result word: converter i in bits [8i+7:8i]) and every sampling instant of every converter (AMSC
SAMP: the fall of its sample pin, with the voltages then). The FIFO takes the first conversion of a trigger. So the
program's k-th sample line must equal, digit for digit, the result of a trigger's first conversion, the triggers
taken in order (a skipped trigger is allowed: the program clears the FIFO; a repeated or stale one is not); that
conversion's sampling instants then give the voltages.

Two checks per printed code (converter i on pair i/2, as BOARD.md's pad map has it: 0 and 1 on pads 16/17, 2 and
3 on pads 12/13):
  PAD     the chip: ideal = 128 + 128 x (1 + gain) x (vp - vn) / vref, with vp, vn the pair's pads at the core
          side and vref pad 15's core node, all at the sampling instant;
  SENSOR  the board and the sensor: ideal = 128 + 128 x (1 + gain) x (ep - en) / VREF, with ep, en the open-
          circuit voltages of the sensor networks the board wires to that pair and VREF the documented 1.8 V
          (--vref-nom). The zero line (the switches closed) is checked against 127.5 (a zero) instead.
A code passes when |code + 0.5 - ideal| <= tol (default 1.0 LSB: quantisation and the converters' residual
offset and linearity; the gain of the extraction is taken out with --gain, BOARD.md U2's 0.0146).
--mono up:1,3 (or down:...) requires the sample lines' codes of those converters never to fall (rise).
Each failure is named: the other pair's voltages fit (the pairs exchanged), the reference at the pin is off its
1.8 V, the pin does not follow its sensor (settling or an open line), the calibration ended at a stop, ...
Exit 0: every printed code passes both checks and every expected line is there; 1 otherwise (with
--expect-fail: 0 only if it FAILED, by a named reason).
"""
import re
import sys

LSB_NOM = 1.8 / 128.0
TAU = {}          # input k -> its settling time constant (s) with its 100 nF
DIST = []         # (t ns, inputs, what): the switches opening and the scenario's steps


ens2, valids2 = [], []   # the second sensing peripheral (converters 4 and 5), when the chip has it


def parse(path):
    samp = []      # (t, conv, dict)
    ens = []
    valids = []    # (t, result)
    prog = []      # printed lines of the program
    misc = []
    for line in open(path, errors="replace"):
        line = line.rstrip("\n")
        if line.startswith("AMSC SAMP "):
            f = line.split()
            t = float(f[2].split("=")[1])
            d = {f[k]: float(f[k + 1]) for k in range(5, len(f) - 1, 2)}
            if t >= 1000.0:         # the pins' first value at time 0 is not a sampling
                samp.append((t, int(f[4]), d))
        elif line.startswith("AMSC EN "):
            ens.append(float(line.split()[2].split("=")[1]))
        elif line.startswith("AMSC EN2 "):
            ens2.append(float(line.split()[2].split("=")[1]))
        elif line.startswith("AMSC VALID2 "):
            f = line.split()
            valids2.append((float(f[2].split("=")[1]), int(f[4], 16)))
        elif line.startswith("AMSC VALID "):
            f = line.split()
            valids.append((float(f[2].split("=")[1]), int(f[4], 16)))
        elif line.startswith("AMSC TAU "):
            f = line.split()
            TAU[int(f[3])] = float(f[5])
        elif line.startswith("AMSC ZSW ") and line.rstrip().endswith("open"):
            f = line.split()
            pr = int(f[4])
            DIST.append((float(f[2].split("=")[1]), (2 * pr, 2 * pr + 1), "pair %d's zero switch opened" % pr))
            misc.append(line)
        elif line.startswith("AMSC SEG "):
            f = line.split()
            if f[3] == "input":
                DIST.append((float(f[2].split("=")[1]), (int(f[4]),), " ".join(f[3:])))
            misc.append(line)
        elif line.startswith("[BOARD] UART2 prog: "):
            prog.append(line[len("[BOARD] UART2 prog: "):])
        elif line.startswith("AMSC ") or line.startswith("[BOARD] UART2 rom") or "spectre completes" in line \
                or line.startswith("inventory"):
            misc.append(line)
    return samp, ens, valids, prog, misc


def conversions(samp, valids, ens):
    """each valid: its result and, per converter, the last sampling instant before it (after the previous valid)"""
    convs = []
    si = 0
    last = {}
    for tv, res in valids:
        while si < len(samp) and samp[si][0] < tv:
            t, c, d = samp[si]
            last[c] = (t, d)
            si += 1
        convs.append({"t": tv, "res": res, "s": dict(last)})
        last = {}
    # the first conversion of each trigger: the first valid after each EN rise
    first = []
    vi = 0
    for te in ens:
        while vi < len(convs) and convs[vi]["t"] < te:
            vi += 1
        if vi < len(convs):
            first.append(vi)
    return convs, sorted(set(first))


LANE = re.compile(r" c(\d)=(\d+)")


def ideal(vp, vn, vref, gain):
    return 128.0 + 128.0 * (1.0 + gain) * (vp - vn) / vref


def main():
    a = sys.argv[1:]
    if not a:
        sys.exit(__doc__)
    opt = lambda k, d: a[a.index(k) + 1] if k in a else d
    tol = float(opt("--tol", "1.0"))
    gain = float(opt("--gain", "0"))
    gconv = {int(x.split(":")[0]): float(x.split(":")[1]) for x in opt("--gain-conv", "").split(",") if x}   # per converter
    vnom = float(opt("--vref-nom", "1.8"))
    expect_n = opt("--expect-n", None)
    mono = opt("--mono", None)
    etrim = opt("--expect-trim", None)       # "<conv>:<code>,...": the trimb codes a quiet calibration gives (a reference run)
    expect_fail = "--expect-fail" in a
    samp, ens, valids, prog, misc = parse(a[0])
    convs, firsts = conversions(samp, valids, ens)
    fails = []
    notes = []
    for m in misc:
        if m.startswith("AMSC BOARD") or m.startswith("AMSC SCN") or m.startswith("AMSC RTLCOPY") or "spectre completes" in m \
                or m.startswith("inventory"):
            print("    " + m)
    print("    monitor: %d sampling instants, %d conversion starts (triggers), %d conversions completed" % (len(samp), len(ens), len(valids)))
    if not prog:
        fails.append("the program printed nothing on UART2")
    for m in misc:
        if m.startswith("AMSC ERROR"):
            fails.append(m)
    trim_line = [p for p in prog if p.startswith("trim ")]
    for p in trim_line:
        if "END-STOP" in p:
            fails.append("calibration: %s (C3: an end stop)" % p)
        if etrim:
            b = int(p.split(" b ")[1].split()[0], 16)
            for c, code in (x.split(":") for x in etrim.split(",")):
                got = (b >> (8 * int(c))) & 0x1F
                if abs(got - int(code)) > 1:
                    fails.append("CALIBRATION converter %s: trimb %d printed, %s from a calibration with the converters quiet: the calibration was disturbed (%+d trim units, about %+.1f mV at 2.1 mV a unit)"
                                 % (c, got, code, got - int(code), 2.1 * (got - int(code))))
                else:
                    notes.append("converter %s calibrated to trimb %d (the quiet calibration: %s)" % (c, got, code))
    end = [p for p in prog if p.startswith("ams_chip: end") or p.strip() == "END"]
    if not end:
        fails.append("the program's last line (ams_chip: end) did not come")
    elif not (end[0].startswith("ams_chip: end, 0 faults") or end[0].strip() == "END"):
        fails.append("the program says: %s" % end[0])
    # the printed sample lines, in order, against the triggers' first conversions
    pi = -1
    nval = npad = nsen = 0
    worst_pad = worst_sen = 0.0
    rows = []
    seq = {}
    # the campaign's lines (of_ams_chip_campaign): "G<phase> m<mask> <word> ...", "Z m<mask> <word>": each word one
    # sample, its lanes the converters in the mask; turned into lines of the logger's form
    cprog = []
    for p in prog:
        mg = re.match(r"([GZ])(\d*) m([0-9A-F]) ((?:[0-9A-F]{8} ?)+)$", p.strip())
        if mg:
            msk = int(mg.group(3), 16)
            for w in mg.group(4).split():
                v = int(w, 16)
                lanes = "".join(" c%d=%d" % (i, (v >> (8 * i)) & 0xFF) for i in range(4) if msk >> i & 1)
                cprog.append(("zero" if mg.group(1) == "Z" else "s%s" % mg.group(2)) + " t=0" + lanes)
        else:
            cprog.append(p)
    campaign = any(re.match(r"G\d+ m", p) for p in prog)
    if campaign:
        prog = cprog
    for p in prog:
        kind = "s" if re.match(r"s\d+ t=", p) else "zero" if p.startswith("zero") else "cal" if p.startswith("cal sample") else None
        if kind is None:
            continue
        got = {int(i): int(c) for i, c in LANE.findall(p)}
        if not got:
            continue
        hit = None
        for q in firsts:
            if q <= pi:
                continue
            r = convs[q]["res"]
            if all(((r >> (8 * i)) & 0xFF) == got[i] for i in got):
                hit = q
                break
        if hit is None:
            fails.append("printed \"%s\": no trigger's first conversion after the last one matched has these codes (a stale, repeated or invented sample)" % p)
            continue
        skipped = len([q for q in firsts if pi < q < hit])
        if skipped and kind == "s" and seq:
            notes.append("before \"%s\": %d triggers whose samples were not printed" % (p, skipped))
        pi = hit
        cv = convs[hit]
        if kind == "cal":
            continue
        for i, code in sorted(got.items()):
            if i not in cv["s"]:
                fails.append("\"%s\": converter %d has no sampling instant in that conversion" % (p, i))
                continue
            ts, d = cv["s"][i]
            nval += 1
            g = gconv.get(i, gain)
            ip = ideal(d["vp"], d["vn"], d["vrefc"], g)
            ep = code + 0.5 - ip
            npad += 1
            worst_pad = max(worst_pad, abs(ep))
            if kind == "zero" or int(d.get("zsw", 0)) == 1:
                isn = 128.0
                why = "the zero (the pair's switch closed): 127.5 expected"
            else:
                isn = ideal(d["ep"], d["en"], vnom, g)
                why = ""
            es = code + 0.5 - isn
            if campaign and p.split()[0] == "s3":
                es = 0.0            # a sine through the driver's RC: judged by the fit below, not a sample at a time
            nsen += 1
            worst_sen = max(worst_sen, abs(es))
            rows.append((p.split()[0], i, ts, code, ip, ep, isn, es, d))
            seq.setdefault(i, []).append(code)
            name = "%s converter %d (code %d, sampled at %.0f ns)" % (p.split()[0], i, code, ts)
            if abs(ep) > tol:
                fails.append("PAD %s: ideal %.2f from the pads (vp %.4f, vn %.4f, vref %.4f V), error %+.2f LSB%s"
                             % (name, ip, d["vp"], d["vn"], d["vrefc"], ep, explain(i, code, ts, d, cv, gain, tol, "pad")))
            if abs(es) > tol:
                fails.append("SENSOR %s: ideal %.2f from %s, error %+.2f LSB%s"
                             % (name, isn, why or "the sensors (ep %.4f, en %.4f V; VREF %.3f V)" % (d["ep"], d["en"], vnom), es,
                                explain(i, code, ts, d, cv, gain, tol, "sensor", vnom)))
    # the second sensing peripheral: "zl c4=.. c5=.." (its zero taken with the lifts in use: the offset a lifted lane
    # subtracts) and "q<k> t=.. c4=.. c5=.." (a sample), against its own stream of conversions
    if valids2:
        convs2, firsts2 = conversions([x for x in samp if x[1] >= 4], valids2, ens2)
        zl = {}
        pi2 = -1
        for p in prog:
            kind = "q" if re.match(r"q\d+ t=", p) else "zl" if p.startswith("zl") else None
            if kind is None:
                continue
            got = {int(i): int(c) for i, c in LANE.findall(p)}
            hit = None
            for q in firsts2:
                if q <= pi2:
                    continue
                r = convs2[q]["res"]
                if all(((r >> (8 * (i - 4))) & 0xFF) == got[i] for i in got):
                    hit = q
                    break
            if hit is None:
                fails.append("printed \"%s\": no conversion of the second peripheral after the last one matched has these codes" % p)
                continue
            pi2 = hit
            cv = convs2[hit]
            for i, code in sorted(got.items()):
                if i not in cv["s"]:
                    fails.append("\"%s\": converter %d has no sampling instant in that conversion" % (p, i))
                    continue
                ts, d = cv["s"][i]
                g = gconv.get(i, gain)
                if kind == "zl":
                    zl[i] = code
                    notes.append("converter %d's zero with its lift (%d): code %d, offset %+.1f codes, subtracted from its samples"
                                 % (i, int(d.get("lift", 0)), code, code - 127.5))
                    continue
                corr = code - (zl[i] - 127.5) if (int(d.get("lift", 0)) and i in zl) else code
                ip = ideal(d["vp"], d["vn"], d["vrefc"], g)
                isn = ideal(d["ep"], d["en"], vnom, g)
                ep, es = corr + 0.5 - ip, corr + 0.5 - isn
                nval += 1; npad += 1; nsen += 1
                worst_pad = max(worst_pad, abs(ep)); worst_sen = max(worst_sen, abs(es))
                rows.append((p.split()[0], i, ts, code, ip, ep, isn, es, d))
                name = "%s converter %d (code %d%s, sampled at %.0f ns)" % (p.split()[0], i, code,
                        ", %.1f after its lifted zero" % corr if corr != code else "", ts)
                if abs(ep) > tol:
                    fails.append("PAD %s: ideal %.2f from the pads (vp %.4f, vn %.4f, vref %.4f V), error %+.2f LSB"
                                 % (name, ip, d["vp"], d["vn"], d["vrefc"], ep))
                if abs(es) > tol:
                    fails.append("SENSOR %s: ideal %.2f from the sensors (ep %.4f, en %.4f V), error %+.2f LSB"
                                 % (name, isn, d["ep"], d["en"], es))
    print("    %-5s %-4s %-12s %-5s %-9s %-7s %-9s %-7s %-9s %-9s %-9s %-9s %-8s"
          % ("line", "conv", "t (ns)", "code", "ideal pad", "err", "ideal sen", "err", "vp-vn", "ep-en", "pinp", "ep", "vrefp"))
    for (ln, i, ts, code, ip, ep, isn, es, d) in rows:
        print("    %-5s %-4d %-12.0f %-5d %-9.2f %+-7.2f %-9.2f %+-7.2f %-+9.4f %-+9.4f %-9.4f %-9.4f %-8.4f"
              % (ln, i, ts, code, ip, ep, isn, es, d["vp"] - d["vn"], d["ep"] - d["en"], d["pinp"], d["ep"], d["vrefp"]))
    ns = len([p for p in prog if re.match(r"s\d+ t=", p)])
    if campaign:
        campaign_report(rows, prog, misc, gain, tol, fails, notes)
    if expect_n is not None and ns != int(expect_n):
        fails.append("%d sample lines printed, %s expected" % (ns, expect_n))
    if mono:
        direc, cs = mono.split(":")
        for c in cs.split(","):
            v = seq.get(int(c), [])[1:] if any(r[0] == "zero" and r[1] == int(c) for r in rows) else seq.get(int(c), [])
            bad = [(x, y) for x, y in zip(v, v[1:]) if (y < x if direc == "up" else y > x)]
            if bad:
                fails.append("MONOTONIC converter %s: the codes %s go %s at %s" % (c, v, "down" if direc == "up" else "up", bad[:3]))
            else:
                notes.append("converter %s's codes %s never go %s" % (c, v, "down" if direc == "up" else "up"))
    for n in notes:
        print("    note: " + n)
    for f in fails[:40]:
        print("    FAIL: " + f)
    if len(fails) > 40:
        print("    ... %d more" % (len(fails) - 40))
    verdict = "PASS" if not fails else "FAIL"
    print("AMS_CHIP: %s: %d printed codes checked, at the pads worst %.2f LSB, against the sensors worst %.2f LSB (tolerance %.2f, gain %.4f); %d sample lines; %d failures"
          % (verdict, nval, worst_pad, worst_sen, tol, gain, ns, len(fails)))
    if expect_fail:
        if fails:
            print("AMS_CHIP: the control FAILED, as it must")
            return 0
        print("AMS_CHIP: the control PASSED: it must fail")
        return 1
    return 0 if not fails else 1


def fitline(xs, ys):
    n = len(xs)
    mx, my = sum(xs) / n, sum(ys) / n
    sxx = sum((x - mx) ** 2 for x in xs)
    g = sum((x - mx) * (y - my) for x, y in zip(xs, ys)) / sxx if sxx else 0.0
    return g, my - g * mx


def sinefit(ts, ys, f):
    """least squares y = c + a sin(wt) + b cos(wt) (w known): amplitude, offset, residual rms"""
    import math
    w = 2 * math.pi * f
    rows = [(1.0, math.sin(w * t), math.cos(w * t)) for t in ts]
    m = [[sum(r[i] * r[j] for r in rows) for j in range(3)] for i in range(3)]
    v = [sum(r[i] * y for r, y in zip(rows, ys)) for i in range(3)]
    for i in range(3):                                   # Gauss-Jordan, 3 x 3
        piv = m[i][i]
        m[i] = [x / piv for x in m[i]]; v[i] /= piv
        for k in range(3):
            if k != i:
                fk = m[k][i]
                m[k] = [a - fk * b for a, b in zip(m[k], m[i])]; v[k] -= fk * v[i]
    c, a, b = v
    res = [y - (c + a * r[1] + b * r[2]) for y, r in zip(ys, rows)]
    return math.hypot(a, b), c, (sum(e * e for e in res) / len(res)) ** 0.5


def campaign_report(rows, prog, misc, gain, tol, fails, notes):
    """part G's analyses: the transfer curve (phase 1), random points (2), the sine fit (3), the dither (6), the FIFO's
    overflow flag (7), the boots"""
    print("    CAMPAIGN:")
    f0 = f1 = None
    for m in misc:
        g = re.search(r"sine ([0-9.]+) Hz / ([0-9.]+) Hz", m)
        if g:
            f0, f1 = float(g.group(1)), float(g.group(2))
    by = {}
    for (ln, i, ts, code, ip, ep, isn, es, d) in rows:
        by.setdefault((ln, i), []).append((ts, code, ip, ep, isn, es, d))
    for i in range(4):
        r = by.get(("s1", i), [])
        if r:
            g, o = fitline([x[2] for x in r], [x[1] + 0.5 for x in r])
            codes = [x[1] for x in r]
            rep = sum(1 for a, b in zip(codes, codes[1:]) if a == b)
            mono = all(b >= a for a, b in zip(codes, codes[1:])) or all(b <= a for a, b in zip(codes, codes[1:]))
            steps = [b - a for a, b in zip(codes, codes[1:])]
            isteps = [b[2] - a[2] for a, b in zip(r, r[1:])]
            dev = max(abs(s - t) for s, t in zip(steps, isteps)) if steps else 0.0
            print("      transfer curve, converter %d: %d points, codes %d..%d, worst error %+.2f LSB at the pads, fitted gain %.4f "
                  "offset at mid-scale %+.2f LSB, %s, %d repeated codes, each step within %.2f code of its ideal size"
                  % (i, len(r), min(codes), max(codes), max((x[3] for x in r), key=abs), g, o - 128.0 * (1.0 - g),
                     "monotonic" if mono else "NOT MONOTONIC", rep, dev))
            if not mono:
                fails.append("TRANSFER converter %d: the staircase's codes are not monotonic" % i)
    for i in range(4):
        r = by.get(("s2", i), [])
        if r:
            print("      random points, converter %d: %d points, worst %+.2f LSB at the pads, %+.2f against the sensors"
                  % (i, len(r), max((x[3] for x in r), key=abs), max((x[5] for x in r), key=abs)))
    for i in range(4):
        r = by.get(("s3", i), [])
        if r and f0:
            f = f0 if i < 2 else f1
            ts = [x[0] * 1e-9 for x in r]
            ac, cc, rc = sinefit(ts, [x[1] + 0.5 for x in r], f)
            ai, ci, ri = sinefit(ts, [x[2] for x in r], f)
            ae, ce, re_ = sinefit(ts, [x[4] for x in r], f)
            print("      sine, converter %d: %d samples at %.1f Hz: codes' amplitude %.2f, offset %.2f, residual rms %.2f LSB; "
                  "the pads' ideal: %.2f, %.2f, %.2f; the sensor's (before its RC): %.2f, %.2f"
                  % (i, len(r), f, ac, cc, rc, ai, ci, ri, ae, ce))
            if abs(ac - ai) > tol or abs(cc - ci) > tol or rc > 0.75:
                fails.append("SINE converter %d: amplitude %.2f against %.2f, offset %.2f against %.2f, residual %.2f LSB rms"
                             % (i, ac, ai, cc, ci, rc))
    st = [p for p in prog if p.startswith("F status ")]
    for p in st:
        v = int(p.split()[2], 16)
        print("      the FIFO read late: status %08X: overflow flag (bit 4) %d, FIFO state [1:0] %d" % (v, v >> 4 & 1, v & 3))
        if not v >> 4 & 1:
            fails.append("FIFO: read late and the overflow flag (status bit 4) is not set")
    dl = [p for p in prog if p.startswith("D ")]
    if dl:
        r1 = by.get(("s6", 1), []); r3 = by.get(("s6", 3), [])
        for p in dl:
            f = p.split()
            for lane, hexv, rr in ((1, f[2], r1), (3, f[4], r3)):
                mean = int(hexv, 16) / 256.0
                if rr:
                    ideal_m = rr[0][2] - 0.5
                    print("      dither, converter %d: mean %.3f code, the input's ideal %.3f (code + 0.5 = %.3f): %+.3f code"
                          % (lane, mean, ideal_m, rr[0][2], mean - ideal_m))
                else:
                    print("      dither, converter %d: mean %.3f code" % (lane, mean))
    boots = [p for p in prog if re.match(r"B\d", p)]
    print("      boots: %s; the ROM's banner %d times on UART2 after the first"
          % (" ".join(boots), sum(1 for p in prog if p.startswith("nanosoc OpenFrame boot"))))
    nb = len(rows)
    bad = [r for r in rows if abs(r[5]) > tol or abs(r[7]) > tol]
    print("SAMPLES: %d conversions checked end to end, %d beyond the tolerance%s"
          % (nb, len(bad), "" if not bad else " (" + "; ".join("%s converter %d code %d pad %+.2f sensor %+.2f" % (r[0], r[1], r[3], r[5], r[7]) for r in bad[:8]) + ")"))


def explain(i, code, ts, d, cv, gain, tol, which, vnom=1.8):
    """what fits instead"""
    out = []
    # the other pair: its sampling instant's voltages in the same conversion
    j = i ^ 2
    if j in cv["s"]:
        _, e = cv["s"][j]
        if which == "pad":
            alt = ideal(e["vp"], e["vn"], e["vrefc"], gain)
        else:
            alt = ideal(e["ep"], e["en"], vnom, gain)
        if abs(code + 0.5 - alt) <= tol:
            out.append("; the OTHER pair's %s give %.2f, which fits: the pairs are exchanged between the board and the converters" % (
                "pads" if which == "pad" else "sensors", alt))
    if abs(d["vrefp"] - vnom) > 0.01 * vnom:
        out.append("; the reference at pad 15's pin is %.4f V, %+.1f %% off %.2f V" % (d["vrefp"], 100.0 * (d["vrefp"] / vnom - 1), vnom))
    if which == "sensor":
        if abs(d["pinp"] - d["ep"]) > LSB_NOM / 4 or abs(d["pinn"] - d["en"]) > LSB_NOM / 4:
            out.append("; the pins are not at their sensors' voltages (VINP pin %.4f against %.4f, VINN pin %.4f against %.4f): "
                       "the network has not settled, or a line is open" % (d["pinp"], d["ep"], d["pinn"], d["en"]))
    if int(d.get("zsw", 0)) == 1:
        out.append("; the pair's zero switch was closed")
    if which == "sensor":
        q = 2 * (i // 2)
        for k in (q, q + 1):
            ev = [e for e in DIST if e[0] <= ts and k in e[1]]
            if ev and k in TAU:
                t0, _, what = ev[-1]
                n = (ts - t0) * 1e-9 / TAU[k]
                if n < 6.2:
                    out.append("; BY RULE A2 (spacing): input %d sampled %.2f time constants (%.2f ms each: its R x 100 nF) after '%s'; "
                               "half an LSB needs 6.2" % (k, n, TAU[k] * 1e3, what))
    return "".join(out)


if __name__ == "__main__":
    sys.exit(main())
