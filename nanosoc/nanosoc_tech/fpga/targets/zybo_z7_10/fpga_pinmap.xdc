##################################################################################
##                                                                              ##
## Zybo Z7-10 pin map (PL-only target)                                          ##
##                                                                              ##
##################################################################################
#
# Pins from Digilent's Zybo-Z7-Master.xdc (sysclk, btn[0], led[3:0]).

# 125 MHz PL clock
set_property -dict { PACKAGE_PIN K17 IOSTANDARD LVCMOS33 } [get_ports sysclk]
create_clock -name sysclk -period 8.000 [get_ports sysclk]

# BTN0: reset while pressed (asynchronous, synchronised in the wrapper)
set_property -dict { PACKAGE_PIN K18 IOSTANDARD LVCMOS33 } [get_ports btn0]
set_false_path -from [get_ports btn0]

# LD0..LD3: heartbeat, out of reset, MMCM locked, off
set_property -dict { PACKAGE_PIN M14 IOSTANDARD LVCMOS33 } [get_ports {led[0]}]
set_property -dict { PACKAGE_PIN M15 IOSTANDARD LVCMOS33 } [get_ports {led[1]}]
set_property -dict { PACKAGE_PIN G14 IOSTANDARD LVCMOS33 } [get_ports {led[2]}]
set_property -dict { PACKAGE_PIN D18 IOSTANDARD LVCMOS33 } [get_ports {led[3]}]
set_false_path -to [get_ports {led[*]}]

# To bring the external-debugger path (pmoda in the block design) out to Pmod
# header JE instead of tying it off, add PMOD0_0..PMOD0_7 inout ports to
# nanosoc_design_wrapper.v as the pynq_z2 wrapper does, and uncomment:
#set_property -dict { PACKAGE_PIN V12 IOSTANDARD LVCMOS33 PULLDOWN true } [get_ports PMOD0_0]; # JE1
#set_property -dict { PACKAGE_PIN W16 IOSTANDARD LVCMOS33 PULLDOWN true } [get_ports PMOD0_1]; # JE2
#set_property -dict { PACKAGE_PIN J15 IOSTANDARD LVCMOS33 PULLUP   true } [get_ports PMOD0_2]; # JE3
#set_property -dict { PACKAGE_PIN H15 IOSTANDARD LVCMOS33 PULLUP   true } [get_ports PMOD0_3]; # JE4
#set_property -dict { PACKAGE_PIN V13 IOSTANDARD LVCMOS33 PULLUP   true } [get_ports PMOD0_4]; # JE7
#set_property -dict { PACKAGE_PIN U17 IOSTANDARD LVCMOS33 PULLUP   true } [get_ports PMOD0_5]; # JE8
#set_property -dict { PACKAGE_PIN T17 IOSTANDARD LVCMOS33 PULLUP   true } [get_ports PMOD0_6]; # JE9
#set_property -dict { PACKAGE_PIN Y17 IOSTANDARD LVCMOS33 PULLUP   true } [get_ports PMOD0_7]; # JE10
