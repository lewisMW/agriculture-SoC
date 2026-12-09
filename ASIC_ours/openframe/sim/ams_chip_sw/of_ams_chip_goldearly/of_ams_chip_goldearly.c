/*
 * of_ams_chip_goldearly.c -- ../of_ams_chip_golden with the zero switches opened as soon as the calibration's status
 * bits read idle (today's finding: the converters' second calibration is still running then): the golden run's
 * control; run by ../../run_ams_chip.sh.
 */
#define OFAC_EARLY_OPEN 1
#include "../of_ams_chip_golden/of_ams_chip_golden.c"
