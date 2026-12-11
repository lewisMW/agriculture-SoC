### ADC keep-out check: begin
### The clocked cells near the ADC macros, measured after placement in every build
### (floorplan.tcl's ADC_FF_KEEPOUT, um from a macro's edge to a cell's edge; 0: no
### check; the work is floorplan.tcl's adc_keepout_check). For each macro: the nearest
### clocked cell that is not the converters' own logic, how many of them stand within
### 50 um, 100 um and the keep-out, and the same for the cells of flip-flop memory
### arrays (..u_sram_g_*.u_ff..). The build stops when an ARRAY cell stands nearer
### than the keep-out, whatever holds the arrays in place (nothing, a guide, a
### region), and, with ADC_KEEPOUT_CLOCKED on, when a cell that its region holds
### does; the few clocked cells no region holds are counted and reported.
if {[info exists ADC_FF_KEEPOUT] && [info exists adc_insts] && $ADC_FF_KEEPOUT > 0} {
    adc_keepout_check $adc_insts $ADC_FF_KEEPOUT [expr {[info exists ADC_KEEPOUT_CLOCKED] && $ADC_KEEPOUT_CLOCKED}]
}
### (the second row's halo, ADC_ROW2_CELL_HALO: adc_row2_halo_check, at the end of this file, after the tie cells)
### ADC keep-out check: end

set_db add_tieoffs_max_fanout 10
# Keep each tie cell by its loads. Without a limit one conb_1 drove pad control pins
# 1.3 mm away (23 Sep chip), and that long tie net crossed a VDD via stack: a VDD-VSS
# short through the conb_1 in sign-off LVS, and ~17 of its check_drc violations. 100 um
# still reaches the pads' control pins, 60-80 um outside the core rows.
set_db add_tieoffs_max_distance 100
# contains both HI and LO
# NOTE!! I had to remove the quotation marks of the cell sky130_fd_sc_hd__conb_1 in the .lib file, for cadence to be happy
# --- BEFORE ---
# direction : "output",
# function : "1",
# --- AFTER  ---
# direction : output,
# function : 1,
# TODO tieoff_exclude not exactly working yet
set_db add_tieoffs_cells sky130_fd_sc_hd__conb_1
#add_tieoffs -lib_cell sky130_fd_sc_hd__conb_1 -prefix LTIE -matching_power_domains true -exclude_pin ../scripts/tieoff_exclude
# trying to put tieoff cells in the PD_IO domain resulted in innovus creashing...
add_tieoffs -lib_cell sky130_fd_sc_hd__conb_1 -prefix LTIE -power_domain PD_TOP
#add_tieoffs -lib_cell sky130_fd_sc_hd__conb_1 -prefix LTIE -power_domain PD_ACC -exclude_pin ../scripts/tieoff_exclude
#add_tieoffs -prefix LTIE -power_domain PD_TOP
check_tieoffs
### ADC second-row halo check (floorplan.tcl's ADC_ROW2_CELL_HALO): no standard cell of
### any kind, the tie cells just added included, inside the placement-halo box of a
### second-row ADC macro; the build stops if there is one.
if {[info exists adc_insts]} { adc_row2_halo_check }