/*
 * of_adc_clkdiv_short.c -- of_adc_clkdiv with its short list, (4, 8) (16, 0) (5, 9) (2, 2), for the runs with delays
 * (sim/run_adc_clkdiv.sh picks it for "sdf"). A program of its own rather than a define, because build 7's
 * sim/run_gl_sim.sh passes no defines to a program.
 */
#define OF_ADC_CLKDIV_SHORT
#include "../of_adc_clkdiv/of_adc_clkdiv.c"
