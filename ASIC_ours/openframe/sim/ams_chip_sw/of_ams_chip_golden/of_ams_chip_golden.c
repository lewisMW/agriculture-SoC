/*
 * of_ams_chip_golden.c -- the golden run's program (../../run_ams_chip.sh, scenario "golden"): ../of_ams_chip_logger,
 * the documented sequence (F1, the calibration through the zero switches with the converters' second calibration
 * waited out, the zero, the switches opened, RTC polling), converters 1 and 3 (U1), with what makes it shorter
 * to simulate and nothing of the sequence left out: no first line, 30 RTC ticks (ms) of settling after the
 * switches open (VINN's bias, 66.7 kohm x 100 nF, back from the 0.24-0.34 V the joined pins put on it to about
 * 0.27 LSB at worst: 4.5 time constants),
 * and four samples.
 */
#define OFAC_TINY
#define OFAC_SETTLE 30u
#define OFAC_N 4u
#include "../of_ams_chip_logger/of_ams_chip_logger.c"
