# opensoc_sim.f -- simulation-only models for the open SoC, read together with
# opensoc.f (same format). Never read these in synthesis: there the macros and
# the standard cell come from their libraries.

# DFFRAM512x32 block (behavioural, holds Do0 while EN0 is low)
sim/dffram512x32_model.v
# sar_afe analog macro (behavioural; makes its own input signal)
../../agriculture_soc_main/ADC/sim/sar_afe_model.v
# the standard cell of the ADC's comparator latch
../../agriculture_soc_main/ADC/sim/sky130_fd_sc_hd__nand2_1.v
