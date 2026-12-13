// =============================================================================
// Module: core
// Role:   5-stage, dual-issue in-order RV32E CPU core with two register-file
//         read ports, one general-purpose lane (Lane 0), and one ADDI lane
//         with dependent immediate folding (Lane 1).
//
// Pipeline Stages:
//   1. Fetch    : Aligned 64-bit packet read (imem_addr advances by 8).
//   2. Pair     : Pair low/high words, hold unused high word, loop-predict.
//   3. Decode   : 2-read-port RF + EX/WB bypass + 13-bit ADDI folding.
//   4. Execute  : Compute results, resolve branches/jumps, issue load/store.
//   5. Mem/WB   : Capture load data, align/sign-extend, retire pair in order.
//
// Notes:
//   - Load-use interlock: loads take 1 extra response cycle (`pending`), and
//     both lanes of a load pair hold (`use0 || use1`) until data returns.
// =============================================================================
module core #(
    parameter bit DUAL = 1,
    parameter bit FOLD = 1
) (
    // Clock and synchronous active-high reset
    input  logic        clk,
    input  logic        rst,

    // Aligned 64-bit instruction packet memory
    output logic [31:0] imem_addr,
    input  logic [63:0] imem_data,

    // Continuous data read interface (dmem_read marks load retirement)
    output logic [31:0] dmem_addr,
    output logic [31:0] dmem_wdata,
    output logic [3:0]  dmem_wstrb,
    output logic        dmem_read,
    input  logic [31:0] dmem_rdata,

    // Core status and in-order retirement trace
    output logic        halted,
    output logic        retire0,
    output logic        retire1,
    output logic [31:0] pc0,
    output logic [31:0] data0,
    output logic [31:0] data1,
    output logic [3:0]  rd0,
    output logic [3:0]  rd1
);

    // -------------------------------------------------------------------------
    // 1. Local parameters / constants
    // -------------------------------------------------------------------------
    localparam logic [6:0] OP_LOAD = 7'h03;

    // -------------------------------------------------------------------------
    // 2. Internal signals
    // -------------------------------------------------------------------------
    // Fetch/Pair -> Decode boundary
    logic        d_valid;
    logic        d_predicted;
    logic        d_pair;
    logic        d_fold;
    logic [31:0] d_pc;
    logic [31:0] d_insn;
    logic [3:0]  d_b;
    logic [3:0]  d_rd1;
    logic [11:0] d_imm;

    // Decode -> Execute boundary
    logic        x_valid;
    logic        x_predicted;
    logic        x_pair;
    logic        x_sub;
    logic        x_reg;
    logic        x_store;
    logic [31:0] x_pc;
    logic [31:0] x_insn;
    logic [31:0] x_a;
    logic [31:0] x_b;
    logic [12:0] x_offset;

    // Execute results -> Decode bypass & Stage 5 registers
    logic        redirect;
    logic [31:0] target;
    logic        bypass0;
    logic        bypass1;
    logic [3:0]  dest0;
    logic [3:0]  dest1;
    logic [31:0] result0;
    logic [31:0] result1;
    logic [31:0] addr;
    logic [31:0] store_data;
    logic [3:0]  strobes;
    logic        load;
    logic        stopped;

    // Hazard / stall control
    logic        use0;
    logic        use1;
    logic        load_use;
    logic        stall;

    // Stage 5: Memory and retirement registers
    logic        pending;
    logic        wb_valid;
    logic        wb_pair;
    logic        wb_read;
    logic [3:0]  wb_mask;
    logic [2:0]  size;
    logic [31:0] alu;
    logic [31:0] response;
    logic [15:0] half_data;
    logic [7:0]  byte_data;

    // -------------------------------------------------------------------------
    // 3. Combinational logic and pipeline stages
    // -------------------------------------------------------------------------
    // Stall Fetch/Decode while a load is in Execute or awaiting its response
    // when Decode consumes either destination of the pending load pair.
    assign use0     = (rd0 != 4'd0) && ((rd0 == d_insn[18:15]) || (rd0 == d_b));
    assign use1     = wb_pair && (rd1 != 4'd0) && ((rd1 == d_insn[18:15]) || (rd1 == d_b));
    assign load_use = pending && (use0 || use1);
    assign stall    = (x_valid && (x_insn[6:0] == OP_LOAD)) || load_use;

    // Stages 1 & 2: Fetch and Pair
    fetch_stage #(
        .DUAL (DUAL),
        .FOLD (FOLD)
    ) fetch (
        .clk         (clk),
        .rst         (rst),
        .redirect    (redirect),
        .stall       (stall),
        .target      (target),
`ifdef SKY130_SRAM
        .packet_addr (imem_addr),
`else
        .imem_addr   (imem_addr),
`endif
        .imem_data   (imem_data),
        .d_valid     (d_valid),
        .d_predicted (d_predicted),
        .d_pair      (d_pair),
        .d_fold      (d_fold),
        .d_pc        (d_pc),
        .d_insn      (d_insn),
        .d_b         (d_b),
        .d_rd1       (d_rd1),
        .d_imm       (d_imm)
    );

    // Stage 3: Decode, Register Read, Forwarding, and ADDI Folding
    decode_stage decode (
        .clk         (clk),
        .rst         (rst),
        .redirect    (redirect),
        .d_valid     (d_valid),
        .d_predicted (d_predicted),
        .d_pair      (d_pair),
        .d_fold      (d_fold),
        .d_pc        (d_pc),
        .d_insn      (d_insn),
        .d_b         (d_b),
        .d_rd1       (d_rd1),
        .d_imm       (d_imm),
        .bypass0     (x_valid),
        .bypass1     (x_valid && x_pair),
        .stall       (stall),
        .dest0       (dest0),
        .dest1       (dest1),
        .result0     (result0),
        .result1     (result1),
        .wb_rd1      (rd1),
        .retire0     (retire0),
        .retire1     (retire1),
        .rd0         (rd0),
        .data0       (data0),
        .data1       (data1),
        .rd1         (dest1),
        .x_valid     (x_valid),
        .x_predicted (x_predicted),
        .x_pair      (x_pair),
        .x_sub       (x_sub),
        .x_reg       (x_reg),
        .x_store     (x_store),
        .pc0         (x_pc),
        .x_insn      (x_insn),
        .x_a         (x_a),
        .x_b         (x_b),
        .x_offset    (x_offset)
    );

    // Stage 4: Dual-Lane Execute
    execute_stage #(
        .DUAL (DUAL)
    ) execute_pair (
        .clk         (clk),
        .rst         (rst),
        .x_valid     (x_valid),
        .x_predicted (x_predicted),
        .x_pair      (x_pair),
        .x_sub       (x_sub),
        .x_reg       (x_reg),
        .x_store     (x_store),
        .pc0         (x_pc),
        .x_insn      (x_insn),
        .x_a         (x_a),
        .x_b         (x_b),
        .x_offset    (x_offset),
        .dmem_addr   (addr),
        .dmem_wdata  (store_data),
        .dmem_wstrb  (strobes),
        .dmem_read   (load),
        .retire0     (bypass0),
        .retire1     (bypass1),
        .halted      (stopped),
        .redirect    (redirect),
        .rd0         (dest0),
        .data0       (result0),
        .data1       (result1),
        .target      (target)
    );

    // -------------------------------------------------------------------------
    // 4. Stage 5: Memory Capture, Load Alignment, and Retirement
    // -------------------------------------------------------------------------
    assign dmem_wstrb = rst ? 4'd0 : wb_mask;
    assign dmem_read  = !rst && wb_read;
    assign retire0    = wb_valid && !pending && !rst;
    assign retire1    = wb_pair && retire0;

    always_ff @(posedge clk) begin
        pending <= load;
`ifndef SKY130_SRAM
        response <= dmem_rdata;
`endif
        halted <= !rst && stopped;

        if (!pending || rst) begin
            wb_valid   <= bypass0;
            wb_pair    <= bypass1;
            pc0        <= x_pc;
            rd0        <= dest0;
            rd1        <= dest1;
            alu        <= result0;
            data1      <= result1;
            dmem_addr  <= addr;
            dmem_wdata <= store_data;
            size       <= x_insn[14:12];
        end

        wb_mask <= strobes;
        wb_read <= !rst && pending;
    end

`ifdef SKY130_SRAM
    // Synchronous SRAM supplies its output directly after the clock edge
    assign response = dmem_rdata;
`endif

    // Byte / halfword alignment and sign-extension for returning loads
    assign half_data = dmem_addr[1] ? response[31:16] : response[15:0];
    assign byte_data = dmem_addr[0] ? half_data[15:8] : half_data[7:0];

    always_comb begin
        if (!dmem_read) begin
            data0 = alu;
        end else begin
            case (size[1:0])
                2'd0:    data0 = {{24{!size[2] && byte_data[7]}}, byte_data};
                2'd1:    data0 = {{16{!size[2] && half_data[15]}}, half_data};
                default: data0 = response;
            endcase
        end
    end

endmodule
