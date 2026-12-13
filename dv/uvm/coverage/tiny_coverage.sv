// Functional coverage collector for CPU, dual-issue, boot, memory, and PIO priority bins
package tiny_coverage_pkg;
    import tiny_uvm_pkg::*;

    class tiny_coverage extends uvm_component;
        bit is_soc;

        // CPU instruction bins (37 RV32E base instructions)
        int unsigned cov_lui, cov_auipc, cov_jal, cov_jalr;
        int unsigned cov_beq[2], cov_bne[2], cov_blt[2], cov_bge[2], cov_bltu[2], cov_bgeu[2];
        int unsigned cov_lb[4], cov_lh[2], cov_lw, cov_lbu[4], cov_lhu[2];
        int unsigned cov_sb[4], cov_sh[2], cov_sw;
        int unsigned cov_addi, cov_slti, cov_sltiu, cov_xori, cov_ori, cov_andi;
        int unsigned cov_slli, cov_srli, cov_srai;
        int unsigned cov_add, cov_sub, cov_sll, cov_slt, cov_sltu, cov_xor, cov_srl, cov_sra, cov_or, cov_and;
        int unsigned cov_fence;
        int unsigned cov_illegal_op, cov_high_reg, cov_unaligned_fault;

        // Dual-issue bins
        int unsigned cov_pair_indep, cov_pair_shared_b, cov_pair_reject_dep;
        int unsigned cov_fold_normal, cov_fold_extremes, cov_same_rd;
        int unsigned cov_fwd_ex0, cov_fwd_ex1, cov_fwd_wb0, cov_fwd_wb1;
        int unsigned cov_pred_hit, cov_pred_miss;

        // Boot & memory bins
        int unsigned cov_boot_empty, cov_boot_partial, cov_boot_one, cov_boot_512;
        int unsigned cov_boot_oversized, cov_boot_reload, cov_boot_rst_mid;
        int unsigned cov_ram_low, cov_ram_high, cov_unmapped_rd, cov_unmapped_wr;

        // PIO bins
        int unsigned cov_pio_op[10];
        int unsigned cov_pio_wait_stall, cov_pio_wait_rel_hi, cov_pio_wait_rel_lo;
        int unsigned cov_pio_div0, cov_pio_div_gt0;
        int unsigned cov_pio_delay0, cov_pio_delay_gt0;
        int unsigned cov_pio_cnt0, cov_pio_cnt_gt0;
        int unsigned cov_pio_loop_taken, cov_pio_loop_fall;
        int unsigned cov_pio_pc_wrap;
        int unsigned cov_pio_set_mask0, cov_pio_set_mask_nz;
        int unsigned cov_proto_uart, cov_proto_pwm, cov_proto_spi;

        // Internal state for edge/wrap detection
        logic [2:0] pending_load_f3;
        logic [3:0] prev_pio_pc;
        bit prev_pio_running;
        bit prev_pio_wait_blocked;
        bit prev_ready;
        int unsigned ready_count;

        function new(string name = "tiny_coverage", uvm_component parent = null, bit is_soc = 0);
            super.new(name, parent);
            this.is_soc = is_soc;
        endfunction

        function void sample_cpu(cpu_retire_item tr);
            // Fault bins (detected in Execute before halt)
            if (tr.x_valid && tr.ex_fault) begin
                logic [6:0] fop = tr.x_insn[6:0];
                bit high_rd = fop inside {7'h03,7'h13,7'h17,7'h33,7'h37,7'h67,7'h6f} && tr.x_insn[11];
                bit high_rs1 = fop inside {7'h03,7'h13,7'h23,7'h33,7'h63,7'h67} && tr.x_insn[19];
                bit high_rs2 = fop inside {7'h23,7'h33,7'h63} && tr.x_insn[24];
                if (high_rd || high_rs1 || high_rs2) ++cov_high_reg;
                else if (tr.misaligned) ++cov_unaligned_fault;
                else if (tr.x_insn != 32'h00100073) ++cov_illegal_op;
            end

            if (tr.reject_dep) ++cov_pair_reject_dep;
            if (tr.d_valid) begin
                logic [6:0] dop = tr.d_insn[6:0];
                bit uses_a = dop inside {7'h03,7'h13,7'h23,7'h33,7'h63,7'h67};
                bit uses_b = tr.d_pair || dop inside {7'h23,7'h33,7'h63};
                if (tr.d_pair && tr.d_fold) begin
                    ++cov_fold_normal;
                    if ((tr.d_imm == 12'h800 || tr.d_imm == 12'h7ff) &&
                        (tr.d_insn[31:20] == 12'h800 || tr.d_insn[31:20] == 12'h7ff))
                        ++cov_fold_extremes;
                end else if (tr.d_pair) begin
                    if (dop == 7'h33 || dop == 7'h23 || dop == 7'h63)
                        ++cov_pair_shared_b;
                    else
                        ++cov_pair_indep;
                end

                // Forwarding bins
                if (uses_a && tr.rs1 != 4'd0) begin
                    if (tr.bypass1 && tr.dest1 == tr.rs1) ++cov_fwd_ex1;
                    else if (tr.bypass0 && tr.dest0 == tr.rs1) ++cov_fwd_ex0;
                    else if (tr.retire1 && tr.rd1 == tr.rs1) ++cov_fwd_wb1;
                    else if (tr.retire0 && tr.rd0 == tr.rs1) ++cov_fwd_wb0;
                end
                if (uses_b && tr.rs2 != 4'd0) begin
                    if (tr.bypass1 && tr.dest1 == tr.rs2) ++cov_fwd_ex1;
                    else if (tr.bypass0 && tr.dest0 == tr.rs2) ++cov_fwd_ex0;
                    else if (tr.retire1 && tr.rd1 == tr.rs2) ++cov_fwd_wb1;
                    else if (tr.retire0 && tr.rd0 == tr.rs2) ++cov_fwd_wb0;
                end
            end

            // Branch prediction outcomes
            if (tr.x_valid && tr.x_predicted) begin
                if (tr.ex_taken) ++cov_pred_hit;
                else ++cov_pred_miss;
            end

            if (tr.retire0 && tr.retire1 && tr.rd0 == tr.rd1 && tr.rd0 != 4'd0) begin
                ++cov_same_rd;
            end

            if (tr.x_valid && !tr.ex_fault) begin
                logic [6:0] op  = tr.x_insn[6:0];
                logic [2:0] f3  = tr.x_insn[14:12];
                logic [6:0] f7  = tr.x_insn[31:25];
                case (op)
                    7'h37: ++cov_lui;
                    7'h17: ++cov_auipc;
                    7'h6f: ++cov_jal;
                    7'h67: ++cov_jalr;
                    7'h63: begin
                        int t = tr.ex_taken ? 1 : 0;
                        case (f3)
                            3'b000: ++cov_beq[t];
                            3'b001: ++cov_bne[t];
                            3'b100: ++cov_blt[t];
                            3'b101: ++cov_bge[t];
                            3'b110: ++cov_bltu[t];
                            3'b111: ++cov_bgeu[t];
                            default: ;
                        endcase
                    end
                    7'h13: begin
                        case (f3)
                            3'b000: ++cov_addi;
                            3'b010: ++cov_slti;
                            3'b011: ++cov_sltiu;
                            3'b100: ++cov_xori;
                            3'b110: ++cov_ori;
                            3'b111: ++cov_andi;
                            3'b001: ++cov_slli;
                            3'b101: if (f7[5]) ++cov_srai; else ++cov_srli;
                        endcase
                    end
                    7'h33: begin
                        case (f3)
                            3'b000: if (f7[5]) ++cov_sub; else ++cov_add;
                            3'b001: ++cov_sll;
                            3'b010: ++cov_slt;
                            3'b011: ++cov_sltu;
                            3'b100: ++cov_xor;
                            3'b101: if (f7[5]) ++cov_sra; else ++cov_srl;
                            3'b110: ++cov_or;
                            3'b111: ++cov_and;
                        endcase
                    end
                    7'h0f: ++cov_fence;
                    7'h03: pending_load_f3 = f3;
                    default: ;
                endcase
                if (tr.x_pair && !tr.ex_taken) ++cov_addi; // lane 1 ADDI
            end

            // Load/store width & byte alignment at retirement
            if (tr.dmem_read) begin
                sample_load(pending_load_f3, tr.dmem_addr[1:0]);
            end
            if (tr.dmem_wstrb != 4'b0) begin
                case (tr.dmem_wstrb)
                    4'b0001: ++cov_sb[0];
                    4'b0010: ++cov_sb[1];
                    4'b0100: ++cov_sb[2];
                    4'b1000: ++cov_sb[3];
                    4'b0011: ++cov_sh[0];
                    4'b1100: ++cov_sh[1];
                    4'b1111: ++cov_sw;
                    default: ;
                endcase
            end

        endfunction

        // Explicit load sampling from scoreboard/agent where load funct3 + addr[1:0] is known
        function void sample_load(logic [2:0] funct3, logic [1:0] align);
            case (funct3)
                3'b000: ++cov_lb[align];
                3'b001: ++cov_lh[align[1]];
                3'b010: ++cov_lw;
                3'b100: ++cov_lbu[align];
                3'b101: ++cov_lhu[align[1]];
                default: ;
            endcase
        endfunction

        function void sample_soc(soc_cycle_item tr);
            // Boot & memory boundaries
            if (tr.ready && !prev_ready) begin
                ++ready_count;
                if (ready_count > 1) ++cov_boot_reload;
                if (tr.boot_words == 10'd1) ++cov_boot_one;
                if (tr.boot_words == 10'd512) ++cov_boot_512;
            end
            if (tr.boot_overflow) ++cov_boot_oversized;

            if (tr.cpu_retire0) begin
                bit ram_hit = (tr.cpu_dmem_addr[31:10] == 22'h040000); // 0x10000000..0x100003FF
                bit pio_hit = (tr.cpu_dmem_addr[31:7]  == 25'h0400000); // 0x20000000..0x2000007F
                if (tr.cpu_dmem_read) begin
                    if (ram_hit && tr.cpu_dmem_addr[9:2] == 8'h00) ++cov_ram_low;
                    if (ram_hit && tr.cpu_dmem_addr[9:2] == 8'hff) ++cov_ram_high;
                    if (!ram_hit && !pio_hit) ++cov_unmapped_rd;
                end
                if (tr.cpu_dmem_wstrb != 4'b0) begin
                    if (ram_hit && tr.cpu_dmem_addr[9:2] == 8'h00) ++cov_ram_low;
                    if (ram_hit && tr.cpu_dmem_addr[9:2] == 8'hff) ++cov_ram_high;
                    if (!ram_hit && !pio_hit) ++cov_unmapped_wr;
                end
            end

            // PIO coverage when running and ticking
            if (tr.pio_running) begin
                if (tr.pio_divider == 16'd0) ++cov_pio_div0;
                else ++cov_pio_div_gt0;

                if (prev_pio_running && prev_pio_pc == 4'd15 && tr.pio_pc == 4'd0)
                    ++cov_pio_pc_wrap;

                if (tr.pio_tick) begin
                    logic [3:0] opc = tr.pio_insn[15:12];
                    if (opc <= 4'd9) ++cov_pio_op[opc];
                    if (opc == 4'd1) begin
                        if (tr.pio_insn[7:4] == 4'd0) ++cov_pio_set_mask0;
                        else ++cov_pio_set_mask_nz;
                    end
                    if (opc == 4'd7) begin
                        if (tr.pio_insn[11:0] == 12'd0) ++cov_pio_delay0;
                        else ++cov_pio_delay_gt0;
                    end
                    if (opc == 4'd8) begin
                        if (tr.pio_insn[7:0] == 8'd0) ++cov_pio_cnt0;
                        else ++cov_pio_cnt_gt0;
                    end
                    if (opc == 4'd9) begin
                        if (tr.pio_count != 8'd0) ++cov_pio_loop_taken;
                        else ++cov_pio_loop_fall;
                    end
                    if (opc == 4'd5) begin
                        if (!tr.wait_match) begin
                            ++cov_pio_wait_stall;
                            prev_pio_wait_blocked = 1;
                        end else if (prev_pio_wait_blocked) begin
                            if (tr.pio_insn[2]) ++cov_pio_wait_rel_hi;
                            else ++cov_pio_wait_rel_lo;
                            prev_pio_wait_blocked = 0;
                        end
                    end else prev_pio_wait_blocked = 0;
                end
            end else begin
                prev_pio_wait_blocked = 0;
            end

            prev_pio_pc      = tr.pio_pc;
            prev_pio_running = tr.pio_running;
            prev_ready       = tr.ready;
        endfunction

        function void record_boot_outcome(string kind);
            if (kind == "empty") ++cov_boot_empty;
            else if (kind == "partial") ++cov_boot_partial;
            else if (kind == "rst_mid") ++cov_boot_rst_mid;
        endfunction

        function void record_protocol(string proto);
            if (proto == "uart") ++cov_proto_uart;
            else if (proto == "pwm") ++cov_proto_pwm;
            else if (proto == "spi") ++cov_proto_spi;
        endfunction

        string cov_uncovered[$];

        function int check_bin(string name, int unsigned cnt);
            if (cnt > 0) return 1;
            cov_uncovered.push_back(name);
            return 0;
        endfunction

        function void report_summary(string file_path, bit is_dual, bit is_fold);
            int fd;
            int h, t;
            int pct10;
            h = 0;
            cov_uncovered.delete();

            if (!is_soc) begin
                // CPU (37 instructions + alignments + faults)
                h += check_bin("cpu.lui", cov_lui);
                h += check_bin("cpu.auipc", cov_auipc);
                h += check_bin("cpu.jal", cov_jal);
                h += check_bin("cpu.jalr", cov_jalr);
                h += check_bin("cpu.beq.untaken", cov_beq[0]);
                h += check_bin("cpu.beq.taken", cov_beq[1]);
                h += check_bin("cpu.bne.untaken", cov_bne[0]);
                h += check_bin("cpu.bne.taken", cov_bne[1]);
                h += check_bin("cpu.blt.untaken", cov_blt[0]);
                h += check_bin("cpu.blt.taken", cov_blt[1]);
                h += check_bin("cpu.bge.untaken", cov_bge[0]);
                h += check_bin("cpu.bge.taken", cov_bge[1]);
                h += check_bin("cpu.bltu.untaken", cov_bltu[0]);
                h += check_bin("cpu.bltu.taken", cov_bltu[1]);
                h += check_bin("cpu.bgeu.untaken", cov_bgeu[0]);
                h += check_bin("cpu.bgeu.taken", cov_bgeu[1]);
                for (int i = 0; i < 4; i++) h += check_bin($sformatf("cpu.lb[%0d]", i), cov_lb[i]);
                for (int i = 0; i < 2; i++) h += check_bin($sformatf("cpu.lh[%0d]", i*2), cov_lh[i]);
                h += check_bin("cpu.lw", cov_lw);
                for (int i = 0; i < 4; i++) h += check_bin($sformatf("cpu.lbu[%0d]", i), cov_lbu[i]);
                for (int i = 0; i < 2; i++) h += check_bin($sformatf("cpu.lhu[%0d]", i*2), cov_lhu[i]);
                for (int i = 0; i < 4; i++) h += check_bin($sformatf("cpu.sb[%0d]", i), cov_sb[i]);
                for (int i = 0; i < 2; i++) h += check_bin($sformatf("cpu.sh[%0d]", i*2), cov_sh[i]);
                h += check_bin("cpu.sw", cov_sw);
                h += check_bin("cpu.addi", cov_addi);
                h += check_bin("cpu.slti", cov_slti);
                h += check_bin("cpu.sltiu", cov_sltiu);
                h += check_bin("cpu.xori", cov_xori);
                h += check_bin("cpu.ori", cov_ori);
                h += check_bin("cpu.andi", cov_andi);
                h += check_bin("cpu.slli", cov_slli);
                h += check_bin("cpu.srli", cov_srli);
                h += check_bin("cpu.srai", cov_srai);
                h += check_bin("cpu.add", cov_add);
                h += check_bin("cpu.sub", cov_sub);
                h += check_bin("cpu.sll", cov_sll);
                h += check_bin("cpu.slt", cov_slt);
                h += check_bin("cpu.sltu", cov_sltu);
                h += check_bin("cpu.xor", cov_xor);
                h += check_bin("cpu.srl", cov_srl);
                h += check_bin("cpu.sra", cov_sra);
                h += check_bin("cpu.or", cov_or);
                h += check_bin("cpu.and", cov_and);
                h += check_bin("cpu.fence", cov_fence);
                h += check_bin("cpu.fault.illegal", cov_illegal_op);
                h += check_bin("cpu.fault.high_reg", cov_high_reg);
                h += check_bin("cpu.fault.unaligned", cov_unaligned_fault);

                // Forwarding & branch prediction
                h += check_bin("fwd.ex0", cov_fwd_ex0);
                h += check_bin("fwd.wb0", cov_fwd_wb0);
                h += check_bin("pred.hit", cov_pred_hit);
                h += check_bin("pred.miss", cov_pred_miss);

                if (is_dual) begin
                    h += check_bin("dual.indep_pair", cov_pair_indep);
                    h += check_bin("dual.shared_port_b", cov_pair_shared_b);
                    h += check_bin("dual.reject_dep", cov_pair_reject_dep);
                    h += check_bin("dual.same_rd", cov_same_rd);
                    h += check_bin("dual.fwd_ex1", cov_fwd_ex1);
                    h += check_bin("dual.fwd_wb1", cov_fwd_wb1);
                    if (is_fold) begin
                        h += check_bin("dual.fold_normal", cov_fold_normal);
                        h += check_bin("dual.fold_extremes", cov_fold_extremes);
                    end
                end
            end else begin
                h += check_bin("boot.empty", cov_boot_empty);
                h += check_bin("boot.partial", cov_boot_partial);
                h += check_bin("boot.one_word", cov_boot_one);
                h += check_bin("boot.512_words", cov_boot_512);
                h += check_bin("boot.oversized", cov_boot_oversized);
                h += check_bin("boot.reload", cov_boot_reload);
                h += check_bin("boot.rst_during_upload", cov_boot_rst_mid);
                h += check_bin("mem.ram_low_boundary", cov_ram_low);
                h += check_bin("mem.ram_high_boundary", cov_ram_high);
                h += check_bin("mem.unmapped_read", cov_unmapped_rd);
                h += check_bin("mem.unmapped_write", cov_unmapped_wr);

                for (int i = 0; i < 10; i++) h += check_bin($sformatf("pio.opcode_%0d", i), cov_pio_op[i]);
                h += check_bin("pio.wait_stall", cov_pio_wait_stall);
                h += check_bin("pio.wait_release_hi", cov_pio_wait_rel_hi);
                h += check_bin("pio.wait_release_lo", cov_pio_wait_rel_lo);
                h += check_bin("pio.div_0", cov_pio_div0);
                h += check_bin("pio.div_gt0", cov_pio_div_gt0);
                h += check_bin("pio.delay_0", cov_pio_delay0);
                h += check_bin("pio.delay_gt0", cov_pio_delay_gt0);
                h += check_bin("pio.count_0", cov_pio_cnt0);
                h += check_bin("pio.count_gt0", cov_pio_cnt_gt0);
                h += check_bin("pio.loop_taken", cov_pio_loop_taken);
                h += check_bin("pio.loop_fallthrough", cov_pio_loop_fall);
                h += check_bin("pio.pc_wrap_15_to_0", cov_pio_pc_wrap);
                h += check_bin("pio.set_mask_0", cov_pio_set_mask0);
                h += check_bin("pio.set_mask_nz", cov_pio_set_mask_nz);
                h += check_bin("pio.proto_uart", cov_proto_uart);
                h += check_bin("pio.proto_pwm", cov_proto_pwm);
                h += check_bin("pio.proto_spi", cov_proto_spi);
            end

            t = h + cov_uncovered.size();
            pct10 = (t != 0) ? (1000 * h / t) : 1000;
            uvm_report_info("COVERAGE", $sformatf("Covered %0d/%0d bins (%0d.%0d%%)",
                            h, t, pct10 / 10, pct10 % 10));
            foreach (cov_uncovered[i]) begin
                uvm_report_error("COVERAGE_GAP", $sformatf("Uncovered priority bin: %s", cov_uncovered[i]));
            end

            fd = $fopen(file_path, "w");
            if (fd == 0) uvm_report_error("COVERAGE", file_path);
            else begin
                $fwrite(fd, "covered=%0d\ntotal=%0d\n", h, t);
                foreach (cov_uncovered[i]) $fwrite(fd, "uncovered=%s\n", cov_uncovered[i]);
                $fclose(fd);
            end
        endfunction
    endclass
endpackage
