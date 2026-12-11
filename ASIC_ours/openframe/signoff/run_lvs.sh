#!/usr/bin/env bash
# =====================================================================
# run_lvs.sh -- Pegasus LVS of the OpenFrame wrapper: the merged GDS against
# the Innovus netlist, with the chip flow's script
# (../../Cadence/signoff/run_chip_lvs.sh) and the wrapper's supplies.
#
# Usage: ./run_lvs.sh <stream_dir> <out_dir> [run_chip_lvs.sh options]
#   <stream_dir>  output of run_stream_out.sh (openframe_project_wrapper.gds, .pg.v)
#   <out_dir>     new directory; <out_dir>.in holds the two generated inputs
#
# What differs from the chip:
#   - Supplies are the frame's (vccd1/vssd1 core; vccd2/vssd2 for the ADC macros'
#     vdda/vssa; the macros' vref is on the net of pad 15's analog_noesd_io[15] or
#     analog_io[15], as config.tcl's adc_vref_pin says; with config.tcl's adc_vref2 the
#     second sensing peripheral's two on pad 14's pin of the same kind: a net of its
#     own, which the port-tie check (lvs_port_ties.py) would show joined to pad 15's
#     if the layout joined them, and check_macro_supplies.py judges per placement).
#   - The ADC macros are whatever config.tcl's adc_macros names (sar_macro,
#     sar_macro_hv and their mirrored _r variants; sar_afe on older layouts):
#     black boxes by their pins, or with --bb-default --full adc each at transistor
#     level from its own CDL (every macro's subcells are named <macro>__<cell>, so
#     the kinds do not clash). The macros' vssa must be one net in METAL (the
#     substrate is one region): a full comparison of two macros whose grounds are
#     apart reports a stamping conflict. With --full adc the comparison runs on a
#     copy of the GDS with the PDK's substrate-isolation marker (areaid.st, 81/53)
#     over each macro (lvs_isolate_macros.py): the chip's other ground, vssd1, has
#     taps in the same substrate, and without the marker both grounds stamp it and
#     every macro cell gets an extra pin (build 2 of 8 Dec). The copy is for LVS
#     only; the submitted GDS has no such marker.
#   - "Run Result : MATCH" does not say whether the extraction joined two nets through
#     a well or the substrate: lvs_stamping.py reads the run's summary for that after
#     every run (LVS_STAMPING: PASS: no stamping conflict; none is known on this chip)
#     and this script fails on one. LVS_ISOLATE_ARGS="-rd control_skip=0" is the
#     control of that judge: the full run with ONE macro left without its substrate cut.
#   - Each frame supply has several pins on the wrapper's edge, joined outside
#     it by the frame, so texts of one supply name are one net here
#     (virtual_connect -name). The core grid itself carries no text: it gets
#     its name only through the metal from a frame pin, so a pin that does not
#     reach the grid still shows up as a mismatch.
#   - vccd1_connection / vssd1_connection are layout-only blocks (metal from the
#     frame pins to the core ring): empty subcircuits in the source, and their
#     layout is extracted like any other metal.
# This is our own sign-off LVS. ChipFoundry's precheck runs its own
# (Magic + netgen) from lvs/openframe_project_wrapper/lvs_config.json.
#
# After the comparison, check_macro_supplies.py reads from the EXTRACTED layout
# netlist (<out_dir>/openframe_project_wrapper.spi) which net each supply pin of
# every ADC macro is on. A macro is a black box here, and the netlist comes from
# the same database as the layout, so a supply pin left open, on a tie cell or
# on the wrong rail is the same on both sides and compares as MATCH. Exit status
# 0 only if the comparison says MATCH and that check passes. MACRO_SUPPLY_ARGS
# adds options to it (e.g. --expect). With --full adc (or its older name --full
# sar_afe) the macros are not black boxes and the check is not run (it says so).
# =====================================================================
set -uo pipefail
SD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 2 ] || { sed -n '2,33p' "$0"; exit 2; }
ST="$(cd "$1" && pwd)" || exit 2
OUT="$2"; shift 2
TOP=openframe_project_wrapper
IN="$OUT.in"; mkdir -p "$IN"; IN="$(cd "$IN" && pwd)"

POWER="vccd1 vdda1 vccd vccd2 vdda vdda2 vddio"
GROUND="vssd1 vssa1 vssd vssd2 vssa vssa2 vssio"

cat > "$IN/openframe_extra.cdl" <<'EOF'
* layout-only blocks of the OpenFrame template: no pins, no devices
.SUBCKT vccd1_connection
.ENDS
.SUBCKT vssd1_connection
.ENDS
EOF
cat > "$IN/openframe_extra.pvl" <<EOF
schematic_path "$IN/openframe_extra.cdl" cdl
// the frame joins the pins of one supply outside the wrapper
virtual_connect -name $POWER $GROUND
EOF

# the memory blocks are black boxes (as the OpenRAM macro was): pins from their
# LEFs, by OF_MEM as in ../Cadence/scripts/config.tcl
case "${OF_MEM:-prebuilt}" in
  prebuilt)   # (the 512-word block's LEF from its own directory when the build has the
              # released block: config.tcl's of_dffram512, dffram512.sh)
              # Which one: the stream-out's record of the block it merged (dffram512.txt,
              # from the database), so that the pins are those of the layout's block
              if [ -s "$ST/dffram512.txt" ]; then
                  R512="$(cat "$ST/dffram512.txt")"
                  [ -z "${OF_DFFRAM512:-}" ] || [ "$OF_DFFRAM512" = "$R512" ] || { echo "run_lvs.sh: OF_DFFRAM512=$OF_DFFRAM512, the stream-out merged the $R512 DFFRAM512x32 ($ST/dffram512.txt)"; exit 2; }
                  export OF_DFFRAM512="$R512"
              fi
              D512="$("$SD/dffram512.sh" dir)" || exit 2
              echo "run_lvs.sh: DFFRAM512x32's pins from the $("$SD/dffram512.sh" which) block's LEF ($D512/layout/lef)"
              [ -f "$D512/layout/lef/DFFRAM512x32.lef" ] || { echo "no $D512/layout/lef/DFFRAM512x32.lef (../fetch_dffram.sh; DFFRAM512_ROOT)"; exit 2; }
              MEMLEF="$(ls "${DFFRAM_ROOT:-$SD/../ip/OL-DFFRAM}"/layout/lef/*.lef 2>/dev/null \
                        | sed "s|^.*/DFFRAM512x32\.lef\$|$D512/layout/lef/DFFRAM512x32.lef|" | paste -s -d:)" ;;
  compiler_*) MEMROOT="${DFFRAM_COMPILER_ROOT:-$SD/../ip/DFFRAM_${OF_MEM#compiler_}}"
              MEMLEF="$MEMROOT/RAM1024/lef/RAM1024.lef:$MEMROOT/RAM512/lef/RAM512.lef" ;;
  *) echo "OF_MEM is '${OF_MEM}'"; exit 2 ;;
esac
export LVS_EXTRA_LEF="$MEMLEF"

# --full adc: the GDS copy with the macros' substrate isolated (see the header)
LVS_GDS="$ST/$TOP.gds"
case " $* " in
  *" --full sar_afe "*|*" --full adc "*)
    klayout -b -r "$SD/lvs_isolate_macros.py" -rd gds="$ST/$TOP.gds" -rd out="$IN/$TOP.lvs.gds" -rd top="$TOP" ${LVS_ISOLATE_ARGS:-} \
        || { echo "lvs_isolate_macros.py failed"; exit 2; }
    LVS_GDS="$IN/$TOP.lvs.gds" ;;
esac

# PGNETS=- : keep every supply text (no thinning to one per net)
PGNETS=- LVS_SUPPLY0=vssd1 LVS_SUPPLY1=vccd1 \
LVS_POWER_NAMES="$POWER" LVS_GROUND_NAMES="$GROUND" \
"$SD/../../Cadence/signoff/run_chip_lvs.sh" "$LVS_GDS" "$ST/$TOP.pg.v" "$TOP" "$OUT" \
     --deck-extra "$IN/openframe_extra.pvl" "$@"
LVS_RC=$?

# the macros' supply pins, from the layout side alone (see the header)
echo "=== ADC macro supplies in the extracted layout (check_macro_supplies.py); LVS exit status was $LVS_RC"
case " $* " in
  *" --full sar_afe "*|*" --full adc "*)
    echo "NOT CHECKED: --full adc, the macros are not black boxes in this run"; SUP_RC=0 ;;
  *)
    if [ -f "$OUT/$TOP.spi" ]; then
        python3 "$SD/check_macro_supplies.py" ${MACRO_SUPPLY_ARGS:-} "$OUT/$TOP.spi"; SUP_RC=$?
    else
        echo "RESULT FAIL: no $OUT/$TOP.spi (the extraction did not finish)"; SUP_RC=1
    fi ;;
esac
# what the comparison does not show: two nets joined through a well or the substrate
echo "=== stamping conflicts of the extraction (lvs_stamping.py)"
python3 "$SD/lvs_stamping.py" "$OUT"; STAMP_RC=$?
[ "$LVS_RC" -eq 0 ] && [ "$SUP_RC" -eq 0 ] && [ "$STAMP_RC" -eq 0 ]
