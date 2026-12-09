/*
 * of_ams_chip_plumb6.c -- ../of_ams_chip_plumb with the second sensing peripheral (a chip with it: six converters):
 * after each sample of the first, one of the second, plain (no zero, no lift); run by ../../run_ams_chip.sh.
 */
#define OFAC_P2
#define OFAC_P2_AUX 0x0u
#include "../of_ams_chip_plumb/of_ams_chip_plumb.c"
