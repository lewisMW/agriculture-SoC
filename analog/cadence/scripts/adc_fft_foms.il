;; adc_fft_foms.il -- single-tone FFT figures of merit (ENOB/SNR/SINAD/THD/SFDR
;; and selected harmonics) for the 8-bit SAR ADC, computed directly from the
;; digital output codes rather than relying on an ADE-XL output expression.
;;
;; Why: on tb_sar_adc there is no analog "/vout" reconstruction node -- only
;; "/vp" "/vn" "/result<7:0>" "/clk" "/en" "/rstn" "/cal" "/valid" get saved --
;; so any Maestro expression chained off VT("/vout") evaluates to nil and
;; every downstream expression (fft_vout, H1/H3/H5/H7, enob, sfdr, sinad, snr,
;; thd) fails the same way. This script works straight off the digital code
;; bus instead, so it runs against any tb that saves "/result<7:0>".
;;
;; Load once in the CIW:   load("scripts/adc_fft_foms.il")
;; Then run after a sine_fft test:
;;   adcFftFoms()                                                  ; last known sine_fft run, defaults below
;;   adcFftFoms(?resDir "/path/to/psf" ?fin_1 3027.34375 ?Nfft 1024
;;              ?t0 4.15e-05 ?t1 0.0102815 ?harmonics '(1 3 5 7))
;;
;; Method: rebuild the 0..255 ADC code with awvDigital2Analog() on the
;; "/result<7:0>" bus (same primitive already used in adc_dnl_inl.il), take
;; its windowed dft() between t0/t1 with Nfft points, then read the magnitude
;; at the fundamental and each requested harmonic bin directly off that
;; spectrum. SNR/SINAD/THD/SFDR/ENOB follow from summing bin powers across
;; the full one-sided spectrum, same definitions ADE-XL's spectrumMeasurement
;; uses, just computed by hand so it doesn't depend on the Calculator context.

procedure(adcFftFoms(@key
    (resDir "/root/simulation/sar_adc/tb_sar_adc/maestro/results/maestro/Interactive.3/11/sar_adc_sine_fft/psf")
    (bus "/result<7:0>")
    (t0 4.15e-05)
    (t1 0.0102815)
    (Nfft 1024)
    (fin_1 3027.34375)
    (harmonics '(1 3 5 7))
    (plot t))
  prog((code fftc df nBins k freq mag m isHarm h sigBin sigPow harmPow totPow
       noisePow dcMag dcPow spurMax spurFreq snr sinad thd sfdr enob sigpower
       harmMags win)
    openResults(resDir)
    selectResult('tran)
    code = awvDigital2Analog(getData(bus ?result "tran") 255 0 "vhi" ?mode "busvalue" ?outWaveType "zeroT")
    fftc = dft(code t0 t1 Nfft "Rectangular" 1 "default" 1.0)
    df   = 1.0/(t1-t0)
    nBins = floor(Nfft/2) - 1

    ;; fundamental + requested harmonics, read straight off the spectrum
    harmMags = nil
    foreach(h harmonics
      freq = h*fin_1
      mag  = errset(abs(value(fftc freq)))
      harmMags = cons(list(h if(car(mag) == nil then 0.0 else car(mag))) harmMags)
    )
    harmMags = reverse(harmMags)
    sigBin = cadr(car(harmMags))      ; magnitude at harmonic 1 (the fundamental)
    sigPow = sigBin**2

    ;; sweep every other usable bin to get total power, DC, and the worst spur
    totPow  = 0.0
    dcMag   = abs(value(fftc 0.0))
    dcPow   = dcMag**2
    harmPow = 0.0
    spurMax = 0.0
    spurFreq = 0.0
    for(k 1 nBins
      freq = k*df
      mag  = errset(abs(value(fftc freq)))
      when(car(mag) != nil
        m = car(mag)
        totPow = totPow + m**2
        isHarm = nil
        foreach(h harmonics when(abs(freq - h*fin_1) < (df/2) isHarm = t))
        when(isHarm && !(abs(freq - fin_1) < (df/2))
          harmPow = harmPow + m**2)
        when(!isHarm && !(abs(freq - fin_1) < (df/2)) && m > spurMax
          spurMax = m
          spurFreq = freq)
      )
    )
    noisePow = totPow - sigPow - harmPow
    sigpower = sigPow/2

    when(sigBin == 0.0 || sigPow == 0.0
      printf("\nADC single-tone FFT FOMs  (%s)\n" resDir)
      printf("  fundamental (H1 @ %g Hz) has zero amplitude -- the ADC code has no AC\n" fin_1)
      printf("  content in this window: code ymin=%L ymax=%L (flat if equal).\n"
             errset(ymin(code)) errset(ymax(code)))
      printf("  Nothing to measure -- check the input stimulus on /vp,/vn before rerunning.\n\n")
      return(list(nil 'code code 'fft fftc 'harmonics harmMags 'error "zero fundamental")))

    when(noisePow <= 0.0 || spurMax == 0.0
      printf("\nADC single-tone FFT FOMs  (%s)\n" resDir)
      printf("  fundamental H1 = %.6g LSB, but noisePow=%L spurMax=%L look degenerate\n"
             sigBin noisePow spurMax)
      printf("  (too few usable bins, or Nfft/t0/t1 don't match this run -- check them).\n\n")
      return(list(nil 'code code 'fft fftc 'harmonics harmMags 'error "degenerate spectrum")))

    snr   = 10*log10(sigPow/noisePow)
    sinad = 10*log10(sigPow/(noisePow+harmPow))
    thd   = 10*log10(harmPow/sigPow)
    sfdr  = 20*log10(sigBin/spurMax)
    enob  = (sinad - 1.76)/6.02

    printf("\nADC single-tone FFT FOMs  (%s)\n" resDir)
    printf("  fin_1 = %g Hz   df = %g Hz   Nfft = %d   window = %g..%g s\n" fin_1 df Nfft t0 t1)
    foreach(hm harmMags
      printf("  H%-2d  = %.6g LSB  (%.2f dBc)\n" car(hm) cadr(hm)
             20*log10(cadr(hm)/sigBin)))
    printf("  worst spur       : %.6g LSB at %g Hz (%.2f dBc)\n" spurMax spurFreq 20*log10(spurMax/sigBin))
    printf("  SNR              : %.2f dB\n" snr)
    printf("  THD              : %.2f dB\n" thd)
    printf("  SINAD            : %.2f dB\n" sinad)
    printf("  SFDR             : %.2f dB\n" sfdr)
    printf("  ENOB             : %.2f bits\n\n" enob)

    when(plot
      win = newWindow()
      plot(code ?expr list("ADC code (0..255 LSB)"))
      addSubwindow()
      plot(mag(fftc) ?expr list("|FFT(code)|")))

    list(nil 'code code 'fft fftc 'harmonics harmMags 'snr snr 'sinad sinad
         'thd thd 'sfdr sfdr 'enob enob 'sigpower sigpower
         'spurMax spurMax 'spurFreq spurFreq)))
