/*
 * of_ams_chip_restore.c -- ../of_ams_chip_logger without the calibration: BOARD.md C4, the codes a calibration
 * found (of_ams_chip_logger prints them; 15 here, the code the calibrating runs printed for converters 1 and 3)
 * restored through the override at boot. A segment of the end-to-end run that fits a run's time limit where
 * the calibration does not (the extracted macros, the delays); run by ../../run_ams_chip.sh.
 */
#define OFAC_CAL 0
#define OFAC_RESTORE_B 0x0F0F0F0Fu
#include "../of_ams_chip_logger/of_ams_chip_logger.c"
