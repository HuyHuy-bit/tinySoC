// CPU UVM scoreboard bridging to shared DPI-C RV32E differential model + coverage
package cpu_scoreboard_pkg;
    import tiny_uvm_pkg::*;
    import tiny_coverage_pkg::*;

    import "DPI-C" function void diff_reset(string cfg_name, string test_name,
                                            int unsigned prog_seed, int unsigned mem_seed,
                                            int unsigned stop_insn);
    import "DPI-C" function void diff_load_word(int unsigned index, int unsigned word);
    import "DPI-C" function int unsigned diff_get_mem_word(int unsigned word_idx);
    import "DPI-C" function int diff_check_cycle(int retire0, int retire1, int unsigned pc0,
                                                 int unsigned rd0, int unsigned data0,
                                                 int unsigned rd1, int unsigned data1,
                                                 int dmem_read, int unsigned dmem_addr,
                                                 int unsigned dmem_wstrb, int unsigned dmem_wdata,
                                                 int halted);
    import "DPI-C" function int diff_check_halt_reached();
    import "DPI-C" function int unsigned diff_get_retired_count();
    import "DPI-C" function int unsigned diff_get_pair_count();
    import "DPI-C" function void diff_clear_accum_trace();
    import "DPI-C" function void diff_append_current_trace();
    import "DPI-C" function int diff_dump_accum_trace(string path);

    class cpu_sb_subscriber extends uvm_subscriber #(cpu_retire_item);
        tiny_coverage cov;
        int unsigned total_mismatches;
        int unsigned total_cycles;

        function new(string name = "cpu_sb_subscriber", uvm_component parent = null);
            super.new(name, parent);
            total_mismatches = 0;
            total_cycles = 0;
        endfunction

        virtual function void write(cpu_retire_item tr);
            int ok;
            ++total_cycles;
            ok = diff_check_cycle(int'(tr.retire0), int'(tr.retire1), tr.pc0,
                                  {28'b0, tr.rd0}, tr.data0,
                                  {28'b0, tr.rd1}, tr.data1,
                                  int'(tr.dmem_read), tr.dmem_addr,
                                  {28'b0, tr.dmem_wstrb}, tr.dmem_wdata,
                                  int'(tr.halted));
            if (ok == 0) begin
                ++total_mismatches;
                uvm_report_error("CPU_SB", $sformatf("Differential mismatch at cycle %0d (pc=0x%08x)",
                                                     tr.cycle, tr.pc0));
            end
            if (cov != null) cov.sample_cpu(tr);
        endfunction
    endclass

    class cpu_scoreboard extends uvm_scoreboard;
        cpu_sb_subscriber sub;
        tiny_coverage     cov;
        int unsigned      workloads_run;
        int unsigned      total_retired;
        int unsigned      total_pairs;

        function new(string name = "cpu_scoreboard", uvm_component parent = null);
            super.new(name, parent);
            workloads_run = 0;
            total_retired = 0;
            total_pairs   = 0;
        endfunction

        virtual function void build_phase();
            sub = new("sub", this);
        endfunction

        virtual function void connect_phase();
            sub.cov = cov;
        endfunction

        function void begin_workload(string cfg_name, cpu_prog_item item);
            diff_reset(cfg_name, item.test_name, item.seed, item.mem_seed, item.stop_insn);
            foreach (item.prog[i]) begin
                diff_load_word(i, item.prog[i]);
            end
        endfunction

        function void end_workload(string test_name, bit timed_out);
            ++workloads_run;
            if (timed_out) begin
                uvm_report_error("CPU_SB", $sformatf("Workload %s timed out waiting for halt", test_name));
            end else if (diff_check_halt_reached() == 0) begin
                uvm_report_error("CPU_SB", $sformatf("Workload %s failed halt check", test_name));
            end
            total_retired += diff_get_retired_count();
            total_pairs   += diff_get_pair_count();
            diff_append_current_trace();
        endfunction

        virtual function void report_phase();
            uvm_report_info("CPU_SB",
                            $sformatf("Workloads=%0d Retired=%0d Pairs=%0d Mismatches=%0d",
                                      workloads_run, total_retired, total_pairs, sub.total_mismatches));
        endfunction
    endclass
endpackage
