/*
 * of_ams_chip_golden6.c -- ../of_ams_chip_golden with the second sensing peripheral: converter 4 with lift 1x
 * (0x100 bits [3:2] = 10) and converter 5 with lift 01 (bits [9:8] = 01) for sensors near ground; both keep the
 * reset trim and a zero taken with the same lift (0x100 bit 0 and bit 10 with the lifts) is printed first, to be
 * subtracted (BOARD.md, the lifted lane's rule); run by ../../run_ams_chip.sh, scenario golden6.
 */
#define OFAC_P2
#define OFAC_P2_AUX  0x108u
#define OFAC_P2_ZAUX 0x509u
#include "../of_ams_chip_golden/of_ams_chip_golden.c"
