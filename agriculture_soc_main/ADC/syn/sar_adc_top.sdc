#-----------------------------------------------------------------------------
# sar_adc_top.sdc -- constraints for synthesising sar_adc on its own
# (sar_adc_genus.tcl). The block sees what it sees inside the chip: the chip's
# PCLK on clk, and adc_apb_wrapper_rev2's PCLK flops on its digital ports.
# The ADC's own constraints are sar_adc.sdc, sourced below exactly as the chip
# constraints source it.
#-----------------------------------------------------------------------------
set SAR_ADC_INST    ""
set SAR_ADC_MASTER  clk
set SAR_ADC_SOURCE  clk
set SAR_ADC_PERIOD  30.0        ;# ASIC_ours/Cadence/inputs/constraints.sdc: EXTCLK_PERIOD (33.3 MHz)
set SAR_ADC_CLK_DIV 1         ;# the fastest setting of the run-time divider

set_units -time ns
set_units -capacitance pF

create_clock -name clk -period $SAR_ADC_PERIOD -waveform [list 0 [expr {$SAR_ADC_PERIOD / 2.0}]] [get_ports clk]
set_clock_uncertainty 0.001 [get_clocks clk]          ;# as the chip SDC (CLK_ERROR)

# en, cal, rstn, the instance enables and resets, both dividers' settings and the
# trim override come from PCLK flops (wrapper_control_2, the registers, the reset
# synchroniser); valid, result and the trim read-back go to PCLK flops (the valid
# synchroniser, adc_sample, the register read). The 2 ns allows for wiring between
# the blocks.
set sar_adc_in [get_ports {en rstn cal* inst_en* inst_rst* clk_div* sample_div* trim_ovr_en* trima_ovr* trimb_ovr*}]
set sar_adc_out [get_ports {valid result* mac_trima* mac_trimb*}]
set_input_delay  -clock clk 2.0 $sar_adc_in
set_output_delay -clock clk 0.0 $sar_adc_out
set_driving_cell -lib_cell sky130_fd_sc_hd__dfrtp_1 -pin Q $sar_adc_in
set_load 0.005 $sar_adc_out

# The same line as in the chip constraints:
source $::env(ACCELERATOR_DIR)/ADC/sar_adc.sdc
