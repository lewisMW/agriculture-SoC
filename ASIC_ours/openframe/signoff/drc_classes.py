#!/usr/bin/env python3
"""drc_classes.py -- the verdict on a chip DRC run (../../Cadence/signoff/run_chip_drc.sh):
are the REAL rules with results only the known ones, each only in its known place?

  drc_classes.py <drc_dir>/violations.txt [--filled] [--density <density_before_after.txt>]

run_chip_drc.sh ends with status 1 on every build, because two rules of the standard-cell
library's own cells have results; so its status says nothing, and the classes have to be
read. This script reads them (violations.txt, written by classify_drc.py) and states what
it expects:

  1. the classification finished and classified every result of every REAL rule;
  2. no REAL rule has a result in our routing (top-level) or where our routing meets a
     block (ip+top);
  3. a REAL rule with results in standard-cell layout (std-cell) is one of STD_KNOWN:
     the library cells' own CDR.li.5 and licon.8a (the same on every build since
     November; their counts follow the number of cells and are not judged);
  4. a REAL rule with results inside a block (ip-internal) is in IP_KNOWN for that kind of
     block: the pre-built memory blocks' own CDR.li.5, licon.8a (their library cells') and
     x.prBndry, the frame's connection blocks' x.prBndry. Kinds of block: DFFRAM (DFFRAM<w>x<b>, RAM<n>), ADC
     (sar_macro*, sar_afe*), CONNECTION (v*_connection), IO (the pads). A rule in a
     block kind that is not listed (an ADC macro has none) fails;
  5. the "KNOWN notices" (the ADC macros' older fill-block layers, every result inside a
     macro) are accepted as classify_drc.py found them.
  --filled: the DRC of the filled layout (run_fill.sh's drc_filled): x.prBndry also in
     standard-cell layout (the fill cells) and in the ADC macros (as on build 6).
  --density <file>: run_fill.sh's density_before_after.txt: after the fill every windowed
     rule (*.local.*) must pass; a global rule still failing is listed with its value and
     accepted only if it is in GLOBAL_KNOWN and not under the floor given there (met1 and
     met3 global minimum: 32.1 % and 30.3 % of 33 % on build 6; the shuttle fills the chip
     itself, and its own density check is the precheck's), any other fails.
     met2 joined the list with the chip of four 512-word memory blocks (10 Dec): 32.2 %.
     Our fill generator puts nothing inside a memory block, and the four blocks are 32 %
     of the area; the shuttle's fill does go inside them (on the chip it filled for us:
     16.8 % of a block's area on met2, 38.3 % on met3). Its own figure for this layout,
     predicted by a model that reproduces its figures for that chip on all six layers to
     0.01 point, is 42.4 % on met2 (met1 39.7, met3 44.1), and its precheck's metal density
     check passes on the layout. The floors are 2 points under the lowest value measured
     with our own fill (met1 32.1, met2 32.2, met3 29.9): a layout that falls further is
     another case and fails here until it has been looked at.
Density windows before the fill are listed by run_chip_drc.sh, not judged here.
Prints DRC_CLASSES: PASS or FAIL; exit 0 only on PASS.
"""
import re
import sys

STD_KNOWN = {"CDR.li.5", "licon.8a"}
IP_KNOWN = {            # rule -> kinds of block it is known in
    # the memory blocks are made of the same library cells: the library's two rules may be
    # reported inside one (a hierarchical result is listed once, wherever its first placement
    # is). Measured: the repository's 512- and the 256-word block show CDR.li.5 on the chip
    # of 8 Dec; the released 512-word block's own GDS shows CDR.li.5 (7), licon.8a (1) and
    # x.prBndry (8), and nothing else
    "CDR.li.5": {"DFFRAM"},
    "licon.8a": {"DFFRAM"},
    "x.prBndry": {"DFFRAM", "CONNECTION"},
}
FILLED_STD = {"x.prBndry"}
FILLED_IP = {"x.prBndry": {"ADC"}}
GLOBAL_KNOWN = {"CDRW.m1.global.min": 30.1, "CDRW.m2.global.min": 30.2,     # rule -> floor, % (see --density above)
                "CDRW.m3.global.min": 27.9}


def kind(cell):
    if re.match(r"^(DFFRAM\d+x\d+\w*|RAM\d+)$", cell):
        return "DFFRAM"
    if re.match(r"^(sar_macro|sar_afe)\w*$", cell):
        return "ADC"
    if re.match(r"^v\w+_connection$", cell):
        return "CONNECTION"
    if re.match(r"^sky130_(ef|fd)_io__", cell):
        return "IO"
    return "OTHER(%s)" % cell


def main(argv):
    filled = "--filled" in argv
    dens = None
    if "--density" in argv:
        dens = argv[argv.index("--density") + 1]
    files = [a for i, a in enumerate(argv) if not a.startswith("--") and (i == 0 or argv[i - 1] != "--density")]
    if len(files) != 1:
        sys.exit(__doc__)
    try:
        text = open(files[0], errors="replace").read()
    except OSError as e:
        print("DRC_CLASSES: FAIL (no classification: %s)" % e)
        return 1
    std_ok = STD_KNOWN | (FILLED_STD if filled else set())
    ip_ok = {r: set(k) for r, k in IP_KNOWN.items()}
    if filled:
        for r, k in FILLED_IP.items():
            ip_ok.setdefault(r, set()).update(k)
    print("drc_classes.py: %s%s" % (files[0], " (the filled layout)" if filled else ""))
    print("expected: nothing in our routing (top-level, ip+top); std-cell only %s; inside blocks only %s"
          % (", ".join(sorted(std_ok)), "; ".join("%s in %s" % (r, "/".join(sorted(k))) for r, k in sorted(ip_ok.items()))))
    fails = []
    if not re.search(r"^\s*=> \d+ REAL rules", text, re.M):
        fails.append("no classification in the file (classify_drc.py did not finish: see classify.log)")
    rows = re.findall(r"^\s+(\S+)\s+(\d+)\s+(\d+) \| top-level (\d+), std-cell (\d+), ip\+top (\d+), ip-internal (\d+)(?: \[([^\]]*)\])?(.*)$", text, re.M)
    for rule, hier, flat, top, std, ipt, ipi, cells, note in rows:
        top, std, ipt, ipi = int(top), int(std), int(ipt), int(ipi)
        why = []
        if "classified" in note:
            why.append("not every result classified%s: raise --max-results" % note)
        if top:
            why.append("%d in our routing (top-level)" % top)
        if ipt:
            why.append("%d where our routing meets a block (ip+top)" % ipt)
        if std and rule not in std_ok:
            why.append("%d in standard-cell layout, not a known rule there" % std)
        by_kind = {}
        for c in [x.strip() for x in (cells or "").split(",") if x.strip()]:
            m = re.match(r"^(.*\S)\s+(\d+)$", c)
            name, n = (m.group(1), int(m.group(2))) if m else (c, 0)
            ks = {kind(p) for p in name.replace("extent over ", "").split("+")}
            for k in ks:
                by_kind[k] = by_kind.get(k, 0) + n
        if ipi and not by_kind:
            why.append("%d inside blocks, the blocks not named" % ipi)
        for k, n in sorted(by_kind.items()):
            if k not in ip_ok.get(rule, set()):
                why.append("%d inside %s block(s), not a known rule there" % (n, k))
        print("  %-22s hier %6s flat %8s | top-level %d, std-cell %d, ip+top %d, ip-internal %d%s: %s"
              % (rule, hier, flat, top, std, ipt, ipi, " [%s]" % cells if cells else "", "FAIL: " + "; ".join(why) if why else "known"))
        fails += ["%s: %s" % (rule, w) for w in why]
    m = re.search(r"^KNOWN notices.*\n((?:\s+\S+\s+\d+\n)*)", text, re.M)
    if m:
        print("  known notices (the ADC macros' older fill-block layers): %s"
              % ", ".join(l.split()[0] for l in m.group(1).splitlines() if l.strip()))
    if dens:
        try:
            dt = open(dens, errors="replace").read()
        except OSError as e:
            dt = ""
            fails.append("no density table: %s" % e)
        drows = re.findall(r"^(\S+\.(?:local|global)\.\S+)\s+(.*?)\s{2,}(pass|FAIL[^\n]*?)\s{2,}(pass|FAIL[^\n]*?)\s*$", dt, re.M)
        if dt and not drows:
            fails.append("no density rule in %s" % dens)
        nloc = 0
        for rule, limit, before, after in drows:
            if ".local." in rule:
                nloc += 1
                if after != "pass":
                    fails.append("%s after the fill: %s (limit %s)" % (rule, after, limit))
                    print("  %-22s after the fill: %s (limit %s): FAIL" % (rule, after, limit))
            elif after != "pass":
                vm = re.search(r"min\s+([0-9.]+)\s*%", after)
                value = float(vm.group(1)) if vm else None
                floor = GLOBAL_KNOWN.get(rule)
                known = floor is not None and value is not None and value >= floor
                why = ("noted (a known global shortfall, floor %.1f %%; the shuttle's own density check is the precheck's)" % floor if known
                       else "FAIL (a known global shortfall, but under its floor of %.1f %%)" % floor if floor is not None and value is not None
                       else "FAIL")
                print("  %-22s after the fill: %s (limit %s): %s" % (rule, after, limit, why))
                if not known:
                    fails.append("%s after the fill: %s (limit %s)" % (rule, after, limit))
        print("  density after the fill: %d windowed rule(s) and %d global rule(s) read" % (nloc, len(drows) - nloc))
        if drows and nloc == 0:
            fails.append("no windowed density rule in the table")
    for f in fails:
        print("FAIL: %s" % f)
    print("DRC_CLASSES: %s (%d REAL rule(s) with results, %d failure(s)%s)" % (
        "FAIL" if fails else "PASS", len(rows), len(fails), "; filled layout" if filled else ""))
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
