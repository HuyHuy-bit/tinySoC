// SoC UVM agent (serial_boot + GPIO driver and passive SoC monitor)
package soc_agent_pkg;
    import tiny_uvm_pkg::*;

    class soc_driver extends uvm_driver;
        virtual soc_if vif;

        function new(string name = "soc_driver", uvm_component parent = null);
            super.new(name, parent);
        endfunction

        task automatic tick(int n = 1);
            repeat (n) @(posedge vif.clk);
        endtask

        task automatic reset_soc(int cycles = 4);
            vif.boot_en   <= 1'b0;
            vif.boot_sck  <= 1'b0;
            vif.boot_data <= 1'b0;
            vif.gpio_in   <= 4'b0;
            vif.rst       <= 1'b1;
            tick(cycles);
            vif.rst       <= 1'b0;
            tick(cycles);
        endtask

        task automatic begin_upload();
            vif.boot_en <= 1'b1;
            tick(6);
        endtask

        task automatic send_bits(input logic [31:0] word, input int nbits = 32);
            for (int i = 31; i >= 32 - nbits; i--) begin
                vif.boot_data <= word[i];
                tick(3);
                vif.boot_sck  <= 1'b1;
                tick(3);
                vif.boot_sck  <= 1'b0;
                tick(3);
            end
        endtask

        task automatic finish_upload();
            vif.boot_en <= 1'b0;
            tick(4);
        endtask

        task automatic upload_binary(input string path, output bit ok);
            int fd;
            logic [31:0] w;
            int nbytes = 0;
            logic [31:0] words[$];
            byte buf4[4];
            int c;

            ok = 1;
            fd = $fopen(path, "rb");
            if (fd == 0) begin
                uvm_report_error("SOC_DRV", $sformatf("Cannot open firmware binary: %s", path));
                ok = 0;
                return;
            end
            while (!$feof(fd)) begin
                int idx = nbytes % 4;
                c = $fgetc(fd);
                if (c < 0) break;
                buf4[idx] = byte'(c);
                ++nbytes;
                if (nbytes % 4 == 0) begin
                    w = {buf4[3], buf4[2], buf4[1], buf4[0]};
                    words.push_back(w);
                end
            end
            $fclose(fd);

            if (nbytes == 0 || (nbytes % 4) != 0 || words.size() > 512) begin
                uvm_report_error("SOC_DRV", $sformatf("Invalid binary %s (%0d bytes)", path, nbytes));
                ok = 0;
                return;
            end

            begin_upload();
            foreach (words[i]) begin
                send_bits(words[i], 32);
            end
            finish_upload();
        endtask
    endclass

    class soc_monitor extends uvm_monitor;
        virtual soc_if vif;
        uvm_analysis_port #(soc_cycle_item) ap;
        bit active;

        function new(string name = "soc_monitor", uvm_component parent = null);
            super.new(name, parent);
            ap = new("ap", this);
            active = 1;
        endfunction

        task automatic run_monitor();
            forever begin
                @(posedge vif.clk);
                if (active) begin
                    soc_cycle_item tr = new("soc_cycle_item");
                    tr.ready          = vif.ready;
                    tr.cpu_retire0    = vif.cpu_retire0;
                    tr.cpu_dmem_addr  = vif.cpu_dmem_addr;
                    tr.cpu_dmem_wstrb = vif.cpu_dmem_wstrb;
                    tr.cpu_dmem_read  = vif.cpu_dmem_read;
                    tr.pio_running    = vif.pio_running;
                    tr.pio_tick    = vif.pio_tick;
                    tr.wait_match    = vif.wait_match;
                    tr.pio_pc         = vif.pio_pc;
                    tr.pio_insn       = vif.pio_insn;
                    tr.pio_divider    = vif.pio_divider;
                    tr.pio_delay_left = vif.pio_delay_left;
                    tr.pio_count      = vif.pio_count;
                    tr.boot_words     = vif.boot_words;
                    tr.boot_overflow  = vif.boot_overflow;
                    ap.write(tr);
                end
            end
        endtask
    endclass

    class soc_agent extends uvm_agent;
        soc_driver  drv;
        soc_monitor mon;

        function new(string name = "soc_agent", uvm_component parent = null);
            super.new(name, parent);
        endfunction

        virtual function void build_phase();
            drv = new("drv", this);
            mon = new("mon", this);
        endfunction
    endclass
endpackage
