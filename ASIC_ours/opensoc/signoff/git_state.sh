#!/usr/bin/env bash
# =====================================================================
# git_state.sh -- which commit is this checkout at, and are the inputs of the
# open design's build as committed? Used by ../Cadence/scripts/setup_env.sh,
# run_flow.sh, the sign-off stage (route_drc.tcl, through the relative path
# ../../signoff/git_state.sh) and the sign-off wrappers here.
# Same interface as ASIC_ours/openframe/signoff/git_state.sh:
#
#   git_state.sh              prints "<commit> <dirty> <branch>"
#                               commit  HEAD, or "unknown"
#                               dirty   1 if an INPUT of the build differs from
#                                       HEAD (tracked and modified, or new and not
#                                       yet committed under ASIC_ours/opensoc), else 0
#                               branch  the branch name, or "detached"
#   git_state.sh same A B     exit 0 if the build's inputs are the same in commits
#                             A and B, 1 if they differ or cannot be compared
#   git_state.sh inputs       prints the path lists below
#   git_state.sh git          prints the git program used
#
# The inputs are every tracked file EXCEPT those that no stage of the open
# design's run_flow.sh reads (a file wrongly counted costs a rebuild; one wrongly
# left out would let a changed design pass for the built one):
#   *.md                                  documentation
#   ASIC_ours/opensoc/sim/                simulation
#   ASIC_ours/opensoc/sw/                 firmware sources: the boot ROM reaches the
#                                         build only as the generated, checked-in
#                                         rtl/opensoc_bootrom.v, which counts
#   ASIC_ours/opensoc/signoff/*.sh, *.py  what runs after the build (this
#                                         directory's timing_margins.tcl IS an input)
#   nanosoc/ apart from nanosoc/asic_flow/Cadence/ (the stage scripts),
#   software/                             the other design; the open one reads none of it
#   ASIC_ours/openframe/{rtl,sim,sw,cf}/, ASIC_ours/openframe/signoff/ apart from
#   timing_margins.tcl                    the present design's own sources and
#                                         sign-off, its ATPG files included (its
#                                         Cadence/ scripts and inputs, several of
#                                         which the open flow sources unchanged:
#                                         power_plan.tcl, dft_setup.tcl,
#                                         constraints_scan.sdc ..., ARE inputs)
#   ASIC_ours/Cadence/signoff/            the stream-out, DRC and LVS scripts
#   agriculture_soc_main/verif/, AMS/, ADC/sim/, ADC/tb/, */equiv/, the makefiles
#   and the *_tb.* and tb_* benches       the sensing peripheral's simulation side:
#                                         the build reads only the files rtl/opensoc.f
#                                         names (its RTL), which stay inputs
# Unlike the present design's git_state.sh, a file under ASIC_ours/opensoc that
# is new and not committed (and not git-ignored) also makes the tree dirty: the
# open design's file list, RTL and flow are new, and a build of files that are in
# no commit cannot be tied to one. The fetched Hazard3 tree (ip/, git-ignored)
# is pinned by fetch_hazard3.sh; setup_env.sh records its commit in the stamps.
#
# git: a linked worktree cannot be read by a git older than 2.5 (the machine's
# own is 1.8.3). $OF_GIT names the program; otherwise the git on PATH if new
# enough, else the first new enough one in a few usual places.
# =====================================================================
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SD/../../.." && pwd)"
INPUTS=( . ':(exclude)*.md'
         ':(exclude)ASIC_ours/opensoc/sim' ':(exclude)ASIC_ours/opensoc/sw'
         ':(exclude)ASIC_ours/opensoc/signoff/*.sh' ':(exclude)ASIC_ours/opensoc/signoff/*.py'
         ':(exclude)ASIC_ours/opensoc/signoff/io_timing.tcl'
         ':(exclude)nanosoc' ':(exclude)software'
         ':(exclude)ASIC_ours/openframe/rtl' ':(exclude)ASIC_ours/openframe/sim'
         ':(exclude)ASIC_ours/openframe/sw' ':(exclude)ASIC_ours/openframe/cf'
         ':(exclude)ASIC_ours/openframe/signoff/*.sh' ':(exclude)ASIC_ours/openframe/signoff/*.py'
         ':(exclude)ASIC_ours/openframe/signoff/io_timing.tcl' ':(exclude)ASIC_ours/openframe/signoff/hold_whatif.tcl'
         ':(exclude)ASIC_ours/openframe/signoff/sta_signoff.tcl' ':(exclude)ASIC_ours/openframe/signoff/atpg'
         ':(exclude)ASIC_ours/openframe/signoff/signal_reff.tcl'
         ':(exclude)ASIC_ours/Cadence/signoff'
         ':(exclude)agriculture_soc_main/verif' ':(exclude)agriculture_soc_main/AMS'
         ':(exclude)agriculture_soc_main/ADC/sim' ':(exclude)agriculture_soc_main/ADC/tb'
         ':(exclude)agriculture_soc_main/*/equiv'
         ':(exclude)agriculture_soc_main/[Mm]akefile' ':(exclude)agriculture_soc_main/*/[Mm]akefile'
         ':(exclude)agriculture_soc_main/*_tb.*' ':(exclude)agriculture_soc_main/*/*_tb.*'
         ':(exclude)agriculture_soc_main/*/tb_*' )
# ... and the stage scripts, which the exclusion of nanosoc/ above leaves out
# (git lets an exclusion win over any positive path, so they are a second list)
INPUTS2=( nanosoc/asic_flow/Cadence )
# new files that count (git status --untracked-files=all, ignored files not listed)
NEW=( ASIC_ours/opensoc ':(exclude)*.md' ':(exclude)ASIC_ours/opensoc/sim' ':(exclude)ASIC_ours/opensoc/sw'
      ':(exclude)ASIC_ours/opensoc/signoff/*.sh' ':(exclude)ASIC_ours/opensoc/signoff/*.py' )

new_enough () {   # is "$1" a git of version 2.5 or later?
    local v maj min
    v="$("$1" --version 2>/dev/null | sed -n 's/^git version \([0-9][0-9]*\)\.\([0-9][0-9]*\).*/\1 \2/p')"
    [ -n "$v" ] || return 1
    maj="${v% *}"; min="${v#* }"
    [ "$maj" -gt 2 ] || { [ "$maj" -eq 2 ] && [ "$min" -ge 5 ]; }
}
GIT=""
if [ -n "${OF_GIT:-}" ]; then
    if new_enough "$OF_GIT"; then GIT="$OF_GIT"
    else echo "git_state.sh: OF_GIT=$OF_GIT is not a git of version 2.5 or later" >&2; fi
else
    for g in git "$HOME/cc-box/bin/git" "$HOME/.local/bin/git" /usr/local/bin/git \
             /opt/rh/rh-git227/root/usr/bin/git /opt/rh/rh-git218/root/usr/bin/git; do
        if command -v "$g" > /dev/null 2>&1 && new_enough "$g"; then GIT="$(command -v "$g")"; break; fi
    done
    [ -n "$GIT" ] || echo "git_state.sh: no git of version 2.5 or later found; set OF_GIT to one." >&2
fi

case "${1:-state}" in
  git)    [ -n "$GIT" ] && echo "$GIT"; [ -n "$GIT" ] ;;
  inputs) printf '%s\n' "${INPUTS[@]}" "${INPUTS2[@]}"; echo "# new files under:"; printf '%s\n' "${NEW[@]}" ;;
  same)
    [ -n "$GIT" ] && [ -n "${2:-}" ] && [ -n "${3:-}" ] && [ "$2" != unknown ] && [ "$3" != unknown ] || exit 1
    [ "$2" = "$3" ] && exit 0
    cd "$ROOT" && "$GIT" diff --quiet "$2" "$3" -- "${INPUTS[@]}" 2> /dev/null \
               && "$GIT" diff --quiet "$2" "$3" -- "${INPUTS2[@]}" 2> /dev/null ;;
  state)
    [ -n "$GIT" ] || { echo "unknown 1 unknown"; exit 0; }
    cd "$ROOT" || { echo "unknown 1 unknown"; exit 0; }
    c="$("$GIT" rev-parse HEAD 2> /dev/null)" || { echo "unknown 1 unknown"; exit 0; }
    b="$("$GIT" symbolic-ref --short -q HEAD 2> /dev/null)" || b=detached
    d=0
    [ -z "$("$GIT" status --porcelain --untracked-files=no -- "${INPUTS[@]}" 2> /dev/null)" ] || d=1
    [ -z "$("$GIT" status --porcelain --untracked-files=no -- "${INPUTS2[@]}" 2> /dev/null)" ] || d=1
    [ -z "$("$GIT" status --porcelain --untracked-files=all -- "${NEW[@]}" 2> /dev/null)" ] || d=1
    echo "$c $d $b" ;;
  *) sed -n '2,40p' "$0"; exit 2 ;;
esac
