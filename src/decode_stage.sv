// =============================================================================
// Module: decode_stage
// Role:   Stage 3 (Decode). Reads two register operands with EX/WB forwarding,
//         pre-decodes ALU control signals, and adds dependent ADDI immediates.
//
// Notes:
//   - Pre-decoding `x_reg`, `x_store`, and `x_sub` here shortens the Execute
//     stage's adder/comparator critical path.
//   - ADDI folding adds two signed 12-bit immediates into a 13-bit signed
//     `x_offset` (max range [-4096, +4094] fits exactly in 13 signed bits).
// =============================================================================
module decode_stage (
    // Clock and reset
    input  logic        clk,
    input  logic        rst,

    // Flush from Execute
    input  logic        redirect,

    // Inputs from Fetch/Pair
    input  logic        d_valid,
    input  logic        d_predicted,
    input  logic        d_pair,
    input  logic        d_fold,
    input  logic [31:0] d_pc,
    input  logic [31:0] d_insn,
    input  logic [3:0]  d_b,
    input  logic [3:0]  d_rd1,
    input  logic [11:0] d_imm,

    // Execute bypass and load-use interlock
    input  logic        bypass0,
    input  logic        bypass1,
    input  logic        stall,
    input  logic [3:0]  dest0,
    input  logic [3:0]  dest1,
    input  logic [31:0] result0,
    input  logic [31:0] result1,

    // Writeback / retirement inputs
    input  logic [3:0]  wb_rd1,
    input  logic        retire0,
    input  logic        retire1,
    input  logic [3:0]  rd0,
    input  logic [31:0] data0,
    input  logic [31:0] data1,

    // Registered outputs to Execute stage
    output logic [3:0]  rd1,
    output logic        x_valid,
    output logic        x_predicted,
    output logic        x_pair,
    output logic        x_sub,
    output logic        x_reg,
    output logic        x_store,
    output logic [31:0] pc0,
    output logic [31:0] x_insn,
    output logic [31:0] x_a,
    output logic [31:0] x_b,
    output logic [12:0] x_offset
);

    // -------------------------------------------------------------------------
    // 1. Local parameters / constants (RV32 opcodes)
    // -------------------------------------------------------------------------
    localparam logic [6:0] OP_REG   = 7'h33,
                           OP_IMM   = 7'h13,
                           OP_STORE = 7'h23;

    // -------------------------------------------------------------------------
    // 2. Internal signals
    // -------------------------------------------------------------------------
    logic [31:0] a;
    logic [31:0] b;

    // -------------------------------------------------------------------------
    // 3. Register file and forwarding network
    // -------------------------------------------------------------------------
    register_file rf (
        .clk     (clk),
        .rst     (rst),
        .rs1     (d_insn[18:15]),
        .rs2     (d_b),
        .bypass0 (bypass0),
        .bypass1 (bypass1),
        .dest0   (dest0),
        .dest1   (dest1),
        .result0 (result0),
        .result1 (result1),
        .retire0 (retire0),
        .retire1 (retire1),
        .rd0     (rd0),
        .rd1     (wb_rd1),
        .data0   (data0),
        .data1   (data1),
        .a       (a),
        .b       (b)
    );

    // -------------------------------------------------------------------------
    // 4. Decode -> Execute pipeline registers
    // -------------------------------------------------------------------------
    always_ff @(posedge clk) begin
        if (rst) begin
            x_valid <= 1'b0;
        end else begin
            x_valid <= d_valid && !redirect && !stall;
        end

        pc0         <= d_pc;
        x_insn      <= d_insn;
        x_reg       <= (d_insn[6:0] == OP_REG);
        x_store     <= (d_insn[6:0] == OP_STORE);

        // Subtract on R-type SUB or any SLT/SLTU/SLTI/SLTIU (funct3[2:1] == 2'b01)
        x_sub       <= ((d_insn[6:0] == OP_REG) && (d_insn[14:12] == 3'd0) && d_insn[30]) ||
                       (((d_insn[6:0] == OP_IMM) || (d_insn[6:0] == OP_REG)) && (d_insn[14:13] == 2'b01));

        x_a         <= a;
        x_b         <= b;
        x_predicted <= d_predicted;
        x_pair      <= d_pair;
        rd1         <= d_rd1;

        // Two signed 12-bit ADDI immediates sum exactly within 13 signed bits
        x_offset    <= {d_imm[11], d_imm} + (d_fold ? {d_insn[31], d_insn[31:20]} : 13'b0);
    end

endmodule
