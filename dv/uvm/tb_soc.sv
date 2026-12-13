// UVM SoC top-level testbench
module tb_soc;
    import tiny_uvm_pkg::*;
    import tiny_tests_pkg::*;

    logic clk;
    initial clk = 1'b0;
    always #5 clk = ~clk;

    soc_if sif(clk);

    tiny_soc dut (
        .clk       (clk),
        .rst       (sif.rst),
        .boot_en   (sif.boot_en),
        .boot_sck  (sif.boot_sck),
        .boot_data (sif.boot_data),
        .ready     (sif.ready),
        .halted    (sif.halted),
        .gpio_in   (sif.gpio_in),
        .gpio_out  (sif.gpio_out),
        .gpio_oe   (sif.gpio_oe)
    );

    // Passive observability taps for coverage & scoreboard
    assign sif.cpu_retire0    = dut.retire0;
    assign sif.cpu_dmem_addr  = dut.dmem_addr;
    assign sif.cpu_dmem_wstrb = dut.dmem_wstrb;
    assign sif.cpu_dmem_read  = dut.dmem_read;
    assign sif.pio_running    = dut.pio.running && !dut.core_rst &&
                                !(dut.pio.write && dut.pio.addr == 0);
    assign sif.pio_tick       = sif.pio_running && dut.pio.phase == 0 && dut.pio.delay_left == 0;
    assign sif.wait_match     = dut.pio.pins[dut.pio.pin] == dut.pio.insn[2];
    assign sif.pio_pc         = dut.pio.pc;
    assign sif.pio_insn       = dut.pio.insn;
    assign sif.pio_divider    = dut.pio.divider;
    assign sif.pio_delay_left = dut.pio.delay_left;
    assign sif.pio_count      = dut.pio.count;
    assign sif.boot_words     = dut.loader.words;
    assign sif.boot_overflow  = dut.loader.overflow;

    initial begin
        static soc_uvm_test test = new("soc_uvm_test", sif);
        run_uvm_test(test);
        $finish;
    end
endmodule
