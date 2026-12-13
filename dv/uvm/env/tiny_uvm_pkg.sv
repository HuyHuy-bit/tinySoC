// Lightweight reusable SystemVerilog UVM package for Verilator 5.048
package tiny_uvm_pkg;

    int unsigned uvm_info_count  = 0;
    int unsigned uvm_error_count = 0;

    function void uvm_report_info(string id, string msg);
        ++uvm_info_count;
        $display("[UVM_INFO] [%s] %s", id, msg);
    endfunction

    function void uvm_report_error(string id, string msg);
        ++uvm_error_count;
        $display("[UVM_ERROR] [%s] %s", id, msg);
    endfunction

    function void uvm_report_fatal(string id, string msg);
        ++uvm_error_count;
        $display("[UVM_FATAL] [%s] %s", id, msg);
        $fatal(1, msg);
    endfunction

    virtual class uvm_object;
        string name;
        function new(string name = "uvm_object");
            this.name = name;
        endfunction
        virtual function string get_name();
            return name;
        endfunction
    endclass

    class uvm_sequence_item extends uvm_object;
        function new(string name = "uvm_sequence_item");
            super.new(name);
        endfunction
    endclass

    // CPU cycle transaction (architectural + microarchitectural observability)
    class cpu_retire_item extends uvm_sequence_item;
        int unsigned cycle;
        bit          retire0;
        bit          retire1;
        logic [31:0] pc0;
        logic [3:0]  rd0;
        logic [31:0] data0;
        logic [3:0]  rd1;
        logic [31:0] data1;
        bit          dmem_read;
        logic [31:0] dmem_addr;
        logic [3:0]  dmem_wstrb;
        logic [31:0] dmem_wdata;
        bit          halted;

        // Observability for coverage
        bit          x_valid;
        logic [31:0] x_insn;
        bit          x_pair;
        bit          x_predicted;
        bit          d_valid;
        bit          reject_dep;
        bit          misaligned;
        bit          d_fold;
        bit          d_pair;
        logic [11:0] d_imm;
        logic [31:0] d_insn;
        bit          ex_taken;
        bit          ex_fault;
        bit          bypass0;
        bit          bypass1;
        logic [3:0]  dest0;
        logic [3:0]  dest1;
        logic [3:0]  rs1;
        logic [3:0]  rs2;
        logic [3:0]  wb_rd1;

        function new(string name = "cpu_retire_item");
            super.new(name);
        endfunction
    endclass

    // CPU program stimulus item
    class cpu_prog_item extends uvm_sequence_item;
        string       test_name;
        int unsigned seed;
        int unsigned mem_seed;
        int unsigned timeout_cycles;
        logic [31:0] stop_insn;
        logic [31:0] prog[$];

        function new(string name = "cpu_prog_item");
            super.new(name);
            stop_insn = 32'h00100073;
            timeout_cycles = 200000;
            mem_seed = 123;
        endfunction
    endclass

    // SoC cycle observation item
    class soc_cycle_item extends uvm_sequence_item;
        bit          ready;

        bit          cpu_retire0;
        logic [31:0] cpu_dmem_addr;
        logic [3:0]  cpu_dmem_wstrb;
        bit          cpu_dmem_read;

        bit          pio_running;
        bit          pio_tick;
        bit          wait_match;
        logic [3:0]  pio_pc;
        logic [15:0] pio_insn;
        logic [15:0] pio_divider;
        logic [11:0] pio_delay_left;
        logic [7:0]  pio_count;

        logic [9:0]  boot_words;
        bit          boot_overflow;

        function new(string name = "soc_cycle_item");
            super.new(name);
        endfunction
    endclass

    virtual class uvm_component extends uvm_object;
        uvm_component parent;
        uvm_component children[$];

        function new(string name = "uvm_component", uvm_component parent = null);
            super.new(name);
            this.parent = parent;
            if (parent != null) parent.children.push_back(this);
        endfunction

        virtual function void build_phase(); endfunction
        virtual function void connect_phase(); endfunction
        virtual task run_phase(); endtask
        virtual function void check_phase(); endfunction
        virtual function void report_phase(); endfunction

        function void do_build();
            build_phase();
            foreach (children[i]) children[i].do_build();
        endfunction

        function void do_connect();
            connect_phase();
            foreach (children[i]) children[i].do_connect();
        endfunction

        function void do_check();
            check_phase();
            foreach (children[i]) children[i].do_check();
        endfunction

        function void do_report();
            report_phase();
            foreach (children[i]) children[i].do_report();
        endfunction
    endclass

    virtual class uvm_subscriber #(type T = uvm_sequence_item) extends uvm_component;
        function new(string name = "uvm_subscriber", uvm_component parent = null);
            super.new(name, parent);
        endfunction
        pure virtual function void write(T t);
    endclass

    class uvm_analysis_port #(type T = uvm_sequence_item) extends uvm_object;
        uvm_subscriber #(T) listeners[$];

        function new(string name = "uvm_analysis_port", uvm_component parent = null);
            super.new(name);
        endfunction

        function void connect(uvm_subscriber #(T) sub);
            listeners.push_back(sub);
        endfunction

        function void write(T t);
            foreach (listeners[i]) listeners[i].write(t);
        endfunction
    endclass

    virtual class uvm_sequence extends uvm_object;
        function new(string name = "uvm_sequence");
            super.new(name);
        endfunction
        virtual task body(); endtask
    endclass

    virtual class uvm_driver extends uvm_component;
        function new(string name = "uvm_driver", uvm_component parent = null);
            super.new(name, parent);
        endfunction
    endclass

    virtual class uvm_monitor extends uvm_component;
        function new(string name = "uvm_monitor", uvm_component parent = null);
            super.new(name, parent);
        endfunction
    endclass

    virtual class uvm_agent extends uvm_component;
        function new(string name = "uvm_agent", uvm_component parent = null);
            super.new(name, parent);
        endfunction
    endclass

    virtual class uvm_scoreboard extends uvm_component;
        function new(string name = "uvm_scoreboard", uvm_component parent = null);
            super.new(name, parent);
        endfunction
    endclass

    virtual class uvm_env extends uvm_component;
        function new(string name = "uvm_env", uvm_component parent = null);
            super.new(name, parent);
        endfunction
    endclass

    virtual class uvm_test extends uvm_component;
        function new(string name = "uvm_test", uvm_component parent = null);
            super.new(name, parent);
        endfunction
    endclass

    task automatic run_uvm_test(uvm_test t);
        t.do_build();
        t.do_connect();
        t.run_phase();
        t.do_check();
        t.do_report();
        uvm_report_info("UVM_SUMMARY",
                        $sformatf("Test %s finished: UVM_INFO=%0d UVM_ERROR=%0d",
                                  t.get_name(), uvm_info_count, uvm_error_count));
        if (uvm_error_count != 0) begin
            $fatal(1, "UVM test failed with errors");
        end
    endtask

endpackage
