// =============================================================================
// Module: register_file
// Role:   16 x 32-bit RV32E register file (2 read ports, 2 writeback ports)
//         with integrated Execute and Writeback bypass forwarding.
//
// Notes:
//   - Register x0 is hardwired to zero.
//   - Forwarding priority from newest to oldest:
//       EX Lane 1 > EX Lane 0 > WB Lane 1 > WB Lane 0 > Register Array.
//   - Timing optimization: `read_reg` builds mutually-exclusive one-hot
//     enables (`ex1`, `ex0`, `wb1`, `wb0`) and combines them with flat AND-OR
//     masking instead of a deep nested priority mux chain.
// =============================================================================
module register_file (
    // Clock and reset
    input  logic        clk,
    input  logic        rst,

    // Read addresses from Decode
    input  logic [3:0]  rs1,
    input  logic [3:0]  rs2,

    // Execute stage bypass (youngest)
    input  logic        bypass0,
    input  logic        bypass1,
    input  logic [3:0]  dest0,
    input  logic [3:0]  dest1,
    input  logic [31:0] result0,
    input  logic [31:0] result1,

    // Writeback / retirement inputs
    input  logic        retire0,
    input  logic        retire1,
    input  logic [3:0]  rd0,
    input  logic [3:0]  rd1,
    input  logic [31:0] data0,
    input  logic [31:0] data1,

    // Forwarded read operands to Decode
    output logic [31:0] a,
    output logic [31:0] b
);

    // -------------------------------------------------------------------------
    // 1. Storage and combinational bypass read
    // -------------------------------------------------------------------------
    logic [31:0] regs [0:15];

    function automatic [31:0] read_reg(input [3:0] src);
        logic ex0, ex1, wb0, wb1;
        begin
            // Mutually exclusive one-hot selects (newest writer wins)
            ex1 = bypass1 && (dest1 == src) && (src != 4'd0);
            ex0 = bypass0 && (dest0 == src) && (src != 4'd0) && !ex1;
            wb1 = retire1 && (rd1   == src) && (src != 4'd0) && !ex0 && !ex1;
            wb0 = retire0 && (rd0   == src) && (src != 4'd0) && !ex0 && !ex1 && !wb1;

            read_reg = ({32{ex0}} & result0) |
                       ({32{ex1}} & result1) |
                       ({32{wb0}} & data0)   |
                       ({32{wb1}} & data1)   |
                       ({32{!(ex0 || ex1 || wb0 || wb1)}} & regs[src]);
        end
    endfunction

    assign regs[0] = 32'd0;
    assign a       = read_reg(rs1);
    assign b       = read_reg(rs2);

    // -------------------------------------------------------------------------
    // 2. Synchronous register writeback (x1..x15; Lane 1 wins on collision)
    // -------------------------------------------------------------------------
    always_ff @(posedge clk) begin
        for (integer i = 1; i < 16; i = i + 1) begin
            if (rst) begin
                regs[i] <= 32'd0;
            end else if (retire1 && (rd1 == i[3:0])) begin
                regs[i] <= data1;
            end else if (retire0 && (rd0 == i[3:0])) begin
                regs[i] <= data0;
            end
        end
    end

endmodule
