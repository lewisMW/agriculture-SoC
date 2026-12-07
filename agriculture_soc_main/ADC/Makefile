# -----------------------------------------------------------------------------
# ADC/Makefile - SAR ADC digital unit benches (no ARM IP needed).
#
#   make            sar_adc_tb       DC / ramp / sine / FSM handshake / one cal
#   make cal        sar_adc_cal_tb   ADC-1..ADC-4 (codes, calibration vs offset,
#                                    cal/en changes mid-conversion, reset in
#                                    every state) at the default CLK_DIV = 4
#   make div        sar_adc_cal_tb rebuilt at CLK_DIV = 1, 2, 8 (ADC-5)
#   make model      sar_afe_model_tb the macro's behavioural model alone (Icarus:
#                                    X on its clock): decision and reset times,
#                                    a pulse shorter than the decision time, X on
#                                    the clock, a glitch (M1-M7)
#
# Explicit file list (same set as tb/sar_adc_tb.f); never glob. sar_adc_tb also
# runs the sampling FSM: FSM_RTL (../verif/sens_rtl.mk; default the present
# chip's FSM/wrapper_control.v, SENS_CFG=ref2026 for FSM/wrapper_control_2.v).
# One core, BUILD_ROOT: see ../verif/block_tb.mk.
# -----------------------------------------------------------------------------
include ../verif/block_tb.mk

TB_FILES  = $(ADC_FILES) $(FSM_RTL) ./tb/sar_adc_tb.v
CAL_FILES = $(ADC_FILES) ./tb/sar_adc_cal_tb.sv

DIVS ?= 1 2 8

IVERILOG ?= iverilog
VVP      ?= vvp

.PHONY: all cal div model clean

all:
	$(call tb_run,sar_adc_tb,sar_adc_tb,$(TB_FILES),,)

cal:
	$(call tb_run,sar_adc_cal,sar_adc_cal_tb,$(CAL_FILES),,)

# ADC-5: one build per divider; each prints its own summary line.
div:
	$(foreach d,$(DIVS),$(call tb_run,sar_adc_cal_div$(d),sar_adc_cal_tb,$(CAL_FILES),-GCLK_DIV=$(d),)$(newline))

model:
	@mkdir -p $(OBJ)
	$(IVERILOG) -g2012 -s sar_afe_model_tb -o $(OBJ)/sar_afe_model_tb.vvp ./tb/sar_afe_model_tb.v ./sim/sar_afe_model.v
	$(VVP) -n $(OBJ)/sar_afe_model_tb.vvp | grep -v '^sar_afe_model: behavioural'

clean:
	rm -rf $(OBJ)/obj_sar_adc* $(OBJ)/sar_afe_model_tb.vvp obj_dir build*.log *.vcd
