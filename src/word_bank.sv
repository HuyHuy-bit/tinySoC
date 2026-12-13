// =============================================================================
// Module: word_bank
// Role:   256 x 32-bit byte-enabled memory bank used for even/odd instruction
//         storage and data RAM.
//
// Notes:
//   - Default build (`!SKY130_SRAM`): synchronous writes with a combinational
//     read mux built as an explicit 8-level balanced binary OR reduction tree
//     (`tree[1:511]`) to minimize critical-path depth at 1 GHz.
//   - Optional `BANK_PREDECODE`: splits the 8-bit read address into 8x32
//     one-hot row/column selects instead of 256 full 8-bit comparators.
//   - Optional `SKY130_SRAM`: swaps in the OpenRAM 256x32 hard macro with
//     synchronous clocked read/write on port 0.
// =============================================================================
module word_bank (
    input  logic        clk,

    // Synchronous byte-enabled write port
    input  logic [7:0]  wr_addr,
    input  logic [3:0]  wr_mask,
    input  logic [31:0] wr_data,

    // Read port (combinational by default; synchronous under SKY130_SRAM)
    input  logic [7:0]  rd_addr,
    output logic [31:0] rd_data
);

`ifdef SKY130_SRAM
    // -------------------------------------------------------------------------
    // Hard OpenRAM macro (port 0 shared; boot and fetch never overlap)
    // -------------------------------------------------------------------------
    logic        write;
    logic [31:0] unused_data;

    assign write = |wr_mask;

    sky130_sram_1kbyte_1rw1r_32x256_8
`ifdef VERILATOR
    #(
        .VERBOSE (0)
    )
`endif
    mem (
        .clk0   (clk),
        .csb0   (1'b0),
        .web0   (!write),
        .wmask0 (wr_mask),
        .addr0  (write ? wr_addr : rd_addr),
        .din0   (wr_data),
        .dout0  (rd_data),
        .clk1   (clk),
        .csb1   (1'b1),
        .addr1  (8'b0),
        .dout1  (unused_data)
    );
`else
    // -------------------------------------------------------------------------
    // Standard-cell flop array with balanced OR-tree readback
    // -------------------------------------------------------------------------
    logic [31:0] mem  [0:255];
    logic [31:0] tree [1:511];

    always_ff @(posedge clk) begin
        for (integer i = 0; i < 4; i = i + 1) begin
            if (wr_mask[i]) begin
                mem[wr_addr][8*i +: 8] <= wr_data[8*i +: 8];
            end
        end
    end

`ifdef BANK_PREDECODE
    // Split the 8-bit read address into 8 rows x 32 columns
    logic [7:0]  rows;
    logic [31:0] cols;

    assign rows = 8'b1 << rd_addr[7:5];
    assign cols = 32'b1 << rd_addr[4:0];
`endif

    // Mask unselected words to zero at tree leaves (indices 256..511)
    for (genvar i = 0; i < 256; i++) begin : g_word
`ifdef BANK_PREDECODE
        assign tree[256 + i] = (rows[i >> 5] && cols[i % 32]) ? mem[i] : 32'd0;
`else
        assign tree[256 + i] = (rd_addr == i[7:0]) ? mem[i] : 32'd0;
`endif
    end

    // Reduce 256 leaves through 8 balanced OR levels to root tree[1]
    for (genvar i = 1; i < 256; i++) begin : g_reduce
        assign tree[i] = tree[2*i] | tree[2*i + 1];
    end

    assign rd_data = tree[1];
`endif

endmodule
