#!/usr/bin/env bash
# =====================================================================
# git_state.sh -- which commit is this checkout at, and are the inputs of the
# build as committed? One place for the flow (../Cadence/scripts/setup_env.sh,
# run_flow.sh, route_drc.tcl) and the stream-out (run_stream_out.sh) to ask.
#
#   git_state.sh              prints "<commit> <dirty> <branch>"
#                               commit  HEAD, or "unknown" (no repository, or no git
#                                       that can read it)
#                               dirty   1 if a tracked INPUT of the build differs
#                                       from HEAD (or the commit is unknown), else 0
#                               branch  the branch name, or "detached"
#   git_state.sh same A B     exit 0 if the build's inputs are the same in commits
#                             A and B (so a database built from A is still the
#                             build of B), 1 if they differ or cannot be compared
#   git_state.sh inputs       prints the path list below
#   git_state.sh git          prints the git program used
#
# The inputs of the build are every tracked file EXCEPT those that no stage of
# run_flow.sh reads:
#   *.md                              documentation
#   signoff/*.sh, signoff/*.py,       what runs AFTER the build, on its database
#   signoff/io_timing.tcl,            (signoff/timing_margins.tcl IS an input: the
#   signoff/hold_whatif.tcl,          flow sources it)
#   signoff/sta_signoff.tcl,
#   signoff/signal_reff.tcl,
#   signoff/ir_drop_analog_reff.tcl,
#   signoff/rom/,                     (the bench of the boot ROM's read-back)
#   signoff/antenna_chip_known*.json, (the whole-chip antenna judge's records of the
#                                     blocks' own items: read by antenna_chip_judge.py
#                                     after the build; a record brought up to date must
#                                     not make a finished build someone else's)
#   signoff/atpg/                     (run_atpg.sh's own inputs: the scan-entry sequence,
#                                     the pin assignment additions, the ignored measures)
#   Cadence/scripts/ir_drop_analog.tcl
#   sim/, cf/                         simulation, the ChipFoundry project files
#   ASIC_ours/Cadence/signoff/        the stream-out, DRC and LVS scripts
#   sw/flashprog.py, sw/mkflashimg.py, the board's host-side tools: the flash programmer, the
#   sw/openocd_openframe.tcl,         flash image maker and the debug probe's procedures with
#   sw/openocd_xip_selftest.tcl       their stand-in test. They run on a host, never in the
#                                     flow (run_flow.sh builds sw/bootrom/ only; no stage or
#                                     flow script names them: 8 Dec, searched)
#   sw/testcodes/                     the firmware tests: programs the simulation runners
#                                     load (the boot ROM, sw/bootrom/, and the headers and
#                                     linker scripts beside it ARE inputs: the ROM image is
#                                     synthesised)
#   agriculture_soc_main/Wrapper/:    the peripheral wrapper's BENCHES and their scripts,
#     Makefile, *_tb.v, *_tb.sv,      not its sources: the file lists name
#     *.sh, equiv/                    adc_apb_wrapper_*.v and sens_apb_split.v, and those,
#                                     with the generator mk_2nd.py, stay inputs (8 Dec,
#                                     build 10's 01_synth.log reads two of them and no
#                                     bench)
#   analog/cadence/pv/                the analog cells' physical verification, extraction
#                                     and macro export scripts: they MAKE the macros' views
#                                     (ASIC_ours/macros/, which are inputs); no stage of the
#                                     flow reads them
#   agriculture_soc_main/ADC/sim/,    the peripheral's simulation models and
#   agriculture_soc_main/ADC/tb/,     benches, its verification and its AMS set-up:
#   agriculture_soc_main/verif/,      no ASIC file list names them (ADC/sim is in
#   agriculture_soc_main/AMS/         accelerator_sim.flist, which only the
#                                     simulation list top_qs.flist includes), no
#                                     flow script reads them, and synthesis read
#                                     none of them (8 Dec, 01_synth.log's read_hdl)
#   nanosoc/system/verif/             the system's coverage code (the covergroups and
#                                     binds the peripheral's coverage runs and benches
#                                     load); no ASIC file list, flow stage or sign-off
#                                     script names it (10 Dec, searched)
#   sw/sensing_adc.h,                 the sensing peripherals' firmware library: C headers that
#   nanosoc/system/testcodes/         only the test programs and a user's firmware include.
#     sensing_driver.h, sensing_ip.h  Nothing built depends on them: the boot ROM, the one
#                                     program the flow builds, includes <stdint.h> and the
#                                     processor's device headers only (its Makefile's include
#                                     path is the device library's), and no file list names
#                                     them. sw/sensing_adc.h IS read by the flow's inputs stage,
#                                     through mk_2nd.py --check, which compares its two
#                                     SENSING_ADC_2ND_KIND lines with the configured macro
#                                     kinds: a check that can stop the flow, not an input of
#                                     what it builds (a commit that changed only those lines
#                                     would count as the same build, and a rebuild of it would
#                                     stop at that check). The RTL names sensing_ip.h in
#                                     comments only. (11 Dec; corrected the same day: the first
#                                     wording said no flow script names the three.) The other
#                                     headers beside the ROM stay inputs
# Anything else counts, on purpose: a file wrongly taken for an input costs a
# rebuild, one wrongly left out would let a changed design pass for the built one.
# Untracked files never count: every build leaves some, and a new source file
# only reaches the build through a tracked file list.
#
# git: a linked worktree (git worktree add) cannot be read by a git older than
# 2.5, and the machine's own git is 1.8.3. $OF_GIT names the program to use;
# otherwise the git on PATH is taken if it is new enough, else the first new
# enough one in a few usual places. Without one the commit is "unknown", and a
# message on stderr says why.
# =====================================================================
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SD/../../.." && pwd)"
INPUTS=( . ':(exclude)*.md'
         ':(exclude)ASIC_ours/openframe/signoff/*.sh' ':(exclude)ASIC_ours/openframe/signoff/*.py'
         ':(exclude)ASIC_ours/openframe/signoff/io_timing.tcl' ':(exclude)ASIC_ours/openframe/signoff/hold_whatif.tcl'
         ':(exclude)ASIC_ours/openframe/signoff/sta_signoff.tcl' ':(exclude)ASIC_ours/openframe/Cadence/scripts/ir_drop_analog.tcl'
         ':(exclude)ASIC_ours/openframe/signoff/signal_reff.tcl' ':(exclude)ASIC_ours/openframe/signoff/ir_drop_analog_reff.tcl'
         ':(exclude)ASIC_ours/openframe/signoff/rom'
         ':(exclude)ASIC_ours/openframe/signoff/antenna_chip_known*.json' ':(exclude)ASIC_ours/openframe/signoff/atpg'
         ':(exclude)ASIC_ours/openframe/sim' ':(exclude)ASIC_ours/openframe/cf'
         ':(exclude)ASIC_ours/Cadence/signoff'
         ':(exclude)ASIC_ours/openframe/sw/testcodes'
         ':(exclude)ASIC_ours/openframe/sw/flashprog.py' ':(exclude)ASIC_ours/openframe/sw/mkflashimg.py'
         ':(exclude)ASIC_ours/openframe/sw/openocd_openframe.tcl' ':(exclude)ASIC_ours/openframe/sw/openocd_xip_selftest.tcl'
         ':(exclude)agriculture_soc_main/Wrapper/Makefile' ':(exclude)agriculture_soc_main/Wrapper/*.sh'
         ':(exclude)agriculture_soc_main/Wrapper/*_tb.v' ':(exclude)agriculture_soc_main/Wrapper/*_tb.sv'
         ':(exclude)agriculture_soc_main/Wrapper/equiv'
         ':(exclude)analog/cadence/pv'
         ':(exclude)agriculture_soc_main/ADC/sim' ':(exclude)agriculture_soc_main/ADC/tb'
         ':(exclude)agriculture_soc_main/verif' ':(exclude)agriculture_soc_main/AMS'
         ':(exclude)nanosoc/system/verif'
         ':(exclude)ASIC_ours/openframe/sw/sensing_adc.h'
         ':(exclude)nanosoc/system/testcodes/sensing_driver.h' ':(exclude)nanosoc/system/testcodes/sensing_ip.h' )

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
    [ -n "$GIT" ] || echo "git_state.sh: no git of version 2.5 or later found (on PATH: $(git --version 2>/dev/null || echo none)); an older one cannot read a linked worktree. Set OF_GIT to a newer git." >&2
fi

case "${1:-state}" in
  git)    [ -n "$GIT" ] && echo "$GIT"; [ -n "$GIT" ] ;;
  inputs) printf '%s\n' "${INPUTS[@]}" ;;
  same)
    [ -n "$GIT" ] && [ -n "${2:-}" ] && [ -n "${3:-}" ] && [ "$2" != unknown ] && [ "$3" != unknown ] || exit 1
    [ "$2" = "$3" ] && exit 0
    cd "$ROOT" && "$GIT" diff --quiet "$2" "$3" -- "${INPUTS[@]}" 2> /dev/null ;;
  state)
    [ -n "$GIT" ] || { echo "unknown 1 unknown"; exit 0; }
    cd "$ROOT" || { echo "unknown 1 unknown"; exit 0; }
    c="$("$GIT" rev-parse HEAD 2> /dev/null)" || { echo "unknown 1 unknown"; exit 0; }
    b="$("$GIT" symbolic-ref --short -q HEAD 2> /dev/null)" || b=detached
    if [ -z "$("$GIT" status --porcelain --untracked-files=no -- "${INPUTS[@]}" 2> /dev/null)" ]; then d=0; else d=1; fi
    echo "$c $d $b" ;;
  *) sed -n '2,20p' "$0"; exit 2 ;;
esac
