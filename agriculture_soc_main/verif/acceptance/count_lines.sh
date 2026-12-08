#!/bin/bash
# count_lines.sh <worktree> [--fsm F] [--rtc F] [--wrap F] [--rtc-open F] [--add F]...
#                [--list nanosoc|opensoc|both] [--same FILE COMMIT:PATH]... [--files]
#
# Code lines (no comments, no blank lines) per author, by
# `git blame -w -M -C -C -C`, of the files the chip builds read (the nanosoc
# accelerator.flist and the open SoC's opensoc.f), with the named replacement
# files counted in place of today's. Uncommitted lines show as "not committed".
# --same FILE COMMIT:PATH: lines of a replacement identical to an original at a
# commit, and whose they are. Details: count_lines.py --help.
# Needs git 2.x and python 3.6 or later in PATH.
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
exec python3 -I "$HERE/count_lines.py" "$@"
