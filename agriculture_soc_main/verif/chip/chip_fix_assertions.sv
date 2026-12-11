// =============================================================================
// chip_fix_assertions.sv - assertions and cover points for the logic added to
// the sensing wrapper after the review of build 17m (the fix round of 11 Dec):
//
//   the hold of a converter's reset      g_rst_stretch     (INST_RST_STRETCH)
//   status bit 7, an empty sample read   g_st_empty_rd     (STATUS_EMPTY_RD)
//   status bit 8, a dropped trigger, and
//   the follower of the state machine    g_st_trig_drop    (STATUS_TRIG_DROP)
//   rtc_prescale reset by a system reset g_prescale_sysrst (PRESCALE_SYSRST)
//
// A file of its own beside the team's sensing_assertions.sv, which is not
// changed: add this file to a wrapper bench's sources and build with --assert
// (Makefile.chip does it for the three benches of the fixes). It binds into
// the wrapper (module adc_apb_wrapper_rev2 of adc_apb_wrapper_rev1.v; with
// CHIP_SVA_2ND also adc_apb_wrapper_2nd) and needs the four switches at 1,
// their default: it reads the registers inside the generate blocks.
//
// Every assertion is shown to fail on a deliberate change of the logic:
// run_mutations_chip.py (the list of changes is there).
// The pin registers of sar_adc.v have their own bench and control
// (ADC/tb/sar_adc_seam_tb.sv, make seam / seam2nd / seam-neg) and are not here.
//
// Cover points: plain counters, printed at the end of a run as
//   CHIPCOV <point> <hits>
// so that a runner can take the union over several benches without a coverage
// database (Makefile.chip: every point must be hit by at least one bench).
// =============================================================================
module chip_fix_sva #(
    parameter NADC = 1,
    parameter ADC_CLK_DIV = 4,
    parameter [31:0] RTC_PRESCALE_RESET = 32'd5000000
) (
    input wire            PCLK,
    input wire            PRESETn,
    input wire            nPOR,
    // the reset hold
    input wire [NADC-1:0] rst_reg,      // adc_inst_rst_reg: what the program wrote
    input wire [NADC-1:0] rst_hold,     // what the converters get
    input wire [NADC-1:0] rst_keep,
    input wire [NADC-1:0] rst_set,
    input wire [9:0]      rst_cnt,
    input wire            rst_div_wr,
    input wire [7:0]      clkdiv,
    input wire [7:0]      samplediv,
    // the two flags and the follower
    input wire            rd_meas,      // a read of the sample register (0x00C)
    input wire            fifo_empty,
    input wire            fifo_full,
    input wire            fifo_clear,
    input wire            sample_trig,
    input wire            adc_en,
    input wire            empty_rd,
    input wire            trig_drop,
    input wire [2:0]      m_state,
    input wire [31:0]     status,
    // the prescale register
    input wire [31:0]     prescale
);
    // ------------------------------------------------------------ reset hold
    // The length the hold must have, worked out here from the registers and not
    // taken from the logic's own wire: 2 x max(adc_clkdiv, adc_samplediv) + 4,
    // a divider register at 0 counting as the parameter.
    wire [7:0] div_c = (clkdiv == 8'd0) ? ((ADC_CLK_DIV < 1) ? 8'd1 : ADC_CLK_DIV[7:0]) : clkdiv;
    wire [7:0] div_m = (samplediv > div_c) ? samplediv : div_c;
    wire [9:0] need  = {1'b0, div_m, 1'b0} + 10'd4;
    // cycles since the last rise of a reset bit or the last divider write under a hold
    int unsigned held = 0;
    always @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn) held <= 0;
        else if ((|rst_set) || ((|rst_keep) && rst_div_wr)) held <= 0;
        else if (|rst_keep) held <= held + 1;
    end

    a_rst_hold_is: assert property (@(posedge PCLK) disable iff (!PRESETn)
        rst_hold == (rst_reg | rst_keep))
        else $error("CHIP-SVA a_rst_hold_is: the converters' reset %b is not the register %b or the kept bits %b", rst_hold, rst_reg, rst_keep);
    a_rst_rise_kept: assert property (@(posedge PCLK) disable iff (!PRESETn)
        (|rst_set) |=> (rst_keep & $past(rst_set)) == $past(rst_set))
        else $error("CHIP-SVA a_rst_rise_kept: a reset bit that rose is not kept in the next cycle");
    a_rst_hold_len: assert property (@(posedge PCLK) disable iff (!PRESETn)
        ((|rst_keep) && held < need) |=> ((rst_keep & $past(rst_keep)) == $past(rst_keep)))
        else $error("CHIP-SVA a_rst_hold_len: the hold ended after %0d cycles, before 2 x max(divider) + 4", held);
    a_rst_hold_ends: assert property (@(posedge PCLK) disable iff (!PRESETn)
        ((|rst_keep) && held > need + 2 && !rst_div_wr && !(|rst_set)) |=> !(|rst_keep))
        else $error("CHIP-SVA a_rst_hold_ends: the hold is still on %0d cycles after its start", held);

    // -------------------------------------------------- status bit 7 (empty read)
    a_empty_rd_stable: assert property (@(posedge PCLK) disable iff (!PRESETn)
        !(fifo_clear || rd_meas) |=> $stable(empty_rd))
        else $error("CHIP-SVA a_empty_rd_stable: bit 7 changed without a sample read or a fifo_clear");
    a_empty_rd_value: assert property (@(posedge PCLK) disable iff (!PRESETn)
        (rd_meas && !fifo_clear) |=> empty_rd == $past(fifo_empty))
        else $error("CHIP-SVA a_empty_rd_value: bit 7 is not what the FIFO was at the sample read");
    a_empty_rd_clear: assert property (@(posedge PCLK) disable iff (!PRESETn)
        fifo_clear |=> !empty_rd)
        else $error("CHIP-SVA a_empty_rd_clear: bit 7 survives a fifo_clear");

    // --------------------------------- status bit 8 (dropped trigger), the follower
    a_trig_drop_stable: assert property (@(posedge PCLK) disable iff (!PRESETn)
        !(fifo_clear || sample_trig) |=> $stable(trig_drop))
        else $error("CHIP-SVA a_trig_drop_stable: bit 8 changed without a trigger or a fifo_clear");
    a_trig_drop_value: assert property (@(posedge PCLK) disable iff (!PRESETn)
        (sample_trig && !fifo_clear) |=> trig_drop == $past(m_state != 3'd0))
        else $error("CHIP-SVA a_trig_drop_value: bit 8 is not 'the follower was busy at the trigger'");
    a_trig_drop_clear: assert property (@(posedge PCLK) disable iff (!PRESETn)
        fifo_clear |=> !trig_drop)
        else $error("CHIP-SVA a_trig_drop_clear: bit 8 survives a fifo_clear");
    a_follower_codes: assert property (@(posedge PCLK) disable iff (!PRESETn)
        m_state <= 3'd4)
        else $error("CHIP-SVA a_follower_codes: the follower is in an unused code %0d", m_state);
    // the follower against what the state machine shows: a capture under way means not idle
    a_follower_busy: assert property (@(posedge PCLK) disable iff (!PRESETn)
        adc_en |-> m_state != 3'd0)
        else $error("CHIP-SVA a_follower_busy: the ADC is enabled and the follower says idle");
    a_status_flags: assert property (@(posedge PCLK) disable iff (!PRESETn)
        1'b1 |=> (status[7] == $past(empty_rd) && status[8] == $past(trig_drop) && status[31:9] == 23'd0))
        else $error("CHIP-SVA a_status_flags: status bits 8:7 are not the two flags, or a bit above 8 is set (0x%08h)", status);

    // ------------------------------------------------------ prescale register
    // (no disable: the property is about the time a reset is low; from the second
    // clock edge of a reset on, so that a bench's first edge before its reset is not judged)
    wire any_rst = !PRESETn || !nPOR;
    a_prescale_sysrst: assert property (@(posedge PCLK)
        (any_rst && $past(any_rst)) |-> prescale == RTC_PRESCALE_RESET)
        else $error("CHIP-SVA a_prescale_sysrst: rtc_prescale is %0d under a reset, not its reset value", prescale);

    // ------------------------------------------------------------ cover points
    int unsigned c_rst_pulse = 0, c_rst_level = 0, c_rst_div_restart = 0, c_rst_second = 0,
                 c_rst_div1 = 0, c_rst_div_mid = 0, c_rst_div255 = 0, c_rst_sdiv_rules = 0,
                 c_empty_set = 0, c_empty_clr_read = 0, c_empty_clr_clear = 0,
                 c_drop_pre = 0, c_drop_fail = 0, c_drop_run = 0, c_drop_full = 0,
                 c_drop_clr_taken = 0, c_drop_clr_clear = 0, c_both_flags = 0,
                 c_presc_sysrst_changed = 0, c_presc_por = 0, c_full_visit = 0;
    logic        q_empty = 0, q_drop = 0, q_clear = 0, q_trig = 0, q_rdm = 0, q_prstn = 1;
    logic [NADC-1:0] q_keep = 0;
    logic [31:0] q_presc = RTC_PRESCALE_RESET;
    always @(posedge PCLK) begin
        if (PRESETn) begin
            if ((|rst_keep) && (rst_keep & ~rst_reg) != 0) c_rst_pulse++;         // held although the register is back at 0
            if ((|rst_keep) && (rst_keep & rst_reg) == rst_keep && q_keep == 0) c_rst_level++;
            if ((|rst_keep) && rst_div_wr) c_rst_div_restart++;
            if ((|rst_keep) && (|rst_set)) c_rst_second++;
            if ((|rst_set) && div_m == 8'd1) c_rst_div1++;
            if ((|rst_set) && div_m > 8'd1 && div_m < 8'd255) c_rst_div_mid++;
            if ((|rst_set) && div_m == 8'd255) c_rst_div255++;
            if ((|rst_set) && samplediv > div_c) c_rst_sdiv_rules++;
            if (empty_rd && !q_empty) c_empty_set++;
            if (!empty_rd && q_empty && q_rdm && !q_clear) c_empty_clr_read++;
            if (!empty_rd && q_empty && q_clear) c_empty_clr_clear++;
            if (sample_trig && !fifo_clear) begin
                case (m_state)
                    3'd1: c_drop_pre++;
                    3'd2: c_drop_fail++;
                    3'd3: c_drop_run++;
                    3'd4: c_drop_full++;
                    default: ;
                endcase
            end
            if (!trig_drop && q_drop && q_trig && !q_clear) c_drop_clr_taken++;
            if (!trig_drop && q_drop && q_clear) c_drop_clr_clear++;
            if (empty_rd && trig_drop) c_both_flags++;
            if (m_state == 3'd4) c_full_visit++;
        end
        if (!PRESETn && q_prstn && nPOR && q_presc != RTC_PRESCALE_RESET) c_presc_sysrst_changed++;
        if (!nPOR) c_presc_por++;
        q_empty <= empty_rd; q_drop <= trig_drop; q_clear <= fifo_clear; q_trig <= sample_trig; q_rdm <= rd_meas;
        q_keep <= rst_keep; q_prstn <= PRESETn; q_presc <= prescale;
    end
    final begin
        $display("CHIPCOV rst_pulse %0d", c_rst_pulse);
        $display("CHIPCOV rst_level %0d", c_rst_level);
        $display("CHIPCOV rst_div_restart %0d", c_rst_div_restart);
        $display("CHIPCOV rst_second_bit %0d", c_rst_second);
        $display("CHIPCOV rst_at_div1 %0d", c_rst_div1);
        $display("CHIPCOV rst_at_div_mid %0d", c_rst_div_mid);
        $display("CHIPCOV rst_at_div255 %0d", c_rst_div255);
        $display("CHIPCOV rst_samplediv_rules %0d", c_rst_sdiv_rules);
        $display("CHIPCOV empty_rd_set %0d", c_empty_set);
        $display("CHIPCOV empty_rd_cleared_by_read %0d", c_empty_clr_read);
        $display("CHIPCOV empty_rd_cleared_by_clear %0d", c_empty_clr_clear);
        $display("CHIPCOV trig_drop_in_pre %0d", c_drop_pre);
        $display("CHIPCOV trig_drop_in_fail %0d", c_drop_fail);
        $display("CHIPCOV trig_drop_in_run %0d", c_drop_run);
        $display("CHIPCOV trig_drop_cleared_by_taken %0d", c_drop_clr_taken);
        $display("CHIPCOV trig_drop_cleared_by_clear %0d", c_drop_clr_clear);
        $display("CHIPCOV both_flags_set %0d", c_both_flags);
        $display("CHIPCOV prescale_changed_at_sysrst %0d", c_presc_sysrst_changed);
        $display("CHIPCOV prescale_por %0d", c_presc_por);
        // Not gated, reported only: the follower's fifth state (the cycle after a sample that
        // finds the FIFO full). No bench reaches it, the directed one included. By reading, not
        // proven: the state machine refuses a trigger when the FIFO is full and nothing but its
        // own captures fills the FIFO, so a sample cannot find it full; the state is the
        // follower's copy of a state the state machine has.
        $display("CHIPINFO follower_in_full %0d", c_full_visit);
        $display("CHIPINFO trig_drop_in_full %0d", c_drop_full);
    end
endmodule

`ifdef CHIP_SVA_2ND
bind adc_apb_wrapper_2nd chip_fix_sva #(
`else
bind adc_apb_wrapper_rev2 chip_fix_sva #(
`endif
    .NADC(NUM_ADC_INSTANCES), .ADC_CLK_DIV(ADC_CLK_DIV), .RTC_PRESCALE_RESET(RTC_PRESCALE_RESET)
) u_chip_fix_sva (
    .PCLK(PCLK), .PRESETn(PRESETn), .nPOR(nPOR),
    .rst_reg(adc_inst_rst_reg), .rst_hold(adc_inst_rst_hold),
    .rst_keep(g_rst_stretch.rst_keep), .rst_set(g_rst_stretch.rst_set), .rst_cnt(g_rst_stretch.rst_cnt),
    .rst_div_wr(g_rst_stretch.rst_div_wr), .clkdiv(adc_clkdiv_reg), .samplediv(adc_samplediv_reg),
    .rd_meas(read_enable && (PADDR == MEASUREMENT_LO_ADDR)), .fifo_empty(fifo_empty), .fifo_full(fifo_full),
    .fifo_clear(fifo_clear), .sample_trig(sample_trig), .adc_en(adc_en),
    .empty_rd(g_st_empty_rd.empty_rd), .trig_drop(g_st_trig_drop.trig_drop), .m_state(g_st_trig_drop.m_state),
    .status(status_reg), .prescale(rtc_prescale_reg)
);
