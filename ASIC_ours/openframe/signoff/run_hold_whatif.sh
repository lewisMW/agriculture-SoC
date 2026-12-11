#!/usr/bin/env bash
# =====================================================================
# run_hold_whatif.sh -- re-time a routed database of the OpenFrame wrapper
# with the sign-off margins, without changing it (hold_whatif.tcl): how do hold
# and setup look with every clock propagated, five hold views, the memory
# blocks' extracted models, the constraints' own clock uncertainties (read from constraints.sdc; 0.5 ns for hold at the memories)
# and 5 % derates?
#
# Usage: ./run_hold_whatif.sh <run_dir> [<routed_db_dir>] [VAR=value ...]
#   <routed_db_dir> defaults to ../Cadence/scripts/openframe_project_wrapper_signoff
#   VAR=value       RC_SENS=1    also time with wire resistance at 0.8 and 1.2 times
#                   CPUS=8
#                   ADC_COUNT=<n>  the ADC macros expected (default: the configuration's,
#                                adc_macros.py count): the step that sets the 15 ns limit
#                                to every macro's 27 control pins fails on another number
#                   ADC_STEP_ONLY=1  only that step and its per-macro report (minutes)
#                   "COLD_LIBS=<files>" "SLOWCOLD_LIBS=<files>"   the library files of
#                                the ff -40 C and ss -40 C views, for a database that
#                                has no such views and was not built with the
#                                prebuilt memory blocks (see below)
# Environment
#   DFFRAM_ROOT             the prebuilt memory blocks, if not in ../ip/OL-DFFRAM
#   DFFRAM512_ROOT          the shuttle's released 512-word block, when config.tcl's
#                           of_dffram512 is release (dffram512.sh: default beside the
#                           former)
#   OF_DFFRAM_ETM           auto (default), 0 or 1: the two small blocks' extracted
#                           models (timing/pt-etm, ../fetch_dffram.sh gets them), as
#                           in the .mmmc
#   ADC_MACROS              the ADC macros of the database, space-separated, one per
#                           instance, if not config.tcl's adc_macros (adc_macros.py);
#                           each macro's libraries are its <macro>__<corner>.lib
#                           under ../../macros/*/. For an old database give the
#                           macros it was built with (e.g. ADC_MACROS=sar_afe)
#   SAR_AFE_DIR             with ADC_MACROS=sar_afe: that macro's library directory,
#                           if not ../../macros/sar_afe (its pins have changed since)
#   SC_LIB_DIR              the standard-cell libraries, if not those of the PDK
#                           that ../Cadence/scripts/config.tcl names
#   OF_QRC_TECH             an extraction technology file to try, as a last step
#                           (the Cadence SKY130 PDK's is known not to work)
#   HOLD_WHATIF_DRY=1       check the inputs, print the command, start nothing
#
# For a database of the flow before the margins (two hold views) the two -40 C
# views are made here from the files the .mmmc now names, and, if the extracted
# memory models are there, the three old views are switched to them as a step
# of its own. hold_whatif.tcl says what that means for clock latencies and which
# columns of the summary to believe.
#
# Everything is written under <run_dir>; the database is only read. Nothing in
# the checkout is touched: the flow's setup_env.sh is not sourced, so Innovus and
# the licence come from the caller's environment (CDS_LIC_FILE or
# LM_LICENSE_FILE), and Innovus from where setup_env.sh says if it is not on
# PATH. About 10 minutes (the first version took 27, most of it after an
# extraction step that could not work); 5 more with RC_SENS=1.
#
# Prints <run_dir>/summary.txt. Exit status: 0 the re-timing finished and every step
# ran; 1 it finished but a step failed (the summary's "# STEP FAILED" lines: that
# step's numbers are missing, so it proves nothing); 2 it did not finish.
# =====================================================================
set -uo pipefail
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 1 ] || { sed -n '2,45p' "$0"; exit 2; }
abs () { case "$1" in /*) echo "$1" ;; *) echo "$PWD/$1" ;; esac; }
OUT="$(abs "$1")"; shift
DB="$SD/../Cadence/scripts/openframe_project_wrapper_signoff"
if [ $# -ge 1 ] && [[ "$1" != *=* ]]; then DB="$1"; shift; fi
[ -d "$DB" ] || { echo "no routed database $DB"; exit 2; }
DB="$(cd "$DB" && pwd)"

# Innovus: the caller's, else from where the flow's setup_env.sh says the tools are
# (its PATH line only; the script itself is not sourced, it writes in the checkout)
command -v innovus > /dev/null 2>&1 || eval "$(grep -m1 '^export PATH=.*cadence' "$SD/../Cadence/scripts/setup_env.sh")"
command -v innovus > /dev/null 2>&1 || { echo "innovus is not on PATH"; exit 2; }
[ -n "${CDS_LIC_FILE:-}${LM_LICENSE_FILE:-}" ] || { echo "set CDS_LIC_FILE to the Cadence licence server (port@host) first"; exit 2; }
if [ -n "${OF_QRC_TECH:-}" ] && [ "$OF_QRC_TECH" != none ] && [ ! -f "$OF_QRC_TECH" ]; then
    echo "OF_QRC_TECH names no file: $OF_QRC_TECH"; exit 2
fi

# The library files of the five library sets, as openframe_project_wrapper.mmmc
# names them for the prebuilt memory blocks: slow and slowcold (ss, max wires),
# typical (tt, nominal wires), fast (ff -40 C, min wires), cold (ff -40 C, max
# wires); the two small blocks from timing/pt-etm if it is there.
PDK="$(sed -n 's/^set sky130_open_dir  *//p' "$SD/../Cadence/scripts/config.tcl" | head -1)"
SC="${SC_LIB_DIR:-$PDK/libs.ref/sky130_fd_sc_hd/lib}"
MEM="${DFFRAM_ROOT:-$SD/../ip/OL-DFFRAM}"
# the ADC macros' library files at a corner: afe <corner>, every distinct macro once
afe () {
    local m f
    for m in $(ADC_MACROS="${ADC_MACROS:-}" python3 "$SD/adc_macros.py" kinds | awk '{print $1}'); do
        if [ "$m" = sar_afe ] && [ -n "${SAR_AFE_DIR:-}" ]; then f="$SAR_AFE_DIR/sar_afe__$1.lib"
        else f="$(dirname "$(ADC_MACROS="$m" python3 "$SD/adc_macros.py" files .lef)")/${m}__$1.lib"; fi
        echo -n " $f"
    done
}
ETM="${OF_DFFRAM_ETM:-auto}"; USE_ETM=0
if [ "$ETM" != 0 ] && [ -f "$MEM/timing/pt-etm/DFFRAM256x32/ss/DFFRAM256x32.max.lib" ] && [ -f "$MEM/timing/pt-etm/DFFRAM128x32/ss/DFFRAM128x32.max.lib" ]; then USE_ETM=1; fi
if [ "$ETM" = 1 ] && [ "$USE_ETM" = 0 ]; then echo "OF_DFFRAM_ETM=1 and no extracted models under $MEM/timing/pt-etm (run ../fetch_dffram.sh again)"; exit 2; fi
small () {   # small <block> <ss|tt|ff> <min|nom|max>: the block's file for a corner and wire corner
    if [ "$USE_ETM" = 1 ]; then echo "$MEM/timing/pt-etm/$1/$2/$1.$3.lib"
    else case "$2" in ss) echo "$MEM/timing/lib/$3/$1.Slowest.lib" ;; tt) echo "$MEM/timing/lib/$3/$1.Typical.lib" ;; ff) echo "$MEM/timing/lib/$3/$1.Fastest.lib" ;; esac; fi
}
# the 512-word block: the repository's has one library per corner by the corner's name;
# the shuttle's released one (config.tcl's of_dffram512 release; dffram512.sh says which
# and where) has the two kinds the small blocks have. Which one: what the DATABASE was
# built with (build_config.py reads the database's own LEF), not what this tree's
# config.tcl says; no fall-back if its views are not found.
K512="$(python3 "$SD/build_config.py" dffram512 --db "$DB" --other-build)" || { echo "$K512"; exit 2; }
[ "$K512" = none ] || export OF_DFFRAM512="$K512"
W512="$("$SD/dffram512.sh" which)" || exit 2
D512="$("$SD/dffram512.sh" dir)" || exit 2
echo "DFFRAM512x32: the $W512 block's libraries, from $D512"
big () {   # big <the repository block's corner name> <ss|tt|ff> <min|nom|max>
    if [ "$W512" != release ]; then echo "$MEM/timing/lib/$1/DFFRAM512x32__$1.lib"
    elif [ "$USE_ETM" = 1 ]; then echo "$D512/timing/pt-etm/DFFRAM512x32/$2/DFFRAM512x32.$3.lib"
    else case "$2" in ss) echo "$D512/timing/lib/$3/DFFRAM512x32.Slowest.lib" ;; tt) echo "$D512/timing/lib/$3/DFFRAM512x32.Typical.lib" ;; ff) echo "$D512/timing/lib/$3/DFFRAM512x32.Fastest.lib" ;; esac; fi
}
SLOW="$SC/sky130_fd_sc_hd__ss_100C_1v60.lib $(big max_ss_100C_1v60 ss max) $(small DFFRAM256x32 ss max) $(small DFFRAM128x32 ss max) $(afe ss_100C_1v60)"
SLOWCOLD="$SC/sky130_fd_sc_hd__ss_n40C_1v60.lib $(big max_ss_100C_1v60 ss max) $(small DFFRAM256x32 ss max) $(small DFFRAM128x32 ss max) $(afe ss_100C_1v60)"
TYPICAL="$SC/sky130_fd_sc_hd__tt_100C_1v80.lib $(big nom_tt_025C_1v80 tt nom) $(small DFFRAM256x32 tt nom) $(small DFFRAM128x32 tt nom) $(afe tt_100C_1v80)"
FAST="$SC/sky130_fd_sc_hd__ff_100C_1v95.lib $(big min_ff_n40C_1v95 ff min) $(small DFFRAM256x32 ff min) $(small DFFRAM128x32 ff min) $(afe ff_100C_1v95)"
COLD="$SC/sky130_fd_sc_hd__ff_n40C_1v95.lib $(big max_ff_n40C_1v95 ff max) $(small DFFRAM256x32 ff max) $(small DFFRAM128x32 ff max) $(afe ff_100C_1v95)"

EXEC=""; GIVEN_LIBS=0
for a in "$@"; do
    [[ "$a" == *=* ]] || { echo "not VAR=value: $a"; exit 2; }
    case "${a%%=*}" in COLD_LIBS|SLOWCOLD_LIBS) GIVEN_LIBS=1 ;; esac
    EXEC="$EXEC; set ${a%%=*} {${a#*=}}"
done
if [ "$GIVEN_LIBS" = 0 ]; then
    MISSING=0
    for f in $SLOW $SLOWCOLD $TYPICAL $FAST $COLD; do [ -f "$f" ] || { echo "no library file $f"; MISSING=1; }; done
    if [ "$MISSING" = 1 ]; then
        echo "The views cannot be made. Set DFFRAM_ROOT, SAR_AFE_DIR or SC_LIB_DIR, or give"
        echo "COLD_LIBS=... and SLOWCOLD_LIBS=... (a database that already has the views needs neither:"
        echo "pass COLD_LIBS= SLOWCOLD_LIBS= to skip this check)."
        exit 2
    fi
    EXEC="$EXEC; set COLD_LIBS {$COLD}; set SLOWCOLD_LIBS {$SLOWCOLD}"
    # with the extracted models: the three old library sets again, for the step that swaps them in
    [ "$USE_ETM" = 1 ] && EXEC="$EXEC; set SLOW_LIBS {$SLOW}; set TYPICAL_LIBS {$TYPICAL}; set FAST_LIBS {$FAST}"
fi

if [ "${HOLD_WHATIF_DRY:-0}" = 1 ]; then
    echo "all inputs found (the small memory blocks' models: $([ "$USE_ETM" = 1 ] && echo "extracted, timing/pt-etm" || echo "scalar libraries, timing/lib")); would run, in $OUT/work:"
    echo "  innovus -stylus -no_gui -batch -execute \"set DB {$DB}; set OUT {$OUT}; set SIGNOFF_DIR {$SD}$EXEC\" -files $SD/hold_whatif.tcl"
    exit 0
fi
mkdir -p "$OUT/work"; OUT="$(cd "$OUT" && pwd)"
rm -f "$OUT/HOLD_WHATIF_DONE"
# the ADC macros the configuration has, for the control pins' step (ADC_COUNT=<n> as an argument overrides)
case "$EXEC" in *"set ADC_COUNT {"*) ;; *) EXEC="$EXEC; set ADC_COUNT {$(ADC_MACROS="${ADC_MACROS:-}" python3 "$SD/adc_macros.py" count)}" ;; esac
EXEC="set DB {$DB}; set OUT {$OUT}; set SIGNOFF_DIR {$SD}$EXEC"
echo "=== re-timing $DB -> $OUT  ($(date '+%F %T'))"
cd "$OUT/work" || exit 2
T0=$(date +%s)
innovus -stylus -no_gui -batch -execute "$EXEC" -files "$SD/hold_whatif.tcl" < /dev/null > "$OUT/hold_whatif.log" 2>&1
echo "    innovus exit $? after $(( $(date +%s) - T0 )) s (log: $OUT/hold_whatif.log)"
if grep -a -q "Fail to find any .* license\|LMF-10096" "$OUT/hold_whatif.log"; then echo "licence failure; retry later"; exit 2; fi
[ -f "$OUT/summary.txt" ] && cat "$OUT/summary.txt"
if [ ! -f "$OUT/HOLD_WHATIF_DONE" ]; then
    echo "the re-timing did not finish: see $OUT/hold_whatif.log"
    grep -a -E "^HOLD_WHATIF_ERROR|^\*\*ERROR" "$OUT/hold_whatif.log" | grep -v TECHLIB-1204 | tail -5
    exit 2
fi
if grep -q "STEP FAILED" "$OUT/summary.txt" 2>/dev/null; then
    echo "a step of the re-timing failed: $(grep -c 'STEP FAILED' "$OUT/summary.txt") of them (see the summary)"
    exit 1
fi
exit 0
