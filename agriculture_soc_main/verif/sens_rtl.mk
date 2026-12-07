# -----------------------------------------------------------------------------
# sens_rtl.mk - which file of each module of the sensing peripheral the benches
# build. Included by block_tb.mk (ADC/, FSM/, FIFO/, RTC/, Wrapper/,
# first_team/), cov/Makefile and uvm/wrapper/Makefile; lint_check.py,
# sva_mut/run_mutations.py, acceptance/acceptance.sh and
# ../AMS/run_wrapper_ams.sh take the same SENS_CFG values. History and the
# reasons: ../README.md.
#
#   SENS_CFG=present  (default) what the present chip builds
#                     (nanosoc/flist/project/accelerator_digital.flist):
#                     FSM/wrapper_control.v      module wrapper_control_2, the
#                                                first team's state machine
#                                                carried forward
#                     Wrapper/adc_apb_wrapper_rev1.v  module adc_apb_wrapper_rev2,
#                                                the first team's FIFO wrapper
#                                                carried forward
#                     RTC/rtc_control_2.v        + the licensed RTC block
#   SENS_CFG=ref2026  the modules written in 2026, kept for comparison:
#                     FSM/wrapper_control_2.v, Wrapper/adc_apb_wrapper_rev2.v,
#                     RTC/rtc_control_2.v
#   SENS_CFG=open     the open SoC's set: as present, with the RTC control
#                     RTC/rtc_control_v1core.v + RTC/rtc_control.v (no licensed
#                     block). The benches that look inside rtc_control_2, and
#                     every build that binds verif/sensing_assertions.sv (its
#                     rtc_sva reads rtc_control_2's internals), do not build
#                     with it; use acceptance/acceptance.sh --config open.
# FSM_RTL, WRAP_RTL and RTC_RTL override one module each, e.g.
#   make -C Wrapper clo FSM_RTL=../FSM/wrapper_control_2.v
# Both files of a pair declare the same module: never read both.
# -----------------------------------------------------------------------------
SENS_RTL_DIR := $(patsubst %/,%,$(dir $(lastword $(MAKEFILE_LIST))))/..

SENS_CFG ?= present
ifeq ($(filter $(SENS_CFG),present ref2026 open),)
  $(error SENS_CFG must be present, ref2026 or open, not '$(SENS_CFG)')
endif

ifeq ($(SENS_CFG),ref2026)
  FSM_RTL  ?= $(SENS_RTL_DIR)/FSM/wrapper_control_2.v
  WRAP_RTL ?= $(SENS_RTL_DIR)/Wrapper/adc_apb_wrapper_rev2.v
else
  FSM_RTL  ?= $(SENS_RTL_DIR)/FSM/wrapper_control.v
  WRAP_RTL ?= $(SENS_RTL_DIR)/Wrapper/adc_apb_wrapper_rev1.v
endif
# RTC_FILES (the licensed RTC block's sources, or the STUB_RTC stand-in) is
# set by the including makefile; it is expanded where RTC_RTL is used.
ifeq ($(SENS_CFG),open)
  RTC_RTL  ?= $(SENS_RTL_DIR)/RTC/rtc_control_v1core.v $(SENS_RTL_DIR)/RTC/rtc_control.v
else
  RTC_RTL  ?= $(SENS_RTL_DIR)/RTC/rtc_control_2.v $(RTC_FILES)
endif

# The state machine of FSM/wrapper_control.v keeps the first team's 5-bit state
# register, current_state; the benches that force the state register
# (Wrapper/sens_rob_tb.sv) select it with FSM_V1CORE ("v1core" is that file's
# marker for its edits).
FSM_DEFS ?= $(if $(filter %/wrapper_control.v,$(FSM_RTL)),-DFSM_V1CORE)
