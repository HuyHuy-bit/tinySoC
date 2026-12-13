// UVM CPU top-level testbench (supports DUAL and FOLD parameters)
module tb_cpu #(
    parameter bit DUAL = 1'b1,
    parameter bit FOLD = 1'b1
);
    import tiny_uvm_pkg::*;
    import tiny_tests_pkg::*;

    logic clk;
    initial clk = 1'b0;
    always #5 clk = ~clk;

    cpu_if cif(clk);

    core #(.DUAL(DUAL), .FOLD(FOLD)) dut (
        .clk       (clk),
        .rst       (cif.rst),
        .imem_addr (cif.imem_addr),
        .imem_data (cif.imem_data),
        .dmem_addr (cif.dmem_addr),
        .dmem_wdata(cif.dmem_wdata),
        .dmem_wstrb(cif.dmem_wstrb),
        .dmem_read (cif.dmem_read),
        .dmem_rdata(cif.dmem_rdata),
        .halted    (cif.halted),
        .retire0   (cif.retire0),
        .retire1   (cif.retire1),
        .pc0       (cif.pc0),
        .data0     (cif.data0),
        .data1     (cif.data1),
        .rd0       (cif.rd0),
        .rd1       (cif.rd1)
    );

    // Passive coverage taps
    assign cif.x_valid     = dut.x_valid && !dut.stopped;
    assign cif.misaligned  = dut.execute_pair.primary.bad_target ||
        ((dut.x_insn[6:0] == 7'h03 || dut.x_insn[6:0] == 7'h23) &&
         dut.execute_pair.primary.unaligned);

    // An otherwise eligible ADDI blocked by a RAW dependency.
    assign cif.reject_dep = DUAL && dut.fetch.valid && !dut.fetch.skip &&
        !dut.stall && !dut.redirect && !dut.stopped && !dut.fetch.predict &&
        dut.fetch.dependent && !dut.fetch.can_fold && !dut.fetch.pair &&
        dut.fetch.second[6:0] == 7'h13 && dut.fetch.second[14:12] == 0 &&
        !dut.fetch.second[19] && !dut.fetch.second[11] &&
        (!dut.fetch.needs_b || dut.fetch.first[23:20] == dut.fetch.second[18:15]);
    assign cif.x_insn      = dut.x_insn;
    assign cif.x_pair      = dut.x_pair;
    assign cif.x_predicted = dut.x_predicted;
    assign cif.d_valid     = dut.d_valid && !dut.stall && !dut.redirect && !dut.stopped &&
                             !(dut.x_valid && dut.execute_pair.fault);
    assign cif.d_fold      = dut.d_fold;
    assign cif.d_pair      = dut.d_pair;
    assign cif.d_imm       = dut.d_imm;
    assign cif.d_insn      = dut.d_insn;
    assign cif.ex_taken    = dut.execute_pair.taken;
    assign cif.ex_fault    = dut.execute_pair.fault;
    assign cif.bypass0     = dut.x_valid;
    assign cif.bypass1     = dut.x_valid && dut.x_pair;
    assign cif.dest0       = dut.dest0;
    assign cif.dest1       = dut.dest1;
    assign cif.rs1         = dut.decode.rf.rs1;
    assign cif.rs2         = dut.decode.rf.rs2;
    assign cif.wb_rd1      = dut.rd1;

    initial begin
        static cpu_uvm_test test = new("cpu_uvm_test", cif, DUAL, FOLD);
        run_uvm_test(test);
        $finish;
    end
endmodule
