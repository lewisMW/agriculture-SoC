# -----------------------------------------------------------------------------
# verif/uvm/wrapper/Makefile — UVM bench for the whole sensing peripheral
# (module adc_apb_wrapper_rev2: RTC controller + FSM + ADC + FIFO) over APB.
# Builds what the present chip builds (SENS_CFG=ref2026 for the 2026 modules;
# ../../sens_rtl.mk).
#
#   make                          build + run sensing_full_test (ARM IP needed)
#   make TEST=sensing_smoke_test  pick a test
#   make SEED=1234                different random seed
#   make run / make report        re-run / coverage holes
#
# Sign-off results MUST come from a run against the real PL031:
#   export ARM_IP_LIBRARY_PATH=/path/to/nanosoc_arm_ip  &&  make
# -----------------------------------------------------------------------------
include ../../verilator_1core.mk

# build directory: BUILD_ROOT/uvm_wrapper when BUILD_ROOT is set (local disk), else obj_dir
UVM_OBJ = $(if $(BUILD_ROOT),$(BUILD_ROOT)/uvm_wrapper,obj_dir)

ROOT   = ../../..
TOP    = sensing_tb_top
TEST  ?= sensing_full_test
SEED  ?= 1
VERB  ?= UVM_LOW

ifeq ($(STUB_RTC),1)
  $(error STUB_RTC=1: the PL031 stand-in it named is not in the repository; without the licensed RTC block use SENS_CFG=open)
else
  ifeq ($(wildcard $(RTC_IP)),)
    $(error ARM PL031 not found at '$(RTC_IP)'. Set ARM_IP_LIBRARY_PATH)
  endif
  RTC_FILES = $(shell find $(RTC_IP) -type f -name "*.v")
  RTC_INC   = -I$(RTC_IP)
endif

include ../../sens_rtl.mk

# the nanosoc-side APB and RTC-boundary covergroups (nanosoc/system/verif/cov), bound to the wrapper as the
# coverage block runs bind them: this bench resets the peripheral during traffic under its scoreboard (its
# reset sequences), and only here is the reset-during-activity group (cg_sens_rst) measured
NSC_DIR = $(ROOT)/../nanosoc/system/verif/cov
NSC_COV = $(NSC_DIR)/nsc_sens_apb_cov.sv $(NSC_DIR)/nsc_rtc_boundary_cov.sv $(NSC_DIR)/nsc_bind_sensing.sv

FILES = $(VL_UVM) \
        ../apb/apb_if.sv sample_if.sv ../apb/apb_uvm_pkg.sv sensing_uvm_pkg.sv sensing_tb_top.sv \
        $(WRAP_RTL) \
        $(FSM_RTL) \
        $(ROOT)/FIFO/fifo_apb_adc.v \
        $(ROOT)/ADC/sar_adc.v \
        $(ROOT)/../analog/cadence/sar_adc/sarlogic/functional/verilog.v \
        $(ROOT)/ADC/sim/sar_macro_model.v \
        $(ROOT)/Dummy/dummy_amux.v $(ROOT)/Dummy/dummy_pll.v \
        $(RTC_RTL) \
        ../../cov/fifo_cov.sv ../../cov/fsm_cov.sv ../../cov/rtc_cov.sv ../../cov/wrapper_cov.sv \
        $(NSC_COV) \
        ../../sensing_assertions.sv

.PHONY: all build run report clean

# build -> run -> report must stay in order: verilator_1core.mk exports
# MAKEFLAGS=-j$(JOBS), so with JOBS>1 `run` would otherwise start alongside
# `build` and execute the PREVIOUS binary. (Verilator's own C++ compile in
# obj_dir still uses JOBS.)
.NOTPARALLEL:

all: build run report

build:
	@echo "===== BUILD $(TOP) (single core; first UVM build is slow) ====="
	$(RUN_LIMITED) $(VERILATOR) $(VL_COMMON) $(VL_COV_UVM) --assert --Mdir $(UVM_OBJ) -DSIMULATION $(FSM_DEFS) $(RTC_INC) --top $(TOP) -o V$(TOP) \
	    $(FILES) > build.log 2>&1 || { grep -E "^%Error" build.log | head -30; tail -5 build.log; false; }
	@grep -c "^%Warning" build.log | xargs echo "warnings (see build.log):"

run:
	$(UVM_OBJ)/V$(TOP) +UVM_TESTNAME=$(TEST) +UVM_VERBOSITY=$(VERB) +verilator+seed+$(SEED) \
	    +verilator+coverage+file+coverage.dat | tee run.log

report:
	@python3 ../../cov/holes.py coverage.dat

clean:
	rm -rf $(UVM_OBJ) obj_dir build.log run.log coverage.dat
