/* sensing_kinds_host.c -- a host test of sw/sensing_adc.h's constants that depend on the second sensing
 * peripheral's macro kind, per converter (SENSING_ADC_2ND_KIND0 / _KIND1): which lanes have the 32-level binary
 * trim, and the common-mode floors sensing_adc_set_timing() takes for that peripheral (the higher of its two
 * converters' kinds: one adc_clkdiv for both), the first peripheral's unchanged.
 *
 * The registers of both peripherals are a page of anonymous memory mapped at their own addresses (status reads
 * 0: idle); the helper is the header's, compiled for this host. Built once per configuration by
 * run_sensing_kinds_host.sh: -DSENSING_ADC_2ND_KIND0=<n>u -DSENSING_ADC_2ND_KIND1=<n>u, and -DEXPECT_KIND0 /
 * -DEXPECT_KIND1 the kinds whose figures the checks below expect (equal to the header's in a real run; a control
 * builds them different and must fail). Ends with "=== SENSING-KINDS: <p> PASSED, <f> FAILED ===". */
#include <stdio.h>
#include <stdint.h>
#include <sys/mman.h>
#include "sensing_adc.h"

#ifndef EXPECT_KIND0
#define EXPECT_KIND0 SENSING_ADC_2ND_KIND0
#endif
#ifndef EXPECT_KIND1
#define EXPECT_KIND1 SENSING_ADC_2ND_KIND1
#endif

static int np, nf;
static void check(int ok, const char *what, long got)
{
    if (ok) np++;
    else { nf++; printf("FAIL %s: got %ld\n", what, got); }
}

/* the floors the measurements give, in mV, per kind and adc_clkdiv step (4, 8, 16, 32): BOARD.md A5 for
 * sar_macro_zg2 and for the team's comparator (kind 0: the first peripheral's; the same input pair), sar_macro_zg4's
 * README for sar_macro_zg4, each rounded up to 10 mV. -DEXPECT_FIRST_OLD expects the first peripheral's figures of
 * before 10 Dec (a typical die's 670 / 640 / 620 / 590 mV): a control that must fail K3 */
static unsigned floor_of(unsigned kind, unsigned s)
{
#ifdef EXPECT_FIRST_OLD
    static const unsigned team[4] = {670, 640, 620, 590};
#else
    static const unsigned team[4] = {690, 660, 640, 620};
#endif
    static const unsigned zg2[4] = {690, 660, 640, 620}, zg4[4] = {530, 510, 490, 470};
    return kind == 4 ? zg4[s] : kind == 2 ? zg2[s] : team[s];
}

int main(void)
{
    void *m = mmap((void *)(uintptr_t)0x60000000u, 0x2000, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED, -1, 0);
    unsigned s, k0 = EXPECT_KIND0, k1 = EXPECT_KIND1, f[4], div[4] = {4, 8, 16, 32};
    char what[160];
    if (m != (void *)(uintptr_t)0x60000000u) { printf("cannot map the register page\n"); return 2; }
    printf("INFO header kinds %u, %u; expected kinds %u, %u; SENSING_ADC_BIN_LANES_2ND 0x%x\n",
           (unsigned)SENSING_ADC_2ND_KIND0, (unsigned)SENSING_ADC_2ND_KIND1, k0, k1, (unsigned)SENSING_ADC_BIN_LANES_2ND);
    /* the binary-trim lanes: one bit a converter, from its kind (2 and 4 have it, 0 has not) */
    check(SENSING_ADC_BIN_LANES_2ND == (((k0 == 2 || k0 == 4) ? 1u : 0u) | ((k1 == 2 || k1 == 4) ? 2u : 0u)),
          "K1 the second peripheral's binary-trim lanes are its converters' kinds'", (long)SENSING_ADC_BIN_LANES_2ND);
    /* the second peripheral's floors: the higher of its two converters' */
    for (s = 0; s < 4; s++) f[s] = floor_of(k0, s) > floor_of(k1, s) ? floor_of(k0, s) : floor_of(k1, s);
    for (s = 0; s < 4; s++) {
        int r;
        r = sensing_adc_set_timing(SENSING_ADC_2ND_BASE, f[s], 10000u);
        snprintf(what, sizeof what, "K2 second peripheral, kinds %u/%u: common mode %u mV (a floor) -> adc_clkdiv %u", k0, k1, f[s], div[s]);
        check(r == (int)div[s] && SENSING_ADC_REG(SENSING_ADC_2ND_BASE, SENSING_ADC_R_CLKDIV) == div[s], what, r);
        r = sensing_adc_set_timing(SENSING_ADC_2ND_BASE, f[s] - 1u, 10000u);
        snprintf(what, sizeof what, "K2 second peripheral, kinds %u/%u: common mode %u mV (1 mV under it) -> %s", k0, k1, f[s] - 1u,
                 s < 3 ? "the next slower step" : "-1 (outside the rule)");
        check(s < 3 ? r == (int)div[s + 1] : r == -1, what, r);
    }
    /* the first peripheral: its figures as before, whatever the second's kinds */
    for (s = 0; s < 4; s++) {
        int r = sensing_adc_set_timing((uintptr_t)0x60000000u, floor_of(0, s), 10000u), r2 = sensing_adc_set_timing((uintptr_t)0x60000000u, floor_of(0, s) - 1u, 10000u);
        snprintf(what, sizeof what, "K3 first peripheral: %u mV -> %u, 1 mV under it -> the next step", floor_of(0, s), div[s]);
        check(r == (int)div[s] && (s < 3 ? r2 == (int)div[s + 1] : r2 == -1), what, r);
    }
    printf("=== SENSING-KINDS: %d PASSED, %d FAILED ===\n", np, nf);
    return nf ? 1 : 0;
}
