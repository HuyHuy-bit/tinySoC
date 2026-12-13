// Formal verification harness for tiny_pio (PIO-01)
module pio_formal (
    input logic        clk,
    input logic        rst,
    input logic [4:0]  addr,
    input logic        write,
    input logic [31:0] wdata,
    input logic [3:0]  gpio_in
);
    logic past_valid = 1'b0;
    always @(posedge clk) past_valid <= 1'b1;
    always @(*) if (!past_valid) assume (rst);

    logic [31:0] rdata;
    logic [3:0]  gpio_out, gpio_oe;

    // Internal wires exposed by Yosys `expose`
    logic        dut_running;
    logic [3:0]  dut_pc;
    logic [15:0] dut_divider, dut_phase, dut_insn;
    logic [11:0] dut_delay_left;
    logic [7:0]  dut_count;
    logic [31:0] dut_tx, dut_rx;

    tiny_pio dut (
        .clk        (clk),
        .rst        (rst),
        .addr       (addr),
        .write      (write),
        .wdata      (wdata),
        .rdata      (rdata),
        .gpio_in    (gpio_in),
        .gpio_out   (gpio_out),
        .gpio_oe    (gpio_oe),
        .running    (dut_running),
        .pc         (dut_pc),
        .divider    (dut_divider),
        .phase      (dut_phase),
        .delay_left (dut_delay_left),
        .count      (dut_count),
        .tx         (dut_tx),
        .rx         (dut_rx),
        .insn       (dut_insn)
    );

    pio_sva u_pio_sva (
        .clk        (clk),
        .rst        (rst),
        .addr       (addr),
        .write      (write),
        .wdata      (wdata),
        .gpio_out   (gpio_out),
        .gpio_oe    (gpio_oe),
        .running    (dut_running),
        .pc         (dut_pc),
        .divider    (dut_divider),
        .phase      (dut_phase),
        .delay_left (dut_delay_left),
        .count      (dut_count),
        .tx         (dut_tx),
        .rx         (dut_rx),
        .insn       (dut_insn)
    );
endmodule
