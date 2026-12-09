/*
 * of_ams_chip_plumb.c -- ../of_ams_chip_logger with all four converters on and no calibration: the first
 * mixed-signal chip run (../../run_ams_chip.sh, part A), which proves the path from each pad to its
 * converter and on to UART2 before anything slower is run.
 */
#define OFAC_MASK 0xFu
#define OFAC_CAL  0
#define OFAC_N    3u
#include "../of_ams_chip_logger/of_ams_chip_logger.c"
