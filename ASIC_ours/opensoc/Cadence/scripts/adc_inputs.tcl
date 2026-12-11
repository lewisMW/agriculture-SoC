# Used unchanged from the present design (ASIC_ours/openframe/Cadence/scripts/adc_inputs.tcl):
# the ADC's two analog inputs, pad 16 (vinp) and pad 17 (vinn) to the sar_afe macro, drawn
# as fixed 5 um met2/met3/met4 wires and left alone by the router. Sourced by the present
# design's power_plan.tcl as ../scripts/adc_inputs.tcl, so it has to be here; it uses
# sar_afe_inst (floorplan.tcl), OF_CORE and BASE_LEF (config.tcl), and the power plan's
# grid_band, blockring_seg and _die_y2. The pads and the macro are where they are in the
# present design, and the inputs' nets are the pads' port nets analog_io[16]/[17].
# (the stage scripts run in this directory, so the path is relative to it)
source ../../../openframe/Cadence/scripts/adc_inputs.tcl
