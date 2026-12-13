// =============================================================================
// Module: execute
// Role:   Combinational Lane-0 RV32E execution unit (ALU, shared shifter,
//         branch/jump unit, store byte-lane formatter, and fault detector).
//
// Notes:
//   - Single shared 33-bit adder/subtractor (`sum`) computes ADD, SUB, SLT/U
//     comparisons (`lt`/`ltu`), and load/store effective addresses (`addr`).
//   - Unified single barrel shifter: SLL bit-reverses the input, performs an
//     arithmetic/logical right shift, and bit-reverses back (`reverse_bits`).
//   - RV32E compliance: registers x16..x31 (`insn[11]`, `insn[19]`, `insn[24]`)
//     and unaligned data/target addresses trigger `fault`.
// =============================================================================
module execute (
    // Pre-decoded adder controls from Decode
    input  logic        sub,
    input  logic        reg_op,
    input  logic        store,

    // Instruction and source operands
    input  logic [31:0] insn,
    input  logic [31:0] pc,
    input  logic [31:0] a,
    input  logic [31:0] b,

    // Execution result and jump/branch target
    output logic [31:0] result,
    output logic [31:0] target,

    // Memory address and store formatting
    output logic [31:0] addr,
    output logic [31:0] wdata,
    output logic [3:0]  wstrb,

    // Control flags to execute_stage
    output logic        taken,
    output logic        load,
    output logic        fault
);

    // -------------------------------------------------------------------------
    // 1. Local parameters / constants (RV32 base opcodes)
    // -------------------------------------------------------------------------
    localparam logic [6:0] OP_REG    = 7'h33,
                           OP_IMM    = 7'h13,
                           OP_LUI    = 7'h37,
                           OP_AUIPC  = 7'h17,
                           OP_JAL    = 7'h6F,
                           OP_JALR   = 7'h67,
                           OP_BRANCH = 7'h63,
                           OP_LOAD   = 7'h03,
                           OP_STORE  = 7'h23,
                           OP_FENCE  = 7'h0F;

    // -------------------------------------------------------------------------
    // 2. Internal signals & instruction decoding
    // -------------------------------------------------------------------------
    logic [6:0]  op;
    logic [2:0]  fun;
    logic [6:0]  ext;

    // Immediates
    logic [31:0] imm_i;
    logic [31:0] imm_s;
    logic [31:0] imm_u;
    logic [31:0] imm_b;
    logic [31:0] imm_j;

    // Adder & comparison signals
    logic [31:0] rhs;
    logic [32:0] sum;
    logic        ltu;
    logic        lt;

    // Shifter & ALU signals
    logic [31:0] shift_in;
    logic        sign_fill;
    logic [31:0] shifted;
    logic [31:0] alu;

    // Branch / jump resolution signals
    logic [31:0] relative;
    logic        less;
    logic        branch_match;

    // Fault detection signals
    logic        high_rd;
    logic        high_rs1;
    logic        high_rs2;
    logic        unaligned;
    logic        bad_target;

    function automatic [31:0] reverse_bits(input [31:0] value);
        integer i;
        begin
            for (i = 0; i < 32; i = i + 1) begin
                reverse_bits[i] = value[31 - i];
            end
        end
    endfunction

    assign op    = insn[6:0];
    assign fun   = insn[14:12];
    assign ext   = insn[31:25];

    assign imm_i = {{20{insn[31]}}, insn[31:20]};
    assign imm_s = {{20{insn[31]}}, insn[31:25], insn[11:7]};
    assign imm_u = {insn[31:12], 12'b0};
    assign imm_b = {{20{insn[31]}}, insn[7], insn[30:25], insn[11:8], 1'b0};
    assign imm_j = {{12{insn[31]}}, insn[19:12], insn[20], insn[30:21], 1'b0};

    // -------------------------------------------------------------------------
    // 3. Shared adder/subtractor and comparisons
    // -------------------------------------------------------------------------
    assign rhs  = reg_op ? b : (store ? imm_s : imm_i);
    assign sum  = {1'b0, a} + {1'b0, (rhs ^ {32{sub}})} + {32'b0, sub};
    assign ltu  = !sum[32];
    assign lt   = (a[31] ^ rhs[31]) ? a[31] : ltu;
    assign addr = sum[31:0];

    // -------------------------------------------------------------------------
    // 4. Unified barrel shifter and ALU selection
    // -------------------------------------------------------------------------
    assign shift_in  = fun[2] ? a : reverse_bits(a);
    assign sign_fill = fun[2] && insn[30] && a[31];
    assign shifted   = 32'($signed({sign_fill, shift_in}) >>> rhs[4:0]);

    always_comb begin
        case (fun)
            3'b000:  alu = sum[31:0];           // ADD / SUB / ADDI
            3'b001:  alu = reverse_bits(shifted); // SLL / SLLI
            3'b010:  alu = {31'b0, lt};         // SLT / SLTI
            3'b011:  alu = {31'b0, ltu};        // SLTU / SLTIU
            3'b100:  alu = a ^ rhs;             // XOR / XORI
            3'b101:  alu = shifted;             // SRL / SRA / SRLI / SRAI
            3'b110:  alu = a | rhs;             // OR / ORI
            default: alu = a & rhs;             // AND / ANDI
        endcase
    end

    // -------------------------------------------------------------------------
    // 5. Branch and jump resolution
    // -------------------------------------------------------------------------
    assign relative     = pc + ((op == OP_BRANCH) ? imm_b :
                                (op == OP_JAL)    ? imm_j : imm_u);
    assign less         = (a[31] != b[31]) ? (a[31] ^ fun[1]) : (a[30:0] < b[30:0]);
    assign branch_match = fun[2] ? less : (a == b);
    assign target       = (op == OP_JALR) ? {addr[31:1], 1'b0} : relative;
    assign taken        = (op == OP_JAL) || (op == OP_JALR) ||
                          ((op == OP_BRANCH) && (branch_match ^ fun[0]));

    // -------------------------------------------------------------------------
    // 6. Load flag and store byte-enable formatting
    // -------------------------------------------------------------------------
    assign load = (op == OP_LOAD);

    always_comb begin
        wstrb = 4'b0000;
        case (fun[1:0])
            2'b00: begin // SB: replicate byte across all 4 lanes
                wdata = {4{b[7:0]}};
                if (op == OP_STORE) begin
                    wstrb = 4'b0001 << addr[1:0];
                end
            end
            2'b01: begin // SH: replicate halfword across upper/lower halves
                wdata = {2{b[15:0]}};
                if (op == OP_STORE) begin
                    wstrb = addr[1] ? 4'b1100 : 4'b0011;
                end
            end
            default: begin // SW: full 32-bit word
                wdata = b;
                if (op == OP_STORE) begin
                    wstrb = 4'b1111;
                end
            end
        endcase
    end

    // -------------------------------------------------------------------------
    // 7. Writeback result selection
    // -------------------------------------------------------------------------
    always_comb begin
        case (op)
            OP_LUI:            result = imm_u;
            OP_AUIPC:          result = relative;
            OP_JAL, OP_JALR:   result = pc + 32'd4;
            default:           result = alu;
        endcase
    end

    // -------------------------------------------------------------------------
    // 8. RV32E register-range and alignment fault checks
    // -------------------------------------------------------------------------
    assign high_rd    = insn[11];
    assign high_rs1   = insn[19];
    assign high_rs2   = insn[24];
    assign unaligned  = (fun[1] && (|addr[1:0])) || (fun[0] && addr[0]);
    assign bad_target = taken && target[1];

    always_comb begin
        case (op)
            OP_REG:    fault = high_rd || high_rs1 || high_rs2 ||
                               !((ext == 7'd0) || ((ext == 7'h20) && ((fun == 3'd0) || (fun == 3'd5))));
            OP_IMM:    fault = high_rd || high_rs1 ||
                               ((fun == 3'd1) && (ext != 7'd0)) ||
                               ((fun == 3'd5) && (ext != 7'd0) && (ext != 7'h20));
            OP_LUI,
            OP_AUIPC:  fault = high_rd;
            OP_JAL:    fault = high_rd || bad_target;
            OP_JALR:   fault = high_rd || high_rs1 || (fun != 3'd0) || bad_target;
            OP_BRANCH: fault = high_rs1 || high_rs2 || (fun[2:1] == 2'b01) || bad_target;
            OP_LOAD:   fault = high_rd || high_rs1 || (fun == 3'd3) || (fun >= 3'd6) || unaligned;
            OP_STORE:  fault = high_rs1 || high_rs2 || (fun > 3'd2) || unaligned;
            OP_FENCE:  fault = (fun != 3'd0);
            default:   fault = 1'b1;
        endcase
    end

endmodule
