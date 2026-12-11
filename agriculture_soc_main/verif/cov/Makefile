# -----------------------------------------------------------------------------
# verif/cov/Makefile - coverage runs for the sensing peripheral (Verilator 5.052).
#
# Every bench is built twice, in separate directories:
#   functional  --coverage-user  + the covergroup models (+ SVA where listed)
#               -> coverage_<name>.dat, merged into merged.dat
#   code        --coverage-line --coverage-toggle, WITHOUT the covergroup
#               models -> coverage_<name>_code.dat, merged into merged_code.dat
# They are never mixed: --coverage-line in a covergroup build zeroes some bins.
#
#   make <bench>       one functional run   (bench names: see BENCHES below)
#   make code_<bench>  one code-coverage run
#   make free          fifo fsm adc adccal + report             (no ARM IP)
#   make all           every bench + soak + report              (ARM IP)
#   make code          every code-coverage run + code_holes.py --gate
#   make report        merge coverage_*.dat (+ the two UVM runs if present),
#                      holes.py with waivers.txt: HIT / WAIVED / HOLE
#   make gate          report, non-zero exit on any unwaived hole or viol_ hit
#   make soak SEEDS=n  WRP-6 soak, one coverage file per seed
#   (STUB_RTC=1 is refused: the PL031 stand-in it named is not in the repository; without the licensed RTC block use SENS_CFG=open)
#   BUILD_ROOT=<dir>   build directories on another disk (verilator_1core.mk)
#
# Benches (name = top module + its sources + the coverage models bound in):
#   fifo     FIFO/fifo_apb_adc_rand_tb            fsm      FSM/wrapper_control_seq_tb
#   adc      ADC/tb/sar_adc_tb                    adccal   ADC/tb/sar_adc_cal_tb
#   rtc      RTC/tb_rtc_control_rand              rtcdir   RTC/tb_rtc_control
#   rtcclo   RTC/tb_rtc_closure                   wrapper  Wrapper/adc_apb_wrapper_rand_tb
#   wrapdir  Wrapper/adc_apb_wrapper_rev2_tb      gap      Wrapper/sens_gap_tb
#   clo      Wrapper/sens_closure_tb              soak     Wrapper/sens_soak_tb (per seed)
#   rob      Wrapper/sens_rob_tb (code coverage only: it forces illegal states,
#            which the viol_ state bins of the functional models would flag)
#
# Single-core by design - see ../verilator_1core.mk. Explicit file lists only.
# -----------------------------------------------------------------------------
include ../verilator_1core.mk

ROOT = ../..
OBJ  = $(if $(BUILD_ROOT),$(BUILD_ROOT)/cov,.)

ifeq ($(STUB_RTC),1)
  $(error STUB_RTC=1: the PL031 stand-in it named is not in the repository; without the licensed RTC block use SENS_CFG=open)
endif
RTC_FILES = $(shell find $(RTC_IP) -type f -name "*.v" 2>/dev/null)
RTC_INC   = -I$(RTC_IP)

# The SAR ADC: synthesisable sar_adc + sarlogic, plus the sim-only behavioural
# model of the macros on the core (the comparator's latch is inside them).
ADC_FILES  = $(ROOT)/ADC/sar_adc.v \
             $(ROOT)/../analog/cadence/sar_adc/sarlogic/functional/verilog.v \
             $(ROOT)/ADC/sim/sar_macro_model.v
# Which file of the state machine, the wrapper and the RTC control
# (SENS_CFG=present|ref2026, FSM_RTL, WRAP_RTL, RTC_RTL; default: what the
# present chip builds): ../sens_rtl.mk
include ../sens_rtl.mk
RTC_DUT    = $(RTC_RTL)
SENS_DUT   = $(WRAP_RTL) \
             $(FSM_RTL) $(ROOT)/FIFO/fifo_apb_adc.v \
             $(ADC_FILES) $(ROOT)/Dummy/dummy_amux.v $(ROOT)/Dummy/dummy_pll.v \
             $(RTC_DUT)
SVA        = ../sensing_assertions.sv

# nanosoc gap-coverage models (nanosoc/system/verif/cov) ride along on the
# wrapper / rtc runs so the block benches measure them too.
NSC_DIR    = $(ROOT)/../nanosoc/system/verif/cov
NSC_WRAP   = $(NSC_DIR)/nsc_sens_apb_cov.sv $(NSC_DIR)/nsc_rtc_boundary_cov.sv $(NSC_DIR)/nsc_bind_sensing.sv
NSC_RTC    = $(NSC_DIR)/nsc_rtc_boundary_cov.sv $(NSC_DIR)/nsc_rtc_bind_only.sv
WRAP_COV   = fifo_cov.sv fsm_cov.sv rtc_cov.sv wrapper_cov.sv sar_cov.sv $(NSC_WRAP)
RTC_COV    = rtc_cov.sv $(NSC_RTC)

DEFS = -DSIMULATION $(FSM_DEFS)

# ---- bench table: TOP, SRC (bench + DUT), COV (models, functional build only),
# ---- FLG (verilator flags, both builds), FFLG (functional build only), RUN (plusargs)
B_fifo_TOP    = fifo_apb_adc_rand_tb
B_fifo_SRC    = $(ROOT)/FIFO/fifo_apb_adc_rand_tb.v $(ROOT)/FIFO/fifo_apb_adc.v
B_fifo_COV    = fifo_cov.sv $(SVA)
B_fifo_FFLG   = --assert

B_fsm_TOP     = wrapper_control_seq_tb
B_fsm_SRC     = $(ROOT)/FSM/wrapper_control_seq_tb.v $(FSM_RTL) $(ROOT)/Dummy/dummy_adc.v
B_fsm_COV     = fsm_cov.sv $(SVA)
B_fsm_FFLG    = --assert -DSVA_FSM_UNIT

B_adc_TOP     = sar_adc_tb
B_adc_SRC     = $(ROOT)/ADC/tb/sar_adc_tb.v $(ADC_FILES) $(FSM_RTL)
B_adc_COV     = sar_cov.sv fsm_cov.sv $(SVA)
B_adc_FFLG    = --assert
# functional run only: skip the deliberate illegal-state injection (it would
# hit cg_sar's viol_illegal_state bin); the adc step and code coverage run it
B_adc_FRUN    = +no_fault_inject

B_adccal_TOP  = sar_adc_cal_tb
B_adccal_SRC  = $(ROOT)/ADC/tb/sar_adc_cal_tb.sv $(ADC_FILES)
B_adccal_COV  = sar_cov.sv $(SVA)
B_adccal_FFLG = --assert

B_rtc_TOP     = tb_rtc_control_rand
B_rtc_SRC     = $(ROOT)/RTC/tb_rtc_control_rand.v $(RTC_DUT)
B_rtc_COV     = $(RTC_COV)
B_rtc_FLG     = $(RTC_INC)

B_rtcdir_TOP  = tb_rtc_control
B_rtcdir_SRC  = $(ROOT)/RTC/tb_rtc_control.v $(RTC_DUT)
B_rtcdir_COV  = $(RTC_COV)
B_rtcdir_FLG  = $(RTC_INC)

B_rtcclo_TOP  = tb_rtc_closure
B_rtcclo_SRC  = $(ROOT)/RTC/tb_rtc_closure.sv $(RTC_DUT)
B_rtcclo_COV  = $(RTC_COV) $(SVA)
B_rtcclo_FLG  = $(RTC_INC)
B_rtcclo_FFLG = --assert

B_wrapper_TOP = adc_apb_wrapper_rand_tb
B_wrapper_SRC = $(ROOT)/Wrapper/adc_apb_wrapper_rand_tb.v $(SENS_DUT)
B_wrapper_COV = $(WRAP_COV) $(SVA)
B_wrapper_FLG = $(RTC_INC)
B_wrapper_FFLG = --assert

B_wrapdir_TOP = adc_apb_wrapper_rev2_tb
B_wrapdir_SRC = $(ROOT)/Wrapper/adc_apb_wrapper_rev2_tb.v $(SENS_DUT)
B_wrapdir_COV = $(WRAP_COV) $(SVA)
B_wrapdir_FLG = $(RTC_INC)
B_wrapdir_FFLG = --assert

B_gap_TOP     = sens_gap_tb
B_gap_SRC     = $(ROOT)/Wrapper/sens_gap_tb.sv $(SENS_DUT)
B_gap_COV     = $(WRAP_COV) $(SVA)
B_gap_FLG     = $(RTC_INC)
B_gap_FFLG    = --assert

B_clo_TOP     = sens_closure_tb
B_clo_SRC     = $(ROOT)/Wrapper/sens_closure_tb.sv $(SENS_DUT)
B_clo_COV     = $(WRAP_COV) $(SVA)
B_clo_FLG     = $(RTC_INC)
B_clo_FFLG    = --assert

B_soak_TOP    = sens_soak_tb
B_soak_SRC    = $(ROOT)/Wrapper/sens_soak_tb.sv $(SENS_DUT)
B_soak_COV    = $(WRAP_COV) $(SVA)
B_soak_FLG    = $(RTC_INC)
B_soak_FFLG   = --assert

B_rob_TOP     = sens_rob_tb
B_rob_SRC     = $(ROOT)/Wrapper/sens_rob_tb.sv $(SENS_DUT)
B_rob_FLG     = $(RTC_INC)

# ---- the newer benches, added to the merges: the multi-converter bench at the chip's four converters
# (the ADC instance registers 0x11C-0x140, the instance resets, enables dropped during a capture), and the
# acceptance bench (verif/acceptance/acc_tb.sv: every register, byte strobes, aliases, warm and power-on resets,
# reset storms), one run per test as acceptance.sh runs it, at the chip's PADDR width and four converters
B_multi_TOP   = sens_multi_adc_tb
B_multi_SRC   = $(ROOT)/Wrapper/sens_multi_adc_tb.sv $(SENS_DUT)
B_multi_COV   = $(WRAP_COV) $(SVA)
B_multi_FLG   = $(RTC_INC) -GN=4
B_multi_FFLG  = --assert
B_acc_TOP     = acc_tb
B_acc_SRC     = ../acceptance/acc_tb.sv $(SENS_DUT)
# (no assertion binds: as acceptance.sh runs it; several of its tests force faults, e.g. bug_fix2 holds the
# ADC's valid low to prove the conversion timeout, which sensing_assertions.sv's a_valid_all_enabled flags)
B_acc_COV     = $(WRAP_COV)
B_acc_FLG     = $(RTC_INC) -GAW=16 -GNADC=4
# (acceptance.sh's ACC_TESTS, in its order)
ACC_TESTS = regmap_reset regmap_rw strobes addr_alias poll_sequence alarm_change \
            poll_enable manual fifo irq clock_regs calibration reset_sys reset_por \
            rtc_time rtc_pl031 rtc_stall bug_rtc_npor bug_rtc_npor2 bug_rtc_rstrel \
            bug_fix4 bug_fix2 bug_fsm_stale bug_fsm_stale2 bug_fix1 bug_fix3 bug_tmo_div \
            bug_clk_strb bug_f5 bug_f6 bug_f8 bug_rtclr_fwd bug_f18 soak reset_storm

FREE_BENCHES = fifo fsm adc adccal
IP_BENCHES   = rtc rtcdir rtcclo wrapper wrapdir gap clo multi
BENCHES      = $(FREE_BENCHES) $(IP_BENCHES)
CODE_BENCHES = $(BENCHES) soak rob

# Soak seeds collected for coverage here (the 10-seed pass/fail soak is
# `make -C ../../Wrapper soak`; these runs are the same bench with the models).
SEEDS     ?= 3
SEED_LIST  = $(shell seq 1 $(SEEDS))

.PHONY: $(BENCHES) soak acc $(addprefix code_,$(CODE_BENCHES)) free all code report gate holes code_report clean
.NOTPARALLEL:

# ---- functional (covergroups + SVA) -----------------------------------------
define func_build
	@echo "===== COVERAGE: $(1) ====="
	@mkdir -p $(OBJ)
	@rm -f coverage_$(1)*.dat
	$(RUN_LIMITED) $(VERILATOR) $(VL_COMMON) --coverage-user $(DEFS) $(B_$(1)_FLG) $(B_$(1)_FFLG) \
	    --Mdir $(OBJ)/obj_$(1) --top $(B_$(1)_TOP) -o V$(1) $(B_$(1)_SRC) $(B_$(1)_COV) > build_$(1).log 2>&1 \
	    || { tail -30 build_$(1).log; false; }
endef

$(BENCHES):
	$(call func_build,$@)
	$(OBJ)/obj_$@/V$@ $(B_$@_RUN) $(B_$@_FRUN) +verilator+coverage+file+coverage_$@.dat > run_$@.log 2>&1; \
	    grep -E "^FAIL|TIMEOUT|%Error|Assertion|=== " run_$@.log | tail -40
	@test -s coverage_$@.dat || { echo "ERROR: $@ wrote no coverage file (did the run abort?)"; tail -5 run_$@.log; false; }

soak:
	$(call func_build,soak)
	@for s in $(SEED_LIST); do \
	    $(OBJ)/obj_soak/Vsoak +seed=$$s +verilator+coverage+file+coverage_soak_$$s.dat > run_soak_$$s.log 2>&1; \
	    grep -E "^FAIL|TIMEOUT|%Error|Assertion|=== " run_soak_$$s.log | tail -20; \
	    test -s coverage_soak_$$s.dat || { echo "ERROR: soak seed $$s wrote no coverage file"; exit 1; }; \
	done

acc:
	$(call func_build,acc)
	@for t in $(ACC_TESTS); do \
	    $(OBJ)/obj_acc/Vacc +test=$$t +verilator+coverage+file+coverage_acc_$$t.dat > run_acc_$$t.log 2>&1; \
	    grep -E "^FAIL|TIMEOUT|%Error|Assertion|=== " run_acc_$$t.log | tail -5; \
	    test -s coverage_acc_$$t.dat || { echo "ERROR: acc test $$t wrote no coverage file"; exit 1; }; \
	done

# ---- code coverage (line / branch / toggle; no covergroup models) -----------
$(addprefix code_,$(CODE_BENCHES)): code_%:
	@echo "===== CODE COVERAGE: $* ====="
	@mkdir -p $(OBJ)
	@rm -f coverage_$*_code.dat
	$(RUN_LIMITED) $(VERILATOR) $(VL_COMMON) --coverage-line --coverage-toggle $(DEFS) $(B_$*_FLG) \
	    --Mdir $(OBJ)/obj_$*_code --top $(B_$*_TOP) -o V$*_code $(B_$*_SRC) > build_$*_code.log 2>&1 \
	    || { tail -30 build_$*_code.log; false; }
	$(OBJ)/obj_$*_code/V$*_code $(B_$*_RUN) +verilator+coverage+file+coverage_$*_code.dat > run_$*_code.log 2>&1; \
	    grep -E "TIMEOUT|%Error|=== " run_$*_code.log | tail -5
	@test -s coverage_$*_code.dat || { echo "ERROR: code_$* wrote no coverage file"; tail -5 run_$*_code.log; false; }

# ---- groups (sequential - one core) -----------------------------------------
free:
	$(foreach b,$(FREE_BENCHES),$(MAKE) $(b) &&) true
	$(MAKE) report

all:
	$(foreach b,$(BENCHES),$(MAKE) $(b) &&) true
	$(MAKE) soak
	$(MAKE) acc
	$(MAKE) report

code:
	$(foreach b,$(CODE_BENCHES),$(MAKE) code_$(b) &&) true
	$(MAKE) code_report

# ---- reports -----------------------------------------------------------------
# The UVM benches write their own coverage.dat; merge them when present.
UVM_DATS = $(wildcard ../uvm/fifo/coverage.dat ../uvm/wrapper/coverage.dat)
FUNC_DATS = $(filter-out %_code.dat,$(wildcard coverage_*.dat))
CODE_DATS = $(wildcard coverage_*_code.dat)

merged.dat: FORCE
	verilator_coverage --write merged.dat $(FUNC_DATS) $(UVM_DATS)

report: merged.dat
	@echo "===== MERGED FUNCTIONAL COVERAGE: $(words $(FUNC_DATS)) block runs + $(words $(UVM_DATS)) UVM runs ====="
	@python3 holes.py merged.dat

gate: merged.dat
	@echo "===== FUNCTIONAL COVERAGE GATE: $(words $(FUNC_DATS)) block runs + $(words $(UVM_DATS)) UVM runs ====="
	@python3 holes.py merged.dat --all --gate

holes: merged.dat
	@python3 holes.py merged.dat --all

code_report:
	verilator_coverage --write merged_code.dat $(CODE_DATS)
	@echo "===== CODE COVERAGE (line + branch per source line, union over instances and runs) ====="
	@rm -rf annotate && verilator_coverage --annotate annotate --annotate-min 1 merged_code.dat > /dev/null
	@echo "Annotated sources: verif/cov/annotate/ (per-instance view; the gate below is the union)"
	@SENS_CFG=$(SENS_CFG) python3 code_holes.py merged_code.dat --gate

FORCE:

clean:
	rm -rf $(OBJ)/obj_* obj_* coverage_*.dat merged.dat merged_code.dat annotate build_*.log run_*.log *.vcd
