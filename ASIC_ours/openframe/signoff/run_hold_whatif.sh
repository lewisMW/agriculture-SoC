#!/usr/bin/env bash
# =====================================================================
# run_hold_whatif.sh -- re-time a routed database of the OpenFrame wrapper
# with the sign-off margins, without changing it (hold_whatif.tcl): how do hold
# and setup look with five hold views, 0.1 ns of clock uncertainty, 5 % derates
# and wires extracted with the PDK's extraction technology file?
#
# Usage: ./run_hold_whatif.sh <run_dir> [<routed_db_dir>] [VAR=value ...]
#   <routed_db_dir> defaults to ../Cadence/scripts/openframe_project_wrapper_signoff
#   VAR=value       RC_SENS=1    also time with wire resistance at 0.8 and 1.2 times
#                   CPUS=8
#                   "COLD_LIBS=<files>" "SLOWCOLD_LIBS=<files>"   the library files of
#                                the ff -40 C and ss -40 C views, for a database that
#                                has no such views and was not built with the
#                                prebuilt memory blocks (see below)
# Environment
#   SKY130 or OF_QRC_TECH   where the extraction technology file is, as for the flow
#   OF_EXTRACT_EFFORT       high (default; falls back to medium by itself) or medium
#   DFFRAM_ROOT             the prebuilt memory blocks, if not in ../ip/OL-DFFRAM
#   SAR_AFE_DIR             the ADC macro's libraries, if not ../../macros/sar_afe
#   SC_LIB_DIR              the standard-cell libraries, if not those of the PDK
#                           that ../Cadence/scripts/config.tcl names
#   HOLD_WHATIF_DRY=1       check the inputs, print the command, start nothing
#
# For a database of the flow before the margins (two hold views) the two -40 C
# views are made here from the files the .mmmc now names: the standard cells'
# ff_n40C_1v95 and ss_n40C_1v60 libraries, the memories' max-wire files of the
# fast and slow corners, the ADC macro's ff and ss files.
#
# Everything is written under <run_dir>; the database is only read. Nothing in
# the checkout is touched: the flow's setup_env.sh is not sourced, so Innovus and
# the licence come from the caller's environment (CDS_LIC_FILE or
# LM_LICENSE_FILE), and Innovus from the usual place if it is not on PATH.
# About 15 minutes; 25 with RC_SENS=1.
#
# Prints <run_dir>/summary.txt. Exit status: 0 the re-timing finished, with the
# extraction step; 1 it finished but the extraction with the technology file did
# not run (the summary says why; the steps before it are still good); 2 it did
# not finish.
# =====================================================================
set -uo pipefail
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 1 ] || { sed -n '2,36p' "$0"; exit 2; }
OUT="$1"; shift
DB="$SD/../Cadence/scripts/openframe_project_wrapper_signoff"
if [ $# -ge 1 ] && [[ "$1" != *=* ]]; then DB="$1"; shift; fi
[ -d "$DB" ] || { echo "no routed database $DB"; exit 2; }
DB="$(cd "$DB" && pwd)"

# Innovus: the caller's, else from where the flow's setup_env.sh says the tools are
# (its PATH line only; the script itself is not sourced, it writes in the checkout)
command -v innovus > /dev/null 2>&1 || eval "$(grep -m1 '^export PATH=.*cadence' "$SD/../Cadence/scripts/setup_env.sh")"
command -v innovus > /dev/null 2>&1 || { echo "innovus is not on PATH"; exit 2; }
[ -n "${CDS_LIC_FILE:-}${LM_LICENSE_FILE:-}" ] || { echo "set CDS_LIC_FILE to the Cadence licence server (port@host) first"; exit 2; }
if [ "${OF_QRC_TECH:-}" != none ]; then
    QRC="${OF_QRC_TECH:-${SKY130:+$SKY130/quantus/extraction/typical/qrcTechFile}}"
    [ -n "$QRC" ] && [ -f "$QRC" ] || { echo "no extraction technology file (${QRC:-SKY130 and OF_QRC_TECH are not set})"; exit 2; }
fi

# the library files of the two -40 C views, as openframe_project_wrapper.mmmc names
# them for the prebuilt memory blocks
PDK="$(sed -n 's/^set sky130_open_dir  *//p' "$SD/../Cadence/scripts/config.tcl" | head -1)"
SC="${SC_LIB_DIR:-$PDK/libs.ref/sky130_fd_sc_hd/lib}"
MEM="${DFFRAM_ROOT:-$SD/../ip/OL-DFFRAM}"
AFE="${SAR_AFE_DIR:-$SD/../../macros/sar_afe}"
COLD="$SC/sky130_fd_sc_hd__ff_n40C_1v95.lib $MEM/timing/lib/max_ff_n40C_1v95/DFFRAM512x32__max_ff_n40C_1v95.lib $MEM/timing/lib/max/DFFRAM256x32.Fastest.lib $MEM/timing/lib/max/DFFRAM128x32.Fastest.lib $AFE/sar_afe__ff_100C_1v95.lib"
SLOWCOLD="$SC/sky130_fd_sc_hd__ss_n40C_1v60.lib $MEM/timing/lib/max_ss_100C_1v60/DFFRAM512x32__max_ss_100C_1v60.lib $MEM/timing/lib/max/DFFRAM256x32.Slowest.lib $MEM/timing/lib/max/DFFRAM128x32.Slowest.lib $AFE/sar_afe__ss_100C_1v60.lib"

EXEC=""; GIVEN_LIBS=0
for a in "$@"; do
    [[ "$a" == *=* ]] || { echo "not VAR=value: $a"; exit 2; }
    case "${a%%=*}" in COLD_LIBS|SLOWCOLD_LIBS) GIVEN_LIBS=1 ;; esac
    EXEC="$EXEC; set ${a%%=*} {${a#*=}}"
done
if [ "$GIVEN_LIBS" = 0 ]; then
    MISSING=0
    for f in $COLD $SLOWCOLD; do [ -f "$f" ] || { echo "no library file $f"; MISSING=1; }; done
    if [ "$MISSING" = 1 ]; then
        echo "The -40 C views cannot be made. Set DFFRAM_ROOT, SAR_AFE_DIR or SC_LIB_DIR, or give"
        echo "COLD_LIBS=... and SLOWCOLD_LIBS=... (a database that already has the views needs neither:"
        echo "pass COLD_LIBS= SLOWCOLD_LIBS= to skip this check)."
        exit 2
    fi
    EXEC="$EXEC; set COLD_LIBS {$COLD}; set SLOWCOLD_LIBS {$SLOWCOLD}"
fi

if [ "${HOLD_WHATIF_DRY:-0}" = 1 ]; then
    echo "all inputs found; would run, in $OUT/work:"
    echo "  innovus -stylus -no_gui -batch -execute \"set DB {$DB}; set OUT {$OUT}; set SIGNOFF_DIR {$SD}$EXEC\" -files $SD/hold_whatif.tcl"
    exit 0
fi
mkdir -p "$OUT/work"; OUT="$(cd "$OUT" && pwd)"
rm -f "$OUT/HOLD_WHATIF_DONE"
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
grep -q "final=extraction" "$OUT/HOLD_WHATIF_DONE" || { echo "finished, but WITHOUT the extraction step"; exit 1; }
exit 0
