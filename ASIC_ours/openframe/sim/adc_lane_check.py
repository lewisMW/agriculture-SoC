#!/usr/bin/env python3
"""adc_lane_check.py <run log>: every ADC sample word the firmware prints must be a
capture of the converters as they converted: lane i holds the code converter i
converted at that capture.

The macros' behavioural model prints each conversion's code with +sar_macro_report
("sar_macro_model: <time> <instance> conversion <n> code 0x<cc>"; the instance is
...u_adc/u_afe for converter 0 and ...g_adc[<i>]... for the others). The active
converters convert in lock step, so the conversions of one peripheral printed
within WINDOW_NS of the first of them form one capture candidate (at RTL they
carry one time stamp; in a netlist with delays each converter's last clock edge
arrives a little apart, a nanosecond or so, and an exact match of the stamps
then split one capture into candidates none of which had every lane; conversions
of one converter are microseconds apart, and a converter's second conversion
always starts a new candidate). The firmware prints sample words as "sample 0x<8 hex>",
"calibration sample 0x<8 hex>" or a "before:"/"after:" list (it may print them
long after the capture, from a buffer). A word passes when some earlier capture
candidate gives, for every converter that has converted at all in the run, its
lane: the converter's code, or 0 if that converter did not convert then
(disabled). In a calibration word any lane may read 0: a converter that
calibrated has no conversion in that capture.

Two sensing peripherals. A chip may have a second instance of the peripheral with
converters of its own. The converters are grouped by the peripheral they are in
(the instance path up to its u_adc): the first peripheral is the one whose
instance is named sensor_wrapper, any other instance is the second. The second
peripheral's words are printed with a 2 after the keyword: "sample2 0x...",
"calibration sample2 0x...", "before2:", "after2:"; they are checked against the
second peripheral's converters only, and the plain keywords against the first's.
A word of one peripheral that holds the other's codes therefore fails.

A converter whose comparator does not reach its logic, or two converters swapped,
make the logic store codes no capture candidate has: that fails. It needs
converters with different inputs (the frame model gives each its own frequency)
and a test that prints its words.

Exit 0: words checked and all match, or nothing to check (no word printed, or no
conversion reported); exit 1: a word matches no capture, or a peripheral's words
were printed and none of its converters reported a conversion while the other
peripheral's did.
"""
import re
import sys

REP = re.compile(r'sar_macro_model: (\d+)(?: ns)? (.*?) +conversion \d+ code 0x([0-9a-fA-F]{2})')
WORDLINE = re.compile(r'^\s*(?:.*calibration sample(2?) 0x[0-9A-Fa-f]{8}|sample(2?) 0x[0-9A-Fa-f]{8}|(?:before|after)(2?): (?:0x[0-9A-Fa-f]{8}\s*)+)')
WORD = re.compile(r'0x([0-9A-Fa-f]{8})\b')
# the first peripheral's instance at the end of the key (RTL: "...sensor_wrapper."; a netlist's
# flattened name: "..._sensor_wrapper_" or ".../sensor_wrapper/")
FIRST = re.compile(r'sensor_wrapper[._/\\ ]*$')
# conversions of one peripheral this close to a candidate's first one belong to it (well under the
# converters' clock period, the shortest time between two conversions of one converter is many of them)
WINDOW_NS = 50


def conv_of(path):
    """(peripheral key, lane) of a model instance path, or None."""
    k = path.rfind('u_adc')
    if k < 0 or 'u_afe' not in path[k:]:
        return None
    g = re.search(r'g_adc\[(\d)\]', path[k:])
    return path[:k], (int(g.group(1)) if g else 0)


def main(path):
    caps = {}           # peripheral key -> capture candidates: {lane: code}, one per group of time stamps
    cur = {}            # peripheral key -> (time of its first conversion, candidate)
    lanes = {}          # peripheral key -> lanes that have converted so far
    words = []          # (peripheral 1|2, calibration?, word, candidates so far per key, lanes so far per key)
    for line in open(path, errors='replace'):
        m = REP.search(line)
        if m:
            c = conv_of(m.group(2))
            if c is None:
                continue
            key, i = c
            t = int(m.group(1))
            if key not in cur or not 0 <= t - cur[key][0] <= WINDOW_NS or i in cur[key][1]:
                cur[key] = (t, {})
                caps.setdefault(key, []).append(cur[key][1])
            cur[key][1][i] = int(m.group(3), 16)
            lanes.setdefault(key, set()).add(i)
            continue
        if 'sar_macro_model' in line:
            continue
        m = WORDLINE.match(line)
        if not m:
            continue
        p = 2 if any(g == '2' for g in m.groups()) else 1
        cal = 'calibration' in line
        for w in (int(x, 16) for x in WORD.findall(line)):
            words.append((p, cal, w, {k: len(v) for k, v in caps.items()}, {k: set(v) for k, v in lanes.items()}))
    keys = sorted(caps)
    first = [k for k in keys if FIRST.search(k)]
    other = [k for k in keys if not FIRST.search(k)]
    if len(first) > 1 or len(other) > 1:
        print("    ERROR: ADC lane check: converters in more than two peripherals, or two named sensor_wrapper (%s)" % ', '.join(keys))
        return 1
    if not first and other and not any(x[0] == 2 for x in words):
        first, other = other, []        # a single peripheral under another name: it is the one
    pk = {1: first[0] if first else None, 2: other[0] if other else None}
    rc = 0
    for p in (1, 2):
        ws = [x for x in words if x[0] == p]
        key = pk[p]
        name = '' if p == 1 else ', second peripheral'
        if not ws:
            if p == 1:
                print("    ADC lane check: no sample word printed%s" % ('' if caps else ', no conversion reported'))
            continue
        ws = [x for x in ws if key is None or x[4].get(key)]    # (words before any conversion: nothing to check, as before)
        if key is None:
            if caps:
                print("    ERROR: ADC lane check%s: %d words printed, but none of its converters reported a conversion (the other peripheral's did): the words match no capture" % (name, len(ws)))
                rc = 1
            else:
                print("    ADC lane check%s: no sample word printed, no conversion reported" % name)
            continue
        if not ws:
            print("    ADC lane check%s: no sample word printed" % name)
            continue
        n_bad = 0
        for _, cal, w, seen, lset in ws:
            cs = caps[key][:seen.get(key, 0)]
            ln = lset[key]
            got = {i: (w >> (8 * i)) & 0xFF for i in ln}
            # in a calibration word the converters that calibrated read 0
            if any(all(got[i] == c.get(i, 0) or (cal and got[i] == 0) for i in ln) for c in cs + [{}]):
                continue
            n_bad += 1
            # the nearest candidate, to say which lane is wrong
            best = min(cs, key=lambda c: sum(got[i] != c.get(i, 0) for i in ln)) if cs else {}
            wrong = ', '.join('lane %d = 0x%02X, converter %d 0x%02X' % (i, got[i], i, best.get(i, 0))
                              for i in sorted(ln) if got[i] != best.get(i, 0))
            print("    ERROR: ADC word%s 0x%08X matches no capture of the converters (nearest: %s)" % (name, w, wrong))
        print("    ADC lane check%s: %d words, %d converters, %d words match no capture" % (name, len(ws), len(lanes[key]), n_bad))
        if n_bad:
            rc = 1
    return rc


if __name__ == '__main__':
    sys.exit(main(sys.argv[1]))
