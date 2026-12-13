// =============================================================================
// Module: execute_stage
// Role:   Stage 4 (Execute). Pairs Lane 0 (general-purpose RV32E unit) with
//         Lane 1 (parallel / folded ADDI adder), detects branch
//         mispredictions, cancels Lane 1 on taken transfers, and latches
//         sticky halt on faults.
//
// Notes:
//   - Lane 0 (`primary`) handles all RV32E instructions and produces memory
//     requests (`dmem_addr`, `dmem_wdata`, `dmem_wstrb`, `dmem_read`).
//   - Lane 1 computes `x_b + sign_ext(x_offset)` in parallel; if Lane 0 takes
//     a branch or jump (`taken == 1`), `retire1` is canceled cleanly.
//   - `redirect` fires whenever actual branch/jump behavior disagrees with the
//     Pair stage's loop prediction (`taken != x_predicted`).
// =============================================================================
module execute_stage #(
    parameter bit DUAL = 1
) (
    // Clock and reset
    input  logic        clk,
    input  logic        rst,

    // Inputs from Decode stage
    input  logic        x_valid,
    input  logic        x_predicted,
    input  logic        x_pair,
    input  logic        x_sub,
    input  logic        x_reg,
    input  logic        x_store,
    input  logic [31:0] pc0,
    input  logic [31:0] x_insn,
    input  logic [31:0] x_a,
    input  logic [31:0] x_b,
    input  logic [12:0] x_offset,

    // Memory request to Stage 5
    output logic [31:0] dmem_addr,
    output logic [31:0] dmem_wdata,
    output logic [3:0]  dmem_wstrb,
    output logic        dmem_read,

    // Results, retirement enables, and redirect control
    output logic        retire0,
    output logic        retire1,
    output logic        halted,
    output logic        redirect,
    output logic [3:0]  rd0,
    output logic [31:0] data0,
    output logic [31:0] data1,
    output logic [31:0] target
);

    // -------------------------------------------------------------------------
    // 1. Local parameters / constants (RV32 opcodes without rd writeback)
    // -------------------------------------------------------------------------
    localparam logic [6:0] OP_STORE  = 7'h23,
                           OP_BRANCH = 7'h63,
                           OP_FENCE  = 7'h0F;

    // -------------------------------------------------------------------------
    // 2. Internal signals
    // -------------------------------------------------------------------------
    logic [31:0] actual_target;
    logic        taken;
    logic        fault;
    logic        load;
    logic [3:0]  mask;
    logic [6:0]  x_op;

    // -------------------------------------------------------------------------
    // 3. Combinational execution lanes and control
    // -------------------------------------------------------------------------
    // Lane 0: Primary RV32E execution unit
    execute primary (
        .sub     (x_sub),
        .reg_op  (x_reg),
        .store   (x_store),
        .insn    (x_insn),
        .pc      (pc0),
        .a       (x_a),
        .b       (x_b),
        .result  (data0),
        .target  (actual_target),
        .addr    (dmem_addr),
        .wdata   (dmem_wdata),
        .wstrb   (mask),
        .taken   (taken),
        .load    (load),
        .fault   (fault)
    );

    assign x_op = x_insn[6:0];
    assign rd0  = ((x_op == OP_STORE) || (x_op == OP_BRANCH) || (x_op == OP_FENCE))
                  ? 4'd0 : x_insn[10:7];

    // Lane 1: Dedicated ADDI / folded-ADDI adder
    assign data1 = DUAL ? (x_b + {{19{x_offset[12]}}, x_offset}) : 32'd0;

    // Redirect on branch misprediction or unpredicted jump; on a loop exit
    // (predicted taken but actually not taken), fall through to pc0 + 4.
    assign redirect   = x_valid && (taken != x_predicted);
    assign target     = x_predicted ? (pc0 + 32'd4) : actual_target;

    // Faults suppress both retirement and memory side effects
    assign retire0    = x_valid && !rst && !halted && !fault;
    assign retire1    = retire0 && x_pair && !taken;
    assign dmem_wstrb = retire0 ? mask : 4'd0;
    assign dmem_read  = retire0 && load;

    // -------------------------------------------------------------------------
    // 4. Sequential logic (sticky halt flag)
    // -------------------------------------------------------------------------
    always_ff @(posedge clk) begin
        if (rst) begin
            halted <= 1'b0;
        end else if (x_valid && fault) begin
            halted <= 1'b1;
        end
    end

endmodule
