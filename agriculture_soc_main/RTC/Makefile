# -----------------------------------------------------------------------------
# RTC/Makefile - RTC control block benches.
# The present chip's RTC control, RTC/rtc_control_2.v with the licensed RTC block:
#   make        tb_rtc_control       directed (P01-P32)
#   make rand   tb_rtc_control_rand  constrained-random collision / liveness
#   make clo    tb_rtc_closure       closure tests RTC-1..RTC-12 (+ FIX-1) with
#                                    the bound SVA (--assert)
#   The PL031 comes from ARM_IP_LIBRARY_PATH (STUB_RTC=1 is refused: the
#   stand-in it named is not in the repository; without the licensed block,
#   use the open SoC's RTC control below)
# The open SoC's RTC control, RTC/rtc_control_v1core.v (module rtc_control_2)
# over the first team's RTC/rtc_control.v, no licensed block:
#   make v1core tb_rtc_control_v1core  self-checking unit bench (Icarus), V1_SEEDS
#                                      seeds, each with and without torn-copy
#                                      injection at the clock-domain crossing
# Explicit file lists: this directory holds two files of module rtc_control_2,
# rtc_control.v, *_old.v and older testbenches; never glob it.
# One core / BUILD_ROOT: see ../verif/block_tb.mk.
# -----------------------------------------------------------------------------
include ../verif/block_tb.mk

RTC_DUT   = ./rtc_control_2.v $(RTC_FILES)
DIR_FILES = ./tb_rtc_control.v $(RTC_DUT)
RND_FILES = ./tb_rtc_control_rand.v $(RTC_DUT)
CLO_FILES = ./tb_rtc_closure.sv $(RTC_DUT) $(SVA_FILE)

RTC_FLAGS = $(RTC_INC) -Wno-WIDTHEXPAND

IVERILOG ?= iverilog
VVP      ?= vvp
V1_SEEDS ?= 1 2 3 4 5 6

.PHONY: all rand clo v1core clean

all:
	$(call tb_run,rtc,tb_rtc_control,$(DIR_FILES),$(RTC_FLAGS) --trace,)

rand:
	$(call tb_run,rtc_rand,tb_rtc_control_rand,$(RND_FILES),$(RTC_FLAGS) --trace,)

clo:
	$(call tb_run,rtc_clo,tb_rtc_closure,$(CLO_FILES),$(RTC_FLAGS) --assert,)

v1core:
	@mkdir -p $(OBJ)
	$(IVERILOG) -g2012 -s tb_rtc_control_v1core -o $(OBJ)/rtc_v1core.vvp \
	    ./rtc_control.v ./rtc_control_v1core.v ./tb_rtc_control_v1core.v
	@np=0; nf=0; for s in $(V1_SEEDS); do for inj in "" "+inject"; do \
	    lg=run_rtc_v1core_$$s$${inj:+_inj}.log; \
	    $(VVP) -n $(OBJ)/rtc_v1core.vvp +seed=$$s $$inj > $$lg 2>&1; \
	    l="$$(grep -E '^TEST rtc_v1core' $$lg)"; echo "seed $$s $${inj:-plain}: $$l"; \
	    if [ "$$l" = "TEST rtc_v1core PASS" ]; then np=$$((np+1)); else nf=$$((nf+1)); fi; \
	done; done; echo "=== RTC-V1CORE: $$np PASSED, $$nf FAILED ==="; [ $$nf = 0 ]

clean:
	rm -rf $(OBJ)/obj_rtc* $(OBJ)/rtc_v1core.vvp obj_dir build_*.log run_rtc_v1core_*.log waveform.vcd
