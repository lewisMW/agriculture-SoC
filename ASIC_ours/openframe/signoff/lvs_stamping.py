#!/usr/bin/env python3
"""lvs_stamping.py <Pegasus LVS run directory> [<run directory> ...]

What the comparison's "Run Result : MATCH" does not say: whether the EXTRACTION joined two
nets through a well or the substrate. The deck connects every tap to its well softly
(sconnect ptap pwell_all, sconnect ntap nwell); when taps of two different nets sit in one
well or substrate region the tool gives the region to one of them, goes on, and the
comparison can still match (seen at macro level on 8 Dec: a substrate tie bar moved onto the
supply still gave MATCH). The only trace is a warning in the run's summary, under "Warnings
and errors of extraction for cell <cell>":
    [WARN] Stamping conflict in SCONNECT(Multiple source nets stamp one target net)
This reads that section of <run directory>/result.sum (and the same section of the
*.lvsrpt beside it) and requires:
  - NO stamping conflict in any cell. None is known on this chip: with the ADC macros as
    black boxes only the core's own taps are extracted, and in the full run the substrate
    cut round each macro (lvs_isolate_macros.py: the PDK's marker over the macro's placed
    outline) keeps the analog ground's taps on a region of their own. A conflict means a
    tap on the wrong net, a macro left without its cut, or two supplies in one well;
  - no [ERROR] line of the extraction;
  - the summary is there and has its "RUNNING TIME WARNINGS" part (empty on a clean run;
    a summary without it was not an extraction).
Other warnings are listed by class with their counts, not judged ("Different labels for
net <n>": one net carrying two texts, as the frame's tied pad-configuration pins do).
Prints the lines and LVS_STAMPING: PASS or FAIL; exit 0 only on PASS.
"""
import collections
import glob
import os
import re
import sys

HEAD = re.compile(r'^Warnings and errors of extraction for cell\s+"?([^"\s]+)"?')
MSG = re.compile(r"^\s*\[(WARN|ERROR)\]\s*(.*)")
STAMP = re.compile(r"stamping conflict", re.I)


def klass(text):
    t = re.sub(r"\bnet \d+", "net <n>", text)
    t = re.sub(r'"[^"]*"', "<name>", t)
    return t.rstrip(": ")


def sections(path):
    """{cell: Counter((level, class))} of the extraction warnings in a summary or report; None without the file"""
    if not os.path.isfile(path):
        return None
    out, cell = collections.OrderedDict(), None
    for line in open(path, errors="replace"):
        if line.startswith("--- RUNNING TIME WARNINGS"):
            out.setdefault(None, collections.Counter())     # (the part is there)
            continue
        m = HEAD.match(line)
        if m:
            cell = m.group(1)
            out.setdefault(cell, collections.Counter())
            continue
        if cell is None:
            continue
        if line.startswith("---") and "STATISTICS" in line.upper() or line.startswith("*** "):
            cell = None
            continue
        m = MSG.match(line)
        if m:
            out[cell][(m.group(1), klass(m.group(2)))] += 1
    return out


def main(argv):
    dirs = [a for a in argv if not a.startswith("-")]
    if not dirs:
        sys.exit(__doc__)
    fails, nruns = [], 0
    for d in dirs:
        summ = os.path.join(d, "result.sum")
        sec = sections(summ)
        if sec is None:
            print("lvs_stamping.py: %s: no result.sum (the run did not write its summary)" % d)
            fails.append("%s: no summary" % d)
            continue
        if None not in sec:
            print("lvs_stamping.py: %s: no RUNNING TIME WARNINGS part in the summary" % summ)
            fails.append("%s: no extraction part in the summary" % d)
            continue
        del sec[None]
        nruns += 1
        # the same section of the report(s) beside it: a conflict named there counts as well
        for rpt in sorted(glob.glob(os.path.join(d, "*.lvsrpt"))):
            for cell, c in (sections(rpt) or {}).items():
                if cell is None:
                    continue
                for k, n in c.items():
                    if STAMP.search(k[1]) and sec.setdefault(cell, collections.Counter())[k] < n:
                        sec[cell][k] = n
        print("lvs_stamping.py: %s: %d cell(s) named in the extraction's warnings part" % (summ, len(sec)))
        by = collections.OrderedDict()
        for cell, c in sec.items():
            for (lvl, k), n in sorted(c.items()):
                by.setdefault((lvl, k), []).append((cell, n))
        stamp = []
        for (lvl, k), cells in by.items():
            where = ", ".join("%d in %s" % (n, cell) for cell, n in cells[:6]) + (" ..." if len(cells) > 6 else "")
            if STAMP.search(k):
                stamp += [cell for cell, _ in cells]
                print("  STAMPING CONFLICT: %s: %s" % (where, k))
            elif lvl == "ERROR":
                print("  ERROR of the extraction: %s: %s" % (where, k))
                fails.append("%s: an extraction error in %s" % (d, ", ".join(cell for cell, _ in cells[:4])))
            else:
                print("  warnings, listed: %s: %s" % (where, k))
        if stamp:
            fails.append("%s: a stamping conflict in %s" % (d, ", ".join(stamp[:6])))
        else:
            print("  stamping conflicts (two nets stamp one well or substrate region): none")
    if fails:
        print("LVS_STAMPING: FAIL (%s): two nets are joined through a well or the substrate, or the extraction is not whole; the comparison's MATCH does not show it" % "; ".join(fails))
        return 1
    print("LVS_STAMPING: PASS (no stamping conflict and no extraction error in %d run(s); none is known on this chip)" % nruns)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
