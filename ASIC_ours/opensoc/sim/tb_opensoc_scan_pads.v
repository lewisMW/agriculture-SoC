`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// tb_opensoc_scan_pads.v -- RTL check of the open SoC's scan-test pads and mode
// (rtl/openframe_project_wrapper.v, rtl/opensoc_scan_cfg.v), before any scan
// insertion (so no chains: the scan outputs are the RTL's 0).
//
//   1. reset with TEST low: system configuration (pad 9 an input, pad 8 on its
//      pull-up, pads 24-27 inputs), scan mode off, SE has no effect, and the
//      debug logic is not reset by the reset pad;
//   2. reset with TEST high: scan mode on at the release; pads 0, 7, 8, 9
//      driven strongly with the scan outputs, pads 24-27 inputs whose levels
//      reach the scan-input hookups, SE reaches the shift-enable hookup, the
//      flash's select (pad 39) held high, the debug logic's reset inactive;
//   3. each reset source with TEST low (power-on reset, reset pad, FLASH_PROG)
//      leaves scan mode and resets the debug logic once; TEST falling at each
//      clock round the end of the 64-edge reset hold gives scan mode only when
//      it falls after TEST is sampled, and nothing else.
// Run: sim/run_rtl_sim.sh scanpads. Ends with "TEST scanpads PASS" or
// "TEST scanpads FAIL (<n>)".
// -----------------------------------------------------------------------------
module tb_opensoc_scan_pads;
    localparam real CLK_HALF = 50.0;
    reg porb_l = 1'b1, resetb_l = 1'b1, clk = 1'b0;
    reg test = 1'b0, se = 1'b0, flash_prog = 1'b0;
    reg [3:0] si = 4'b0000;
    wire [43:0] gpio_out, gpio_oeb, gpio_inp_dis, gpio_ib_mode_sel, gpio_vtrip_sel, gpio_slow_sel;
    wire [43:0] gpio_holdover, gpio_analog_en, gpio_analog_sel, gpio_analog_pol;
    wire [43:0] gpio_dm2, gpio_dm1, gpio_dm0, analog_io, analog_noesd_io;
    reg  [43:0] gpio_in;
    always @* begin
        gpio_in = 44'h0;
        gpio_in[38] = clk;
        gpio_in[18] = test;
        gpio_in[19] = se;
        gpio_in[14] = flash_prog;
        gpio_in[5]  = 1'b1;                 // UART RX idle
        gpio_in[27:24] = si;
    end
    openframe_project_wrapper dut (
        .porb_h(porb_l), .porb_l(porb_l), .por_l(~porb_l),
        .resetb_h(resetb_l), .resetb_l(resetb_l), .mask_rev(32'h0),
        .gpio_in(gpio_in), .gpio_in_h(44'h0), .gpio_out(gpio_out), .gpio_oeb(gpio_oeb),
        .gpio_inp_dis(gpio_inp_dis), .gpio_ib_mode_sel(gpio_ib_mode_sel),
        .gpio_vtrip_sel(gpio_vtrip_sel), .gpio_slow_sel(gpio_slow_sel),
        .gpio_holdover(gpio_holdover), .gpio_analog_en(gpio_analog_en),
        .gpio_analog_sel(gpio_analog_sel), .gpio_analog_pol(gpio_analog_pol),
        .gpio_dm2(gpio_dm2), .gpio_dm1(gpio_dm1), .gpio_dm0(gpio_dm0),
        .analog_io(analog_io), .analog_noesd_io(analog_noesd_io),
        .gpio_loopback_one({44{1'b1}}), .gpio_loopback_zero({44{1'b0}})
    );
    always #(CLK_HALF) clk = ~clk;

    integer errors = 0, k, n, nscan, d0;
    // resets of the debug logic (the debug module's reset synchroniser output)
    integer dbg_resets = 0;
    always @(negedge dut.u_soc.rst_n_dbg) dbg_resets = dbg_resets + 1;
    function [2:0] dm(input integer p); dm = {gpio_dm2[p], gpio_dm1[p], gpio_dm0[p]}; endfunction
    task check(input cond, input [8*96-1:0] msg);
        if (!cond) begin errors = errors + 1; $display("FAIL: %0s", msg); end
    endtask
    task cycles(input integer c); repeat (c) @(posedge clk); endtask
    task reset_with_test(input t); begin
        se = 1'b0; test = t; resetb_l = 1'b0; cycles(20); resetb_l = 1'b1; cycles(100);
    end endtask
    // the pads as the system configuration has them after reset (no program
    // has touched the GPIO block yet: the processor runs the boot ROM only)
    task check_system(input [8*40-1:0] when); begin
        check(dut.u_scan_cfg.cfg_scan === 1'b0, {when, ": scan mode off"});
        check(dut.soc_scan_seen === 1'b0 && dut.soc_por_n === 1'b1 && dut.u_soc.rst_n_dbg === 1'b1,
              {when, ": the debug logic out of reset"});
        force dut.flash_csb = 1'b0; #1;
        check(gpio_out[39] === 1'b0, {when, ": the flash's select follows the SPI controller"});
        release dut.flash_csb; #1;
        check(gpio_oeb[9] === 1'b1, {when, ": pad 9 an input"});
        check(dm(8) === 3'b111, {when, ": pad 8 on its pull-up (111)"});
        check(dm(0) === 3'b111, {when, ": pad 0 on its pull-up (111)"});
        for (k = 24; k < 28; k = k + 1) check(gpio_oeb[k] === 1'b1, {when, ": pads 24-27 inputs"});
        se = 1'b1; #1;
        check(dut.soc_scan_enable === 1'b0, {when, ": SE has no effect"});
        se = 1'b0;
    end endtask
    task check_scan; begin
        check(dut.u_scan_cfg.cfg_scan === 1'b1, "scan mode on after reset with TEST high");
        check(dut.soc_scan_mode === 1'b1, "test-mode hookup high");
        check(dut.soc_por_n === 1'b1 && dut.u_soc.rst_n_dbg === 1'b1, "the debug logic's reset inactive in scan mode");
        // (the SPI controller's select forced low: the pad must stay high)
        force dut.flash_csb = 1'b0; #1;
        check(gpio_oeb[39] === 1'b0 && gpio_out[39] === 1'b1, "the flash's select held high in scan mode");
        release dut.flash_csb; #1;
        check(gpio_oeb[0] === 1'b0 && dm(0) === 3'b110 && gpio_out[0] === 1'b0, "pad 0 drives scan out 0 strongly");
        check(gpio_oeb[7] === 1'b0 && dm(7) === 3'b110 && gpio_out[7] === 1'b0, "pad 7 drives scan out 1 strongly");
        check(gpio_oeb[8] === 1'b0 && dm(8) === 3'b110 && gpio_out[8] === 1'b0, "pad 8 drives scan out 2 strongly");
        check(gpio_oeb[9] === 1'b0 && dm(9) === 3'b110 && gpio_out[9] === 1'b0, "pad 9 drives scan out 3 strongly");
        for (k = 24; k < 28; k = k + 1) check(gpio_oeb[k] === 1'b1, "pads 24-27 inputs in scan mode");
        si = 4'b1010; #1;
        check(dut.soc_scan_in === 4'b1010, "pads 24-27 reach the scan-input hookups");
        si = 4'b0101; #1;
        check(dut.soc_scan_in === 4'b0101, "pads 24-27 reach the scan-input hookups (2)");
        si = 4'b0000;
        se = 1'b1; #1; check(dut.soc_scan_enable === 1'b1, "SE reaches the shift-enable hookup");
        se = 1'b0; #1; check(dut.soc_scan_enable === 1'b0, "SE low");
        test = 1'b0; cycles(5);
        check(dut.u_scan_cfg.cfg_scan === 1'b1, "TEST falling later changes nothing");
    end endtask

    initial begin
        #1 porb_l = 1'b0; resetb_l = 1'b0;
        cycles(5); porb_l = 1'b1; resetb_l = 1'b1; cycles(100);
        // 1.
        check_system("after power-on, TEST low");
        d0 = dbg_resets;
        reset_with_test(1'b0);
        check_system("after reset, TEST low");
        check(dbg_resets == d0, "the reset pad with TEST low does not reset the debug logic");
        // 2.
        reset_with_test(1'b1);
        check_scan;
        // 3. leaving scan mode by each reset source
        for (n = 0; n < 3; n = n + 1) begin
            reset_with_test(1'b1);
            check(dut.u_scan_cfg.cfg_scan === 1'b1, "scan mode before recovery");
            d0 = dbg_resets;
            test = 1'b0;
            case (n)
                0: begin porb_l = 1'b0; cycles(5); porb_l = 1'b1; end
                1: begin resetb_l = 1'b0; cycles(5); resetb_l = 1'b1; end
                default: begin flash_prog = 1'b1; cycles(5); flash_prog = 1'b0; end
            endcase
            cycles(100);
            check_system("after recovery");
            check(dbg_resets == d0 + 1, "leaving scan mode resets the debug logic once");
        end
        // TEST falling n clocks after the reset pad rises
        nscan = 0;
        for (n = 56; n <= 72; n = n + 1) begin
            se = 1'b0; test = 1'b1; resetb_l = 1'b0; cycles(20);
            resetb_l = 1'b1; cycles(n); test = 1'b0; cycles(100 - n);
            if (dut.u_scan_cfg.cfg_scan === 1'b1) begin
                nscan = nscan + 1;
                check(gpio_oeb[9] === 1'b0 && dm(8) === 3'b110, "scan mode with its pads");
            end else begin
                check(dut.u_scan_cfg.cfg_scan === 1'b0, "TEST fall: scan mode 0 or 1, never X");
                check(gpio_oeb[9] === 1'b1 && dm(8) === 3'b111, "TEST fall: else the system pads");
                check(nscan == 0, "TEST fall: scan mode only for the later falls");
            end
        end
        $display("TEST falling 56..72 clocks after the reset pad: scan mode in %0d of 17", nscan);
        check(nscan > 0 && nscan < 17, "the fall position decides");
        if (errors == 0) $display("TEST scanpads PASS");
        else             $display("TEST scanpads FAIL (%0d)", errors);
        $finish;
    end
endmodule
