#!/usr/bin/env bash
# =====================================================================
# export_macro.sh -- hand-off views of the ADC analog macro for the digital
# (Innovus) flow. One set per placement variant (see afe_lay.il):
#   sar_afe    analog inputs on the left edge   (macro at the chip's bottom-left)
#   sar_afe_r  analog inputs on the right edge  (bottom-right)
#   sar_afe_b  analog inputs on the bottom edge (bottom, mid-chip)
#
#   CELL.gds   stream of the layout; every subcell renamed CELL__<name> so
#              nothing collides with the standard-cell/SRAM/IO GDS (or with
#              another variant)
#              ; then the layout-rule rectangles of the macro's own top
#              cell, if macro_rule_shapes.py lists any for the cell
#   CELL.lef   CLASS BLOCK abstract: pins, OBS on li1..met5, antenna areas
#              (gate and diffusion per pin, and the macro's own metal and cut
#              area on each pin per layer, traced from the GDS by antenna.py)
#   CELL__<corner>.lib  timing/capacitance model per corner of the digital
#              flow's MMMC (ss_100C_1v60 tt_025C_1v80 tt_100C_1v80 ff_100C_1v95)
#   CELL.v     port declaration (black box)
#   CELL.cdl   LVS source netlist, subcells renamed as in the GDS
#
# Usage:  ./export_macro.sh [--cell CELL]... [OUTDIR]
#         (default: all three cells, into <repo>/ASIC_ours/macros/sar_afe)
#         AFE_NAME=sar_afe_hv ./export_macro.sh --cell sar_afe_hv
#         (the macro on the high-voltage switch: afe_lay.il; its views go to
#         <repo>/ASIC_ours/macros/sar_afe_hv, its netlists are sar_afe_hv's)
#
# Run each cell's sign-off first; this script uses their outputs:
#   ../run_lvs.sh sar_adc CELL --blackbox sarcta__C0  (CDL)
#   ../run_pex.sh sar_adc sar_afe --gnd vssa --filter-source "C (CP)"
#       (wire C, optional; the variants are sar_afe mirrored/rotated, so its
#       extraction gives their pin capacitances too)
# Env overrides: SKY130, CDSLIB (default ../../cds.lib), LVSROOT (default
# ../runs/lvs), PEXROOT (../runs/pex), EXPORTROOT (../runs/export), SCH (the
# Spectre netlist of sar_afe's schematic: default the extraction run's
# sar_afe.sch.scs, else the AMS flow's copy).
# The supplies are named in one place, the table at the top of
# export_macro.py; the export stops if the layout's pins, or the ports of a
# netlist it reads, do not fit it.
# Needs virtuoso, strmout, klayout and python3 on PATH (the Cadence box).
# =====================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PV="$(cd "$SCRIPT_DIR/.." && pwd)"
REPO="$(cd "$PV/../../.." && pwd)"
SKY130="${SKY130:-/opt/pdk/cadence_SKY130/sky130_release_0.1.0}"
SKY130="${SKY130%/}"
CDSLIB="${CDSLIB:-$PV/../cds.lib}"
LVSROOT="${LVSROOT:-$PV/runs/lvs}"
PEXROOT="${PEXROOT:-$PV/runs/pex}"
EXPORTROOT="${EXPORTROOT:-$PV/runs/export}"
LAYERMAP="$SKY130/libs/sky130_fd_pr_main/sky130_fd_pr_main.layermap"
# the macro's base name: its netlists and the default cells and output dir
BASE="${AFE_NAME:-sar_afe}"
PEX="$PEXROOT/$BASE/$BASE.pex.scs"
# all variants: one circuit. run_pex.sh netlists the schematic next to the
# extraction; the AMS flow keeps a copy, which can be older than the library.
if [ -z "${SCH:-}" ]; then
  SCH="$PEXROOT/$BASE/$BASE.sch.scs"
  [ -f "$SCH" ] || SCH="$REPO/agriculture_soc_main/AMS/spice/$BASE.sch.scs"
fi

die(){ echo "ERROR: $*" >&2; exit 2; }
CELLS=(); OUT=""
while [ $# -gt 0 ]; do
  case "$1" in
    --cell) CELLS+=("${2:?}"); shift 2;;
    -*) die "unknown option: $1";;
    *) OUT="$1"; shift;;
  esac
done
[ ${#CELLS[@]} -gt 0 ] || CELLS=("$BASE" "${BASE}_r" "${BASE}_b")
OUT="${OUT:-$REPO/ASIC_ours/macros/$BASE}"

for t in virtuoso strmout klayout python3; do command -v "$t" >/dev/null || die "$t not on PATH"; done
[ -f "$SCH" ] || die "no schematic netlist $SCH (netlist_spectre.sh sar_adc $BASE $SCH)"
PEXOPT=(); if [ -f "$PEX" ]; then PEXOPT=(--pex "$PEX" --pex-top "$BASE"); else echo "WARN: no $PEX; pin capacitances are gate-only"; fi
export LC_ALL="${LC_ALL:-en_US.utf8}" LANG="${LANG:-en_US.utf8}" SKY130
mkdir -p "$OUT"

for CELL in "${CELLS[@]}"; do
  PREFIX="${CELL}__"
  CDL="$LVSROOT/$CELL/$CELL.cdl"
  [ -f "$CDL" ] || die "no LVS run at $(dirname "$CDL") (run_lvs.sh sar_adc $CELL --blackbox sarcta__C0)"
  grep -q "Run Result *: *MATCH" "$(dirname "$CDL")/$CELL.lvsrpt.cls" 2>/dev/null \
    || die "the last LVS run of $CELL did not MATCH"
  RUN="$EXPORTROOT/$CELL"
  rm -rf "$RUN"; mkdir -p "$RUN"; cd "$RUN"
  echo "INCLUDE $(cd "$(dirname "$CDSLIB")" && pwd)/$(basename "$CDSLIB")" > cds.lib
  echo "=== $CELL"

  echo ">>> [1/4] pins and outline (afe_pins.il) ..."
  PINS_CELL="$CELL" PINS_OUT="$RUN/$CELL.pins" virtuoso -nograph -replay "$SCRIPT_DIR/afe_pins.il" -log afe_pins.log > /dev/null 2>&1 || true
  [ -s "$CELL.pins" ] || { grep -h "Error" afe_pins.log | head; die "pin dump failed (see $RUN/afe_pins.log)"; }

  echo ">>> [2/4] GDS (strmout, subcells prefixed $PREFIX) ..."
  strmout -library sar_adc -topCell "$CELL" -view layout -strmFile "$CELL.raw.gds" \
    -layerMap "$LAYERMAP" -case preserve -convertPin geometryAndText \
    -logFile strmout.log -summaryFile strmout.sum > /dev/null 2>&1 \
    || { tail -20 strmout.log; die "strmout failed (see $RUN/strmout.log)"; }
  klayout -b -r "$SCRIPT_DIR/gds_prefix.py" -rd src="$CELL.raw.gds" -rd dst="$CELL.prefixed.gds" \
    -rd top="$CELL" -rd prefix="$PREFIX" | tee gds_prefix.log
  # layout-rule rectangles of the macro's own top cell (macro_rule_shapes.py:
  # the table and the reason are there); a cell without an entry is copied
  # unchanged. Where rectangles were added, the two rules are measured on the
  # result and the export stops if either is still broken.
  python3 "$SCRIPT_DIR/macro_rule_shapes.py" --cell "$CELL" --src "$CELL.prefixed.gds" --dst "$OUT/$CELL.gds" \
    | tee rule_shapes.log
  if grep -q "rectangles" rule_shapes.log; then
    klayout -b -r "$SCRIPT_DIR/macro_rule_check.py" -rd gds="$OUT/$CELL.gds" -rd cell="$CELL" | tee rule_check.log \
      || die "$CELL: a thick-oxide enclosure rule is still broken after macro_rule_shapes.py (see $RUN/rule_check.log)"
  fi

  echo ">>> [3/4] antenna trace of the GDS (antenna.py) ..."
  klayout -b -r "$SCRIPT_DIR/antenna.py" -rd gds="$OUT/$CELL.gds" -rd cell="$CELL" \
    -rd pins="$RUN/$CELL.pins" -rd out="$RUN/$CELL.ant" | tee antenna.log
  [ -s "$CELL.ant" ] || die "antenna trace failed (see $RUN/antenna.log)"

  echo ">>> [4/4] LEF, Liberty, Verilog, CDL ..."
  python3 "$SCRIPT_DIR/export_macro.py" --cell "$CELL" --pins "$CELL.pins" --ant "$CELL.ant" \
    --sch "$SCH" --sch-top "$BASE" ${PEXOPT[@]+"${PEXOPT[@]}"} \
    --cdl "$CDL" --prefix "$PREFIX" --out "$OUT" | tee export.log
  ( cd "$OUT" && md5sum "$CELL".{gds,lef,v,cdl} "$CELL"__*.lib > "$RUN/md5.txt" )
  echo "    wrote $OUT: $(cd "$OUT" && ls "$CELL".* "$CELL"__*.lib | tr "\n" " ")"
done

echo "=== the views against each other and the supply table (check_views.py)"
klayout -b -r "$SCRIPT_DIR/check_views.py" -rd dir="$OUT" -rd cells="${CELLS[*]}" \
  || die "the hand-off views in $OUT disagree (see above)"
