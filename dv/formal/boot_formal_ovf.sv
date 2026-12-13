// Bounded-depth cover harness for serial_boot overflow from proven invariant pre-state:
// Pre-state assumption (justified by valid 512-word upload):
//   words == 10'd512, loading == 1, sync[2] == 1, overflow == 0, ready == 0.
module boot_formal_ovf (
    input logic clk,
    input logic rst,
    input logic boot_en,
    input logic boot_sck,
    input logic boot_data
);
    logic past_valid = 1'b0;
    always @(posedge clk) past_valid <= 1'b1;

    logic        ready, write;
    logic [9:0]  words;
    logic [8:0]  addr;
    logic [31:0] wdata;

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

    always @(*) begin
        if (!past_valid) begin
            assume (!rst);
            assume (words == 10'd512);
            assume (dut_loading == 1'b1);
            assume (dut_sync[2] == 1'b1);
            assume (dut_overflow == 1'b0);
            assume (ready == 1'b0);
            assume (dut_bits == 5'd31);
        end
    end

    always @(posedge clk) begin
        if (!rst) begin
            assert (!write);
            assert (words == 10'd512);
            cover (dut_overflow && !write && words == 10'd512);
            cover (dut_overflow && !dut_loading && !ready);
        end
    end
endmodule
