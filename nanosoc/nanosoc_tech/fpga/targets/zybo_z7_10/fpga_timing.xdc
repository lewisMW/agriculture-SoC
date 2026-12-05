##################################################################################
##                                                                              ##
## Zybo Z7-10 timing (PL-only target)                                           ##
##                                                                              ##
##################################################################################
#
# The build flow adds only fpga_pinmap.xdc, so the constraints live there:
# sysclk is 125 MHz (create_clock in fpga_pinmap.xdc); the MMCM's 25 MHz output,
# which clocks the whole design, is derived from it automatically. The button
# and LEDs are false paths. This file is here so every target directory has the
# same layout.
