/*
 * of_logger_sim.c -- of_logger as a simulation can run it: the same source with
 * one thing changed, the length of the RTC's second. 10,000 clock cycles in
 * place of 10 million: a sample every 100,000 cycles, 10 ms at the board's
 * 10 MHz, which leaves time to print each line at 38,400 baud (a line with
 * four converters' codes, about 30 characters, takes about 8 ms).
 *
 * sim/run_board_sim.sh runs this one. What goes into the board's flash is
 * ../of_logger.
 */
#define OF_LOGGER_RTC_PRESCALE 5000u
#include "../of_logger/of_logger.c"
