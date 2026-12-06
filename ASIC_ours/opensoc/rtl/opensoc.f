# opensoc.f -- the RTL of the open SoC, in read order, for synthesis and
# simulation. This list alone decides what is read.
#
# Format: one entry per line. Paths are relative to ASIC_ours/opensoc/, or
# start with $HAZARD3/ for files of the Hazard3 tree that fetch_hazard3.sh puts
# in ip/hazard3. "+incdir+<path>" and "+define+<NAME>[=value]" lines; "#" starts
# a comment. Simulation-only models are in opensoc_sim.f.
#
# Hard macros (no RTL here; the flow takes their .lib/.lef):
#   DFFRAM512x32       u_soc/u_ram/u_blk0 .. u_blk3
#   sar_afe            u_soc/u_sensing/u_adc/u_afe
#   sky130_fd_sc_hd__nand2_1 (standard cell, instantiated by sar_comp_latch)
#
# Options:
#   +define+OPENSOC_RAM_2BLK   two RAM blocks (4 kbyte) instead of four (8 kbyte)

+incdir+$HAZARD3/hdl

# Read order: the team's files and the pad block first, because several
# third-party files set `default_nettype none and one of them (the timer, read
# last of them) leaves it set; the team's files rely on implicit nets.

# The team's sensing peripheral and ADC. The state machine, the wrapper and the RTC
# control are the first digital team's 2025 files, brought up to today's interfaces
# in place (each file's header says what changed): FSM/wrapper_control.v declares
# wrapper_control_2, Wrapper/adc_apb_wrapper_rev1.v declares adc_apb_wrapper_rev2,
# RTC/rtc_control_v1core.v declares rtc_control_2 around RTC/rtc_control.v. Never
# list FSM/wrapper_control_2.v, Wrapper/adc_apb_wrapper_rev2.v or RTC/rtc_control_2.v
# with them: they declare the same modules (the 2026 versions, kept as references;
# the last one wraps a licensed RTC).
../../agriculture_soc_main/FIFO/fifo_apb_adc.v
../../agriculture_soc_main/ADC/sar_comp_latch.v
../../analog/cadence/sar_adc/sarlogic/functional/verilog.v
../../agriculture_soc_main/ADC/sar_adc.v
../../agriculture_soc_main/FSM/wrapper_control.v
../../agriculture_soc_main/RTC/rtc_control.v
../../agriculture_soc_main/RTC/rtc_control_v1core.v
../../agriculture_soc_main/Dummy/dummy_amux.v
../../agriculture_soc_main/Dummy/dummy_pll.v
../../agriculture_soc_main/Wrapper/adc_apb_wrapper_rev1.v

# ChipFoundry's pad-configuration block (Apache-2.0), as the nanosoc OpenFrame design
../openframe/rtl/CF_gpio_config.v

# Hazard3 processor (Apache-2.0)
$HAZARD3/hdl/arith/hazard3_alu.v
$HAZARD3/hdl/arith/hazard3_branchcmp.v
$HAZARD3/hdl/arith/hazard3_mul_fast.v
$HAZARD3/hdl/arith/hazard3_muldiv_seq.v
$HAZARD3/hdl/arith/hazard3_onehot_encode.v
$HAZARD3/hdl/arith/hazard3_onehot_priority.v
$HAZARD3/hdl/arith/hazard3_onehot_priority_dynamic.v
$HAZARD3/hdl/arith/hazard3_priority_encode.v
$HAZARD3/hdl/arith/hazard3_shift_barrel.v
$HAZARD3/hdl/hazard3_csr.v
$HAZARD3/hdl/hazard3_decode.v
$HAZARD3/hdl/hazard3_frontend.v
$HAZARD3/hdl/hazard3_instr_decompress.v
$HAZARD3/hdl/hazard3_irq_ctrl.v
$HAZARD3/hdl/hazard3_pmp.v
$HAZARD3/hdl/hazard3_power_ctrl.v
$HAZARD3/hdl/hazard3_regfile_1w2r.v
$HAZARD3/hdl/hazard3_triggers.v
$HAZARD3/hdl/hazard3_core.v
$HAZARD3/hdl/hazard3_cpu_1port.v

# Hazard3 debug module and JTAG transport (Apache-2.0)
$HAZARD3/hdl/debug/cdc/hazard3_reset_sync.v
$HAZARD3/hdl/debug/cdc/hazard3_sync_1bit.v
$HAZARD3/hdl/debug/cdc/hazard3_apb_async_bridge.v
$HAZARD3/hdl/debug/dm/hazard3_dm.v
$HAZARD3/hdl/debug/dtm/hazard3_jtag_dtm_core.v
$HAZARD3/hdl/debug/dtm/hazard3_jtag_dtm.v

# libfpga (Hazard3's example-SoC library, WTFPL-style licence): bus fabric,
# UART, SPI and their helpers
$HAZARD3/example_soc/libfpga/common/onehot_mux.v
$HAZARD3/example_soc/libfpga/common/reset_sync.v
$HAZARD3/example_soc/libfpga/common/sync_fifo.v
$HAZARD3/example_soc/libfpga/common/clkdiv_frac.v
$HAZARD3/example_soc/libfpga/cdc/sync_1bit.v
$HAZARD3/example_soc/libfpga/busfabric/ahbl_splitter.v
$HAZARD3/example_soc/libfpga/busfabric/ahbl_to_apb.v
$HAZARD3/example_soc/libfpga/busfabric/apb_splitter.v
$HAZARD3/example_soc/libfpga/peris/uart/uart_regs.v
$HAZARD3/example_soc/libfpga/peris/uart/uart_mini.v
$HAZARD3/example_soc/libfpga/peris/spi/spi_regs.v
$HAZARD3/example_soc/libfpga/peris/spi/spi_mini.v

# RISC-V timer of Hazard3's example SoC (Apache-2.0); it leaves
# `default_nettype none set, so it is read after the other third-party files
$HAZARD3/example_soc/soc/peri/hazard3_riscv_timer.v

# This design (every file of it is correct with `default_nettype none)
rtl/opensoc_bootrom.v
rtl/opensoc_rom.v
rtl/opensoc_ram.v
rtl/opensoc_gpio.v
rtl/opensoc.v
rtl/opensoc_scan_cfg.v
rtl/openframe_project_wrapper.v
