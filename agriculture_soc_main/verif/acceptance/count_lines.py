#!/usr/bin/env python3
"""Code lines per author of the files the chip build reads.

usage: count_lines.py <worktree> [--fsm F] [--rtc F] [--wrap F] [--rtc-open F]
                      [--add F]... [--list nanosoc|opensoc|both]
                      [--same FILE COMMIT:PATH]...
                      [--files] [--plain] [--rev COMMIT]

Reads the file lists of the two chip builds:
  nanosoc  nanosoc/flist/project/accelerator.flist  (synthesis list of the
           present chip, with the lists it includes by -f;
           accelerator_sim.flist, simulation models only, is shown apart and
           not counted)
  opensoc  ASIC_ours/opensoc/rtl/opensoc.f          (opensoc_sim.f likewise)
--fsm, --rtc, --wrap name a file to count in place of the state machine, the
RTC control or the wrapper file the list names (either generation:
FSM/wrapper_control.v or FSM/wrapper_control_2.v, RTC/rtc_control_2.v,
Wrapper/adc_apb_wrapper_rev1.v or adc_apb_wrapper_rev2.v), as the list line
would be changed to; --rtc-open replaces the open SoC's own rtl/rtc_control_2.v;
--add counts a further file in both chip lists (a file a replacement needs).

For each file: its code lines (comments and blank lines left out), each line's
author by `git blame -w -M -C -C -C` on the working tree (--plain: by
`git blame -w` alone, which credits a moved or copied line to the commit that
moved it); lines not yet committed (and every line of a file git does not
track) count as "not committed"; files outside git (fetched third-party code,
licensed IP) are listed but not counted. --rev COMMIT counts the lists and
files as they were at COMMIT instead of the working tree.

--same FILE COMMIT:PATH  for a replacement FILE, how many of its code lines are
identical to code lines of PATH as it was at COMMIT (an in-order match, as a
diff sees it), and whose those original lines are by `git blame -w -M -C -C -C`
at COMMIT. Exact text and whitespace-insensitive matches are both given.
Repeat for several files.
"""
import os
import re
import subprocess
import sys
from collections import OrderedDict, defaultdict

NOT_COMMITTED = "not committed"
BLAME_MOVES = ["-M", "-C", "-C", "-C"]   # emptied by --plain
REV = None                               # set by --rev: read everything at this commit


def run_git(wt, args, check=True):
    p = subprocess.run(["git", "-C", wt] + args, stdout=subprocess.PIPE,
                       stderr=subprocess.PIPE, universal_newlines=True)
    if check and p.returncode != 0:
        raise RuntimeError("git %s: %s" % (" ".join(args), p.stderr.strip()))
    return p


def code_flags(text):
    """For each line of a Verilog text: True if it holds code once comments
    are removed. Handles // and /* */ comments and double-quoted strings."""
    flags = []
    in_block = False
    for line in text.split("\n"):
        out = []
        i, n = 0, len(line)
        in_str = False
        while i < n:
            c = line[i]
            if in_block:
                if line.startswith("*/", i):
                    in_block = False
                    i += 2
                else:
                    i += 1
                continue
            if in_str:
                out.append(c)
                if c == "\\" and i + 1 < n:
                    out.append(line[i + 1])
                    i += 2
                    continue
                if c == '"':
                    in_str = False
                i += 1
                continue
            if line.startswith("//", i):
                break
            if line.startswith("/*", i):
                in_block = True
                i += 2
                continue
            if c == '"':
                in_str = True
            out.append(c)
            i += 1
        flags.append("".join(out).strip() != "")
    return flags


def code_lines(text):
    lines = text.split("\n")
    fl = code_flags(text)
    return [(i, lines[i]) for i in range(len(lines)) if fl[i]]


def lcs_match(a, b):
    """Indexes into a of a longest common subsequence of a and b (the lines a
    diff keeps)."""
    n, m = len(a), len(b)
    # row-by-row lengths, kept for the trace-back
    L = [[0] * (m + 1) for _ in range(n + 1)]
    for i in range(n - 1, -1, -1):
        ai = a[i]
        Li, Li1 = L[i], L[i + 1]
        for j in range(m - 1, -1, -1):
            if ai == b[j]:
                Li[j] = Li1[j + 1] + 1
            else:
                Li[j] = Li1[j] if Li1[j] >= Li[j + 1] else Li[j + 1]
    res = []
    i = j = 0
    while i < n and j < m:
        if a[i] == b[j]:
            res.append(i)
            i += 1
            j += 1
        elif L[i + 1][j] >= L[i][j + 1]:
            i += 1
        else:
            j += 1
    return res


def blame_authors(wt, relpath, rev=None):
    """Author per line (0-based list) by git blame -w -M -C -C -C (or -w)."""
    args = ["blame", "-w"] + BLAME_MOVES + ["--line-porcelain"]
    rev = rev or REV
    if rev:
        args.append(rev)
    args += ["--", relpath]
    out = run_git(wt, args).stdout.split("\n")
    authors = []
    cur = None
    commit = None
    for l in out:
        if re.match(r"^[0-9a-f]{40} ", l):
            commit = l.split()[0]
            cur = None
        elif l.startswith("author "):
            cur = l[len("author "):]
        elif l.startswith("\t"):
            if commit and set(commit) == {"0"}:
                authors.append(NOT_COMMITTED)
            else:
                authors.append(cur or "?")
    return authors


def tracked(wt, relpath):
    if REV:
        return git_kind(wt, relpath) == "blob"
    return run_git(wt, ["ls-files", "--error-unmatch", "--", relpath], check=False).returncode == 0


def git_kind(wt, relpath):
    """'blob', 'tree' or '' for a path at REV."""
    p = run_git(wt, ["cat-file", "-t", "%s:%s" % (REV, relpath)], check=False)
    return p.stdout.strip() if p.returncode == 0 else ""


def read_text(wt, path):
    """A file of the working tree, or at REV with --rev."""
    if REV:
        return run_git(wt, ["show", "%s:%s" % (REV, os.path.relpath(path, wt))]).stdout
    with open(path, errors="replace") as f:
        return f.read()


def is_file(wt, path):
    if REV:
        return git_kind(wt, os.path.relpath(path, wt)) == "blob"
    return os.path.isfile(path)


def is_dir(wt, path):
    if REV:
        return git_kind(wt, os.path.relpath(path, wt)) == "tree"
    return os.path.isdir(path)


def parse_nanosoc(wt, path):
    """Entries of a nanosoc .flist: (kind, value, note)."""
    agri = os.path.join(wt, "agriculture_soc_main")
    proj = os.path.join(wt, "nanosoc")
    res = []
    for raw in read_text(wt, path).split("\n"):
            line = raw.split("//", 1)[0].strip()
            if not line or line.startswith("+libext") or line.startswith("+incdir+"):
                continue
            if line.startswith("-f "):   # an included list: its entries, in place
                inc = line[3:].strip().replace("$(SOCLABS_PROJECT_DIR)", proj)
                res += parse_nanosoc(wt, os.path.normpath(inc))
                continue
            if line.startswith("-y "):
                res.append(("libdir", line[3:].strip(), "library directory"))
                continue
            if "$(ARM_IP_LIBRARY_PATH)" in line:
                res.append(("licensed", line, "licensed IP, outside the repository"))
                continue
            p = line.replace("$(ACCELERATOR_DIR)", agri).replace("$(SOCLABS_PROJECT_DIR)", proj)
            if "$(" in p:
                res.append(("other", line, "unknown variable"))
                continue
            p = os.path.normpath(p)
            if is_dir(wt, p):
                res.append(("dir", p, "directory entry: the file-list tool drops it"))
            else:
                res.append(("file", p, ""))
    return res


def parse_opensoc(wt, path):
    root = os.path.join(wt, "ASIC_ours", "opensoc")
    hz = os.path.join(root, "ip", "hazard3")
    res = []
    for raw in read_text(wt, path).split("\n"):
            line = raw.split("#", 1)[0].strip()
            if not line or line.startswith("+incdir+") or line.startswith("+define+"):
                continue
            if line.startswith("$HAZARD3/") or line.startswith("${HAZARD3}/"):
                res.append(("thirdparty", os.path.join(hz, line.split("/", 1)[1]), "fetched third-party code"))
                continue
            res.append(("file", os.path.normpath(os.path.join(root, line)), ""))
    return res


def main():
    argv = sys.argv[1:]
    if not argv or argv[0] in ("-h", "--help"):
        sys.exit(__doc__)
    wt = os.path.abspath(argv[0])
    agri = os.path.join(wt, "agriculture_soc_main")
    subst = {}
    sames = []
    adds = []
    which = "both"
    show_files = False
    i = 1

    def pick(f):
        if os.path.isabs(f):
            return f
        if os.path.exists(os.path.join(wt, f)):
            return os.path.join(wt, f)
        return os.path.abspath(f)
    while i < len(argv):
        a = argv[i]
        if a in ("--fsm", "--rtc", "--wrap", "--rtc-open"):
            subst[a] = pick(argv[i + 1])
            i += 2
        elif a == "--add":
            adds.append(pick(argv[i + 1]))
            i += 2
        elif a == "--list":
            which = argv[i + 1]
            i += 2
        elif a == "--same":
            sames.append((pick(argv[i + 1]), argv[i + 2]))
            i += 3
        elif a == "--files":
            show_files = True
            i += 1
        elif a == "--plain":
            BLAME_MOVES[:] = []
            i += 1
        elif a == "--rev":
            global REV
            REV = argv[i + 1]
            i += 2
        else:
            sys.exit("count_lines: unknown option %s" % a)

    repl = {}
    # either file of a pair, whichever the list names (both declare the same module)
    for opt, paths in (("--fsm", ("FSM/wrapper_control.v", "FSM/wrapper_control_2.v")),
                       ("--rtc", ("RTC/rtc_control_2.v",)),
                       ("--wrap", ("Wrapper/adc_apb_wrapper_rev1.v", "Wrapper/adc_apb_wrapper_rev2.v"))):
        if opt in subst:
            for rp in paths:
                repl[os.path.join(agri, rp)] = subst[opt]
    repl_open = dict(repl)
    if "--rtc-open" in subst:
        repl_open[os.path.join(wt, "ASIC_ours", "opensoc", "rtl", "rtc_control_2.v")] = subst["--rtc-open"]

    lists = []
    if which in ("nanosoc", "both"):
        d = os.path.join(wt, "nanosoc", "flist", "project")
        lists.append(("nanosoc chip (accelerator.flist)", parse_nanosoc(wt, os.path.join(d, "accelerator.flist"))
                      + [("file", a, "added") for a in adds], repl, True))
        lists.append(("nanosoc simulation models (accelerator_sim.flist, not counted)",
                      parse_nanosoc(wt, os.path.join(d, "accelerator_sim.flist")), repl, False))
    if which in ("opensoc", "both"):
        d = os.path.join(wt, "ASIC_ours", "opensoc", "rtl")
        lists.append(("open SoC chip (opensoc.f)", parse_opensoc(wt, os.path.join(d, "opensoc.f"))
                      + [("file", a, "added") for a in adds], repl_open, True))
        lists.append(("open SoC simulation models (opensoc_sim.f, not counted)",
                      parse_opensoc(wt, os.path.join(d, "opensoc_sim.f")), repl_open, False))

    cache = {}

    def count_file(p):
        if p in cache:
            return cache[p]
        rel = os.path.relpath(p, wt)
        text = read_text(wt, p) if not rel.startswith("..") else open(p, errors="replace").read()
        cl = code_lines(text)
        per = defaultdict(int)
        if rel.startswith(".."):
            state = "outside the worktree"
            per[NOT_COMMITTED] = len(cl)
        elif not tracked(wt, rel):
            state = "not tracked by git"
            per[NOT_COMMITTED] = len(cl)
        else:
            state = ""
            au = blame_authors(wt, rel)
            for (ln, _) in cl:
                per[au[ln] if ln < len(au) else "?"] += 1
        cache[p] = (len(cl), per, state)
        return cache[p]

    for title, entries, rp, counted in lists:
        print("== %s" % title)
        tot = defaultdict(int)
        ntot = 0
        for kind, val, note in entries:
            if kind != "file":
                if show_files or kind not in ("thirdparty",):
                    print("   %-60s %s" % (os.path.relpath(val, wt) if kind in ("dir", "thirdparty") else val, note))
                continue
            p = rp.get(val, val)
            if not (is_file(wt, p) if p == val else os.path.isfile(p)):
                print("   %-60s MISSING" % os.path.relpath(p, wt))
                continue
            n, per, state = count_file(p)
            ntot += n
            for a, c in per.items():
                tot[a] += c
            who = ", ".join("%s %d" % (a, c) for a, c in sorted(per.items(), key=lambda x: -x[1]))
            mark = " (in place of %s)" % os.path.relpath(val, wt) if p != val else (" (added)" if note == "added" else "")
            print("   %-60s %5d  %s%s%s" % (os.path.relpath(p, wt), n, who,
                                           (" [%s]" % state) if state else "", mark))
        if counted:
            nth = sum(1 for e in entries if e[0] == "thirdparty")
            print("   %-60s %5d  %s" % ("TOTAL (team files in git or the worktree)", ntot,
                                       ", ".join("%s %d" % (a, c) for a, c in sorted(tot.items(), key=lambda x: -x[1]))))
            if nth:
                print("   (%d third-party files fetched from outside the repository are not counted)" % nth)
        print()

    for fpath, spec in sames:
        if ":" not in spec:
            sys.exit("count_lines: --same needs COMMIT:PATH, got %s" % spec)
        commit, opath = spec.split(":", 1)
        orig = run_git(wt, ["show", "%s:%s" % (commit, opath)]).stdout
        with open(fpath, errors="replace") as f:
            new = f.read()
        ocl = code_lines(orig)
        ncl = code_lines(new)
        oau = blame_authors(wt, opath, commit)

        def norm_exact(s):
            return s.rstrip()

        def norm_ws(s):
            return " ".join(s.split())
        print("== %s against %s at %s" % (os.path.relpath(fpath, wt), opath, commit))
        print("   code lines: %d in the replacement, %d in the original" % (len(ncl), len(ocl)))
        for label, nf in (("identical text", norm_exact), ("identical ignoring whitespace", norm_ws)):
            matched = lcs_match([nf(l) for _, l in ocl], [nf(l) for _, l in ncl])
            per = defaultdict(int)
            for oi in matched:
                ln = ocl[oi][0]
                per[oau[ln] if ln < len(oau) else "?"] += 1
            who = ", ".join("%s %d" % (a, c) for a, c in sorted(per.items(), key=lambda x: -x[1]))
            pct_new = 100.0 * len(matched) / len(ncl) if ncl else 0.0
            pct_old = 100.0 * len(matched) / len(ocl) if ocl else 0.0
            print("   %-30s %4d lines (%.0f %% of the replacement, %.0f %% of the original); original authors: %s"
                  % (label, len(matched), pct_new, pct_old, who or "-"))
        print()


if __name__ == "__main__":
    main()
