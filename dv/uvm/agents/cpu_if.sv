// CPU testbench interface with modeled IMEM and 1024-word DMEM
interface cpu_if (input logic clk);
    logic        rst;
    logic [31:0] imem_addr;
    logic [63:0] imem_data;
    logic [31:0] dmem_addr;
    logic [31:0] dmem_wdata;
    logic [3:0]  dmem_wstrb;
    logic        dmem_read;
    logic [31:0] dmem_rdata;

    logic        halted;
    logic        retire0;
    logic        retire1;
    logic [31:0] pc0;
    logic [31:0] data0;
    logic [31:0] data1;
    logic [3:0]  rd0;
    logic [3:0]  rd1;

    // Passive internal taps for functional coverage
    logic        x_valid;
    logic [31:0] x_insn;
    logic        x_pair;
    logic        x_predicted;
    logic        d_valid;
    logic        reject_dep;
    logic        misaligned;
    logic        d_fold;
    logic        d_pair;
    logic [11:0] d_imm;
    logic [31:0] d_insn;
    logic        ex_taken;
    logic        ex_fault;
    logic        bypass0;
    logic        bypass1;
    logic [3:0]  dest0;
    logic [3:0]  dest1;
    logic [3:0]  rs1;
    logic [3:0]  rs2;
    logic [3:0]  wb_rd1;

    // Modeled program ROM and 4 KiB data RAM
    localparam int IMEM_WORDS = 8192;
    localparam int DMEM_WORDS = 1024;
    logic [31:0] imem [0:IMEM_WORDS-1];
    logic [31:0] dmem [0:DMEM_WORDS-1];
    logic [31:0] stop_insn;
    int unsigned prog_len;

    wire [31:0] idx0 = {2'b00, imem_addr[31:2]};
    wire [31:0] idx1 = idx0 + 32'd1;
    assign imem_data[31:0]  = (imem_addr[1:0] == 2'b00 && idx0 < prog_len) ? imem[idx0[12:0]] : stop_insn;
    assign imem_data[63:32] = (imem_addr[1:0] == 2'b00 && idx1 < prog_len) ? imem[idx1[12:0]] : stop_insn;

    wire [9:0] dmem_word_idx = dmem_addr[11:2];
    assign dmem_rdata = dmem[dmem_word_idx];

    always_ff @(posedge clk) begin
        if (!rst) begin
            for (int b = 0; b < 4; b++) begin
                if (dmem_wstrb[b]) begin
                    dmem[dmem_word_idx][8*b +: 8] <= dmem_wdata[8*b +: 8];
                end
            end
        end
    end

    task automatic clear_imem(input logic [31:0] fill = 32'h00100073);
        stop_insn = fill;
        prog_len  = 0;
        for (int i = 0; i < IMEM_WORDS; i++) imem[i] = fill;
    endtask

    task automatic write_imem(input int idx, input logic [31:0] word);
        if (idx >= 0 && idx < IMEM_WORDS) begin
            imem[idx] = word;
            if (idx + 1 > int'(prog_len)) prog_len = idx + 1;
        end
    endtask

    task automatic write_dmem_word(input int idx, input logic [31:0] word);
        if (idx >= 0 && idx < DMEM_WORDS) dmem[idx] = word;
    endtask
endinterface
