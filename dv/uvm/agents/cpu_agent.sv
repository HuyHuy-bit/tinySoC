// CPU UVM agent (driver + passive monitor)
package cpu_agent_pkg;
    import tiny_uvm_pkg::*;

    class cpu_driver extends uvm_driver;
        virtual cpu_if vif;

        function new(string name = "cpu_driver", uvm_component parent = null);
            super.new(name, parent);
        endfunction

        task automatic run_program(cpu_prog_item item,
                                 output bit timed_out,
                                 output int unsigned elapsed_cycles);
            int unsigned cyc = 0;
            timed_out = 0;

            vif.clear_imem(item.stop_insn);
            foreach (item.prog[i]) begin
                vif.write_imem(i, item.prog[i]);
            end

            // Apply synchronous reset
            vif.rst <= 1'b1;
            @(posedge vif.clk);
            #1;
            vif.rst <= 1'b0;

            // Run until halt or timeout, holding 1 cycle after halt for stability check
            while (!vif.halted && cyc < item.timeout_cycles) begin
                @(posedge vif.clk);
                ++cyc;
            end
            if (!vif.halted) begin
                timed_out = 1;
            end else begin
                @(posedge vif.clk);
                ++cyc;
            end
            elapsed_cycles = cyc;
        endtask
    endclass

    class cpu_monitor extends uvm_monitor;
        virtual cpu_if vif;
        uvm_analysis_port #(cpu_retire_item) ap;
        bit active;
        int unsigned cycle_count;

        function new(string name = "cpu_monitor", uvm_component parent = null);
            super.new(name, parent);
            ap = new("ap", this);
            active = 0;
            cycle_count = 0;
        endfunction

        task automatic run_monitor();
            forever begin
                @(posedge vif.clk);
                if (active && !vif.rst) begin
                    cpu_retire_item tr = new("cpu_retire_item");
                    tr.cycle       = cycle_count;
                    tr.retire0     = vif.retire0;
                    tr.retire1     = vif.retire1;
                    tr.pc0         = vif.pc0;
                    tr.rd0         = vif.rd0;
                    tr.data0       = vif.data0;
                    tr.rd1         = vif.rd1;
                    tr.data1       = vif.data1;
                    tr.dmem_read   = vif.dmem_read;
                    tr.dmem_addr   = vif.dmem_addr;
                    tr.dmem_wstrb  = vif.dmem_wstrb;
                    tr.dmem_wdata  = vif.dmem_wdata;
                    tr.halted      = vif.halted;
                    tr.x_valid     = vif.x_valid;
                    tr.x_insn      = vif.x_insn;
                    tr.x_pair      = vif.x_pair;
                    tr.x_predicted = vif.x_predicted;
                    tr.d_valid     = vif.d_valid;
                    tr.reject_dep     = vif.reject_dep;
                    tr.misaligned     = vif.misaligned;
                    tr.d_fold      = vif.d_fold;
                    tr.d_pair      = vif.d_pair;
                    tr.d_imm       = vif.d_imm;
                    tr.d_insn      = vif.d_insn;
                    tr.ex_taken    = vif.ex_taken;
                    tr.ex_fault    = vif.ex_fault;
                    tr.bypass0     = vif.bypass0;
                    tr.bypass1     = vif.bypass1;
                    tr.dest0       = vif.dest0;
                    tr.dest1       = vif.dest1;
                    tr.rs1         = vif.rs1;
                    tr.rs2         = vif.rs2;
                    tr.wb_rd1      = vif.wb_rd1;
                    ap.write(tr);
                    ++cycle_count;
                end
            end
        endtask
    endclass

    class cpu_agent extends uvm_agent;
        cpu_driver  drv;
        cpu_monitor mon;

        function new(string name = "cpu_agent", uvm_component parent = null);
            super.new(name, parent);
        endfunction

        virtual function void build_phase();
            drv = new("drv", this);
            mon = new("mon", this);
        endfunction
    endclass
endpackage
