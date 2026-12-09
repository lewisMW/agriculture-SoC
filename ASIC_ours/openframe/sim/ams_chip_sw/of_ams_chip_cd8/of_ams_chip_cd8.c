/*
 * of_ams_chip_cd8.c -- ../of_ams_chip_logger with adc_clkdiv 8: a single-ended sensor that reaches ground against
 * VINN at 1.40 V (BOARD.md A5, T2; the floor with mismatch margin is 0.683 V at the reset clock); run by
 * ../../run_ams_chip.sh.
 */
#define OFAC_CLKDIV 8u
#include "../of_ams_chip_logger/of_ams_chip_logger.c"
