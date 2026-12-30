`timescale 1ns/1ps
`default_nettype none

// ============================================================================
// Testbench: tb_user_project_wrapper
// Verifies Phase 4B standalone Caravel-compatible rtl/caravel/user_project_wrapper.v
// by directly driving the Logic Analyzer (LA) and GPIO ports.
//
// Checks performed on EVERY step:
//   - la_data_out[127:0] matches independent exact-rational + integer golden
//     vector file (tb/vector_unified_alu_vectors.hex)
//   - Flag mapping:
//       Overflow[3:0]  == io_out[23:20]
//       Exception[3:0] == io_out[27:24]
//       Underflow[3:0] == io_out[31:28]
//   - GPIO directions:
//       io_oeb[31:20]  === 12'd0      (OUTPUT)
//       io_oeb[19:0]   === 20'hFFFFF  (INPUT / unused)
//       io_oeb[37:32]  === 6'b111111  (unused)
//   - Deterministic unused outputs:
//       io_out[19:0]   === 20'd0
//       io_out[37:32]  === 6'd0
//       wbs_ack_o      === 1'b0
//       wbs_dat_o      === 32'd0
//       user_irq       === 3'b000
//   - No unexpected X/Z on any digital wrapper output or operand register
//   - Deliberately toggles unsupported Wishbone, la_oenb, wb_clk_i, wb_rst_i,
//     and user_clock2 inputs to confirm they do not disturb outputs.
// ============================================================================

module tb_user_project_wrapper;

    localparam [37:0] EXP_IO_OEB = 38'h3F_000F_FFFF; // bits 31:20 = 0 (out), others = 1

    // Caravel wrapper signals
    reg          wb_clk_i;
    reg          wb_rst_i;
    reg          wbs_stb_i;
    reg          wbs_cyc_i;
    reg          wbs_we_i;
    reg  [3:0]   wbs_sel_i;
    reg  [31:0]  wbs_dat_i;
    reg  [31:0]  wbs_adr_i;
    wire         wbs_ack_o;
    wire [31:0]  wbs_dat_o;

    reg  [127:0] la_data_in;
    wire [127:0] la_data_out;
    reg  [127:0] la_oenb;

    reg  [37:0]  io_in;
    wire [37:0]  io_out;
    wire [37:0]  io_oeb;

    wire [28:0]  analog_io;
    reg          user_clock2;
    wire [2:0]   user_irq;

    // File & accounting
    integer fd;
    integer rc;
    integer cat;
    integer rst_i, ce_i, sel_i, op_i, no_clk_i;
    reg [127:0] opd_v;
    reg [127:0] exp_a;
    reg [127:0] exp_b;
    reg [127:0] exp_out;
    reg [3:0]   exp_exc;
    reg [3:0]   exp_ovf;
    reg [3:0]   exp_unf;

    integer total_tests;
    integer pass_count;
    integer fail_count;
    integer dir_pass, dir_fail;
    integer reg_pass, reg_fail;
    integer rand_pass, rand_fail;
    integer xz_fail_count;
    integer tieoff_fail_count;
    integer oeb_fail_count;

    integer op_pass [0:15];
    integer op_fail [0:15];
    integer idx;
    reg has_xz;
    reg tieoff_ok;
    reg oeb_ok;
    reg ok;

    // Driven via GPIO io_in[17] (preserving paper's LA+GPIO interface)
    reg gpio_clk;

    user_project_wrapper dut (
        .wb_clk_i    (wb_clk_i),
        .wb_rst_i    (wb_rst_i),
        .wbs_stb_i   (wbs_stb_i),
        .wbs_cyc_i   (wbs_cyc_i),
        .wbs_we_i    (wbs_we_i),
        .wbs_sel_i   (wbs_sel_i),
        .wbs_dat_i   (wbs_dat_i),
        .wbs_adr_i   (wbs_adr_i),
        .wbs_ack_o   (wbs_ack_o),
        .wbs_dat_o   (wbs_dat_o),
        .la_data_in  (la_data_in),
        .la_data_out (la_data_out),
        .la_oenb     (la_oenb),
        .io_in       (io_in),
        .io_out      (io_out),
        .io_oeb      (io_oeb),
        .analog_io   (analog_io),
        .user_clock2 (user_clock2),
        .user_irq    (user_irq)
    );

    initial gpio_clk = 1'b0;
    always #5 gpio_clk = ~gpio_clk;

    always @(*) begin
        io_in[17] = gpio_clk;
    end

    // Unrelated clocks/inputs toggled to prove isolation
    initial wb_clk_i = 1'b0;
    always #3 wb_clk_i = ~wb_clk_i;

    initial user_clock2 = 1'b0;
    always #7 user_clock2 = ~user_clock2;

    task check_step;
        input [31:0]  step_cat;
        input         do_wb_noise;
        begin
            // Toggle unsupported inputs to ensure they cannot affect outputs
            if (do_wb_noise) begin
                wb_rst_i  = step_cat[0] ^ total_tests[0];
                wbs_stb_i = total_tests[1];
                wbs_cyc_i = total_tests[0];
                wbs_we_i  = total_tests[2];
                wbs_sel_i = {4{total_tests[0]}};
                wbs_adr_i = 32'h3000_0000 + total_tests;
                wbs_dat_i = 32'hA5A5_0000 ^ total_tests;
                la_oenb   = total_tests[0] ? 128'hFFFF_FFFF_FFFF_FFFF_FFFF_FFFF_FFFF_FFFF : 128'd0;
                io_in[11:0]  = {12{total_tests[0]}};
                io_in[37:20] = {18{total_tests[1]}};
                #1;
            end

            has_xz = (^la_data_out             === 1'bx) ||
                     (^io_out                  === 1'bx) ||
                     (^io_oeb                  === 1'bx) ||
                     (wbs_ack_o                === 1'bx) || (wbs_ack_o === 1'bz) ||
                     (^wbs_dat_o               === 1'bx) ||
                     (^user_irq                === 1'bx) ||
                     (^dut.u_vector_unified_alu.a_operand_Q === 1'bx) ||
                     (^dut.u_vector_unified_alu.b_operand_Q === 1'bx);

            oeb_ok = (io_oeb === EXP_IO_OEB);

            tieoff_ok = (io_out[19:0]  === 20'd0)  &&
                        (io_out[37:32] === 6'd0)   &&
                        (wbs_ack_o     === 1'b0)   &&
                        (wbs_dat_o     === 32'd0)  &&
                        (user_irq      === 3'b000);

            ok = (!has_xz) && oeb_ok && tieoff_ok &&
                 (dut.u_vector_unified_alu.a_operand_Q === exp_a)   &&
                 (dut.u_vector_unified_alu.b_operand_Q === exp_b)   &&
                 (la_data_out                          === exp_out) &&
                 (io_out[23:20]                        === exp_ovf) &&
                 (io_out[27:24]                        === exp_exc) &&
                 (io_out[31:28]                        === exp_unf);

            total_tests = total_tests + 1;
            if (has_xz)     xz_fail_count     = xz_fail_count + 1;
            if (!oeb_ok)    oeb_fail_count    = oeb_fail_count + 1;
            if (!tieoff_ok) tieoff_fail_count = tieoff_fail_count + 1;

            if (ok) begin
                pass_count    = pass_count + 1;
                op_pass[op_i] = op_pass[op_i] + 1;
                if (step_cat == 0)      dir_pass  = dir_pass + 1;
                else if (step_cat == 1) reg_pass  = reg_pass + 1;
                else                    rand_pass = rand_pass + 1;
            end else begin
                fail_count    = fail_count + 1;
                op_fail[op_i] = op_fail[op_i] + 1;
                if (step_cat == 0)      dir_fail  = dir_fail + 1;
                else if (step_cat == 1) reg_fail  = reg_fail + 1;
                else                    rand_fail = rand_fail + 1;

                if (fail_count <= 20) begin
                    $display("[FAIL] step=%0d cat=%0d op=%b(%2d) xz=%b oeb_ok=%b tie_ok=%b",
                             total_tests, step_cat, op_i[3:0], op_i, has_xz, oeb_ok, tieoff_ok);
                    $display("       LA_OUT exp=%032h act=%032h", exp_out, la_data_out);
                    $display("       FLAGS  exp(u=%b e=%b o=%b) act(u=%b e=%b o=%b)",
                             exp_unf, exp_exc, exp_ovf,
                             io_out[31:28], io_out[27:24], io_out[23:20]);
                    $display("       IO_OEB exp=%010h act=%010h", EXP_IO_OEB, io_oeb);
                    $display("       TIEOFF io[19:0]=%05h io[37:32]=%02h ack=%b dat=%08h irq=%b",
                             io_out[19:0], io_out[37:32], wbs_ack_o, wbs_dat_o, user_irq);
                end
            end
        end
    endtask

    initial begin
        $dumpfile("sim/caravel_wrapper/tb_user_project_wrapper.vcd");
        $dumpvars(0, tb_user_project_wrapper);

        wb_rst_i      = 1'b0;
        wbs_stb_i     = 1'b0;
        wbs_cyc_i     = 1'b0;
        wbs_we_i      = 1'b0;
        wbs_sel_i     = 4'd0;
        wbs_dat_i     = 32'd0;
        wbs_adr_i     = 32'd0;
        la_data_in    = 128'd0;
        la_oenb       = 128'd0;
        io_in         = 38'd0;

        total_tests       = 0;
        pass_count        = 0;
        fail_count        = 0;
        dir_pass          = 0; dir_fail  = 0;
        reg_pass          = 0; reg_fail  = 0;
        rand_pass         = 0; rand_fail = 0;
        xz_fail_count     = 0;
        tieoff_fail_count = 0;
        oeb_fail_count    = 0;

        for (idx = 0; idx < 16; idx = idx + 1) begin
            op_pass[idx] = 0;
            op_fail[idx] = 0;
        end

        $display("======================================================================");
        $display("PHASE 4B: Standalone Caravel-Compatible user_project_wrapper Test");
        $display("LA+GPIO interface | Remapped flags: OVF[23:20] EXC[27:24] UNF[31:28]");
        $display("======================================================================");

        fd = $fopen("tb/vector_unified_alu_vectors.hex", "r");
        if (fd == 0) begin
            $fatal(1, "Could not open tb/vector_unified_alu_vectors.hex.");
        end

        while (!$feof(fd)) begin
            rc = $fscanf(fd, "%x %x %x %x %x %x %x %x %x %x %x %x %x\n",
                         cat, rst_i, ce_i, sel_i, op_i, no_clk_i,
                         opd_v, exp_a, exp_b, exp_out, exp_exc, exp_ovf, exp_unf);
            if (rc == 13) begin
                @(negedge gpio_clk);
                io_in[18]    = rst_i[0];  // i_rst
                io_in[19]    = ce_i[0];   // iCE
                io_in[16]    = sel_i[0];  // i_operand_sel
                io_in[15:12] = op_i[3:0]; // Operation
                la_data_in   = opd_v;     // operand

                if (no_clk_i != 0) begin
                    #2;
                end else begin
                    @(posedge gpio_clk);
                    #1;
                end

                check_step(cat, 1'b1);
            end
        end

        $fclose(fd);

        $display("----------------------------------------------------------------------");
        $display("PER-OPCODE COVERAGE (pass / fail):");
        for (idx = 0; idx < 16; idx = idx + 1) begin
            $display("  op=%b(%2d): pass=%0d fail=%0d", idx[3:0], idx, op_pass[idx], op_fail[idx]);
        end
        $display("----------------------------------------------------------------------");
        $display("CATEGORY SUMMARY:");
        $display("  directed       : pass=%0d fail=%0d", dir_pass, dir_fail);
        $display("  regression     : pass=%0d fail=%0d", reg_pass, reg_fail);
        $display("  randomized     : pass=%0d fail=%0d", rand_pass, rand_fail);
        $display("  oeb_failures   : %0d", oeb_fail_count);
        $display("  tieoff_failures: %0d", tieoff_fail_count);
        $display("  unexpected_XZ  : %0d", xz_fail_count);
        $display("SUMMARY_CARAVEL_WRAPPER: total=%0d pass=%0d fail=%0d",
                 total_tests, pass_count, fail_count);
        $display("----------------------------------------------------------------------");

        if (fail_count != 0)
            $fatal(1, "Phase 4B user_project_wrapper verification FAILED with %0d error(s).", fail_count);
        else
            $finish;
    end

endmodule

`default_nettype wire
