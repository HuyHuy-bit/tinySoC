// Formal verification harness for serial_boot (BOOT-01)
module boot_formal (
    input logic clk,
    input logic rst,
    input logic boot_en,
    input logic boot_sck,
    input logic boot_data
);
    logic past_valid = 1'b0;
    always @(posedge clk) past_valid <= 1'b1;
    always @(*) if (!past_valid) assume (rst);

    logic        ready, write;
    logic [9:0]  words;
    logic [8:0]  addr;
    logic [31:0] wdata;

    // Internal wires exposed by Yosys `expose`
    logic [2:0] dut_sync;
    logic       dut_prev_sck, dut_loading, dut_overflow;
    logic [4:0] dut_bits;

    serial_boot dut (
        .clk      (clk),
        .rst      (rst),
        .boot_en  (boot_en),
        .boot_sck (boot_sck),
        .boot_data(boot_data),
        .ready    (ready),
        .words    (words),
        .write    (write),
        .addr     (addr),
        .wdata    (wdata),
        .sync     (dut_sync),
        .prev_sck (dut_prev_sck),
        .loading  (dut_loading),
        .overflow (dut_overflow),
        .bits     (dut_bits)
    );

    boot_sva u_boot_sva (
        .clk      (clk),
        .rst      (rst),
        .ready    (ready),
        .words    (words),
        .write    (write),
        .addr     (addr),
        .sync     (dut_sync),
        .prev_sck (dut_prev_sck),
        .loading  (dut_loading),
        .overflow (dut_overflow),
        .bits     (dut_bits)
    );

    // Supporting inductive invariants (proved in base + step, no assumptions)
    always @(posedge clk) begin
        if (!rst) begin
            assert (!dut_overflow || words[9]);
            assert (!dut_sync[2] || !dut_loading || !ready);
        end
    end
endmodule
