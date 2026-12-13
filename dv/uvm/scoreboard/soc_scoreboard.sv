// SoC UVM scoreboard routing pin/internal observations to protocol & coverage checkers
package soc_scoreboard_pkg;
    import tiny_uvm_pkg::*;
    import tiny_coverage_pkg::*;

    class soc_sb_subscriber extends uvm_subscriber #(soc_cycle_item);
        tiny_coverage cov;

        function new(string name = "soc_sb_subscriber", uvm_component parent = null);
            super.new(name, parent);
        endfunction

        virtual function void write(soc_cycle_item tr);
            if (cov != null) cov.sample_soc(tr);
        endfunction
    endclass

    class soc_scoreboard extends uvm_scoreboard;
        soc_sb_subscriber sub;
        tiny_coverage     cov;
        int unsigned      checks_passed;

        function new(string name = "soc_scoreboard", uvm_component parent = null);
            super.new(name, parent);
            checks_passed = 0;
        endfunction

        virtual function void build_phase();
            sub = new("sub", this);
        endfunction

        virtual function void connect_phase();
            sub.cov = cov;
        endfunction

        function void expect_cond(bit cond, string msg);
            if (cond) ++checks_passed;
            else uvm_report_error("SOC_SB", msg);
        endfunction

        virtual function void report_phase();
            uvm_report_info("SOC_SB", $sformatf("SoC protocol checks passed=%0d", checks_passed));
        endfunction
    endclass
endpackage
