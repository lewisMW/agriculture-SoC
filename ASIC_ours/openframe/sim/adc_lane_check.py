#!/usr/bin/env python3
"""adc_lane_check.py <run log>: every ADC sample word the firmware prints must be a
capture of the converters as they converted: lane i holds the code converter i
converted at that capture.

The macros' behavioural model prints each conversion's code with +sar_macro_report
("sar_macro_model: <time> <instance> conversion <n> code 0x<cc>"; the instance is
...u_adc/u_afe for converter 0 and ...g_adc[<i>]... for the others). The active
converters convert in lock step, so the conversions printed with one time stamp
form one capture candidate. The firmware prints sample words as "sample 0x<8 hex>",
"calibration sample 0x<8 hex>" or a "before:"/"after:" list (it may print them
long after the capture, from a buffer). A word passes when some earlier capture
candidate gives, for every converter that has converted at all in the run, its
lane: the converter's code, or 0 if that converter did not convert then
(disabled). In a calibration word any lane may read 0: a converter that
calibrated has no conversion in that capture.

A converter whose comparator does not reach its logic, or two converters swapped,
make the logic store codes no capture candidate has: that fails. It needs
converters with different inputs (the frame model gives each its own frequency)
and a test that prints its words.

Exit 0: words checked and all match, or nothing to check (no word printed, or no
conversion reported); exit 1: a word matches no capture.
"""
import re
import sys

REP = re.compile(r'sar_macro_model: (\d+)(?: ns)? (.*?) +conversion \d+ code 0x([0-9a-fA-F]{2})')
WORDLINE = re.compile(r'^\s*(?:.*calibration sample 0x[0-9A-Fa-f]{8}|sample 0x[0-9A-Fa-f]{8}|(?:before|after): (?:0x[0-9A-Fa-f]{8}\s*)+)')
WORD = re.compile(r'0x([0-9A-Fa-f]{8})\b')


def lane_of(path):
    g = re.search(r'g_adc\[(\d)\]', path)
    if g:
        return int(g.group(1))
    return 0 if 'u_afe' in path else None


def main(path):
    caps = []           # capture candidates: {lane: code}, one per time stamp
    cur_t, cur = None, None
    lanes = set()
    n_words = n_bad = 0
    for line in open(path, errors='replace'):
        m = REP.search(line)
        if m:
            i = lane_of(m.group(2))
            if i is None:
                continue
            t = int(m.group(1))
            if t != cur_t:
                cur_t, cur = t, {}
                caps.append(cur)
            cur[i] = int(m.group(3), 16)
            lanes.add(i)
            continue
        if 'sar_macro_model' in line or not WORDLINE.match(line):
            continue
        cal = 'calibration' in line
        for w in (int(x, 16) for x in WORD.findall(line)):
            if not lanes:
                break
            n_words += 1
            got = {i: (w >> (8 * i)) & 0xFF for i in lanes}
            # in a calibration word the converters that calibrated read 0
            if any(all(got[i] == c.get(i, 0) or (cal and got[i] == 0) for i in lanes) for c in caps + [{}]):
                continue
            n_bad += 1
            # the nearest candidate, to say which lane is wrong
            best = min(caps, key=lambda c: sum(got[i] != c.get(i, 0) for i in lanes)) if caps else {}
            wrong = ', '.join('lane %d = 0x%02X, converter %d 0x%02X' % (i, got[i], i, best.get(i, 0))
                              for i in sorted(lanes) if got[i] != best.get(i, 0))
            print("    ERROR: ADC word 0x%08X matches no capture of the converters (nearest: %s)" % (w, wrong))
    if n_words == 0:
        print("    ADC lane check: no sample word printed%s" % ('' if lanes else ', no conversion reported'))
        return 0
    print("    ADC lane check: %d words, %d converters, %d words match no capture" % (n_words, len(lanes), n_bad))
    return 1 if n_bad else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1]))
