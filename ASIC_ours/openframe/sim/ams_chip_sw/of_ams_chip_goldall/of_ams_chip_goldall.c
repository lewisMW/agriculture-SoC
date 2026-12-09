/*
 * of_ams_chip_goldall.c -- ../of_ams_chip_golden with all four converters on (the comparison mode of BOARD.md U1),
 * for the golden runs with delays, in which converter 1 (sar_macro_hv) and converter 2 (sar_macro) are extracted
 * and 0 and 3 schematic: each pair then has one extracted converter; run by ../../run_ams_chip.sh.
 */
#define OFAC_MASK 0xFu
#include "../of_ams_chip_golden/of_ams_chip_golden.c"
