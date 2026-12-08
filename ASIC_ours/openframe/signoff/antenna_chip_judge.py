#!/usr/bin/env python3
# antenna_chip_judge.py -- judge the reports of antenna_chip.drc (the whole-chip antenna check).
#
#   antenna_chip_judge.py [--cells <file>] <report.lyrdb> [<report.lyrdb> ...] [--log <log> ...]
#                         [--dffram512 repository|release] [--memory-limit-factor <f>]
#
# Every report item is one error shape of a net over its limit, in the cell that holds the net.
#   - In our own routing (the top cell) and in any cell not listed below: every item FAILS.
#   - In the hard blocks we take as they are (the pre-built DFFRAM memories, the ADC macros):
#     the items found on the candidate of 8 Dec (bbf4ba1, build 6) are KNOWN, per check and
#     cell: their count, their ratio range, and their exact sorted list of ratios
#     (antenna_chip_known.json, ratios rounded to 0.01). A block must show exactly that list,
#     each ratio within 0.01 of its recorded value (the deck's arithmetic on the same block
#     geometry gives the same numbers; 0.01 covers the rounding of the record), so that an
#     item replaced by another of the same count and range fails too. The GDS of a block does
#     not change, so neither do its items: anything else means a different block or a different
#     check, and FAILS until the record is brought up to date.
#     A known cell that is not in the layout (--cells, one cell name a line) is skipped.
#     DFFRAM512x32 is one of two hardenings under one name (../Cadence/scripts/config.tcl's
#     of_dffram512: the repository's main-branch block or the released one), each with its
#     own items: the record of the one config.tcl names is used (--dffram512 overrides, to
#     judge a layout of another build). The released block's were counted on the block
#     alone, with this deck (8 Dec); for the repository's block that count is the chip's.
#   - The memory blocks' worst ratio over its limit (the limit of each item as the deck
#     reports it) is printed per block; --memory-limit-factor <f> makes an item of a DFFRAM
#     block over f times its limit a failure (the hardened chip: 2).
#   - Every check of the deck must have run (its category in a report) and every log given must
#     end with the deck's ANTENNA_CHIP line, so that a stage that died cannot pass.
# Exit 0 only on PASS.
import json
import os
import re
import sys
from collections import defaultdict

RATIO_TOL = 0.01
KNOWN_LISTS = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "antenna_chip_known.json")))

CHECKS = ["li1 75+450A", "mcon 3+18A",
          "met1 400 no diffusion", "met1 2200+400A", "via1 3+18A",
          "met2 400 no diffusion", "met2 2200+400A", "via2 6+36A",
          "met3 400 no diffusion", "met3 2200+400A", "via3 6+36A",
          "met4 400 no diffusion", "met4 2200+400A", "via4 6+36A",
          "met5 400 no diffusion", "met5 2200+400A"]

# (check, cell): (items, lowest ratio allowed, highest ratio allowed, what)
DFF = ("the pre-built memory block's own wiring (antenna-1 of review round 4: violations inside "
       "the block, not repairable by us; a known risk of these blocks)")
XI9 = ("the termination-capacitor driver XI9 of each cdac_8b array (the known item of "
       "antenna_adc.py; judged acceptable by us, TODO.md)")
KNOWN = {
    ("met1 400 no diffusion", "DFFRAM128x32"): (16, 400.0, 598.9, DFF),
    ("met1 400 no diffusion", "DFFRAM256x32"): (25, 400.0, 649.9, DFF),
    ("met2 400 no diffusion", "DFFRAM128x32"): (1, 400.0, 427.6, DFF),
    ("met3 400 no diffusion", "DFFRAM256x32"): (2, 400.0, 1801.9, DFF),
    ("met2 2200+400A", "sar_macro"): (2, 35900.0, 35973.4, XI9),
    ("met2 2200+400A", "sar_macro_hv"): (4, 35900.0, 35973.4, XI9),
    ("met3 2200+400A", "sar_macro"): (20, 34300.0, 34368.9, XI9),
    ("met3 2200+400A", "sar_macro_hv"): (20, 34300.0, 34368.9, XI9),
}
# DFFRAM512x32, by hardening (config.tcl's of_dffram512). The record's key of the released
# block's lists ends in "@release".
KNOWN_512 = {
    "repository": {
        ("met1 400 no diffusion", "DFFRAM512x32"): (43, 400.0, 819.5, DFF),
        ("met2 400 no diffusion", "DFFRAM512x32"): (8, 400.0, 532.5, DFF),
        ("met3 2200+400A", "DFFRAM512x32"): (33, 2200.0, 4215.5, DFF),
        ("met4 2200+400A", "DFFRAM512x32"): (5, 2200.0, 3120.4, DFF),
    },
    "release": {
        ("met1 400 no diffusion", "DFFRAM512x32"): (26, 400.0, 717.9, DFF),
        ("met3 2200+400A", "DFFRAM512x32"): (1, 2200.0, 2972.4, DFF),
    },
}


def config_dffram512():
    """config.tcl's "set of_dffram512 <which>" (the line signoff/dffram512.sh reads)"""
    cfg = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Cadence", "scripts", "config.tcl")
    m = re.search(r"^set of_dffram512\s+(\w+)", open(cfg).read(), re.M)
    if not m:
        sys.exit("antenna_chip_judge.py: no 'set of_dffram512' line in %s (give --dffram512)" % cfg)
    return m.group(1)


def main(argv):
    reports, logs, cells_file, which512, mem_factor = [], [], None, None, None
    it = iter(argv)
    for a in it:
        if a == "--log":
            logs.append(next(it))
        elif a == "--cells":
            cells_file = next(it)
        elif a == "--dffram512":
            which512 = next(it)
        elif a == "--memory-limit-factor":
            mem_factor = float(next(it))
        else:
            reports.append(a)
    if which512 is None:
        which512 = config_dffram512()
    if which512 not in KNOWN_512:
        sys.exit("antenna_chip_judge.py: DFFRAM512x32 is '%s'; repository or release" % which512)
    KNOWN.update(KNOWN_512[which512])
    if not reports:
        sys.exit(__doc__ if __doc__ else "usage: antenna_chip_judge.py <lyrdb> ... [--log <log>] [--cells <file>]")
    cells = set(l.strip() for l in open(cells_file)) if cells_file else None
    items = defaultdict(list)
    factors = defaultdict(list)      # ratio over the item's own limit, as the deck reports it
    ran = set()
    fails = []
    for f in reports:
        try:
            t = open(f, errors="replace").read()
        except OSError:
            fails.append("%s: no report (the run did not write one)" % f)
            continue
        for c in re.findall(r"<category>\s*<name>(.*?)</name>", t, re.S):
            ran.add(c.strip().strip("'"))
        for body in re.findall(r"<item>(.*?)</item>", t, re.S):
            cat = re.search(r"<category>(.*?)</category>", body).group(1).strip().strip("'")
            cell = re.search(r"<cell>(.*?)</cell>", body).group(1).strip()
            m = re.search(r"\[#ratio\] \w+: ([0-9.eE+-]+)", body)
            items[(cat, cell)].append(float(m.group(1)) if m else float("nan"))
            lim = (re.search(r"\[#max_ratio_eff\] \w+: ([0-9.eE+-]+)", body)
                   or re.search(r"\[#max_ratio\] \w+: ([0-9.eE+-]+)", body))
            factors[(cat, cell)].append(float(m.group(1)) / float(lim.group(1)) if m and lim else float("nan"))
    print("antenna_chip_judge: %d report(s), %d item(s)" % (len(reports), sum(len(v) for v in items.values())))
    missing = [c for c in CHECKS if c not in ran]
    if missing:
        fails.append("checks that did not run: %s" % ", ".join(missing))
    for lg in logs:
        try:
            lt = open(lg, errors="replace").read()
        except OSError:
            lt = ""
        if not re.search(r"^ANTENNA_CHIP: ", lt, re.M):
            fails.append("%s: no ANTENNA_CHIP line (the run did not finish)" % lg)
    print("%-22s %-28s %5s %5s  %-19s %s" % ("check", "cell", "found", "known", "ratio range", "verdict"))
    for key in sorted(set(items) | set(KNOWN)):
        chk, cell = key
        rs = items.get(key, [])
        rng = "%.1f-%.1f" % (min(rs), max(rs)) if rs else "-"
        if key in KNOWN:
            n, lo, hi, _ = KNOWN[key]
            if cells is not None and cell not in cells:
                print("%-22s %-28s %5d %5d  %-19s %s" % (chk, cell, len(rs), n, rng, "not in this layout"))
                if rs:
                    fails.append("%s in %s: items in a cell the layout does not have" % (chk, cell))
                continue
            bad = [r for r in rs if not (lo <= r <= hi)]
            rec = KNOWN_LISTS.get("%s|%s%s" % (chk, cell, "@release" if cell == "DFFRAM512x32" and which512 == "release" else ""), [])
            same = len(rec) == len(rs) and all(abs(a - b) <= RATIO_TOL for a, b in zip(sorted(rs), rec))
            if len(rs) == n and not bad and same:
                v = "KNOWN"
            else:
                v = "CHANGED (expected %d, worst %.1f)" % (n, hi)
                fails.append("%s in %s: %d item(s), %d expected; %d outside %.1f-%.1f; %s" % (
                    chk, cell, len(rs), n, len(bad), lo, hi,
                    "ratios as recorded" if same else "ratios differ from the record (antenna_chip_known.json)"))
            print("%-22s %-28s %5d %5d  %-19s %s" % (chk, cell, len(rs), n, rng, v))
        else:
            print("%-22s %-28s %5d %5s  %-19s %s" % (chk, cell, len(rs), "-", rng, "OVER"))
            fails.append("%s in %s: %d item(s) over the limit (worst %.1f)" % (chk, cell, len(rs), max(rs)))
    for k in sorted(set(v[3] for v in KNOWN.values())):
        print("known: %s" % k)
    # the memory blocks against their limits: the worst item of each block, as a multiple of
    # that item's limit
    worst = {}
    for (chk, cell), fs in factors.items():
        if cell.startswith("DFFRAM") and fs:
            w = max(fs) if all(f == f for f in fs) else float("nan")
            if cell not in worst or not (w <= worst[cell][0]):
                worst[cell] = (w, chk)
    print("memory blocks, worst ratio over its limit: %s" % (
        "; ".join("%s %.2f x (%s)" % (c, worst[c][0], worst[c][1]) for c in sorted(worst)) or "no item in a memory block"))
    if mem_factor is not None:
        for c in sorted(worst):
            if not (worst[c][0] <= mem_factor):
                fails.append("%s: an item at %.2f times its limit (%s); the limit for the memory blocks is %.2f times (--memory-limit-factor)" % (
                    c, worst[c][0], worst[c][1], mem_factor))
    for f in fails:
        print("FAIL: %s" % f)
    print("ANTENNA_CHIP_JUDGE: %s (%d failure(s); known items as counted on build 6, bbf4ba1%s)" % (
        "FAIL" if fails else "PASS", len(fails),
        "; DFFRAM512x32: the released block, as counted on the block alone"
        if which512 == "release" and (cells is None or "DFFRAM512x32" in cells) else ""))
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
