// =============================================================================
// Module: fetch_stage
// Role:   Stages 1 & 2 (Fetch and Pair). Reads aligned 64-bit instruction
//         packets, pairs a primary instruction with an ADDI partner, folds
//         dependent ADDI chains, and predicts short backward loops.
//
// Notes:
//   - Decoupled fetch: `imem_addr` always advances by +8 bytes (`advance`)
//     without waiting for instruction-pairing decisions.
//   - `carry`: 1 when the previous packet's upper word (`saved`) is Lane 0 and
//     the current packet's lower word is the candidate partner.
//   - `skip`: 1 after a redirect/prediction to an odd word address (`PC[2]==1`)
//     so the unwanted lower word of the newly fetched packet is skipped.
//   - Loop predictor: predicts backward branches (`funct3` any, negative B-imm)
//     whose target stays inside the same 256-byte block using a 6-bit carry.
//   - Dual-issue rule: Lane 1 accepts any RV32E ADDI whose second source fits
//     within the core's 2 register-file read ports (either `first` needs no rs2
//     or `first.rs2 == second.rs1`), plus dependent ADDI folding when `FOLD=1`.
// =============================================================================
module fetch_stage #(
    parameter bit DUAL = 1,
    parameter bit FOLD = 1
) (
    // Clock, reset, and pipeline control
    input  logic        clk,
    input  logic        rst,
    input  logic        redirect,
    input  logic        stall,
    input  logic [31:0] target,

    // Aligned 64-bit instruction memory
`ifdef SKY130_SRAM
    output logic [31:0] packet_addr,
`else
    output logic [31:0] imem_addr,
`endif
    input  logic [63:0] imem_data,

    // Outputs to Decode stage
    output logic        d_valid,
    output logic        d_predicted,
    output logic        d_pair,
    output logic        d_fold,
    output logic [31:0] d_pc,
    output logic [31:0] d_insn,
    output logic [3:0]  d_b,
    output logic [3:0]  d_rd1,
    output logic [11:0] d_imm
);

    // -------------------------------------------------------------------------
    // 1. Local parameters / constants (RV32 opcodes)
    // -------------------------------------------------------------------------
    localparam logic [6:0] OP_REG    = 7'h33,
                           OP_IMM    = 7'h13,
                           OP_BRANCH = 7'h63,
                           OP_STORE  = 7'h23,
                           OP_FENCE  = 7'h0F;

    // -------------------------------------------------------------------------
    // 2. Internal signals
    // -------------------------------------------------------------------------
    // Packet buffer and pairing state
    logic [63:0] packet;
    logic [31:0] packet_pc;
    logic [31:0] saved;
    logic [31:0] saved_pc;
    logic        valid;
    logic        carry;
    logic        skip;

    // Candidate pair selection
    logic [31:0] first;
    logic [31:0] second;
    logic [6:0]  op;
    logic        needs_b;
    logic        writes;
    logic        dependent;
    logic        can_fold;
    logic        pair;
    logic [3:0]  partner;
    logic        advance;

    // Local 256-byte backward branch loop predictor
    logic [31:0] issue_pc;
    logic [6:0]  sum;
    logic        predict;
    logic [31:0] loop_pc;

    // -------------------------------------------------------------------------
    // 3. Combinational pairing & loop prediction
    // -------------------------------------------------------------------------
    // Select Lane 0 (`first`) and candidate Lane 1 (`second`) instructions
    assign first  = carry ? saved        : packet[31:0];
    assign second = carry ? packet[31:0] : packet[63:32];
    assign op     = first[6:0];

    // Resource and RAW dependency analysis between `first` and `second`
    assign needs_b   = (op == OP_REG) || (op == OP_STORE) || (op == OP_BRANCH);
    assign writes    = (op != OP_STORE) && (op != OP_BRANCH) && (op != OP_FENCE);
    assign dependent = writes && (first[10:7] != 4'd0) && (first[10:7] == second[18:15]);
    assign can_fold  = (op == OP_IMM) && (first[14:12] == 3'd0) && FOLD;

    // Predict local backward branches whose 6-bit word offset wraps within
    // the same 256-byte page (sign bits [30:28] == 3'b111, bit[8] == 0, carry == 1)
    assign issue_pc = carry ? saved_pc : packet_pc;
    assign sum      = {1'b0, issue_pc[7:2]} + {1'b0, first[27:25], first[11:9]};
    assign predict  = (op == OP_BRANCH) && first[31] && first[7] &&
                      (&first[30:28]) && !first[8] && sum[6];
    assign loop_pc  = {issue_pc[31:8], sum[5:0], 2'b00};

    // Dual-issue eligibility:
    //   - `second` is a legal RV32E ADDI (rd[4]==0, rs1[4]==0)
    //   - Either independent or foldable (`!dependent || can_fold`)
    //   - Fits in 2 RF read ports (`!needs_b` or `first.rs2 == second.rs1`)
    assign pair = DUAL && !predict &&
                  (second[6:0] == OP_IMM) && (second[14:12] == 3'd0) &&
                  !second[19] && !second[11] &&
                  (!dependent || can_fold) &&
                  (!needs_b || (first[23:20] == second[18:15]));

    // When folding a dependent ADDI, route Lane 0's rs1 through port B as well
    assign partner = dependent ? first[18:15] : second[18:15];

    // Hold the fetched packet when only the saved upper word issues alone
    assign advance = !valid || skip || !carry || pair;

`ifdef SKY130_SRAM
    // Synchronous SRAM captures the address on clk: re-read `packet_pc` on hold
    logic [31:0] imem_addr;
    assign packet_addr = (advance && !stall) ? imem_addr : packet_pc;
    assign packet      = imem_data;
`endif

    // -------------------------------------------------------------------------
    // 4. Sequential logic
    // -------------------------------------------------------------------------
    always_ff @(posedge clk) begin
        if (rst || redirect) begin
            imem_addr <= rst ? 32'd0 : {target[31:3], 3'b000};
            valid     <= 1'b0;
            carry     <= 1'b0;
            skip      <= !rst && target[2];
            d_valid   <= 1'b0;
        end else if (!stall) begin
            if (valid && !skip && predict) begin
                // Branch predicted taken: redirect fetch to predicted loop target
                imem_addr <= {loop_pc[31:3], 3'b000};
                valid     <= 1'b0;
                carry     <= 1'b0;
                skip      <= loop_pc[2];
            end else begin
                if (advance) begin
                    imem_addr <= imem_addr + 32'd8;
`ifndef SKY130_SRAM
                    packet <= imem_data;
`endif
                    packet_pc <= imem_addr;
                end
                valid <= 1'b1;
                if (valid) begin
                    skip  <= 1'b0;
                    // A high-word redirect skips the first low word
                    carry <= skip || (carry == pair);
                end
            end
            d_valid <= valid && !skip;
        end

        if (!stall) begin
            saved       <= packet[63:32];
            saved_pc    <= {packet_pc[31:3], 3'b100};
            d_pc        <= issue_pc;
            d_insn      <= first;
            d_predicted <= predict;
            d_pair      <= pair;
            d_fold      <= FOLD && dependent;
            d_b         <= pair ? partner : first[23:20];
            d_rd1       <= DUAL ? second[10:7] : 4'd0;
            d_imm       <= second[31:20];
        end
    end

endmodule
