# -----------------------------------------------------------------------------
# Wrapper/fix_benches.mk - the benches of the fixes made after the review of
# build 17m, one per fix, each a new file (the directory's Makefile and the
# team's benches are not changed for them). Run from Wrapper/:
#
#   make -f fix_benches.mk rstpulse   sens_rstpulse_tb: a converter reset written
#                                     as a pulse is taken at every phase and divider
#                                     Pass: "=== RSTPULSE: n PASSED, 0 FAILED ==="
#   make -f fix_benches.mk all        every bench above
#
# Each takes the Makefile's settings (SENS_CFG, WRAP_RTL, BUILD_ROOT, ...):
# SENS_CFG=open builds without the licensed RTC block.
# -----------------------------------------------------------------------------
include ../verif/block_tb.mk

.PHONY: all rstpulse

all: rstpulse

rstpulse:
	$(call tb_run,fix_rstpulse,sens_rstpulse_tb,./sens_rstpulse_tb.sv $(SENS_DUT),$(RTC_INC),)
