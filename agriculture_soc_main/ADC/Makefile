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

.PHONY: all cal div quad model macro-model macro-var macro-var-lawneg powerup cal2nd cal2nd-neg cal2nd-cmneg cal2nd-lawneg cal2nd-swapneg seam seam2nd seam-neg seam-trim seam2nd-trim clean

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
# macro-var-lawneg, the control of the trim-law figures by macro kind: the model compiled with
# SAR_MACRO_LAW_SWAP (sar_macro_zg2 takes sar_macro_zg4's figures and the reverse) must fail
# BOTH kinds' checks against their measured thresholds, by name (ZG2-2 and ZG4-2).
macro-var-lawneg:
	@mkdir -p $(OBJ)
	@$(IVERILOG) -g2012 -DSAR_MACRO_LAW_SWAP -s sar_macro_var_tb -o $(OBJ)/sar_macro_var_lawneg_tb.vvp ./tb/sar_macro_var_tb.v ./sim/sar_macro_model.v
	@$(VVP) -n $(OBJ)/sar_macro_var_lawneg_tb.vvp > $(OBJ)/macro_var_lawneg.log 2>&1; \
	 if grep -q '^FAIL.*ZG2-2 ' $(OBJ)/macro_var_lawneg.log && grep -q '^FAIL.*ZG4-2 ' $(OBJ)/macro_var_lawneg.log; then \
	   echo "macro-var-lawneg: each kind with the other kind's figures FAILS as it must: $$(grep -c '^FAIL' $(OBJ)/macro_var_lawneg.log) checks, ZG2-2 and ZG4-2 among them"; \
	 else echo "macro-var-lawneg: the bench did not fail ZG2-2 and ZG4-2 with the figures exchanged (see $(OBJ)/macro_var_lawneg.log)"; false; fi

# The second peripheral's ADC logic (sar_adc_2nd.v, as mk_2nd.py wrote it) on the
# macros' model: the logic's calibration on each converter's trim law ends on the codes
# measured for ITS macro kind (the bench's table "THE EXPECTATIONS BY MACRO KIND"; the
# kind of each converter read from sar_adc_2nd.v's u_afe lines, as sim/run_adc2nd.sh
# reads it). Pass: "=== SAR_ADC_2ND_CAL: <n> PASSED, 0 FAILED ===". The controls, each
# must fail by name ("cal2nd-...: ... FAILS as it must"):
#   cal2nd-neg      sar_macro_zg's law in these cells (+sar_macro_bin_law=1): ZC1 converter 0
#   cal2nd-cmneg    each cell's 1.2 V figures at every common mode (+sar_macro_law_cmflat):
#                   the lifted conversions after a calibration at 1.2 V (ZC4 / ZC6)
#   cal2nd-lawneg   the model compiled with SAR_MACRO_LAW_SWAP (each kind with the other
#                   kind's figures): ZC1 on EVERY converter
#   cal2nd-swapneg  the two converters' kinds exchanged in the bench only: ZC1 on every
#                   converter whose kind differs from the other's (with one kind on both:
#                   nothing to exchange; it says so and passes)
CAL2_FILES  = $(ADC_FILES) ./sar_adc_2nd.v ./tb/sar_adc_2nd_cal_tb.sv
CAL2_KIND0 := $(shell sed -n 's/^    \(sar_macro[a-z0-9_]*\) u_afe .$$/\1/p' ./sar_adc_2nd.v | head -1 | sed 's/_r$$//')
CAL2_KIND1 := $(shell sed -n 's/^            \(sar_macro[a-z0-9_]*\) u_afe .$$/\1/p' ./sar_adc_2nd.v | head -1 | sed 's/_r$$//')
CAL2_KINDS  = +cal2nd_kind0=$(CAL2_KIND0) +cal2nd_kind1=$(CAL2_KIND1)
CAL2_BIN    = $(OBJ)/obj_sar_adc_2nd_cal/Vsar_adc_2nd_cal
cal2nd:
	$(call tb_run,sar_adc_2nd_cal,sar_adc_2nd_cal_tb,$(CAL2_FILES),,$(CAL2_KINDS))
cal2nd-neg: cal2nd
	@$(CAL2_BIN) $(CAL2_KINDS) +sar_macro_bin_law=1 > $(OBJ)/cal2nd_neg.log 2>&1; \
	 if grep -q '^FAIL .*ZC1 converter 0' $(OBJ)/cal2nd_neg.log && ! grep -q ' 0 FAILED ===' $(OBJ)/cal2nd_neg.log; then \
	   echo "cal2nd-neg: sar_macro_zg's trim law in these cells FAILS as it must: $$(grep -m1 '^FAIL .*ZC1 converter 0' $(OBJ)/cal2nd_neg.log)"; \
	 else echo "cal2nd-neg: the bench did not fail on ZC1 with the old law (see $(OBJ)/cal2nd_neg.log)"; false; fi
cal2nd-cmneg: cal2nd
	@$(CAL2_BIN) $(CAL2_KINDS) +sar_macro_law_cmflat > $(OBJ)/cal2nd_cmneg.log 2>&1; \
	 if grep -q '^FAIL .*ZC[46] converter' $(OBJ)/cal2nd_cmneg.log && ! grep -q ' 0 FAILED ===' $(OBJ)/cal2nd_cmneg.log; then \
	   echo "cal2nd-cmneg: the law without its common-mode dependence FAILS as it must: $$(grep -m1 '^FAIL .*ZC[46] converter' $(OBJ)/cal2nd_cmneg.log)"; \
	 else echo "cal2nd-cmneg: the bench did not fail on ZC4 / ZC6 (see $(OBJ)/cal2nd_cmneg.log)"; false; fi
cal2nd-lawneg:
	@mkdir -p $(OBJ)
	@$(RUN_LIMITED) $(VERILATOR) $(VL_COMMON) $(TB_DEFS) -DSAR_MACRO_LAW_SWAP --Mdir $(OBJ)/obj_sar_adc_2nd_cal_lawneg --top sar_adc_2nd_cal_tb \
	    -o Vsar_adc_2nd_cal_lawneg $(CAL2_FILES) > $(OBJ)/build_cal2nd_lawneg.log 2>&1 || { tail -30 $(OBJ)/build_cal2nd_lawneg.log; false; }
	@$(OBJ)/obj_sar_adc_2nd_cal_lawneg/Vsar_adc_2nd_cal_lawneg $(CAL2_KINDS) > $(OBJ)/cal2nd_lawneg.log 2>&1; \
	 if grep -q '^FAIL .*ZC1 converter 0 ' $(OBJ)/cal2nd_lawneg.log && grep -q '^FAIL .*ZC1 converter 1 ' $(OBJ)/cal2nd_lawneg.log; then \
	   echo "cal2nd-lawneg: each kind with the other kind's figures FAILS as it must: $$(grep '^FAIL .*ZC1 converter' $(OBJ)/cal2nd_lawneg.log | sed 's/ (.*: / /' | tr '\n' ';')"; \
	 else echo "cal2nd-lawneg: the bench did not fail ZC1 on both converters with the figures exchanged (see $(OBJ)/cal2nd_lawneg.log)"; false; fi
cal2nd-swapneg: cal2nd
	@if [ "$(CAL2_KIND0)" = "$(CAL2_KIND1)" ]; then \
	   echo "cal2nd-swapneg: both converters are $(CAL2_KIND0): exchanging their kinds changes nothing (no control in this configuration)"; \
	 else $(CAL2_BIN) +cal2nd_kind0=$(CAL2_KIND1) +cal2nd_kind1=$(CAL2_KIND0) > $(OBJ)/cal2nd_swapneg.log 2>&1; \
	   if grep -q '^FAIL .*ZC1 converter 0 ' $(OBJ)/cal2nd_swapneg.log && grep -q '^FAIL .*ZC1 converter 1 ' $(OBJ)/cal2nd_swapneg.log; then \
	     echo "cal2nd-swapneg: the kinds exchanged in the bench FAIL as they must: $$(grep '^FAIL .*ZC1 converter' $(OBJ)/cal2nd_swapneg.log | sed 's/ (.*: / /' | tr '\n' ';')"; \
	   else echo "cal2nd-swapneg: the bench did not fail ZC1 on both converters with the kinds exchanged (see $(OBJ)/cal2nd_swapneg.log)"; false; fi; fi

# The seam to the macros (tb/sar_adc_seam_tb.sv): when each control pin of each macro
# moves, against the comparator's decision edge and the sampling edges, at ADC clock
# dividers 1, 2, 4, 8, 37, 255 and sampling dividers 0, 1, 255 (A1-A8; the second
# peripheral's samplep / samplez / lift: Z1, Z2).
#   seam      sar_adc, four converters      "=== SAR_ADC_SEAM: <n> PASSED, 0 FAILED ==="
#   seam2nd   sar_adc_2nd, two converters   "=== SAR_ADC_SEAM_2ND: <n> PASSED, 0 FAILED ==="
#   seam-neg  the control: both built WITHOUT the pin registers (PIN_REG=0: the pins
#             driven as before the registers existed) must FAIL A1 on sample and on a
#             trim line, by name
# The structural half of the same check (one flop behind every registered control
# pin, on a block-level netlist or the routed chip's): syn/seam_cone_genus.tcl and
# syn/seam_cone.py (--trim-only for the chip's setting, --pins for the count).
SEAM_FILES  = $(ADC_FILES) ./tb/sar_adc_seam_tb.sv
SEAM2_FILES = $(ADC_FILES) ./sar_adc_2nd.v ./tb/sar_adc_seam_tb.sv
seam:
	$(call tb_run,sar_adc_seam,sar_adc_seam_tb,$(SEAM_FILES),,)
seam2nd:
	$(call tb_run,sar_adc_seam_2nd,sar_adc_seam_tb,$(SEAM2_FILES),-DSEAM_2ND,)
# The trim-only build (sar_adc's PIN_REG_SAMPLE = 0, PIN_REG_TRIM = 1): the bench's PIN_REG_S = 0.
# THIS IS WHAT THE CHIP BUILDS (sar_adc.v's defaults): seam-trim and seam2nd-trim are its gate; seam and
# seam2nd set both registers themselves and describe a build with the sample register in.
#   seam-trim, seam2nd-trim   "=== SAR_ADC_SEAM[trim-only]: <n> PASSED, 0 FAILED ===" (SAR_ADC_SEAM_2ND[trim-only])
seam-trim:
	$(call tb_run,sar_adc_seam_trim,sar_adc_seam_tb,$(SEAM_FILES),-GPIN_REG_S=0,)
seam2nd-trim:
	$(call tb_run,sar_adc_seam_2nd_trim,sar_adc_seam_tb,$(SEAM2_FILES),-DSEAM_2ND -GPIN_REG_S=0,)
seam-neg:
	@mkdir -p $(OBJ)
	@$(RUN_LIMITED) $(VERILATOR) $(VL_COMMON) $(TB_DEFS) -GPIN_REG=0 --Mdir $(OBJ)/obj_sar_adc_seam_neg --top sar_adc_seam_tb \
	    -o Vsar_adc_seam_neg $(SEAM_FILES) > $(OBJ)/build_seam_neg.log 2>&1 || { tail -30 $(OBJ)/build_seam_neg.log; false; }
	@$(RUN_LIMITED) $(VERILATOR) $(VL_COMMON) $(TB_DEFS) -DSEAM_2ND -GPIN_REG=0 --Mdir $(OBJ)/obj_sar_adc_seam_2nd_neg --top sar_adc_seam_tb \
	    -o Vsar_adc_seam_2nd_neg $(SEAM2_FILES) > $(OBJ)/build_seam_2nd_neg.log 2>&1 || { tail -30 $(OBJ)/build_seam_2nd_neg.log; false; }
	@for v in sar_adc_seam_neg sar_adc_seam_2nd_neg; do \
	   $(OBJ)/obj_$$v/V$$v > $(OBJ)/$$v.log 2>&1; \
	   if grep -q '^FAIL .* A1 converter [0-9] sample ' $(OBJ)/$$v.log && grep -q '^FAIL .* A1 converter [0-9] trim[ab] ' $(OBJ)/$$v.log \
	      && ! grep -q ' 0 FAILED ===' $(OBJ)/$$v.log; then \
	     echo "seam-neg $$v: the logic without the pin registers FAILS as it must: $$(grep -m1 '^FAIL .* A1 converter [0-9] trim' $(OBJ)/$$v.log | cut -c1-150); $$(tail -1 $(OBJ)/$$v.log)"; \
	   else echo "seam-neg $$v: the bench did not fail A1 on sample and on a trim line (see $(OBJ)/$$v.log)"; exit 1; fi; done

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
