// Directed, fault, and constrained-random CPU sequences
package cpu_sequences_pkg;
    import tiny_uvm_pkg::*;

    import "DPI-C" function int unsigned diff_rand_program_gen(int unsigned seed, int unsigned length);
    import "DPI-C" function int unsigned diff_get_prog_word(int unsigned idx);

    function automatic logic [31:0] enc_imm(int rd, int rs1, int imm12, int f3 = 0, int op = 'h13);
        return ((imm12 & 32'hfff) << 20) | ((rs1 & 31) << 15) | ((f3 & 7) << 12) | ((rd & 31) << 7) | (op & 127);
    endfunction

    function automatic logic [31:0] enc_reg(int rd, int rs1, int rs2, int f3, bit alt = 0);
        return enc_imm(rd, rs1, (rs2 & 31) | (alt ? 32'h400 : 32'h0), f3, 'h33);
    endfunction

    function automatic logic [31:0] enc_store(int rs1, int rs2, int imm12, int f3);
        int n = imm12 & 'hfff;
        return ((n >> 5) << 25) | ((rs2 & 31) << 20) | ((rs1 & 31) << 15) | ((f3 & 7) << 12) | ((n & 31) << 7) | 'h23;
    endfunction

    function automatic logic [31:0] enc_branch(int rs1, int rs2, int imm13, int f3);
        int n = imm13 & 'h1fff;
        return (((n >> 12) & 1) << 31) | (((n >> 5) & 63) << 25) | ((rs2 & 31) << 20) |
               ((rs1 & 31) << 15) | ((f3 & 7) << 12) | (((n >> 1) & 15) << 8) | (((n >> 11) & 1) << 7) | 'h63;
    endfunction

    class cpu_suite_seq extends uvm_sequence;
        cpu_prog_item items[$];
        int unsigned  base_seed;
        int unsigned  num_random_seeds;

        function new(string name = "cpu_suite_seq", int unsigned base_seed = 1, int unsigned num_random_seeds = 8);
            super.new(name);
            this.base_seed = base_seed;
            this.num_random_seeds = num_random_seeds;
        endfunction

        virtual task body();
            items.delete();

            // 1. All 37 RV32E instructions, taken/untaken branches, all load/store widths & offsets
            begin
                cpu_prog_item it = new("uvm_isa_all");
                it.test_name = "uvm_isa_all";
                it.prog = '{
                    // Upper immediates & all I-type ALU ops
                    32'h123450b7,                  // LUI x1, 0x12345000
                    32'h00001117,                  // AUIPC x2, 0x1000
                    enc_imm(3, 0, -5),             // ADDI x3, x0, -5
                    enc_imm(4, 3, -1, 2),          // SLTI x4, x3, -1  (1)
                    enc_imm(5, 3, 1, 3),           // SLTIU x5, x3, 1  (0)
                    enc_imm(6, 3, 'h55, 4),        // XORI
                    enc_imm(7, 3, 'h0f, 6),        // ORI
                    enc_imm(8, 3, 'hff, 7),        // ANDI
                    enc_imm(9, 8, 3, 1),           // SLLI
                    enc_imm(10, 9, 1, 5),          // SRLI
                    enc_imm(11, 3, 'h401, 5),      // SRAI
                    // All R-type ALU ops
                    enc_reg(12, 9, 10, 0, 0),      // ADD
                    enc_reg(13, 12, 9, 0, 1),      // SUB
                    enc_reg(14, 9, 4, 1, 0),       // SLL
                    enc_reg(15, 3, 4, 2, 0),       // SLT
                    enc_reg(1, 3, 4, 3, 0),        // SLTU
                    enc_reg(2, 12, 13, 4, 0),      // XOR
                    enc_reg(3, 12, 4, 5, 0),       // SRL
                    enc_reg(4, 11, 4, 5, 1),       // SRA
                    enc_reg(5, 12, 13, 6, 0),      // OR
                    enc_reg(6, 12, 13, 7, 0),      // AND
                    32'h0ff0000f,                  // FENCE
                    // All 6 branches: untaken then taken
                    enc_branch(4, 5, 8, 0),        // BEQ untaken
                    enc_branch(4, 4, 8, 0),        // BEQ taken (skip next)
                    enc_imm(1, 0, 99),
                    enc_branch(4, 4, 8, 1),        // BNE untaken
                    enc_branch(4, 5, 8, 1),        // BNE taken
                    enc_imm(1, 0, 99),
                    enc_imm(7, 0, -1),             // x7 = -1
                    enc_imm(8, 0, 2),              // x8 = 2
                    enc_branch(8, 7, 8, 4),        // BLT untaken (2 < -1 false)
                    enc_branch(7, 8, 8, 4),        // BLT taken (-1 < 2 true)
                    enc_imm(1, 0, 99),
                    enc_branch(7, 8, 8, 5),        // BGE untaken (-1 >= 2 false)
                    enc_branch(8, 7, 8, 5),        // BGE taken (2 >= -1 true)
                    enc_imm(1, 0, 99),
                    enc_branch(7, 8, 8, 6),        // BLTU untaken (0xffffffff < 2 false)
                    enc_branch(8, 7, 8, 6),        // BLTU taken (2 < 0xffffffff true)
                    enc_imm(1, 0, 99),
                    enc_branch(8, 7, 8, 7),        // BGEU untaken (2 >= 0xffffffff false)
                    enc_branch(7, 8, 8, 7),        // BGEU taken (0xffffffff >= 2 true)
                    enc_imm(1, 0, 99),
                    // Stores & Loads across ALL widths and byte/half offsets
                    enc_imm(10, 0, 'h80),          // x10 = base 0x80
                    enc_imm(11, 0, -1),            // x11 = 0xffffffff
                    enc_store(10, 11, 0, 2),       // SW offset 0
                    enc_imm(12, 0, 'h12),
                    enc_store(10, 12, 0, 0),       // SB offset 0
                    enc_store(10, 12, 1, 0),       // SB offset 1
                    enc_store(10, 12, 2, 0),       // SB offset 2
                    enc_store(10, 12, 3, 0),       // SB offset 3
                    enc_store(10, 11, 4, 1),       // SH offset 0 (addr+4)
                    enc_store(10, 11, 6, 1),       // SH offset 2 (addr+6)
                    enc_imm(1, 10, 0, 0, 3),       // LB offset 0
                    enc_imm(2, 10, 1, 0, 3),       // LB offset 1
                    enc_imm(3, 10, 2, 0, 3),       // LB offset 2
                    enc_imm(4, 10, 3, 0, 3),       // LB offset 3
                    enc_imm(5, 10, 0, 4, 3),       // LBU offset 0
                    enc_imm(6, 10, 1, 4, 3),       // LBU offset 1
                    enc_imm(7, 10, 2, 4, 3),       // LBU offset 2
                    enc_imm(8, 10, 3, 4, 3),       // LBU offset 3
                    enc_imm(1, 10, 4, 1, 3),       // LH offset 0
                    enc_imm(2, 10, 6, 1, 3),       // LH offset 2
                    enc_imm(3, 10, 4, 5, 3),       // LHU offset 0
                    enc_imm(4, 10, 6, 5, 3),       // LHU offset 2
                    enc_imm(5, 10, 0, 2, 3),       // LW
                    // JAL and JALR
                    32'h008003ef,                  // JAL x7, +8 (x7 = PC_jal + 4)
                    enc_imm(1, 0, 99),
                    enc_imm(8, 7, 8, 0, 'h67),     // JALR x8, x7, 8 -> PC_jal + 12 (skip next)
                    enc_imm(1, 0, 99),
                    enc_imm(9, 0, 1)
                };
                items.push_back(it);
            end

            // 2. Dual-issue, ADDI folding extremes, same-rd writes, forwarding from all 4 sources, loop prediction
            begin
                cpu_prog_item it = new("uvm_dual_hazard");
                it.test_name = "uvm_dual_hazard";
                it.prog = '{
                    // Independent pair + shared port B pair + rejected dep
                    enc_imm(1, 0, 10), enc_imm(2, 0, 20),
                    enc_reg(3, 1, 2, 0), enc_imm(4, 2, 5),         // shared B (rs2==rs1_2==x2)
                    enc_imm(5, 3, 1, 4), enc_imm(6, 5, 4),         // XORI to dependent ADDI
                    // Folded ADDI pairs at signed 12-bit extremes
                    enc_imm(7, 0, -2048), enc_imm(8, 7, -2048),
                    enc_imm(9, 8, 2047),  enc_imm(10, 9, 2047),
                    enc_imm(11, 10, -2048), enc_imm(12, 11, 2047),
                    // Same-destination write in a single pair (younger lane wins)
                    enc_imm(13, 0, 100), enc_imm(13, 13, 23),
                    enc_reg(14, 13, 1, 0), enc_imm(14, 0, 77),
                    // WB forwarding (both lane 0 and lane 1 via load/stall spacing)
                    enc_imm(1, 0, 0, 2, 3), enc_imm(2, 0, 7),
                    enc_imm(0, 0, 0),
                    enc_reg(3, 1, 2, 0),
                    // Backward loop prediction hit + exit + recovery pair
                    enc_imm(1, 0, 4), enc_imm(2, 0, 0), enc_imm(3, 0, 0),
                    enc_imm(2, 2, 1), enc_imm(1, 1, -1), enc_branch(1, 0, -8, 1),
                    enc_imm(4, 0, 11), enc_reg(5, 4, 2, 0)
                };
                items.push_back(it);
            end

            // 3. Targeted fault cases (illegal op, SYSTEM, high rd/rs1/rs2, misaligned loads/stores/branches/jumps)
            begin
                logic [31:0] faults[10] = '{
                    32'hffffffff, 32'h00000073, enc_imm(16, 0, 0), enc_imm(1, 16, 1),
                    enc_reg(3, 0, 16, 0), enc_imm(1, 0, 2, 2, 3), enc_store(0, 1, 1, 1),
                    enc_branch(0, 0, 2, 0), 32'h002000ef, enc_imm(1, 0, 2, 0, 'h67)
                };
                foreach (faults[i]) begin
                    cpu_prog_item it = new($sformatf("uvm_fault_%0d", i));
                    it.test_name = $sformatf("uvm_fault_%0d", i);
                    it.stop_insn = faults[i];
                    it.prog = '{enc_imm(1, 0, 1)};
                    items.push_back(it);
                end
            end

            // 4. Constrained-random workloads using shared DPI-C generator
            for (int unsigned s = 0; s < num_random_seeds; s++) begin
                int unsigned seed = base_seed + s;
                cpu_prog_item it = new($sformatf("uvm_rand_%0d", seed));
                int unsigned plen;
                it.test_name = $sformatf("uvm_rand_%0d", seed);
                it.seed      = seed;
                it.mem_seed  = 1000 + seed;
                plen = diff_rand_program_gen(seed, 2000);
                for (int unsigned i = 0; i < plen; i++) begin
                    it.prog.push_back(diff_get_prog_word(i));
                end
                items.push_back(it);
            end
        endtask
    endclass
endpackage
