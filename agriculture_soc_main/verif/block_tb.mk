# -----------------------------------------------------------------------------
# block_tb.mk - shared rules for the block-level bench makefiles
# (ADC/, FSM/, FIFO/, RTC/, Wrapper/). Include it as  include ../verif/block_tb.mk
#
# Gives every block makefile:
#   - the single-core / memory-capped Verilator settings (verilator_1core.mk)
#   - (STUB_RTC=1 is refused: the PL031 stand-in it named was never in the
#     repository; without the licensed RTC block use SENS_CFG=open, which builds
#     the first team's RTC control and needs no PL031)
#   - BUILD_ROOT   build directories on another disk (see verilator_1core.mk)
#   - explicit file lists for the sensing DUT (never glob the block directories:
#     they hold legacy revisions and other testbenches)
#   - SENS_CFG=present|ref2026|open, FSM_RTL, WRAP_RTL, RTC_RTL: which file of
#     each module is built (sens_rtl.mk; default: what the present chip builds)
#   - $(call tb_run,name,top,files,verilator-flags,run-args): build without
#     coverage and run; the bench prints its own
#     "=== NAME: N PASSED, M FAILED ===" line.
# -----------------------------------------------------------------------------
BLOCK_MK_DIR := $(dir $(lastword $(MAKEFILE_LIST)))
include $(BLOCK_MK_DIR)verilator_1core.mk

AGRI   = $(BLOCK_MK_DIR)..
VERIF  = $(BLOCK_MK_DIR)

# Build-directory root for this makefile: <BUILD_ROOT>/<block dir name>, or "."
OBJ    = $(if $(BUILD_ROOT),$(BUILD_ROOT)/$(notdir $(CURDIR)),.)

ifeq ($(STUB_RTC),1)
  $(error STUB_RTC=1: the PL031 stand-in it named (verif/stubs/pl031_stub.v) is not in the repository. Without the licensed RTC block, build SENS_CFG=open (the first team's RTC control, no PL031), as acceptance.sh --config open does)
endif
# The PL031 kit directory is a flat directory of IP modules with no
# testbenches, so taking every .v in it is safe (unlike the block dirs).
RTC_FILES = $(shell find $(RTC_IP) -type f -name "*.v" 2>/dev/null)
RTC_INC   = -I$(RTC_IP)

# SAR ADC: synthesisable sar_adc + sarlogic, and the simulation-only
# behavioural model of the macros (sar_macro, sar_macro_hv, mirrored cells;
# the comparator's latch is inside them).
ADC_RTL   = $(AGRI)/ADC/sar_adc.v \
            $(AGRI)/../analog/cadence/sar_adc/sarlogic/functional/verilog.v
ADC_SIM   = $(AGRI)/ADC/sim/sar_macro_model.v
ADC_FILES = $(ADC_RTL) $(ADC_SIM)

# Which file of the state machine, the wrapper and the RTC control: FSM_RTL,
# WRAP_RTL, RTC_RTL (RTC_RTL includes RTC_FILES where it needs them), FSM_DEFS.
include $(BLOCK_MK_DIR)sens_rtl.mk

# The whole sensing peripheral (module adc_apb_wrapper_rev2 and everything under it).
SENS_DUT  = $(WRAP_RTL) \
            $(FSM_RTL) $(AGRI)/FIFO/fifo_apb_adc.v \
            $(ADC_FILES) $(AGRI)/Dummy/dummy_amux.v $(AGRI)/Dummy/dummy_pll.v \
            $(RTC_RTL)

SVA_FILE  = $(VERIF)sensing_assertions.sv

TB_DEFS   = -DSIMULATION $(FSM_DEFS)

# $(call tb_run,name,top,files,verilator-flags,run-args)
define tb_run
	@mkdir -p $(OBJ)
	$(RUN_LIMITED) $(VERILATOR) $(VL_COMMON) $(TB_DEFS) $(4) --Mdir $(OBJ)/obj_$(1) --top $(2) -o V$(1) $(3) \
	    > build_$(1).log 2>&1 || { tail -30 build_$(1).log; false; }
	$(OBJ)/obj_$(1)/V$(1) $(5)
endef

.NOTPARALLEL:

# a literal newline, for $(foreach ...) over $(call tb_run,...)
define newline


endef
