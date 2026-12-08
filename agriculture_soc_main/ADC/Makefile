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
#                                    the clock, a glitch (M1-M7) (the old macro)
#   make quad       sar_adc_quad_tb  four instances on the macros: input pairs,
#                                    trims crossed at every macro, calibration
#                                    against offsets, the two kinds of a pair
#                                    compared over a sweep, inst_rst, trim
#                                    read-back and override (Q1-Q7); run twice,
#                                    on the model's default trim law (the
#                                    core's) and on the linear one
#                                    (+sar_macro_trim_law=0)
#   make powerup    sar_adc_powerup_tb power-up and reset with every flop and
#                                    latch starting X, supplies missing, corrupted
#                                    states (P1-P9); default and linear trim law
#   make macro-model sar_macro_model_tb the model of the macros on the core
#                                    (sar_macro, sar_macro_hv and the mirrored
#                                    cells side by side, Icarus): decision and
#                                    hold times, the core's trim sense, short
#                                    pulses, X on the clock, held top plates and
#                                    code steps (K1-K8); then with supply pins
#                                    (P1-P2)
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
QUAD_FILES = $(ADC_FILES) ./tb/sar_adc_quad_tb.sv

IVERILOG ?= iverilog
VVP      ?= vvp

.PHONY: all cal div quad model macro-model macro-var powerup cal2nd cal2nd-neg cal2nd-cmneg clean

all:
	$(call tb_run,sar_adc_tb,sar_adc_tb,$(TB_FILES),,)

cal:
	$(call tb_run,sar_adc_cal,sar_adc_cal_tb,$(CAL_FILES),,)

# ADC-5: one build per divider; each prints its own summary line.
div:
	$(foreach d,$(DIVS),$(call tb_run,sar_adc_cal_div$(d),sar_adc_cal_tb,$(CAL_FILES),-GCLK_DIV=$(d),)$(newline))

quad:
	$(call tb_run,sar_adc_quad,sar_adc_quad_tb,$(QUAD_FILES),$(QUAD_DEFS),)
	$(OBJ)/obj_sar_adc_quad/Vsar_adc_quad +sar_macro_trim_law=0

model:
	@mkdir -p $(OBJ)
	$(IVERILOG) -g2012 -s sar_afe_model_tb -o $(OBJ)/sar_afe_model_tb.vvp ./tb/sar_afe_model_tb.v ./sim/sar_afe_model.v
	$(VVP) -n $(OBJ)/sar_afe_model_tb.vvp | grep -v '^sar_afe_model: behavioural'

macro-model:
	@mkdir -p $(OBJ)
	$(IVERILOG) -g2012 -s sar_macro_model_tb -o $(OBJ)/sar_macro_model_tb.vvp ./tb/sar_macro_model_tb.v ./sim/sar_macro_model.v
	$(VVP) -n $(OBJ)/sar_macro_model_tb.vvp | grep -v '^sar_macro_model: behavioural'
	$(IVERILOG) -g2012 -DUSE_POWER_PINS -s sar_macro_model_tb -o $(OBJ)/sar_macro_model_pg_tb.vvp ./tb/sar_macro_model_tb.v ./sim/sar_macro_model.v
	$(VVP) -n $(OBJ)/sar_macro_model_pg_tb.vvp +sar_macro_supply_nofatal | grep -v '^sar_macro_model: behavioural' | sed 's/=== SAR_MACRO_MODEL:/=== SAR_MACRO_MODEL[pg]:/'

# The improved macros' models (sar_macro_z: on-chip zero; sar_macro_g: common-mode
# lift) and the model's common-mode law, with their negative controls.
macro-var:
	@mkdir -p $(OBJ)
	$(IVERILOG) -g2012 -s sar_macro_var_tb -o $(OBJ)/sar_macro_var_tb.vvp ./tb/sar_macro_var_tb.v ./sim/sar_macro_model.v
	$(VVP) -n $(OBJ)/sar_macro_var_tb.vvp | grep -v '^sar_macro_model: behavioural'
	$(IVERILOG) -g2012 -DUSE_POWER_PINS -s sar_macro_var_tb -o $(OBJ)/sar_macro_var_pg_tb.vvp ./tb/sar_macro_var_tb.v ./sim/sar_macro_model.v
	$(VVP) -n $(OBJ)/sar_macro_var_pg_tb.vvp | grep -v '^sar_macro_model: behavioural' | sed 's/=== SAR_MACRO_VAR:/=== SAR_MACRO_VAR[pg]:/'

# The second peripheral's ADC logic (sar_adc_2nd.v, as mk_2nd.py wrote it) on the
# macros' model: the logic's calibration on comparator_bin's trim law (sar_macro_zg2)
# ends on the codes the macro's builders measured (ZC0-ZC3). cal2nd-neg, the control:
# the same build with sar_macro_zg's law in those cells (+sar_macro_bin_law=1) must
# fail ZC1. Pass: "=== SAR_ADC_2ND_CAL: <n> PASSED, 0 FAILED ===", and
# "cal2nd-neg: ... FAILS as it must".
CAL2_FILES = $(ADC_FILES) ./sar_adc_2nd.v ./tb/sar_adc_2nd_cal_tb.sv
cal2nd:
	$(call tb_run,sar_adc_2nd_cal,sar_adc_2nd_cal_tb,$(CAL2_FILES),,)
cal2nd-neg: cal2nd
	@$(OBJ)/obj_sar_adc_2nd_cal/Vsar_adc_2nd_cal +sar_macro_bin_law=1 > $(OBJ)/cal2nd_neg.log 2>&1; \
	 if grep -q '^FAIL .*ZC1 converter 0' $(OBJ)/cal2nd_neg.log && ! grep -q ' 0 FAILED ===' $(OBJ)/cal2nd_neg.log; then \
	   echo "cal2nd-neg: sar_macro_zg's trim law in sar_macro_zg2 FAILS as it must: $$(grep -m1 '^FAIL .*ZC1 converter 0' $(OBJ)/cal2nd_neg.log)"; \
	 else echo "cal2nd-neg: the bench did not fail on ZC1 with the old law (see $(OBJ)/cal2nd_neg.log)"; false; fi
# cal2nd-cmneg, the control of the law's common-mode dependence: the unit and the own offset
# held at their 1.2 V figures at 0.9 V too; the lifted conversions after a calibration at 1.2 V
# then read mid-scale, not one code high as measured in the macro: ZC4 must fail.
cal2nd-cmneg: cal2nd
	@$(OBJ)/obj_sar_adc_2nd_cal/Vsar_adc_2nd_cal +sar_macro_vtrim2_u09=3.957e-3 +sar_macro_vtrim2_vos09=3.68e-3 > $(OBJ)/cal2nd_cmneg.log 2>&1; \
	 if grep -q '^FAIL .*ZC4 converter 0' $(OBJ)/cal2nd_cmneg.log && ! grep -q ' 0 FAILED ===' $(OBJ)/cal2nd_cmneg.log; then \
	   echo "cal2nd-cmneg: the law without its common-mode dependence FAILS as it must: $$(grep -m1 '^FAIL .*ZC4 converter 0' $(OBJ)/cal2nd_cmneg.log)"; \
	 else echo "cal2nd-cmneg: the bench did not fail on ZC4 (see $(OBJ)/cal2nd_cmneg.log)"; false; fi

# Power-up and reset with every flop and latch starting X: sarlogic without its
# initial block (stripped into the build directory; the RTL keeps it), the
# macros' model (its latch starts X), four converters, Icarus; on the default
# trim law and on the linear one.
SARLOGIC_V = ../../analog/cadence/sar_adc/sarlogic/functional/verilog.v
powerup:
	@mkdir -p $(OBJ)
	awk '/^[ \t]*initial begin/ { skip = 1; next } skip && /^[ \t]*end[ \t]*$$/ { skip = 0; next } !skip' $(SARLOGIC_V) > $(OBJ)/sarlogic_noinit.v
	@! grep -q 'initial begin' $(OBJ)/sarlogic_noinit.v || { echo "powerup: sarlogic's initial block not removed"; false; }
	$(IVERILOG) -g2012 -DUSE_POWER_PINS -s sar_adc_powerup_tb -o $(OBJ)/sar_adc_powerup_tb.vvp ./tb/sar_adc_powerup_tb.v ./sar_adc.v $(OBJ)/sarlogic_noinit.v ./sim/sar_macro_model.v
	$(VVP) -n $(OBJ)/sar_adc_powerup_tb.vvp +sar_macro_mode=2 +sar_macro_vdc=0.02 +sar_macro_supply_nofatal | grep -E '^(FAIL|===|     P)'
	$(VVP) -n $(OBJ)/sar_adc_powerup_tb.vvp +sar_macro_mode=2 +sar_macro_vdc=0.02 +sar_macro_supply_nofatal +sar_macro_trim_law=0 | grep -E '^(FAIL|===)' | sed 's/=== SAR_ADC_POWERUP:/=== SAR_ADC_POWERUP[linear]:/'

clean:
	rm -rf $(OBJ)/obj_sar_adc* $(OBJ)/sar_afe_model_tb.vvp $(OBJ)/sar_macro_model*_tb.vvp $(OBJ)/sar_adc_powerup_tb.vvp $(OBJ)/sarlogic_noinit.v obj_dir build*.log *.vcd
