// Formal BMC & cover harness for core (CPU-01, CPU-02, CPU-03)
module cpu_formal (
    input logic        clk,
    input logic        rst,
    input logic [63:0] imem_data,
    input logic [31:0] dmem_rdata
);
    logic past_valid = 1'b0;
    always @(posedge clk) past_valid <= 1'b1;
    always @(*) if (!past_valid) assume (rst);

    logic [31:0] imem_addr, dmem_addr, dmem_wdata, pc0, data0, data1;
    logic [3:0]  dmem_wstrb, rd0, rd1;
    logic        dmem_read, halted, retire0, retire1;

    // Internal wires exposed by Yosys `flatten` + `expose`
    logic        f_valid, f_predict, f_pair;
    logic        d_valid, d_predicted, d_pair;
    logic        x_valid, x_predicted, x_pair;
    logic        redirect;
    logic        ex_taken, ex_fault, ex_retire0, ex_retire1, ex_dmem_read;
    logic [3:0]  ex_dmem_wstrb;
    logic [3:0]  rf_rs1, rf_rs2, rf_dest0, rf_dest1;
    logic        rf_bypass0, rf_bypass1;
    logic [31:0] rf_result0, rf_result1, rf_a, rf_b;

    core dut (
        .clk                        (clk),
        .rst                        (rst),
        .imem_addr                  (imem_addr),
        .imem_data                  (imem_data),
        .dmem_addr                  (dmem_addr),
        .dmem_wdata                 (dmem_wdata),
        .dmem_wstrb                 (dmem_wstrb),
        .dmem_read                  (dmem_read),
        .dmem_rdata                 (dmem_rdata),
        .halted                     (halted),
        .retire0                    (retire0),
        .retire1                    (retire1),
        .pc0                        (pc0),
        .data0                      (data0),
        .data1                      (data1),
        .rd0                        (rd0),
        .rd1                        (rd1),
        .\fetch.valid               (f_valid),
        .\fetch.predict             (f_predict),
        .\fetch.pair                (f_pair),
        .d_valid                    (d_valid),
        .d_predicted                (d_predicted),
        .d_pair                     (d_pair),
        .x_valid                    (x_valid),
        .x_predicted                (x_predicted),
        .x_pair                     (x_pair),
        .redirect                   (redirect),
        .\execute_pair.taken        (ex_taken),
        .\execute_pair.fault        (ex_fault),
        .\execute_pair.retire0      (ex_retire0),
        .\execute_pair.retire1      (ex_retire1),
        .\execute_pair.dmem_read    (ex_dmem_read),
        .\execute_pair.dmem_wstrb   (ex_dmem_wstrb),
        .\decode.rf.rs1             (rf_rs1),
        .\decode.rf.rs2             (rf_rs2),
        .\decode.rf.bypass0         (rf_bypass0),
        .\decode.rf.bypass1         (rf_bypass1),
        .\decode.rf.dest0           (rf_dest0),
        .\decode.rf.dest1           (rf_dest1),
        .\decode.rf.result0         (rf_result0),
        .\decode.rf.result1         (rf_result1),
        .\decode.rf.a               (rf_a),
        .\decode.rf.b               (rf_b)
    );

    cpu_sva u_cpu_sva (
        .clk           (clk),
        .rst           (rst),
        .fetch_valid   (f_valid),
        .fetch_predict (f_predict),
        .fetch_pair    (f_pair),
        .d_valid       (d_valid),
        .d_predicted   (d_predicted),
        .d_pair        (d_pair),
        .x_valid       (x_valid),
        .x_predicted   (x_predicted),
        .x_pair        (x_pair),
        .redirect      (redirect),
        .ex_taken      (ex_taken),
        .ex_fault      (ex_fault),
        .ex_retire0    (ex_retire0),
        .ex_retire1    (ex_retire1),
        .ex_dmem_read  (ex_dmem_read),
        .ex_dmem_wstrb (ex_dmem_wstrb),
        .halted        (halted),
        .retire0       (retire0),
        .retire1       (retire1),
        .rd0           (rd0),
        .rd1           (rd1),
        .data0         (data0),
        .data1         (data1),
        .dmem_read     (dmem_read),
        .dmem_wstrb    (dmem_wstrb),
        .rs1           (rf_rs1),
        .rs2           (rf_rs2),
        .bypass0       (rf_bypass0),
        .bypass1       (rf_bypass1),
        .dest0         (rf_dest0),
        .dest1         (rf_dest1),
        .result0       (rf_result0),
        .result1       (rf_result1),
        .rf_a          (rf_a),
        .rf_b          (rf_b)
    );
endmodule
