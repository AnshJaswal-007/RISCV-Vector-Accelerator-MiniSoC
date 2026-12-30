`timescale 1ns/1ps
`default_nettype none

// ============================================================================
// Testbench: tb_vector_integer_alu
// Verifies rtl/vector_integer_alu.v (4-lane 128-bit SIMD integer accelerator)
// instantiating four copies of rtl/integer_alu.v.
//
// Coverage:
//   1. Async reset (clears X and non-zero A/B with NO posedge clk, even if iCE=1)
//   2. Reset priority over iCE=1 (for both sel=1 and sel=0)
//   3. Selective A/B loading and holding the unselected register
//   4. Original iCE=0 B-register corruption regression (single & multi-cycle)
//   5. Explicit directed 4-lane tests for ALL 10 implemented integer opcodes
//      (OR, AND, XOR, SLL, SRA, NOT, ADD, SUB, MUL_HI, MUL_LO) and ALL 6
//      unsupported opcodes (0, 1, 2, 3, 9, 15)
//   6. Per-lane flag independence (Overflow patterns 0000/0001/0101/1010/1111)
//   7. No cross-lane carry (ADD) or shift leakage (SLL/SRA boundaries)
//   8. Single-lane incremental updates (changing one lane leaves others intact)
//   9. Dynamic Operation sweep across all 16 opcodes while iCE=0
//  10. Reproducible randomized sequence (500 cycles / 2,000 lane evaluations)
//      with shadow golden registers, strict X/Z rejection, per-opcode tracking,
//      and race-free stimulus/sampling (negedge drive, posedge+#1 sample).
// ============================================================================

module tb_vector_integer_alu;

    localparam [3:0] OP_OR     = 4'd4;  // 0100
    localparam [3:0] OP_AND    = 4'd5;  // 0101
    localparam [3:0] OP_XOR    = 4'd6;  // 0110
    localparam [3:0] OP_SLL    = 4'd7;  // 0111
    localparam [3:0] OP_SRA    = 4'd8;  // 1000
    localparam [3:0] OP_NOT    = 4'd10; // 1010
    localparam [3:0] OP_ADD    = 4'd11; // 1011
    localparam [3:0] OP_SUB    = 4'd12; // 1100
    localparam [3:0] OP_MUL_HI = 4'd13; // 1101
    localparam [3:0] OP_MUL_LO = 4'd14; // 1110
    localparam [3:0] OP_ZERO   = 4'd15; // 1111

    localparam integer RAND_CYCLES = 500;

    // Distinct 4-lane vectors matching Phase 1 BASE-TOP: {Lane3, Lane2, Lane1, Lane0}
    localparam [127:0] VEC_A = {32'h8000_0000, 32'h1234_5678, 32'h0000_000A, 32'hFFFF_FFFF};
    localparam [127:0] VEC_B = {32'h0000_0001, 32'h0000_000F, 32'h0000_0019, 32'h0000_0001};

    localparam [127:0] VEC_POISON_1 = 128'hDEAD_BEEF_CAFE_BABE_1111_2222_3333_4444;
    localparam [127:0] VEC_POISON_2 = 128'h0F0F_F0F0_A5A5_5A5A_7654_3210_89AB_CDEF;

    // Per-lane shift test vectors: shift amounts {31, 16, 1, 0}
    localparam [127:0] VEC_SLL_A  = {32'h0000_0001, 32'h0000_ABCD, 32'h8000_0001, 32'h1234_5678};
    localparam [127:0] VEC_SLL_SH = {32'd31,        32'd16,        32'd1,        32'd0};
    // Cross-lane boundary SLL vectors (bit 31 set in lanes 0..2; bit 0 set in lanes 1..3)
    localparam [127:0] VEC_SLL_BND_A  = {32'h8000_0000, 32'h8000_0000, 32'h8000_0000, 32'h8000_0000};
    localparam [127:0] VEC_SLL_BND_SH = {32'd31,        32'd16,        32'd4,        32'd1};
    // Lane 3 negative sh=31, Lane 2 positive sh=16, Lane 1 negative sh=1, Lane 0 negative sh=0
    localparam [127:0] VEC_SRA_A  = {32'h8000_0000, 32'h7FFF_0000, 32'h8000_0001, 32'hF000_0001};
    localparam [127:0] VEC_SRA_SH = {32'd31,        32'd16,        32'd1,        32'd0};
    // Cross-lane boundary SRA vectors (alternating signs + LSB=1 so bit 0 cannot enter lower lane's MSB)
    localparam [127:0] VEC_SRA_BND_A  = {32'h0000_0001, 32'h8000_0001, 32'h0000_0001, 32'h8000_0001};
    localparam [127:0] VEC_SRA_BND_SH = {32'd1,         32'd1,         32'd4,         32'd1};

    reg          clk;
    reg          i_rst;
    reg          iCE;
    reg          i_operand_sel;
    reg  [127:0] operand;
    reg  [3:0]   Operation;
    wire [127:0] ALU_Output;
    wire [3:0]   Exception;
    wire [3:0]   Overflow;
    wire [3:0]   Underflow;

    // Golden shadow registers matching specification
    reg [127:0] exp_reg_a;
    reg [127:0] exp_reg_b;

    integer seed;
    integer total_tests;
    integer pass_count;
    integer fail_count;
    integer dir_pass, dir_fail;
    integer reg_pass, reg_fail;
    integer unsup_pass, unsup_fail;
    integer sweep_pass, sweep_fail;
    integer rand_pass, rand_fail;
    integer xz_fail_count;

    integer op_pass [0:15];
    integer op_fail [0:15];

    integer i;
    integer op_i;
    integer r_cyc;
    reg         r_rst;
    reg         r_ce;
    reg         r_sel;
    reg [127:0] r_opd;
    reg [3:0]   r_op;
    reg [31:0]  tmp32;

    vector_integer_alu dut (
        .clk           (clk),
        .i_rst         (i_rst),
        .iCE           (iCE),
        .i_operand_sel (i_operand_sel),
        .operand       (operand),
        .Operation     (Operation),
        .ALU_Output    (ALU_Output),
        .Exception     (Exception),
        .Overflow      (Overflow),
        .Underflow     (Underflow)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    // Independent single-lane golden calculation
    task golden_lane;
        input  [3:0]  op;
        input  [31:0] a;
        input  [31:0] b;
        output [31:0] g_out;
        output        g_exc;
        output        g_ovf;
        output        g_unf;
        reg [32:0] g_sum;
        reg [63:0] g_prod;
        integer    sh;
        begin
            g_out  = 32'd0;
            g_exc  = 1'b0;
            g_ovf  = 1'b0;
            g_unf  = 1'b0;
            sh     = b & 32'h0000_001F;
            g_sum  = 33'd0;
            g_prod = 64'd0;

            case (op)
                OP_OR:  g_out = a | b;
                OP_AND: g_out = a & b;
                OP_XOR: g_out = a ^ b;
                OP_SLL: g_out = a << sh;
                OP_SRA: begin
                    // Explicit bit-wise sign-extending shift (independent of >>>)
                    if (sh == 0) begin
                        g_out = a;
                    end else if (a[31] == 1'b1) begin
                        g_out = (a >> sh) | (32'hFFFF_FFFF << (32 - sh));
                    end else begin
                        g_out = a >> sh;
                    end
                end
                OP_NOT: g_out = ~a;
                OP_ADD: begin
                    g_sum = {1'b0, a} + {1'b0, b};
                    g_out = g_sum[31:0];
                    g_ovf = g_sum[32]; // Unsigned carry-out ONLY
                end
                OP_SUB:    g_out = a - b; // Modulo-2^32
                OP_MUL_HI: begin
                    g_prod = {32'd0, a} * {32'd0, b};
                    g_out  = g_prod[63:32];
                end
                OP_MUL_LO: begin
                    g_prod = {32'd0, a} * {32'd0, b};
                    g_out  = g_prod[31:0];
                end
                default: begin
                    g_out = 32'd0;
                    g_exc = 1'b0;
                    g_ovf = 1'b0;
                    g_unf = 1'b0;
                end
            endcase
        end
    endtask

    task golden_vector;
        input  [3:0]   op;
        input  [127:0] va;
        input  [127:0] vb;
        output [127:0] gout;
        output [3:0]   gexc;
        output [3:0]   govf;
        output [3:0]   gunf;
        reg [31:0] lo_out;
        reg        lo_exc, lo_ovf, lo_unf;
        integer    ln;
        begin
            gout = 128'd0;
            gexc = 4'd0;
            govf = 4'd0;
            gunf = 4'd0;
            for (ln = 0; ln < 4; ln = ln + 1) begin
                golden_lane(op, va[ln*32 +: 32], vb[ln*32 +: 32], lo_out, lo_exc, lo_ovf, lo_unf);
                gout[ln*32 +: 32] = lo_out;
                gexc[ln]          = lo_exc;
                govf[ln]          = lo_ovf;
                gunf[ln]          = lo_unf;
            end
        end
    endtask

    // Check outputs and internal registers against golden shadow state; reject X/Z
    // category: 0=directed, 1=regression, 2=sweep, 3=random, 4=unsupported
    task check_state;
        input [2:0]      category;
        input [8*30-1:0] name;
        input [3:0]      op;
        input            verbose;
        reg [127:0] e_out;
        reg [3:0]   e_exc, e_ovf, e_unf;
        reg         has_xz;
        reg         ok;
        begin
            golden_vector(op, exp_reg_a, exp_reg_b, e_out, e_exc, e_ovf, e_unf);

            has_xz = (^ALU_Output      === 1'bx) ||
                     (^Exception       === 1'bx) ||
                     (^Overflow        === 1'bx) ||
                     (^Underflow       === 1'bx) ||
                     (^dut.a_operand_Q === 1'bx) ||
                     (^dut.b_operand_Q === 1'bx);

            ok = (!has_xz) &&
                 (ALU_Output      === e_out)     &&
                 (Exception       === e_exc)     &&
                 (Overflow        === e_ovf)     &&
                 (Underflow       === e_unf)     &&
                 (dut.a_operand_Q === exp_reg_a) &&
                 (dut.b_operand_Q === exp_reg_b);

            total_tests = total_tests + 1;
            if (has_xz) xz_fail_count = xz_fail_count + 1;

            if (ok) begin
                pass_count  = pass_count + 1;
                op_pass[op] = op_pass[op] + 1;
                case (category)
                    3'd0: dir_pass   = dir_pass + 1;
                    3'd1: reg_pass   = reg_pass + 1;
                    3'd2: sweep_pass = sweep_pass + 1;
                    3'd4: unsup_pass = unsup_pass + 1;
                    default: rand_pass = rand_pass + 1;
                endcase
                if (verbose) begin
                    $display("[PASS] %0s | op=%b(%2d) | e=%b o=%b u=%b | out=%032h",
                             name, op, op, Exception, Overflow, Underflow, ALU_Output);
                end
            end else begin
                fail_count  = fail_count + 1;
                op_fail[op] = op_fail[op] + 1;
                case (category)
                    3'd0: dir_fail   = dir_fail + 1;
                    3'd1: reg_fail   = reg_fail + 1;
                    3'd2: sweep_fail = sweep_fail + 1;
                    3'd4: unsup_fail = unsup_fail + 1;
                    default: rand_fail = rand_fail + 1;
                endcase
                $display("[FAIL] %0s | op=%b(%2d) | has_xz=%b", name, op, op, has_xz);
                $display("       REG_A exp=%032h act=%032h", exp_reg_a, dut.a_operand_Q);
                $display("       REG_B exp=%032h act=%032h", exp_reg_b, dut.b_operand_Q);
                $display("       OUT   exp=%032h act=%032h", e_out, ALU_Output);
                $display("       FLAGS exp(e=%b o=%b u=%b) act(e=%b o=%b u=%b)",
                         e_exc, e_ovf, e_unf, Exception, Overflow, Underflow);
            end
        end
    endtask

    // Apply stimulus away from posedge clk, advance one posedge clk, settle #1
    task drive_cycle;
        input         rst_v;
        input         ce_v;
        input         sel_v;
        input [127:0] opd_v;
        input [3:0]   op_v;
        begin
            @(negedge clk);
            i_rst         = rst_v;
            iCE           = ce_v;
            i_operand_sel = sel_v;
            operand       = opd_v;
            Operation     = op_v;

            if (rst_v) begin
                exp_reg_a = 128'd0;
                exp_reg_b = 128'd0;
            end else if (ce_v) begin
                if (sel_v) exp_reg_a = opd_v;
                else       exp_reg_b = opd_v;
            end

            @(posedge clk);
            #1;
        end
    endtask

    // Asynchronous reset pulse with NO rising clock edge
    task do_async_reset_no_clk;
        input [2:0]      category;
        input [8*30-1:0] name;
        input            ce_v;
        input [127:0]    opd_v;
        begin
            @(negedge clk);
            i_rst     = 1'b1;
            iCE       = ce_v;
            operand   = opd_v;
            Operation = OP_OR;
            exp_reg_a = 128'd0;
            exp_reg_b = 128'd0;
            #2;
            check_state(category, name, OP_OR, 1'b1);
        end
    endtask

    initial begin
        $dumpfile("sim/vector_integer_alu/tb_vector_integer_alu.vcd");
        $dumpvars(0, tb_vector_integer_alu);

        seed          = 32'h2026_0226;
        i_rst         = 1'b0;
        iCE           = 1'b0;
        i_operand_sel = 1'b0;
        operand       = 128'd0;
        Operation     = OP_ZERO;
        exp_reg_a     = 128'd0;
        exp_reg_b     = 128'd0;

        total_tests   = 0;
        pass_count    = 0;
        fail_count    = 0;
        dir_pass      = 0; dir_fail   = 0;
        reg_pass      = 0; reg_fail   = 0;
        unsup_pass    = 0; unsup_fail = 0;
        sweep_pass    = 0; sweep_fail = 0;
        rand_pass     = 0; rand_fail  = 0;
        xz_fail_count = 0;

        for (op_i = 0; op_i < 16; op_i = op_i + 1) begin
            op_pass[op_i] = 0;
            op_fail[op_i] = 0;
        end

        $display("======================================================================");
        $display("PHASE 2B: 4-Lane 128-bit vector_integer_alu Verification");
        $display("Random PRNG seed = 32'h%08h (%0d cycles)", seed, RAND_CYCLES);
        $display("======================================================================");

        // --- 1. Asynchronous reset & reset priority over iCE ---
        do_async_reset_no_clk(3'd0, "RST_initial_async_no_clk", 1'b0, 128'd0);

        // Release reset, load non-zero A and B, then assert async reset while iCE=1 with NO clk edge
        drive_cycle(1'b0, 1'b1, 1'b1, VEC_A, OP_OR);
        check_state(3'd0, "LOAD_A_from_zero", OP_OR, 1'b1);
        drive_cycle(1'b0, 1'b1, 1'b0, VEC_B, OP_OR);
        check_state(3'd0, "LOAD_B_keeps_A", OP_OR, 1'b1);

        do_async_reset_no_clk(3'd0, "RST_async_nonzero_iCE1_noclk", 1'b1, {4{32'hFFFF_FFFF}});

        // Reset priority over iCE=1 with sel=1 and sel=0 on posedge clk
        drive_cycle(1'b1, 1'b1, 1'b1, {4{32'hFFFF_FFFF}}, OP_OR);
        check_state(3'd0, "RST_priority_iCE1_sel1", OP_OR, 1'b1);
        drive_cycle(1'b1, 1'b1, 1'b0, {4{32'hAAAA_5555}}, OP_OR);
        check_state(3'd0, "RST_priority_iCE1_sel0", OP_OR, 1'b1);

        // Release reset with iCE=0 and poison operand
        drive_cycle(1'b0, 1'b0, 1'b1, VEC_POISON_1, OP_OR);
        check_state(3'd0, "RST_release_hold_zero", OP_OR, 1'b1);

        // --- 2. Regression: iCE=0 B-register corruption (Phase 1 BASE-TOP bug) ---
        drive_cycle(1'b0, 1'b1, 1'b1, VEC_A, OP_XOR);
        check_state(3'd1, "REG_load_A_only", OP_XOR, 1'b1);
        // Previously B=0 became B=A on first posedge clk with iCE=0
        drive_cycle(1'b0, 1'b0, 1'b0, VEC_POISON_1, OP_XOR);
        check_state(3'd1, "REG_iCE0_after_load_A_only", OP_XOR, 1'b1);

        // Load distinct B while A stays VEC_A
        drive_cycle(1'b0, 1'b1, 1'b0, VEC_B, OP_XOR);
        check_state(3'd1, "REG_load_B_keeps_A", OP_XOR, 1'b1);

        // Hold for 3 cycles with iCE=0, alternating sel and poison values
        drive_cycle(1'b0, 1'b0, 1'b1, VEC_POISON_1, OP_XOR);
        check_state(3'd1, "REG_iCE0_hold_clk1_sel1_XOR", OP_XOR, 1'b1);

        @(negedge clk);
        Operation = OP_ADD;
        #1;
        // Previously lane 3 showed spurious overflow (1001) because B became A
        check_state(3'd1, "REG_iCE0_hold_clk1_ADD_ovf", OP_ADD, 1'b1);

        drive_cycle(1'b0, 1'b0, 1'b0, VEC_POISON_2, OP_XOR);
        check_state(3'd1, "REG_iCE0_hold_clk2_sel0_XOR", OP_XOR, 1'b1);
        drive_cycle(1'b0, 1'b0, 1'b1, VEC_POISON_1, OP_SUB);
        check_state(3'd1, "REG_iCE0_hold_clk3_sel1_SUB", OP_SUB, 1'b1);

        // --- 3. Explicit 4-lane directed checks for all 10 implemented + 6 unsupported ops ---
        @(negedge clk); Operation = OP_OR;     #1; check_state(3'd0, "DIR_4L_OR",     OP_OR,     1'b1);
        @(negedge clk); Operation = OP_AND;    #1; check_state(3'd0, "DIR_4L_AND",    OP_AND,    1'b1);
        @(negedge clk); Operation = OP_XOR;    #1; check_state(3'd0, "DIR_4L_XOR",    OP_XOR,    1'b1);
        @(negedge clk); Operation = OP_NOT;    #1; check_state(3'd0, "DIR_4L_NOT",    OP_NOT,    1'b1);
        @(negedge clk); Operation = OP_ADD;    #1; check_state(3'd0, "DIR_4L_ADD",    OP_ADD,    1'b1);
        @(negedge clk); Operation = OP_SUB;    #1; check_state(3'd0, "DIR_4L_SUB",    OP_SUB,    1'b1);
        @(negedge clk); Operation = OP_MUL_HI; #1; check_state(3'd0, "DIR_4L_MUL_HI", OP_MUL_HI, 1'b1);
        @(negedge clk); Operation = OP_MUL_LO; #1; check_state(3'd0, "DIR_4L_MUL_LO", OP_MUL_LO, 1'b1);

        @(negedge clk); Operation = 4'd0;  #1; check_state(3'd4, "UNSUP_4L_op0",  4'd0,  1'b1);
        @(negedge clk); Operation = 4'd1;  #1; check_state(3'd4, "UNSUP_4L_op1",  4'd1,  1'b1);
        @(negedge clk); Operation = 4'd2;  #1; check_state(3'd4, "UNSUP_4L_op2",  4'd2,  1'b1);
        @(negedge clk); Operation = 4'd3;  #1; check_state(3'd4, "UNSUP_4L_op3",  4'd3,  1'b1);
        @(negedge clk); Operation = 4'd9;  #1; check_state(3'd4, "UNSUP_4L_op9",  4'd9,  1'b1);
        @(negedge clk); Operation = 4'd15; #1; check_state(3'd4, "UNSUP_4L_op15", 4'd15, 1'b1);

        // --- 4. Dynamic Operation sweep while iCE=0 (combinational output + intact regs) ---
        for (op_i = 0; op_i < 16; op_i = op_i + 1) begin
            @(negedge clk);
            i_rst         = 1'b0;
            iCE           = 1'b0;
            i_operand_sel = op_i[0];
            operand       = op_i[0] ? VEC_POISON_1 : VEC_POISON_2;
            Operation     = op_i[3:0];
            #1;
            check_state(3'd2, "SWEEP_iCE0_comb", op_i[3:0], 1'b0);
            @(posedge clk);
            #1;
            check_state(3'd2, "SWEEP_iCE0_postclk", op_i[3:0], 1'b0);
        end

        // --- 5. Distinct 4-lane SLL and SRA tests (0, 1, 16, 31) + cross-lane isolation ---
        drive_cycle(1'b0, 1'b1, 1'b1, VEC_SLL_A,  OP_SLL);
        drive_cycle(1'b0, 1'b1, 1'b0, VEC_SLL_SH, OP_SLL);
        check_state(3'd0, "LANE_SLL_distinct_0_1_16_31", OP_SLL, 1'b1);

        drive_cycle(1'b0, 1'b1, 1'b1, VEC_SLL_BND_A,  OP_SLL);
        drive_cycle(1'b0, 1'b1, 1'b0, VEC_SLL_BND_SH, OP_SLL);
        check_state(3'd0, "LANE_SLL_no_cross_boundary", OP_SLL, 1'b1);

        drive_cycle(1'b0, 1'b1, 1'b1, VEC_SRA_A,  OP_SRA);
        drive_cycle(1'b0, 1'b1, 1'b0, VEC_SRA_SH, OP_SRA);
        check_state(3'd0, "LANE_SRA_distinct_0_1_16_31", OP_SRA, 1'b1);

        drive_cycle(1'b0, 1'b1, 1'b1, VEC_SRA_BND_A,  OP_SRA);
        drive_cycle(1'b0, 1'b1, 1'b0, VEC_SRA_BND_SH, OP_SRA);
        check_state(3'd0, "LANE_SRA_no_cross_boundary", OP_SRA, 1'b1);

        // --- 6. Per-lane carry isolation & Overflow patterns ---
        // ovf = 0000
        drive_cycle(1'b0, 1'b1, 1'b1, {4{32'h0000_0010}}, OP_ADD);
        drive_cycle(1'b0, 1'b1, 1'b0, {4{32'h0000_0020}}, OP_ADD);
        check_state(3'd0, "OVF_pattern_0000", OP_ADD, 1'b1);

        // ovf = 1010 (lanes 1 and 3 carry out; lanes 0 and 2 do not)
        drive_cycle(1'b0, 1'b1, 1'b1, {32'hFFFF_FFFF, 32'h0000_0000, 32'h8000_0000, 32'h7FFF_FFFF}, OP_ADD);
        drive_cycle(1'b0, 1'b1, 1'b0, {32'h0000_0001, 32'h0000_0000, 32'h8000_0000, 32'h0000_0001}, OP_ADD);
        check_state(3'd0, "OVF_pattern_1010_no_leak", OP_ADD, 1'b1);

        // ovf = 0101 (lanes 0 and 2 carry out; lanes 1 and 3 do not)
        drive_cycle(1'b0, 1'b1, 1'b1, {32'h0000_0000, 32'hFFFF_FFFF, 32'h0000_0000, 32'hFFFF_FFFF}, OP_ADD);
        drive_cycle(1'b0, 1'b1, 1'b0, {32'h0000_0000, 32'h0000_0001, 32'h0000_0000, 32'h0000_0001}, OP_ADD);
        check_state(3'd0, "OVF_pattern_0101_no_leak", OP_ADD, 1'b1);

        // ovf = 1111 (all 4 lanes carry out simultaneously)
        drive_cycle(1'b0, 1'b1, 1'b1, {4{32'hFFFF_FFFF}}, OP_ADD);
        drive_cycle(1'b0, 1'b1, 1'b0, {4{32'h0000_0001}}, OP_ADD);
        check_state(3'd0, "OVF_pattern_1111", OP_ADD, 1'b1);

        // --- 7. Incremental single-lane updates (lane independence) ---
        drive_cycle(1'b0, 1'b1, 1'b1, VEC_A, OP_ADD);
        drive_cycle(1'b0, 1'b1, 1'b0, VEC_B, OP_ADD);
        for (i = 0; i < 4; i = i + 1) begin
            r_opd = VEC_A;
            r_opd[i*32 +: 32] = 32'hFFFF_FFFF - i;
            drive_cycle(1'b0, 1'b1, 1'b1, r_opd, OP_ADD);
            check_state(3'd0, "IND_single_lane_A_ADD", OP_ADD, 1'b1);
        end
        // Verify updating B leaves A unchanged
        for (i = 0; i < 4; i = i + 1) begin
            r_opd = VEC_B;
            r_opd[i*32 +: 32] = 32'h0000_0100 + i;
            drive_cycle(1'b0, 1'b1, 1'b0, r_opd, OP_MUL_HI);
            check_state(3'd0, "IND_single_lane_B_MULH", OP_MUL_HI, 1'b1);
        end

        // --- 8. Reproducible randomized sequence testing ---
        for (r_cyc = 0; r_cyc < RAND_CYCLES; r_cyc = r_cyc + 1) begin
            tmp32 = $random(seed);
            // Bias: ~3% reset, ~47% hold (iCE=0), ~50% load (iCE=1)
            r_rst = (tmp32[4:0] == 5'd0);
            r_ce  = tmp32[5];
            r_sel = tmp32[6];
            r_op  = tmp32[10:7];
            r_opd = {$random(seed), $random(seed), $random(seed), $random(seed)};

            drive_cycle(r_rst, r_ce, r_sel, r_opd, r_op);
            check_state(3'd3, "RAND_SEQ", r_op, 1'b0);
        end

        $display("----------------------------------------------------------------------");
        $display("PER-OPCODE SUMMARY (pass/fail):");
        for (op_i = 0; op_i < 16; op_i = op_i + 1) begin
            $display("  op=%b(%2d): pass=%0d fail=%0d", op_i[3:0], op_i, op_pass[op_i], op_fail[op_i]);
        end
        $display("----------------------------------------------------------------------");
        $display("CATEGORY SUMMARY:");
        $display("  directed          : pass=%0d fail=%0d", dir_pass, dir_fail);
        $display("  unsupported       : pass=%0d fail=%0d", unsup_pass, unsup_fail);
        $display("  iCE0_regression   : pass=%0d fail=%0d", reg_pass, reg_fail);
        $display("  op_sweep_iCE0     : pass=%0d fail=%0d", sweep_pass, sweep_fail);
        $display("  randomized_seq    : pass=%0d fail=%0d", rand_pass, rand_fail);
        $display("  unexpected_XZ     : %0d", xz_fail_count);
        $display("SUMMARY_VEC_ALU: total=%0d pass=%0d fail=%0d", total_tests, pass_count, fail_count);
        $display("----------------------------------------------------------------------");

        if (fail_count != 0)
            $fatal(1, "Phase 2B vector_integer_alu verification FAILED with %0d error(s).", fail_count);
        else
            $finish;
    end

endmodule

`default_nettype wire
