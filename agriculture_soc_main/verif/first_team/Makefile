# -----------------------------------------------------------------------------
# verif/first_team/Makefile - the first digital team's own benches (2025), run
# unchanged against the modules they were written for.
#
#   make          all three
#   make fsm      control state machine bench + the state machine (both as of d46e869)
#   make rtc      RTC control bench + the RTC control (both as of d46e869)
#   make wrapper  FIFO-version wrapper bench + that wrapper, its ADC stand-in, the
#                 analog-mux stand-in and the FIFO, all as of 2cf7c1f (the last
#                 commit of the bench's author on them)
# (The FIFO bench of the same team runs in ../../FIFO, "make all", on the FIFO in
# the chip, in its original text.)
#
# Why from history: three of these modules were later overwritten or changed in
# place (FSM/wrapper_control.v in #145; RTC/rtc_control.v in #72, whose two
# commented-out port lines make it fail to compile; Dummy/dummy_adc.v in #72),
# so their 2025 text is taken from the commit named, with `git show`, into the
# build directory. No line of the benches or of the modules is changed. This
# needs a checkout with history (not a shallow clone).
#
# What the benches check is their own: the state machine bench prints
# "Test Case N Failed" on a failure, the RTC bench "Timeout waiting for RTC
# interrupt", the wrapper bench stops with $error ("Assertion failed!"). The
# rules below turn that into
# the "=== NAME: N PASSED, M FAILED ===" line run_all_tests.sh reads.
#
# Simulator: Verilator, as the benches were written for. Known difference: the
# state machine mixes a blocking and a non-blocking assignment to adc_enable in
# its output block; Verilator (and synthesis) give the intended 1, an
# event-driven simulator (Icarus, Xcelium) keeps the non-blocking 0 and the
# bench reports Test Case 1 as failed.
#
# One core / BUILD_ROOT: see ../block_tb.mk.
# -----------------------------------------------------------------------------
include ../block_tb.mk

REV_TEAM = d46e869   # the first team's design as last integrated by them (31 May 2025)
REV_WRAP = 2cf7c1f   # the FIFO-version wrapper and its bench, last commit of their author (12 Feb 2025)

SRC = $(OBJ)/first_team_src

# $(call from_git,rev,path-in-repo,file-in-SRC)
define from_git
	@mkdir -p $(SRC)/$(strip $(1))
	cd $(AGRI) && git show $(strip $(1)):$(strip $(2)) > $(abspath $(SRC))/$(strip $(1))/$(strip $(3))
endef

# $(call verdict,name,log,fail-pattern,pass-pattern): one summary line from the
# exit status of the bench run (in $$st) and the bench's own messages
define verdict
if [ $$st -eq 0 ] && ! grep -q -E '$(3)' $(2) && grep -q -E '$(4)' $(2); then \
	    echo "=== first_team_$(1): 1 PASSED, 0 FAILED ==="; \
	else \
	    echo "=== first_team_$(1): 0 PASSED, 1 FAILED ==="; tail -20 $(2); false; \
	fi
endef

.PHONY: all fsm rtc wrapper clean

all: fsm rtc wrapper

fsm:
	$(call from_git,$(REV_TEAM),agriculture_soc_main/FSM/wrapper_control_tb.v,wrapper_control_tb.v)
	$(call from_git,$(REV_TEAM),agriculture_soc_main/FSM/wrapper_control.v,wrapper_control.v)
	@mkdir -p $(OBJ)
	$(RUN_LIMITED) $(VERILATOR) $(VL_COMMON) $(TB_DEFS) --Mdir $(OBJ)/obj_ft_fsm --top wrapper_control_tb -o Vft_fsm \
	    $(SRC)/$(strip $(REV_TEAM))/wrapper_control_tb.v $(SRC)/$(strip $(REV_TEAM))/wrapper_control.v \
	    > build_ft_fsm.log 2>&1 || { tail -30 build_ft_fsm.log; false; }
	@st=0; $(OBJ)/obj_ft_fsm/Vft_fsm > run_ft_fsm.log 2>&1 || st=$$?; \
	$(call verdict,fsm,run_ft_fsm.log,Failed,finish)

rtc:
	$(call from_git,$(REV_TEAM),agriculture_soc_main/RTC/rtc_control_tb.v,rtc_control_tb.v)
	$(call from_git,$(REV_TEAM),agriculture_soc_main/RTC/rtc_control.v,rtc_control.v)
	@mkdir -p $(OBJ)
	$(RUN_LIMITED) $(VERILATOR) $(VL_COMMON) $(TB_DEFS) --Mdir $(OBJ)/obj_ft_rtc --top rtc_control_tb -o Vft_rtc \
	    $(SRC)/$(strip $(REV_TEAM))/rtc_control_tb.v $(SRC)/$(strip $(REV_TEAM))/rtc_control.v \
	    > build_ft_rtc.log 2>&1 || { tail -30 build_ft_rtc.log; false; }
	@st=0; $(OBJ)/obj_ft_rtc/Vft_rtc > run_ft_rtc.log 2>&1 || st=$$?; \
	$(call verdict,rtc,run_ft_rtc.log,Timeout,RTC Interrupt triggered)

wrapper:
	$(call from_git,$(REV_WRAP),agriculture_soc_main/Bus_Components/adc_apb_fifo_wrapper_tb.v,adc_apb_fifo_wrapper_tb.v)
	$(call from_git,$(REV_WRAP),agriculture_soc_main/Bus_Components/adc_apb_fifo_wrapper.v,adc_apb_fifo_wrapper.v)
	$(call from_git,$(REV_WRAP),agriculture_soc_main/Bus_Components/dummy_adc.v,dummy_adc.v)
	$(call from_git,$(REV_WRAP),agriculture_soc_main/Bus_Components/dummy_amux.v,dummy_amux.v)
	$(call from_git,$(REV_WRAP),agriculture_soc_main/FIFO/fifo_apb_adc.v,fifo_apb_adc.v)
	@mkdir -p $(OBJ)
	$(RUN_LIMITED) $(VERILATOR) $(VL_COMMON) $(TB_DEFS) --Mdir $(OBJ)/obj_ft_wrap --top adc_apb_fifo_wrapper_tb -o Vft_wrap \
	    $(addprefix $(SRC)/$(strip $(REV_WRAP))/,adc_apb_fifo_wrapper_tb.v adc_apb_fifo_wrapper.v dummy_adc.v dummy_amux.v fifo_apb_adc.v) \
	    > build_ft_wrap.log 2>&1 || { tail -30 build_ft_wrap.log; false; }
	@st=0; $(OBJ)/obj_ft_wrap/Vft_wrap > run_ft_wrap.log 2>&1 || st=$$?; \
	$(call verdict,wrapper,run_ft_wrap.log,Assertion failed,Simulation Completed)

clean:
	rm -rf $(SRC) $(OBJ)/obj_ft_* build_ft_*.log run_ft_*.log waveform.vcd *.vcd
