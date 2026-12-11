# -----------------------------------------------------------------------------
# Wrapper/Makefile - sensing peripheral (module adc_apb_wrapper_rev2) integration
# benches: RTC controller + sampling FSM + SAR ADC + FIFO behind one APB slave.
# Every target builds what the present chip builds: Wrapper/adc_apb_wrapper_rev1.v
# and FSM/wrapper_control.v (the first team's files carried forward), today's
# RTC control. SENS_CFG=ref2026 builds the 2026 modules instead; FSM_RTL,
# WRAP_RTL, RTC_RTL pick one module (../verif/sens_rtl.mk).
#
#   make          adc_apb_wrapper_rev2_tb   directed
#   make rand     adc_apb_wrapper_rand_tb   constrained-random APB traffic
#   make sva      same as rand, with the bound SVA (--assert)
#   make gap      sens_gap_tb               coverage-gap tests T1-T13 (+SVA)
#   make clo      sens_closure_tb           closure tests WRP-1..5, ADC-6,
#                                           RTC-2/3/4/7/10 at wrapper level (+SVA)
#   make soak     sens_soak_tb              WRP-6: SEEDS seeds x >= 2000
#                                           autonomous periods, random APB
#                                           traffic, scoreboard, SVA
#   make params   WRP-7: directed + gap with ADDR_WIDTH=12, DEFAULT_ALARM_OFFSET=1
#   make adcdiv   ADC-6: closure bench at ADC_CLK_DIV = 1, 2, 8, 255 (slowest)
#   make rob      ROB-1: illegal-state recovery (no coverage models bound)
#   make multi    MA-1..6: several ADC instances (sens_multi_adc_tb) at
#                 NUM_ADC_INSTANCES = 1..4 (+SVA)
#   make xsafe    ROB-2: directed bench with randomised initial values, 5 seeds
#   make trim     sens_trim_tb: trim read-back (0x130, 0x134) and override
#                 (0x138, 0x13C, 0x140) at NUM_ADC_INSTANCES = 4 (+SVA)
#
# The second sensing peripheral (adc_apb_wrapper_2nd, sar_adc_2nd: copies of
# adc_apb_wrapper_rev1.v and ../ADC/sar_adc.v written by mk_2nd.py):
#   make check2nd   the two copies are what mk_2nd.py writes from the sources
#   make second     2ND-1..8 (sens_2nd_tb): both peripherals behind one APB port
#                   (sens_apb_split) as the subsystem holds them, the first
#                   peripheral alone beside them: reset values, off at reset,
#                   the address window, six converters on six inputs, the input
#                   pairs at the macros' pins, the first unchanged in every cycle
#   make second-neg the same bench on changed copies of the new files
#                   (second_neg.sh): each must FAIL
#   make multi2nd   the multi-converter bench (sens_multi_adc_tb, unchanged) on
#                   the second peripheral's modules, 1 and 2 converters (+SVA)
#   make equiv2nd   the first peripheral's wrapper and the second's side by side
#                   on the same inputs (the benches of "make equiv"), 1 and 2
#                   converters: every output and 21 registers, twice a cycle
#   make lec2nd     Conformal: the second peripheral's modules against the
#                   first's (lec_2nd.sh; needs Conformal)
#   make aux2nd     the control bits of the improved macros (sens_2nd_aux_tb):
#                   the second peripheral as mk_2nd.py writes it with sar_macro_z
#                   (the zero: samplep, samplez) and sar_macro_g (lift[1:0]),
#                   or (AUX_ZG=1, the default when KINDS has sar_macro_zg) with
#                   sar_macro_zg on both (zero AND lift, three bits a converter:
#                   the bench's AUX-9; AUX-10 on the models), on cells of the bench's own:
#                   the enables never high together, moving only with sample;
#                   a bit is taken only while the converter waits, a start is
#                   held until it is; make aux2nd-neg: six changed designs must
#                   fail it (aux_neg.sh); make aux2nd-model: the same bench with
#                   the macros' own cells, on their models in ADC/sim (a zero
#                   conversion must read mid-scale there), and with the model's
#                   zero pin dead, which must fail it; make aux2nd-model-neg:
#                   the lift pins wired to the register bits: the model of
#                   sar_macro_g must report a lift moved in its sampling window
#   make acc2nd     the peripheral's acceptance regression (../verif/acceptance)
#                   on the second peripheral's modules: its wrapper under the
#                   first's module name, its ADC logic and its RTC control, as
#                   mk_2nd.py writes them with the tree's RTC choice and the first
#                   peripheral's macros (sar_macro, sar_macro_hv: the regression
#                   sets the macro models' inputs by name; the macros are not what
#                   it tests). With the
#                   first team's RTC the reference is the regression's "open"
#                   configuration, which has that RTC: the same verdicts, known
#                   differences included
#
#   make lec      Conformal RTL-to-RTL equivalence of adc_apb_wrapper_rev1.v
#                 against adc_apb_wrapper_rev2.v (submodules black-boxed),
#                 ADDR_WIDTH 12 and 16, NUM_ADC_INSTANCES 1, 2 and 4
#                 (LEC_NUMS; needs Conformal)
#   make equiv    the two wrappers side by side on the same inputs, every output
#                 and 21 internal registers compared twice a cycle: the directed
#                 and the random bench run through both (equiv/), and a long
#                 random run (equiv/equiv_long_tb.sv; EQ_SEEDS, EQ_OPS), also
#                 with 2 and 4 ADC instances (EQ_SEEDS16)
#
#   (STUB_RTC=1 is refused: the PL031 stand-in it named is not in the repository; without the licensed RTC block use SENS_CFG=open)
# Explicit file lists - never glob (rev0 and both files of module
# adc_apb_wrapper_rev2 and other benches live here).
# One core / BUILD_ROOT: see ../verif/block_tb.mk.
# -----------------------------------------------------------------------------
include ../verif/block_tb.mk

DIR_FILES  = ./adc_apb_wrapper_rev2_tb.v $(SENS_DUT)
RAND_FILES = ./adc_apb_wrapper_rand_tb.v $(SENS_DUT)
GAP_FILES  = ./sens_gap_tb.sv $(SENS_DUT) $(SVA_FILE)
CLO_FILES  = ./sens_closure_tb.sv $(SENS_DUT) $(SVA_FILE)
SOAK_FILES = ./sens_soak_tb.sv $(SENS_DUT) $(SVA_FILE)
ROB_FILES  = ./sens_rob_tb.sv $(SENS_DUT)
MULTI_FILES = ./sens_multi_adc_tb.sv $(SENS_DUT) $(SVA_FILE)
TRIM_FILES = ./sens_trim_tb.sv $(SENS_DUT) $(SVA_FILE)
# The second peripheral: its two modules and the APB split (second-neg gives changed copies)
SEC_DIR    = $(OBJ)/second
SEC_WRAP  ?= ./adc_apb_wrapper_2nd.v
SEC_ADC   ?= $(AGRI)/ADC/sar_adc_2nd.v
SEC_SPLIT ?= ./sens_apb_split.v
SEC_TAG   ?= wrap_2nd
SEC_G     ?=
# its RTC control by mk_2nd.py's choice: with "first_team" the adapter's copy
# and the first team's RTC (both built whichever is chosen, so that the choice
# is one line; not listed twice when SENS_CFG=open has the RTC already)
SEC_RTC   ?= $(AGRI)/RTC/rtc_control_2nd.v
SEC_RTC_FILES = $(filter-out $(SENS_DUT),$(SEC_RTC) $(AGRI)/RTC/rtc_control.v)
SEC_RTC_FT ?= $(if $(filter first_team,$(shell python3 ./mk_2nd.py --rtc)),1,0)
SEC_FILES  = $(SENS_DUT) $(SEC_WRAP) $(SEC_ADC) $(SEC_SPLIT) $(SEC_RTC_FILES)

SEEDS     ?= 10
SEED_LIST  = $(shell seq 1 $(SEEDS))
ADC_DIVS  ?= 1 2 8 255
ADC_NUMS  ?= 1 2 3 4
X_SEEDS   ?= 1 2 3 4 5

.PHONY: all rand sva gap clo soak params adcdiv multi rob xsafe trim quiet quiet2nd lec equiv equiv-prep clean \
        check2nd second second-neg second-sva multi2nd equiv2nd lec2nd acc2nd \
        aux2nd aux2nd-src aux2nd-run aux2nd-neg aux2nd-model aux2nd-model-neg

all:
	$(call tb_run,wrap,adc_apb_wrapper_rev2_tb,$(DIR_FILES),$(RTC_INC) --trace,)

rand:
	$(call tb_run,wrap_rand,adc_apb_wrapper_rand_tb,$(RAND_FILES),$(RTC_INC) --trace,)

sva:
	$(call tb_run,wrap_sva,adc_apb_wrapper_rand_tb,$(RAND_FILES) $(SVA_FILE),$(RTC_INC) --assert,)

gap:
	$(call tb_run,wrap_gap,sens_gap_tb,$(GAP_FILES),$(RTC_INC) --assert,)

clo:
	$(call tb_run,wrap_clo,sens_closure_tb,$(CLO_FILES),$(RTC_INC) --assert,)

# One build, SEEDS runs.
soak:
	@mkdir -p $(OBJ)
	$(RUN_LIMITED) $(VERILATOR) $(VL_COMMON) $(TB_DEFS) $(RTC_INC) --assert --Mdir $(OBJ)/obj_wrap_soak \
	    --top sens_soak_tb -o Vwrap_soak $(SOAK_FILES) > build_wrap_soak.log 2>&1 \
	    || { tail -30 build_wrap_soak.log; false; }
	@for s in $(SEED_LIST); do $(OBJ)/obj_wrap_soak/Vwrap_soak +seed=$$s || exit 1; done

# WRP-7: the other value of each wrapper parameter (the default builds above
# are ADDR_WIDTH 12 / 16 with DEFAULT_ALARM_OFFSET 5).
params:
	$(call tb_run,wrap_p16,adc_apb_wrapper_rev2_tb,$(DIR_FILES),$(RTC_INC) -GADDR_WIDTH=16 -GDEFAULT_ALARM_OFFSET=1,)
	$(call tb_run,wrap_gap_p12,sens_gap_tb,$(GAP_FILES),$(RTC_INC) --assert -GAW=12 -GDEF_OFF=1,)

# ADC-6: every ADC clock divider, up to the slowest one the conversion timeout
# is sized for (255): no good conversion may time out there either.
adcdiv:
	$(foreach d,$(ADC_DIVS),$(call tb_run,wrap_clo_div$(d),sens_closure_tb,$(CLO_FILES),$(RTC_INC) --assert -GADC_CLK_DIV=$(d),+adc_only)$(newline))

# Several ADC instances: one build per NUM_ADC_INSTANCES.
multi:
	$(foreach n,$(ADC_NUMS),$(call tb_run,wrap_multi_n$(n),sens_multi_adc_tb,$(MULTI_FILES),$(RTC_INC) --assert -GN=$(n),)$(newline))

rob:
	$(call tb_run,wrap_rob,sens_rob_tb,$(ROB_FILES),$(RTC_INC),)

trim:
	$(call tb_run,wrap_trim,sens_trim_tb,$(TRIM_FILES),$(RTC_INC) --assert,)

# "Idle by the status bits" against "the converters have stopped" (sens_quiet_tb.sv): the second conversion
# (calibration) the state machine's held enable starts runs on after status[3:2] reads 0. quiet: the first
# peripheral at four converters; quiet2nd: the second peripheral as mk_2nd.py writes it (two converters).
# Pass: "=== QUIET: ... 0 FAILED ===" / "=== QUIET[2nd]: ... 0 FAILED ===".
QUIET_FILES = ./sens_quiet_tb.sv $(SENS_DUT)
QUIET2_RTC  = $(if $(filter 1,$(SEC_RTC_FT)),$(AGRI)/RTC/rtc_control_2nd.v $(filter-out $(SENS_DUT),$(AGRI)/RTC/rtc_control.v))
quiet:
	$(call tb_run,wrap_quiet,sens_quiet_tb,$(QUIET_FILES),$(RTC_INC),)
quiet2nd:
	$(call tb_run,wrap_quiet2nd,sens_quiet_tb,$(QUIET_FILES) ./adc_apb_wrapper_2nd.v ../ADC/sar_adc_2nd.v $(QUIET2_RTC),$(RTC_INC) -DQUIET_2ND,)

# ---- the second sensing peripheral ---------------------------------------------
# Pass: "=== MK-2ND: 4 PASSED, 0 FAILED ===" (a step of "make verify": signoff.py, second_src): the three copies and the firmware header's kind lines.
check2nd:
	python3 ./mk_2nd.py --check

# The assertions' binds to the first peripheral's two modules, repeated for the
# second's (the checkers themselves are in $(SVA_FILE), which is not changed).
second-sva:
	@mkdir -p $(SEC_DIR)
	@python3 ./mk_2nd.py --sva $(SVA_FILE) $(SEC_DIR)/sva_2nd.sv

# Pass: "=== SENS-2ND: n PASSED, 0 FAILED ===".
second: second-sva
	$(call tb_run,$(SEC_TAG),sens_2nd_tb,./sens_2nd_tb.sv $(SEC_FILES) $(SVA_FILE) $(SEC_DIR)/sva_2nd.sv,$(RTC_INC) --assert -GRTC_FT=$(SEC_RTC_FT) $(SEC_G),)

# Pass: "=== SENS-2ND-NEG: n of n changed designs FAILED the bench ===".
second-neg: second-sva
	@bash ./second_neg.sh "$(MAKE)" "$(abspath $(SEC_DIR))/neg" "$(abspath $(SEC_WRAP))" "$(abspath $(SEC_ADC))" "$(abspath $(SEC_SPLIT))"

# The multi-converter bench as it is, on the second peripheral's modules: its DUT's
# module name, and the path to converter 0's macro model (sar_macro_hv holds the
# model as u_core). Pass: the same counts as "make multi" at 1 and 2 converters.
multi2nd: second-sva
	@python3 ./mk_2nd.py --bench ./sens_multi_adc_tb.sv $(SEC_DIR)/sens_multi_2nd_tb.sv
	$(foreach n,1 2,$(call tb_run,wrap_multi2nd_n$(n),sens_multi_adc_tb,$(SEC_DIR)/sens_multi_2nd_tb.sv $(SEC_FILES) $(SVA_FILE) $(SEC_DIR)/sva_2nd.sv,$(RTC_INC) --assert -GN=$(n),)$(newline))

# The first peripheral's wrapper (uut: $(WRAP_RTL), module adc_apb_wrapper_rev2) and
# the second's (uut_x: adc_apb_wrapper_2nd under the name the equivalence benches
# use) side by side, each with its own ADC module. Pass: "EQUIV: <n> comparisons,
# 0 mismatches" in every run and "=== WRAP-EQUIV2ND: n PASSED, 0 FAILED ===".
# What is compared is what mk_2nd.py writes with both converters sar_macro_hv
# and the first peripheral's RTC control (its --trial output): with an improved
# macro or the first team's RTC in the script's tables the copies in the tree
# differ from the first peripheral by design, and their own benches prove that.
EQ2_SEEDS ?= 1 2
EQ2_OPS   ?= 20000
EQ2_X     ?= $(SEC_DIR)/base/adc_apb_wrapper_2nd.v
EQ2_TAG   ?= eq2
equiv2nd:
	@mkdir -p $(SEC_DIR)
	@python3 ./mk_2nd.py --trial sar_macro_hv,sar_macro_hv,pl031 $(SEC_DIR)/base > /dev/null
	@cmp -s $(SEC_DIR)/base/adc_apb_wrapper_2nd.v $(SEC_WRAP) && cmp -s $(SEC_DIR)/base/sar_adc_2nd.v $(SEC_ADC) \
	    && echo "(equiv2nd: the copies in the tree are that output: they are what is compared)" \
	    || echo "(equiv2nd: the copies in the tree have another macro or RTC: compared is the script's output with sar_macro_hv twice and the first peripheral's RTC)"
	@python3 ./mk_2nd.py --dut $(EQ2_X) $(SEC_DIR)/$(EQ2_TAG)_dut.v
	python3 equiv/mk_dual.py ./adc_apb_wrapper_rev2_tb.v $(SEC_DIR)/eq_dir_tb.v
	python3 equiv/mk_dual.py ./adc_apb_wrapper_rand_tb.v $(SEC_DIR)/eq_rand_tb.v
	$(call eq2_run,$(EQ2_TAG)_dir,adc_apb_wrapper_rev2_tb,$(SEC_DIR)/eq_dir_tb.v,)
	$(call eq2_run,$(EQ2_TAG)_rand,adc_apb_wrapper_rand_tb,$(SEC_DIR)/eq_rand_tb.v,)
	$(call eq2_run,$(EQ2_TAG)_long,equiv_long_tb,equiv/equiv_long_tb.sv,)
	$(call eq2_run,$(EQ2_TAG)_long16n2,equiv_long_tb,equiv/equiv_long_tb.sv,-GADDR_WIDTH=16 -GN=2)
	@bash ./equiv2nd_run.sh "$(SEC_DIR)" "$(EQ2_TAG)" "$(EQ2_OPS)" $(EQ2_SEEDS)

# The improved macros' control bits. aux2nd-src writes the second peripheral with
# both improved macros into the build directory (mk_2nd.py --trial) and gives the
# two cells the names of the bench's own (aux_cell_z, aux_cell_g: the pins, and
# the core's model behind them), so the bench needs no model of either macro.
# AUX_ZG=1 (the default when mk_2nd.py's KINDS has sar_macro_zg): the second peripheral
# written with sar_macro_zg for both converters (three control bits each) and the bench
# built with AUX_ZG (its AUX-9, AUX-10); AUX_ZG=0: with sar_macro_z and sar_macro_g, as
# until 9 Dec (two bits each). Each writes its own build directory.
AUX_ZG  ?= $(if $(findstring sar_macro_zg,$(shell python3 ./mk_2nd.py --kinds)),1,0)
AUX_DIR  = $(SEC_DIR)/aux$(if $(filter 1,$(AUX_ZG)),_$(subst sar_macro_,,$(AUX_ZGKIND)))
AUX_ADC ?= $(AUX_DIR)/sar_adc_2nd_cells.v
AUX_TAG ?= wrap_aux2nd$(if $(filter 1,$(AUX_ZG)),_$(subst sar_macro_,,$(AUX_ZGKIND)))
AUX_DEF  = $(if $(filter 1,$(AUX_ZG)),-DAUX_ZG)
# (the combined kind of the tree's KINDS: its first sar_macro_zg* entry (sar_macro_zg, sar_macro_zg2, ...), else
# sar_macro_zg; AUX_ZGKIND=... for another)
AUX_ZGKIND ?= $(or $(firstword $(filter sar_macro_zg%,$(subst $(,), ,$(shell python3 ./mk_2nd.py --kinds)))),sar_macro_zg)
AUX_KINDS = $(if $(filter 1,$(AUX_ZG)),$(AUX_ZGKIND)$(,)$(AUX_ZGKIND),sar_macro_z$(,)sar_macro_g)
, := ,
AUX_RTC  = $(if $(filter 1,$(SEC_RTC_FT)),$(AUX_DIR)/src/rtc_control_2nd.v $(filter-out $(SENS_DUT),$(AGRI)/RTC/rtc_control.v))
aux2nd-src:
	@mkdir -p $(AUX_DIR)/src
	@python3 ./mk_2nd.py --trial $(AUX_KINDS),$(if $(filter 1,$(SEC_RTC_FT)),first_team,pl031) $(AUX_DIR)/src > /dev/null
	@sed 's/\bsar_macro_zg[0-9]*\b/aux_cell_zg/g;s/\bsar_macro_z\b/aux_cell_z/g;s/\bsar_macro_g\b/aux_cell_g/g' $(AUX_DIR)/src/sar_adc_2nd.v > $(AUX_DIR)/sar_adc_2nd_cells.v
	@echo "(aux2nd: the second peripheral written with $(AUX_KINDS); AUX_ZG=$(AUX_ZG))"

aux2nd-run:
	$(call tb_run,$(AUX_TAG),sens_2nd_aux_tb,./sens_2nd_aux_tb.sv $(SENS_DUT) $(AUX_DIR)/src/adc_apb_wrapper_2nd.v $(AUX_ADC) $(AUX_RTC),$(RTC_INC) --assert $(AUX_DEF),)

aux2nd: aux2nd-src aux2nd-run

# Pass: "=== SENS-2ND-AUX-NEG: n of n changed designs FAILED the bench ===".
aux2nd-neg: aux2nd-src
	@bash ./aux_neg.sh "$(MAKE)" "$(abspath $(AUX_DIR))/neg" "$(abspath $(AUX_DIR))/sar_adc_2nd_cells.v" $(AUX_ZG)

# The same bench on the macros' own models: the DUT's text as mk_2nd.py writes it
# (cells sar_macro_z and sar_macro_g of $(ADC_SIM)); aux_model.sh runs it and then
# again with the model's zero pin dead. Pass: its last line, "aux2nd-model: ...
# both as they must".
AUX_MODEL_ADC ?= $(AUX_DIR)/src/sar_adc_2nd.v
AUX_MODEL_TAG ?= wrap_aux2nd_model$(if $(filter 1,$(AUX_ZG)),_$(subst sar_macro_,,$(AUX_ZGKIND)))
aux2nd-model: aux2nd-src
	@mkdir -p $(OBJ)
	$(RUN_LIMITED) $(VERILATOR) $(VL_COMMON) $(TB_DEFS) $(RTC_INC) --assert $(AUX_DEF) --Mdir $(OBJ)/obj_$(AUX_MODEL_TAG) \
	    --top sens_2nd_aux_tb -o V$(AUX_MODEL_TAG) ./sens_2nd_aux_tb.sv $(SENS_DUT) $(AUX_DIR)/src/adc_apb_wrapper_2nd.v \
	    $(AUX_MODEL_ADC) $(AUX_RTC) > build_$(AUX_MODEL_TAG).log 2>&1 || { tail -30 build_$(AUX_MODEL_TAG).log; false; }
	@bash ./aux_model.sh $(OBJ)/obj_$(AUX_MODEL_TAG)/V$(AUX_MODEL_TAG) $(AUX_DIR) $(AUX_ZG)

# A control for the lift on the macros' own models: the lift pins wired to the
# register bits (one line of the DUT's text changed). The model of sar_macro_g
# must then report a lift moved inside its sampling window, and aux2nd-model
# must fail. Pass: "aux2nd-model-neg: ... FAILS as it must".
aux2nd-model-neg: aux2nd-src
	@bash ./aux_model_neg.sh "$(MAKE)" $(AUX_DIR) $(AUX_ZG)

# Pass: the regression's own last line, "ACCEPTANCE second: ... 0 failed, 0 skipped of <n>",
# with the counts of "acceptance.sh <tree> --config open" (first team's RTC) or
# "--config present" (the first peripheral's RTC).
ACC_JOBS ?= 2
acc2nd:
	@mkdir -p $(SEC_DIR)/acc_src
	@python3 ./mk_2nd.py --trial sar_macro,sar_macro_hv,$(if $(filter 1,$(SEC_RTC_FT)),first_team,pl031) $(SEC_DIR)/acc_src > /dev/null
	@python3 ./mk_2nd.py --as-first $(SEC_DIR)/acc_src/adc_apb_wrapper_2nd.v $(SEC_DIR)/acc_wrap.v
	bash $(VERIF)acceptance/acceptance.sh $(abspath $(AGRI)/..) --config $(if $(filter 1,$(SEC_RTC_FT)),open,present) \
	    --wrap $(abspath $(SEC_DIR))/acc_wrap.v --add $(abspath $(SEC_DIR))/acc_src/sar_adc_2nd.v \
	    $(if $(filter 1,$(SEC_RTC_FT)),--add $(abspath $(SEC_DIR))/acc_src/rtc_control_2nd.v) \
	    --run $(abspath $(SEC_DIR))/acc --label second --jobs $(ACC_JOBS) --clean

lec2nd:
	@mkdir -p $(SEC_DIR)/lec
	@bash ./lec_2nd.sh "$(abspath $(SEC_DIR))/lec" "$(LEC)"

# ROB-2: no dependence on uninitialised state.
xsafe:
	@mkdir -p $(OBJ)
	$(RUN_LIMITED) $(VERILATOR) $(VL_COMMON) $(TB_DEFS) $(RTC_INC) --x-initial unique --x-assign unique \
	    --Mdir $(OBJ)/obj_wrap_x --top adc_apb_wrapper_rev2_tb -o Vwrap_x $(DIR_FILES) > build_wrap_x.log 2>&1 \
	    || { tail -30 build_wrap_x.log; false; }
	@nbad=0; for s in $(X_SEEDS); do \
	    echo "--- xsafe seed $$s ---"; \
	    $(OBJ)/obj_wrap_x/Vwrap_x +verilator+rand+reset+2 +verilator+seed+$$s > $(OBJ)/xsafe_seed$$s.log 2>&1; rc=$$?; \
	    grep -E "FAIL|TIMEOUT|===" $(OBJ)/xsafe_seed$$s.log | sed "s/=== WRAPPER:/=== WRAPPER-XSAFE[seed$$s]:/"; \
	    if [ $$rc -ne 0 ] || ! grep -q -E "^=== WRAPPER: [0-9]+ PASSED, 0 FAILED ===$$" $(OBJ)/xsafe_seed$$s.log; then \
	        echo "xsafe seed $$s: FAILED (exit $$rc)"; nbad=$$((nbad + 1)); fi; \
	done; \
	[ $$nbad -eq 0 ] || { echo "xsafe: $$nbad of the seeds failed"; exit 1; }

# ---- the two wrappers against each other ------------------------------------
# adc_apb_wrapper_rev2.v (uut) and adc_apb_wrapper_rev1.v (uut_x; a copy with
# the module renamed adc_apb_wrapper_rev1_dut) in one simulation, same inputs.
# adc_apb_wrapper_rev1.v holds fixes that adc_apb_wrapper_rev2.v does not have,
# each behind a parameter marked "[fix switch]" (default 1, the chip). equiv
# and lec compare a copy with every such default set to 0: the logic without
# the fixes is what is proved equal; each fix has a bench of its own
# (fix_benches.mk).
EQ_DIR    = $(OBJ)/wrap_equiv
EQ_SENS   = ./adc_apb_wrapper_rev2.v $(filter-out $(WRAP_RTL),$(SENS_DUT))
EQ_SEEDS   ?= 1 2
EQ_SEEDS16 ?= 3
EQ_OPS     ?= 20000
LEC        ?= lec
LEC_NUMS   ?= 1 2 4

# the same for equiv2nd: bench, the second's wrapper as uut_x, both ADC modules
define eq2_run
	@mkdir -p $(SEC_DIR)
	( $(RUN_LIMITED) $(VERILATOR) $(VL_COMMON) $(TB_DEFS) $(RTC_INC) $(4) -I$(CURDIR)/equiv --Mdir $(SEC_DIR)/obj_$(1) \
	    --top $(2) -o V$(1) $(3) $(SEC_DIR)/$(EQ2_TAG)_dut.v $(SENS_DUT) $(SEC_DIR)/base/sar_adc_2nd.v ) > build_$(1).log 2>&1 || { echo "BUILD FAILED: $(1), see build_$(1).log"; false; }
endef

# like tb_run, but the build log is not printed (it may quote licensed sources)
define eq_run
	@mkdir -p $(EQ_DIR)
	( $(RUN_LIMITED) $(VERILATOR) $(VL_COMMON) $(TB_DEFS) $(4) -I$(CURDIR)/equiv --Mdir $(EQ_DIR)/obj_$(1) \
	    --top $(2) -o V$(1) $(3) ) > build_$(1).log 2>&1 || { echo "BUILD FAILED: $(1), see build_$(1).log"; false; }
endef

equiv-prep:
	@mkdir -p $(EQ_DIR)
	sed -e 's/^module adc_apb_wrapper_rev2 #(/module adc_apb_wrapper_rev1_dut #(/' \
	    -e 's/^\(    parameter [A-Z0-9_]* = \)1\(, *\/\/ \[fix switch\]\)/\10\2/' ./adc_apb_wrapper_rev1.v > $(EQ_DIR)/rev1_dut.v
	@grep -q '^module adc_apb_wrapper_rev1_dut ' $(EQ_DIR)/rev1_dut.v
	@grep -q '\[fix switch\]' $(EQ_DIR)/rev1_dut.v && ! grep -q '= 1, *// \[fix switch\]' $(EQ_DIR)/rev1_dut.v
	python3 equiv/mk_dual.py ./adc_apb_wrapper_rev2_tb.v $(EQ_DIR)/eq_dir_tb.v
	python3 equiv/mk_dual.py ./adc_apb_wrapper_rand_tb.v $(EQ_DIR)/eq_rand_tb.v

# Pass: each bench's own checks pass and "EQUIV: <n> comparisons, 0 mismatches".
equiv: equiv-prep
	$(call eq_run,eq_dir,adc_apb_wrapper_rev2_tb,$(EQ_DIR)/eq_dir_tb.v $(EQ_DIR)/rev1_dut.v $(EQ_SENS),$(RTC_INC))
	$(call eq_run,eq_dir16,adc_apb_wrapper_rev2_tb,$(EQ_DIR)/eq_dir_tb.v $(EQ_DIR)/rev1_dut.v $(EQ_SENS),$(RTC_INC) -GADDR_WIDTH=16 -GDEFAULT_ALARM_OFFSET=1)
	$(call eq_run,eq_rand,adc_apb_wrapper_rand_tb,$(EQ_DIR)/eq_rand_tb.v $(EQ_DIR)/rev1_dut.v $(EQ_SENS),$(RTC_INC))
	$(call eq_run,eq_long,equiv_long_tb,equiv/equiv_long_tb.sv $(EQ_DIR)/rev1_dut.v $(EQ_SENS),$(RTC_INC))
	$(call eq_run,eq_long16,equiv_long_tb,equiv/equiv_long_tb.sv $(EQ_DIR)/rev1_dut.v $(EQ_SENS),$(RTC_INC) -GADDR_WIDTH=16)
	$(call eq_run,eq_long16n2,equiv_long_tb,equiv/equiv_long_tb.sv $(EQ_DIR)/rev1_dut.v $(EQ_SENS),$(RTC_INC) -GADDR_WIDTH=16 -GN=2)
	$(call eq_run,eq_long16n4,equiv_long_tb,equiv/equiv_long_tb.sv $(EQ_DIR)/rev1_dut.v $(EQ_SENS),$(RTC_INC) -GADDR_WIDTH=16 -GN=4)
	@np=0; nf=0; \
	 for r in eq_dir eq_dir16 eq_rand $(foreach s,$(EQ_SEEDS),eq_long:$(s)) $(foreach s,$(EQ_SEEDS16),eq_long16:$(s) eq_long16n2:$(s) eq_long16n4:$(s)); do \
	    b=$${r%%:*}; s=$${r#*:}; a=""; [ "$$s" = "$$r" ] || a="+seed=$$s +ops=$(EQ_OPS)"; \
	    $(EQ_DIR)/obj_$$b/V$$b $$a > run_wrap_$${b}_$$s.log 2>&1; \
	    e="$$(grep -E '^EQUIV: ' run_wrap_$${b}_$$s.log | tail -1)"; o="$$(grep -E '^=== ' run_wrap_$${b}_$$s.log | tail -1)"; \
	    echo "$$r: $$o $$e"; \
	    if echo "$$e" | grep -q ' 0 mismatches' && ! echo "$$o" | grep -qE ' [1-9][0-9]* FAILED' && \
	       ! grep -qE '^(EQUIV MISMATCH|FAIL)' run_wrap_$${b}_$$s.log; then np=$$((np+1)); \
	    else nf=$$((nf+1)); grep -m5 -E '^(EQUIV MISMATCH|FAIL)' run_wrap_$${b}_$$s.log; fi; \
	 done; echo "=== WRAP-EQUIV: $$np PASSED, $$nf FAILED ==="; [ $$nf = 0 ]

# Conformal RTL-to-RTL: golden adc_apb_wrapper_rev2.v, revised adc_apb_wrapper_rev1.v,
# both submodule sets black boxes (the same modules in both), so the wrapper
# logic itself is compared: every output, every flop, every black-box input.
# The flop and the two instances whose names differ are paired by renaming
# rules. ADDR_WIDTH 12 (the module's default, the open SoC) and 16 (the nanosoc
# chip), each with NUM_ADC_INSTANCES from LEC_NUMS: a top made from
# equiv/lec_top16.v sets both. LEC names the Conformal executable.
LEC_CFGS = $(foreach n,$(LEC_NUMS),$(foreach aw,12 16,n$(n)_aw$(aw)))
lec:
	@mkdir -p $(EQ_DIR)/lec
	@sed -e 's/^\(    parameter [A-Z0-9_]* = \)1\(, *\/\/ \[fix switch\]\)/\10\2/' ./adc_apb_wrapper_rev1.v > $(EQ_DIR)/lec/rev1_fixes_off.v
	@grep -q '\[fix switch\]' $(EQ_DIR)/lec/rev1_fixes_off.v && ! grep -q '= 1, *// \[fix switch\]' $(EQ_DIR)/lec/rev1_fixes_off.v
	@for c in $(LEC_CFGS); do \
	    n=$${c#n}; n=$${n%%_*}; aw=$${c##*_aw}; \
	    sed -e "s/\[15:0\] PADDR/[$$((aw-1)):0] PADDR/" -e "s/^module lec_top16 /module lec_top /" \
	        -e "s/#(.ADDR_WIDTH(16), .DATA_WIDTH(32))/#(.ADDR_WIDTH($$aw), .DATA_WIDTH(32), .NUM_ADC_INSTANCES($$n))/" \
	        equiv/lec_top16.v > $(EQ_DIR)/lec/lec_top_$$c.v; \
	    grep -q "NUM_ADC_INSTANCES($$n)" $(EQ_DIR)/lec/lec_top_$$c.v || { echo "lec: no top for $$c"; exit 1; }; \
	    { echo "set log file lec_$$c.log -replace"; \
	      echo "set undefined cell black_box -noascend -both"; \
	      echo "add notranslate modules fifo_apb_adc sar_adc wrapper_control_2 rtc_control_2 dummy_amux dummy_pll -both"; \
	      echo "read design -verilog2k -golden lec_top_$$c.v $(CURDIR)/adc_apb_wrapper_rev2.v"; \
	      echo "read design -verilog2k -revised lec_top_$$c.v rev1_fixes_off.v"; \
	      echo "set root module lec_top -both"; \
	      echo 'add renaming rule r_trig "manual_trig" "adc_trig" -golden'; \
	      echo 'add renaming rule r_amux "u_amux" "amux_inst" -golden'; \
	      echo 'add renaming rule r_pll "/u_pll" "/pll" -golden'; \
	      echo "set mapping method -unreach"; echo "set system mode lec"; echo "report unmapped points"; \
	      echo "add compared points -all"; echo "compare"; echo "report compare data -summary"; \
	      echo "report statistics"; echo "exit -force"; } > $(EQ_DIR)/lec/lec_$$c.do; \
	    : > $(EQ_DIR)/lec/lec_$$c.log; \
	    ( cd $(EQ_DIR)/lec && $(LEC) -XL -nogui -dofile lec_$$c.do > lec_$$c.out 2>&1 ); \
	    if [ -s $(EQ_DIR)/lec/lec_$$c.log ]; then \
	        cp $(EQ_DIR)/lec/lec_$$c.log lec_wrapper_$$c.log; \
	    else \
	        echo "$$c: Conformal wrote no log for this run (licence? see $(EQ_DIR)/lec/lec_$$c.out)"; \
	        : > lec_wrapper_$$c.log; \
	    fi; \
	    sed -n '/^Compared points/,/^=====/p' lec_wrapper_$$c.log | grep -E '^[A-Z]' | sed "s/^/$$c: /"; \
	done; \
	np=0; nf=0; for c in $(LEC_CFGS); do \
	    s="$$(sed -n '/^Compared points/,/^=====/p' lec_wrapper_$$c.log | grep -E '^[A-Z]' | grep -v '^Compared points')"; \
	    if [ -n "$$s" ] && ! echo "$$s" | grep -qv '^Equivalent '; then np=$$((np+1)); else nf=$$((nf+1)); fi; \
	done; echo "=== WRAP-LEC: $$np PASSED, $$nf FAILED ==="; [ $$nf = 0 ]

clean:
	rm -rf $(OBJ)/obj_wrap* $(EQ_DIR) obj_dir build_*.log run_wrap_*.log lec_wrapper_*.log waveform.vcd *.vcd
