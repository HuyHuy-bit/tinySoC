// UVM test classes for CPU (scalar/nofold/dual) and SoC
package tiny_tests_pkg;
    import tiny_uvm_pkg::*;
    import tiny_env_pkg::*;
    import cpu_sequences_pkg::*;
    import cpu_scoreboard_pkg::*;
    import soc_sequences_pkg::*;

    class cpu_uvm_test extends uvm_test;
        tiny_env       env;
        virtual cpu_if vif;
        bit            is_dual;
        bit            is_fold;
        int unsigned   base_seed;
        int unsigned   num_seeds;
        int unsigned   timeout_cycles;
        string         filter_test;

        function new(string name = "cpu_uvm_test", virtual cpu_if vif = null,
                     bit is_dual = 1, bit is_fold = 1);
            super.new(name, null);
            this.vif     = vif;
            this.is_dual = is_dual;
            this.is_fold = is_fold;
            base_seed      = 1;
            num_seeds      = 8;
            timeout_cycles = 200000;
            filter_test    = "all";
            void'($value$plusargs("SEED=%d", base_seed));
            void'($value$plusargs("NUM_SEEDS=%d", num_seeds));
            void'($value$plusargs("TIMEOUT=%d", timeout_cycles));
            void'($value$plusargs("TEST=%s", filter_test));
        endfunction

        virtual function void build_phase();
            env = new("env", this, 1'b0, is_dual, is_fold);
        endfunction

        virtual function void connect_phase();
            env.cpu_agt.drv.vif = vif;
            env.cpu_agt.mon.vif = vif;
        endfunction

        virtual task run_phase();
            cpu_suite_seq seq = new("cpu_suite_seq", base_seed, num_seeds);
            string trace_path;

            diff_clear_accum_trace();
            seq.body();

            fork
                env.cpu_agt.mon.run_monitor();
            join_none

            foreach (seq.items[i]) begin
                cpu_prog_item it = seq.items[i];
                bit timed_out;
                int unsigned cyc;
                if (filter_test != "all" && filter_test != "cpu_full" && it.test_name != filter_test)
                    continue;

                it.timeout_cycles = timeout_cycles;
                env.cpu_sb.begin_workload(env.cfg_name, it);
                for (int w = 0; w < 1024; w++) begin
                    vif.write_dmem_word(w, diff_get_mem_word(w));
                end
                env.cpu_agt.mon.active = 1'b1;
                env.cpu_agt.drv.run_program(it, timed_out, cyc);
                env.cpu_agt.mon.active = 1'b0;
                env.cpu_sb.end_workload(it.test_name, timed_out);
            end

            trace_path = $sformatf("build/dv/uvm_trace_%s.bin", env.cfg_name);
            if (diff_dump_accum_trace(trace_path) == 0) begin
                uvm_report_error("CPU_TEST", $sformatf("Failed to dump %s", trace_path));
            end
        endtask
    endclass

    class soc_uvm_test extends uvm_test;
        tiny_env       env;
        virtual soc_if vif;

        function new(string name = "soc_uvm_test", virtual soc_if vif = null);
            super.new(name, null);
            this.vif = vif;
        endfunction

        virtual function void build_phase();
            env = new("env", this, 1'b1, 1'b1, 1'b1);
        endfunction

        virtual function void connect_phase();
            env.soc_agt.drv.vif = vif;
            env.soc_agt.mon.vif = vif;
        endfunction

        virtual task run_phase();
            soc_full_seq seq = new("soc_full_seq");
            seq.drv = env.soc_agt.drv;
            seq.sb  = env.soc_sb;
            seq.cov = env.cov;

            fork
                env.soc_agt.mon.run_monitor();
            join_none

            seq.body();
        endtask
    endclass
endpackage
