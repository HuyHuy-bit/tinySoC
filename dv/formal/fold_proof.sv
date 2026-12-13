// Formal verification harness for ADDI folding datapath on unmodified core
module fold_proof (
    input logic clk
);
    (* anyconst *) logic [31:0] sym_base;
    (* anyconst *) logic [11:0] sym_imm0;
    (* anyconst *) logic [11:0] sym_imm1;
    (* anyconst *) logic [3:0]  sym_rs1;
    (* anyconst *) logic [3:0]  sym_rd0;
    (* anyconst *) logic [3:0]  sym_rd1;

    // Require eligible destination for dependency (rd0 != 0)
    always @(*) assume (sym_rd0 != 4'd0);

    logic past_valid = 1'b0;
    always @(posedge clk) past_valid <= 1'b1;
    wire rst = !past_valid;

    logic [31:0] imem_addr, dmem_addr, dmem_wdata, pc0, data0, data1;
    logic [63:0] imem_data;
    logic [3:0]  dmem_wstrb, rd0, rd1;
    logic        dmem_read, halted, retire0, retire1;

    // Construct LUI + ADDI to load exact arbitrary 32-bit sym_base into sym_rs1
    wire [31:0] eff_base = (sym_rs1 == 4'd0) ? 32'd0 : sym_base;
    wire [19:0] lui_hi   = eff_base[31:12] + {19'b0, eff_base[11]};
    wire [11:0] addi_lo  = eff_base[11:0];

    wire [31:0] insn_lui   = {lui_hi, 1'b0, sym_rs1, 7'h37};
    wire [31:0] insn_load  = {addi_lo, 1'b0, sym_rs1, 3'b000, 1'b0, sym_rs1, 7'h13};
    wire [31:0] insn_jump  = 32'h0080006f; // JAL x0, +8 -> PC=16 cleanly with carry=0, skip=0
    wire [31:0] insn_addi0 = {sym_imm0, 1'b0, sym_rs1, 3'b000, 1'b0, sym_rd0, 7'h13};
    wire [31:0] insn_addi1 = {sym_imm1, 1'b0, sym_rd0, 3'b000, 1'b0, sym_rd1, 7'h13};
    wire [31:0] insn_fence = 32'h0ff0000f;
    // Non-destructive readback instructions (ORI x0, sym_rd*, 0 - non-pairable) after writeback completes
    wire [31:0] insn_rd0   = {12'd0, 1'b0, sym_rd0, 3'b110, 5'd0, 7'h13};
    wire [31:0] insn_rd1   = {12'd0, 1'b0, sym_rd1, 3'b110, 5'd0, 7'h13};
    wire [31:0] insn_stop  = 32'h00100073;

    always @(*) begin
        case (imem_addr[5:2])
            4'd0:  imem_data = {insn_load, insn_lui};
            4'd2:  imem_data = {insn_stop, insn_jump};
            4'd4:  imem_data = {insn_addi1, insn_addi0};
            4'd6:  imem_data = {insn_fence, insn_fence};
            4'd8:  imem_data = {insn_rd1, insn_rd0};
            default: imem_data = {insn_stop, insn_stop};
        endcase
    end

    core #(.DUAL(1'b1), .FOLD(1'b1)) dut (
        .clk        (clk),
        .rst        (rst),
        .imem_addr  (imem_addr),
        .imem_data  (imem_data),
        .dmem_addr  (dmem_addr),
        .dmem_wdata (dmem_wdata),
        .dmem_wstrb (dmem_wstrb),
        .dmem_read  (dmem_read),
        .dmem_rdata (32'd0),
        .halted     (halted),
        .retire0    (retire0),
        .retire1    (retire1),
        .pc0        (pc0),
        .data0      (data0),
        .data1      (data1),
        .rd0        (rd0),
        .rd1        (rd1)
    );

    wire [31:0] sext0 = {{20{sym_imm0[11]}}, sym_imm0};
    wire [31:0] sext1 = {{20{sym_imm1[11]}}, sym_imm1};
    wire [31:0] exp0  = eff_base + sext0;
    wire [31:0] exp1  = exp0 + sext1;

    wire [31:0] arch_rd0_exp = (sym_rd0 == sym_rd1) ? exp1 : exp0;
    wire [31:0] arch_rd1_exp = (sym_rd1 == 4'd0) ? 32'd0 : exp1;

    logic retired_pair;
    logic checked_rd0, checked_rd1;
    logic [4:0] cyc;
    always_ff @(posedge clk) begin
        if (rst) begin
            retired_pair <= 1'b0;
            checked_rd0  <= 1'b0;
            checked_rd1  <= 1'b0;
            cyc          <= 5'd0;
        end else begin
            cyc <= cyc + 5'd1;
            if (retire0 && pc0 == 32'd16) retired_pair <= 1'b1;
            if (retire0 && pc0 == 32'd32) checked_rd0  <= 1'b1;
            if (retire0 && pc0 == 32'd36) checked_rd1  <= 1'b1;
        end
    end

    always @(posedge clk) begin
        if (!rst) begin
            // Non-vacuity check: folded pair + both architectural readbacks complete by cycle 17
            if (cyc >= 5'd17) assert (retired_pair && checked_rd0 && checked_rd1);

            // Check exact intermediate and final folded results at retirement of PC 16
            if (retire0 && pc0 == 32'd16) begin
                assert (retire1);
                assert (rd0 == sym_rd0);
                assert (rd1 == sym_rd1);
                assert (data0 == exp0);
                assert (data1 == exp1);
            end

            // Check architectural register file readback at PC 32 (rd0) and PC 36 (rd1)
            if (retire0 && pc0 == 32'd32) begin
                assert (data0 == arch_rd0_exp);
            end
            if (retire0 && pc0 == 32'd36) begin
                assert (data0 == arch_rd1_exp);
            end

            // Covers: extremes, overlapping rd, distinct rd, rd1 == x0
            cover (checked_rd1 && sym_imm0 == 12'h800 && sym_imm1 == 12'h800);
            cover (checked_rd1 && sym_imm0 == 12'h7ff && sym_imm1 == 12'h7ff);
            cover (checked_rd1 && sym_imm0 == 12'h800 && sym_imm1 == 12'h7ff);
            cover (checked_rd1 && sym_rd0 == sym_rd1);
            cover (checked_rd1 && sym_rd0 != sym_rd1 && sym_rd1 != 4'd0);
            cover (checked_rd1 && sym_rd1 == 4'd0);
        end
    end
endmodule
