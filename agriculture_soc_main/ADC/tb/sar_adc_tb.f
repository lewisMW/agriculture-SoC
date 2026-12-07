// sar_adc_tb: sources, relative to the repo root (run from there).
// Synthesisable sar_adc
agriculture_soc_main/ADC/sar_adc.v
analog/cadence/sar_adc/sarlogic/functional/verilog.v
// Simulation-only model of the macros on the core (sar_macro, sar_macro_hv)
agriculture_soc_main/ADC/sim/sar_macro_model.v
// The wrapper's sampling FSM (the present chip's file; FSM/wrapper_control_2.v
// is the 2026 one with the same module name), and the testbench
agriculture_soc_main/FSM/wrapper_control.v
agriculture_soc_main/ADC/tb/sar_adc_tb.v
