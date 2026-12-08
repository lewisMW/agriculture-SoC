#!/usr/bin/env python3
"""board_value_check.py <run log> [--tol <codes>] [--period]: the VALUES a board program printed on UART2.

run_board_sim.sh's own verdict counts the program's lines; this checks what they say. Every line of
the logger's form ("t=<n> adc 1h=<code> 3h=<code>", any converters, 'h' or not) is checked against
the converters themselves, in order:
  - with of_adc_value_mon.sv in the run (BOARD_ADCV=1: a known, different, stepped voltage on each
    converter), against the IDEAL code of each converter's input at one of its samples: every code
    printed in a line must lie within --tol (default 1.5) of ideal - 0.5, all from ONE sample time;
  - without it, against the codes the macros' model reports (+sar_macro_report): every code printed in
    a line must be the code that converter converted at one capture (the sample times are the frame
    model's sines, 5 kHz + 700 Hz a converter, so the converters differ).
Successive lines must come from successive captures (a capture strictly later than the one of the line
before): a sample printed twice, or a stale one, fails. With --period, the RTC's seconds the lines print
("t=<n>", read when the line is printed) must step by the program's own period ("a sample every <p> s" in
its first line) to within one second: a sample taken by anything but the RTC's alarm at that period (the
missed-alarm watchdog standing in for an alarm that is never re-armed, a wrong prescale) fails. (Not for a
program too slow to print a line within one period, as one run from the flash may be.) A converter is taken from the model's instance
path: u_adc/u_afe is converter 0, g_adc[<i>] converter i (the first sensing peripheral only).
Exit 0: every line matched, or the program printed no such line (nothing to check: said so); 1: a line
matches no capture, or lines were printed and the run has no capture to check them against.
"""
import re
import sys

ADCV = re.compile(r'^\[ADCV\] (\d+)(?: ns)? adc(\d) vd (-?[0-9.]+) ideal (-?[0-9.]+)')
REP = re.compile(r'sar_macro_model: (\d+)(?: ns)? (.*?) +conversion \d+ code 0x([0-9a-fA-F]{2})')
PERIOD = re.compile(r'^\[BOARD\] UART2 prog: .*a sample every (\d+) s')
PROG = re.compile(r'^\[BOARD\] UART2 prog: t=(\d+) adc((?: \d+h?=\d+)+)\s*$')
VAL = re.compile(r' (\d+)(h?)=(\d+)')


def lane_of(path):
    if 'sensor2' in path:
        return None                     # a second peripheral's converter: not in these lines
    g = re.search(r'g_adc\[(\d)\]', path)
    if g:
        return int(g.group(1))
    return 0 if 'u_afe' in path else None


def captures(lines, mode):
    caps, times = [], []
    for line in lines:
        if mode == 'adcv':
            m = ADCV.match(line)
            if not m:
                continue
            t, i, ideal = int(m.group(1)), int(m.group(2)), float(m.group(4))
            val = ideal
        else:
            m = REP.search(line)
            if not m:
                continue
            i = lane_of(m.group(2))
            if i is None:
                continue
            t, val = int(m.group(1)), int(m.group(3), 16)
        if not times or times[-1] != t:
            times.append(t)
            caps.append({})
        caps[-1][i] = val
    return caps, times


def main():
    a = sys.argv[1:]
    if not a:
        sys.exit(__doc__)
    tol = 1.5
    if '--tol' in a:
        tol = float(a[a.index('--tol') + 1])
    lines = open(a[0], errors='replace').read().splitlines()
    mode = 'adcv' if any(ADCV.match(x) for x in lines) else 'report'
    caps, times = captures(lines, mode)
    prog = [(n, PROG.match(x)) for n, x in enumerate(lines) if PROG.match(x)]
    if not prog:
        print("    BOARD VALUES: no logger line printed: nothing to check")
        return 0
    if not caps:
        print("    BOARD VALUES: ERROR: %d logger lines printed and no converter %s in the run to check them against"
              % (len(prog), "input ([ADCV])" if mode == 'adcv' else "report (sar_macro_model ... code)"))
        return 1
    last, bad, nval, worst = -1, 0, 0, 0.0
    for n, m in prog:
        got = {int(i): int(c) for i, _, c in VAL.findall(m.group(2))}
        nval += len(got)
        hit = None
        for k in range(last + 1, len(caps)):
            c = caps[k]
            if not all(i in c for i in got):
                continue
            if mode == 'adcv':
                if all(abs(got[i] + 0.5 - c[i]) <= tol for i in got):
                    hit = k
                    break
            elif all(got[i] == c[i] for i in got):
                hit = k
                break
        if hit is None:
            bad += 1
            # the nearest capture after the last one matched, to say what is wrong
            cand = [k for k in range(last + 1, len(caps)) if all(i in caps[k] for i in got)]
            if cand:
                k = cand[0]
                what = ', '.join('converter %d printed %d, %s %s' % (i, got[i], 'ideal' if mode == 'adcv' else 'converted',
                                 ('%.2f' % caps[k][i]) if mode == 'adcv' else caps[k][i]) for i in sorted(got))
                print("    BOARD VALUES: ERROR: line \"t=%s adc%s\" matches no fresh capture (the next one, at %d ns: %s)"
                      % (m.group(1), m.group(2), times[k], what))
            else:
                print("    BOARD VALUES: ERROR: line \"t=%s adc%s\": no capture of these converters is left (a stale or repeated sample, or a converter that never converted)"
                      % (m.group(1), m.group(2)))
            continue
        if mode == 'adcv':
            worst = max([worst] + [abs(got[i] + 0.5 - caps[hit][i]) for i in got])
        last = hit
    kind = ("against the IDEAL code of each converter's own input (worst %.2f codes, tolerance %.2f)" % (worst, tol)
            if mode == 'adcv' else "against the codes the converters converted")
    print("    BOARD VALUES: %d lines, %d values checked %s, %d captures; %d lines match none"
          % (len(prog), nval, kind, len(caps), bad))
    # the RTC's seconds: the program's period between two lines
    per = [int(m.group(1)) for m in (PERIOD.match(x) for x in lines) if m]
    if '--period' in a and per and len(prog) > 1:
        ts = [int(m.group(1)) for _, m in prog]
        off = [(a, b) for a, b in zip(ts, ts[1:]) if abs(b - a - per[0]) > 1]
        if off:
            bad += 1
            print("    BOARD VALUES: ERROR: the lines' RTC seconds %s do not step by the program's period, %d s (%s)"
                  % (' '.join(map(str, ts)), per[0], ', '.join('%d -> %d' % ab for ab in off[:3])))
        else:
            print("    BOARD VALUES: the lines' RTC seconds step by the program's period, %d s (%s)" % (per[0], ' '.join(map(str, ts))))
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())
