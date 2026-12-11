#!/usr/bin/env python3
# antenna_chip_judge.py -- judge the reports of antenna_chip.drc (the whole-chip antenna check).
#
#   antenna_chip_judge.py [--cells <file>] <report.lyrdb> [<report.lyrdb> ...] [--log <log> ...]
#                         [--dffram512 repository|release] [--memory-limit-factor <f>]
#                         [--print-record <cell>]
#
# Every report item is one error shape of a net over its limit, in the cell that holds the net.
#   - In our own routing (the top cell) and in any cell not listed below: every item FAILS.
#   - In the hard blocks we take as they are (the pre-built DFFRAM memories, the ADC macros):
#     the items RECORDED for the block are KNOWN, per check and cell: their exact sorted list
#     of ratios, rounded to 0.01. The records are two files beside this script:
#       antenna_chip_known.json      the memory blocks (and the two ADC macros of 8 Dec), as
#                                    found on the candidate of 8 Dec (bbf4ba1, build 6); a new
#                                    or replaced memory block gets its lists here
#       antenna_chip_known_adc.json  ADC macro kinds added since (it wins for a key in both)
#     each {"<check>|<cell>": [ratios]}. A block must show exactly its recorded list, each
#     ratio within 0.01 of its recorded value (the deck's arithmetic on the same block
#     geometry gives the same numbers; 0.01 covers the rounding of the record), so that an
#     item replaced by another of the same count and range fails too. The GDS of a block does
#     not change, so neither do its items: anything else means a different block or a different
#     check, and FAILS until the record is brought up to date. The counts and ranges printed
#     come from the records; nothing about a block is written in this script.
#     An ADC macro's recorded items must also lie in the bands of the one item judged
#     acceptable in a macro (XI9, below): a record cannot make another kind of net known.
#     A block of the layout (a DFFRAM* or sar_macro*/sar_afe* cell) without any record is
#     expected to have NO item; the judgement lists the blocks found and what it expects.
#     A recorded cell that is not in the layout (--cells, one cell name a line) is skipped.
#     DFFRAM512x32 is one of two hardenings under one name (../Cadence/scripts/config.tcl's
#     of_dffram512: the repository's main-branch block or the released one), each with its
#     own items: the record of the one config.tcl names is used (--dffram512, or OF_DFFRAM512
#     in the environment as for dffram512.sh, overrides, to judge a layout of another build; a config.tcl without the line is a tree from before
#     the choice existed: the repository's block). The released block's record has keys
#     "<check>|DFFRAM512x32@release"; its items were counted on the block alone, with this
#     deck (8 Dec); for the repository's block that count is the chip's.
#   - The memory blocks' worst ratio over its limit (the limit of each item as the deck
#     reports it) is printed per block; --memory-limit-factor <f> makes an item of a DFFRAM
#     block over f times its limit a failure (the hardened chip: 2).
#   - --print-record <cell>: also print the items found in <cell> as a record (JSON,
#     "<check>|<cell>": [ratios]), to enter a new block or macro kind once its items have
#     been looked at: run the deck on the block's own GDS (run_antenna_chip.sh <block.gds>
#     <out> <cell>) and on a chip that holds it; the two give the same items.
#   - Every check of the deck must have run (its category in a report) and every log given must
#     end with the deck's ANTENNA_CHIP line, so that a stage that died cannot pass.
# Exit 0 only on PASS.
import json
import os
import re
import sys
from collections import defaultdict

RATIO_TOL = 0.01
HERE = os.path.dirname(os.path.abspath(__file__))
KNOWN_FILES = [os.path.join(HERE, f) for f in ("antenna_chip_known.json", "antenna_chip_known_adc.json")]
RAW_LISTS = {}
for _f in KNOWN_FILES:
    if os.path.exists(_f):
        RAW_LISTS.update({k: sorted(v) for k, v in json.load(open(_f)).items() if not k.startswith("_")})
KNOWN_LISTS = {}        # "<check>|<cell>": [ratios] for this layout's blocks (records())
BLOCK = re.compile(r"^(DFFRAM\w+|RAM\d+|sar_macro\w*|sar_afe\w*)$")
ADC = re.compile(r"^(sar_macro|sar_afe)\w*$")

CHECKS = ["li1 75+450A", "mcon 3+18A",
          "met1 400 no diffusion", "met1 2200+400A", "via1 3+18A",
          "met2 400 no diffusion", "met2 2200+400A", "via2 6+36A",
          "met3 400 no diffusion", "met3 2200+400A", "via3 6+36A",
          "met4 400 no diffusion", "met4 2200+400A", "via4 6+36A",
          "met5 400 no diffusion", "met5 2200+400A"]

# what a block's recorded items are, by the block's family
DFF = ("the pre-built memory block's own wiring (antenna-1 of review round 4: violations inside "
       "the block, not repairable by us; a known risk of these blocks)")
XI9 = ("the termination-capacitor driver XI9 of each cdac_8b array (the known item of "
       "antenna_adc.py; judged acceptable by us, TODO.md)")
# the one item accepted inside an ADC macro: its check and ratio band (antenna_adc.py's bands)
XI9_BANDS = {"met2 2200+400A": (35900.0, 35973.4), "met3 2200+400A": (34300.0, 34368.9)}
# (check, cell): (items, lowest recorded ratio, highest recorded ratio, what), from the records
KNOWN = {}
RECORD_ERRORS = []
VARIANTS_512 = ("repository", "release")


def config_dffram512():
    """config.tcl's "set of_dffram512 <which>" (the line signoff/dffram512.sh reads);
    a config.tcl without the line is from before the choice: the repository's block"""
    cfg = os.path.join(HERE, "..", "Cadence", "scripts", "config.tcl")
    m = re.search(r"^set of_dffram512\s+(\w+)", open(cfg).read(), re.M)
    return m.group(1) if m else "repository"


def records(which512):
    """fill KNOWN_LISTS and KNOWN from the record files, DFFRAM512x32 by its hardening"""
    for k, v in RAW_LISTS.items():
        chk, cell = k.split("|", 1)
        var = None
        if "@" in cell:
            cell, var = cell.split("@", 1)
        if cell == "DFFRAM512x32":
            if (var or "repository") != which512:
                continue
        elif var is not None:
            RECORD_ERRORS.append("record %s: only DFFRAM512x32 has hardenings (@%s)" % (k, var))
            continue
        if not v:
            continue
        if ADC.match(cell):
            b = XI9_BANDS.get(chk)
            if b is None or not all(b[0] <= r <= b[1] for r in v):
                RECORD_ERRORS.append("record %s: an ADC macro's items outside the accepted item's bands (%s)" % (
                    k, "; ".join("%s %.1f-%.1f" % (c, lo, hi) for c, (lo, hi) in sorted(XI9_BANDS.items()))))
                continue
        KNOWN_LISTS["%s|%s" % (chk, cell)] = v
        KNOWN[(chk, cell)] = (len(v), min(v) - RATIO_TOL, max(v) + RATIO_TOL, XI9 if ADC.match(cell) else DFF)


def main(argv):
    reports, logs, cells_file, which512, mem_factor, record_cell = [], [], None, None, None, None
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
        elif a == "--print-record":
            record_cell = next(it)
        else:
            reports.append(a)
    src512 = "--dffram512" if which512 else "config.tcl's of_dffram512"
    if which512 is None and os.environ.get("OF_DFFRAM512"):
        which512, src512 = os.environ["OF_DFFRAM512"], "OF_DFFRAM512 (environment)"
    if which512 is None:
        which512 = config_dffram512()
    if which512 not in VARIANTS_512:
        sys.exit("antenna_chip_judge.py: DFFRAM512x32 is '%s'; repository or release" % which512)
    records(which512)
    if not reports:
        sys.exit(__doc__ if __doc__ else "usage: antenna_chip_judge.py <lyrdb> ... [--log <log>] [--cells <file>]")
    cells = set(l.strip() for l in open(cells_file)) if cells_file else None
    items = defaultdict(list)
    factors = defaultdict(list)      # ratio over the item's own limit, as the deck reports it
    ran = set()
    fails = list(RECORD_ERRORS)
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
    # the blocks of this layout, and what is expected of each
    recorded = defaultdict(int)
    for (chk, cell), (n, _, _, _) in KNOWN.items():
        recorded[cell] += n
    if cells is not None:
        blocks = sorted(c for c in cells if BLOCK.match(c) and "__" not in c)
        if "DFFRAM512x32" in cells:
            print("DFFRAM512x32: the %s block's record (%s)" % (which512, src512))
        print("blocks in this layout: %s" % (", ".join(
            "%s (%s)" % (b, "%d recorded item(s) expected" % recorded[b] if b in recorded else "no record: no item expected")
            for b in blocks) or "none"))
        gone = sorted(c for c in recorded if c not in cells)
        if gone:
            print("recorded blocks not in this layout (skipped): %s" % ", ".join(gone))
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
            rec = KNOWN_LISTS.get("%s|%s" % key, [])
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
    print("memory blocks: %s" % ("the limit factor %.2f applied (an item over that many times its limit fails)" % mem_factor
                                 if mem_factor is not None else "no limit factor applied (--memory-limit-factor): their items are judged by the records alone"))
    if mem_factor is not None:
        for c in sorted(worst):
            if not (worst[c][0] <= mem_factor):
                fails.append("%s: an item at %.2f times its limit (%s); the limit for the memory blocks is %.2f times (--memory-limit-factor)" % (
                    c, worst[c][0], worst[c][1], mem_factor))
    if record_cell:
        rec = {"%s|%s" % (chk, cell): sorted(round(r, 2) for r in rs) for (chk, cell), rs in sorted(items.items()) if cell == record_cell}
        print("record of %s (%d item(s)):" % (record_cell, sum(len(v) for v in rec.values())))
        print(json.dumps(rec, indent=1, sort_keys=True))
    for f in fails:
        print("FAIL: %s" % f)
    has512 = cells is None or "DFFRAM512x32" in cells
    print("ANTENNA_CHIP_JUDGE: %s (%d failure(s); known items: the blocks' records, %d item(s) in %d block(s) of this layout%s)" % (
        "FAIL" if fails else "PASS", len(fails),
        sum(n for (c, cell), (n, _, _, _) in KNOWN.items() if cells is None or cell in cells),
        len({cell for (c, cell) in KNOWN if cells is None or cell in cells}),
        "" if not has512 else "; DFFRAM512x32: the repository's block" if which512 == "repository"
        else "; DFFRAM512x32: the released block, as counted on the block alone"))
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
