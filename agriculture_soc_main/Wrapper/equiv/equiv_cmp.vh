// equiv_cmp.vh: compares the reference wrapper (uut, adc_apb_wrapper_rev2.v) with the
// candidate (uut_x, adc_apb_wrapper_rev1.v): every output, and the register state,
// in the middle of every PCLK cycle (negedge) and 2 ns after every rising edge
// (after the bench's #1 drives). Prints the first mismatches and a summary line
// "EQUIV: <n> comparisons, <m> mismatches" at the end.
integer eq_n = 0, eq_bad = 0;
task eq_cmp(input [8*24-1:0] where);
    reg [255:0] r, x;
    begin
        r = {`EQ_R_PRDATA, `EQ_R_PREADY, `EQ_R_PSLVERR, `EQ_R_IRQ, `EQ_R_PRESC,
             uut.status_reg, uut.pll_reg, uut.amux_reg, uut.cal_reg, uut.adc_clkdiv_reg,
             uut.adc_samplediv_reg, uut.irq_enable_reg, uut.alarm_offset_reg, uut.poll_enable_reg,
             uut.adc_inst_en_reg, uut.adc_inst_rst_reg,
             uut.manual_trig, uut.fifo_clear, uut.fifo_rd_en, uut.adc_sample, uut.u_fifo.count,
             uut.u_ctrl.state, uut.u_rtc.state, uut.adc_en, uut.fifo_write_en, uut.rtc_trig};
        x = {X_PRDATA, X_PREADY, X_PSLVERR, X_IRQ, X_PRESC,
             uut_x.status_reg, uut_x.pll_reg, uut_x.amux_reg, uut_x.cal_reg, uut_x.adc_clkdiv_reg,
             uut_x.adc_samplediv_reg, uut_x.irq_enable_reg, uut_x.alarm_offset_reg, uut_x.poll_enable_reg,
             uut_x.adc_inst_en_reg, uut_x.adc_inst_rst_reg,
             uut_x.manual_trig, uut_x.fifo_clear, uut_x.fifo_rd_en, uut_x.adc_sample, uut_x.u_fifo.count,
             uut_x.u_ctrl.state, uut_x.u_rtc.state, uut_x.adc_en, uut_x.fifo_write_en, uut_x.rtc_trig};
        eq_n = eq_n + 1;
        if (r !== x) begin
            eq_bad = eq_bad + 1;
            if (eq_bad <= 20)
                $display("EQUIV MISMATCH [%0t] %0s: PRDATA %h/%h PREADY %b/%b PSLVERR %b/%b IRQ %b/%b PRESC %h/%h status %h/%h fifo %0d/%0d",
                         $time, where, `EQ_R_PRDATA, X_PRDATA, `EQ_R_PREADY, X_PREADY, `EQ_R_PSLVERR, X_PSLVERR,
                         `EQ_R_IRQ, X_IRQ, `EQ_R_PRESC, X_PRESC, uut.status_reg, uut_x.status_reg,
                         uut.u_fifo.count, uut_x.u_fifo.count);
        end
    end
endtask
always @(negedge PCLK) eq_cmp("mid-cycle");
always @(posedge PCLK) begin #2; eq_cmp("after edge"); end
final $display("EQUIV: %0d comparisons, %0d mismatches", eq_n, eq_bad);
