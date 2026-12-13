// Reusable UVM environment supporting both CPU and SoC configurations
package tiny_env_pkg;
    import tiny_uvm_pkg::*;
    import tiny_coverage_pkg::*;
    import cpu_agent_pkg::*;
    import cpu_scoreboard_pkg::*;
    import soc_agent_pkg::*;
    import soc_scoreboard_pkg::*;

    class tiny_env extends uvm_env;
        bit is_soc;
        bit is_dual;
        bit is_fold;
        string cfg_name;

        cpu_agent      cpu_agt;
        cpu_scoreboard cpu_sb;
        soc_agent      soc_agt;
        soc_scoreboard soc_sb;
        tiny_coverage  cov;

        function new(string name = "tiny_env", uvm_component parent = null,
                     bit is_soc = 0, bit is_dual = 1, bit is_fold = 1);
            super.new(name, parent);
            this.is_soc  = is_soc;
            this.is_dual = is_dual;
            this.is_fold = is_fold;
            if (is_soc) cfg_name = "soc";
            else if (!is_dual) cfg_name = "scalar";
            else if (!is_fold) cfg_name = "nofold";
            else cfg_name = "dual";
        endfunction

        virtual function void build_phase();
            cov = new("cov", this, is_soc);
            if (!is_soc) begin
                cpu_agt = new("cpu_agt", this);
                cpu_sb  = new("cpu_sb", this);
                cpu_sb.cov = cov;
            end else begin
                soc_agt = new("soc_agt", this);
                soc_sb  = new("soc_sb", this);
                soc_sb.cov = cov;
            end
        endfunction

        virtual function void connect_phase();
            if (!is_soc) begin
                cpu_agt.mon.ap.connect(cpu_sb.sub);
            end else begin
                soc_agt.mon.ap.connect(soc_sb.sub);
            end
        endfunction

        virtual function void report_phase();
            string cov_path = $sformatf("build/dv/cov_%s.txt", cfg_name);
            cov.report_summary(cov_path, is_dual, is_fold);
        endfunction
    endclass
endpackage
