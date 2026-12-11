# -----------------------------------------------------------------------------
# Wrapper/fix_benches.mk - the benches of the fixes made after the review of
# build 17m, one per fix, each a new file (the directory's Makefile and the
# team's benches are not changed for them). Run from Wrapper/:
#
#   make -f fix_benches.mk rstpulse   sens_rstpulse_tb: a converter reset written
#                                     as a pulse is taken at every phase and divider
#                                     Pass: "=== RSTPULSE: n PASSED, 0 FAILED ==="
#   make -f fix_benches.mk prescale   sens_prescale_rst_tb: rtc_prescale returns to its
#                                     reset value at a system reset, the RTC's time kept
#                                     Pass: "=== PRESCALE-RST: n PASSED, 0 FAILED ==="
#   make -f fix_benches.mk flags      sens_flags_tb: status bit 7 (the last sample read found
#                                     the FIFO empty) and bit 8 (the last trigger was dropped)
#                                     Pass: "=== FLAGS: n PASSED, 0 FAILED ===" (FL_DEFS= builds
#                                     it for a wrapper without the flags' logic: it must fail)
#   make -f fix_benches.mk all        every bench above
#
# Each takes the Makefile's settings (SENS_CFG, WRAP_RTL, BUILD_ROOT, ...):
# SENS_CFG=open builds without the licensed RTC block.
# -----------------------------------------------------------------------------
include ../verif/block_tb.mk

.PHONY: all rstpulse prescale flags

all: rstpulse prescale flags

rstpulse:
	$(call tb_run,fix_rstpulse,sens_rstpulse_tb,./sens_rstpulse_tb.sv $(SENS_DUT),$(RTC_INC),)

prescale:
	$(call tb_run,fix_prescale,sens_prescale_rst_tb,./sens_prescale_rst_tb.sv $(SENS_DUT),$(RTC_INC),)

FL_DEFS ?= -DFL_MIRROR
flags:
	$(call tb_run,fix_flags,sens_flags_tb,./sens_flags_tb.sv $(SENS_DUT),$(RTC_INC) $(FL_DEFS),)
