#!/usr/bin/env python3
"""chip_cov_union.py: judge the run logs of the benches built with chip_fix_assertions.sv.

usage: chip_cov_union.py <run log>...           the verdict over several benches
       chip_cov_union.py --lines <run log>      print one log's summary and assertion lines only

A log passes when it has a bench summary line "=== NAME: N PASSED, 0 FAILED ===" and no
"CHIP-SVA" line (an assertion of chip_fix_assertions.sv that failed). The cover points are the
"CHIPCOV <point> <hits>" lines every bench prints at its end: a point is hit when at least one
bench hit it. Exit 0 only if every log passes and every cover point is hit.
"""
import re
import sys


def read(path):
    try:
        with open(path, errors="replace") as f:
            return f.read().split("\n")
    except OSError:
        return []


def main():
    a = sys.argv[1:]
    if not a or a[0] in ("-h", "--help"):
        sys.exit(__doc__)
    if a[0] == "--lines":
        for l in read(a[1]):
            if l.startswith("=== ") or "CHIP-SVA" in l:
                print(l[:240])
        return 0
    points = {}
    bad = 0
    for path in a:
        lines = read(path)
        ok = any(re.match(r"=== .*: \d+ PASSED, 0 FAILED", l) for l in lines)
        sva = [l for l in lines if "CHIP-SVA" in l]
        if not ok or sva:
            bad += 1
            print("FAIL   %s: %s" % (path, (sva[0][:200] if sva else "no '0 FAILED' summary line")))
        for l in lines:
            m = re.match(r"CHIPCOV (\S+) (\d+)", l)
            if m:
                points[m.group(1)] = points.get(m.group(1), 0) + int(m.group(2))
    holes = sorted(k for k, v in points.items() if v == 0)
    for k in holes:
        print("HOLE   %s" % k)
    print("=== CHIP-FIX-SVA: %d benches, %d with an assertion failure or a failed check ===" % (len(a), bad))
    print("=== CHIP-FIX-COV: %d of %d cover points hit ===" % (len(points) - len(holes), len(points)))
    return 0 if (bad == 0 and points and not holes) else 1


if __name__ == "__main__":
    sys.exit(main())
