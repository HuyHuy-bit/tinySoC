#include "Vcore.h"
#include "rv32e_model.hpp"

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <string>
#include <vector>

using namespace tiny_dv;

namespace {

uint32_t fetch_prog(const std::vector<uint32_t> &p, uint32_t byte_addr,
                    uint32_t stop_insn) {
    uint32_t idx = byte_addr >> 2;
    return ((byte_addr & 3u) == 0 && idx < p.size()) ? p[idx] : stop_insn;
}

bool run_one(Vcore &dut, Rv32eModel &model, const std::string &cfg,
             const std::string &name, const std::vector<uint32_t> &prog,
             uint32_t prog_seed, uint32_t mem_seed, uint32_t stop_insn,
             std::vector<ArchEvent> &accum_trace, uint64_t &total_cycles,
             uint64_t &total_retired, uint64_t &total_pairs) {
    model.reset(prog, stop_insn, mem_seed, cfg, name, prog_seed);

    dut.rst = 1;
    dut.clk = 0;
    dut.imem_data = 0;
    dut.dmem_rdata = 0;
    dut.eval();
    dut.clk = 1;
    dut.eval();
    dut.rst = 0;

    auto check_now = [&]() {
        return model.check_cycle(dut.retire0 != 0, dut.retire1 != 0, dut.pc0,
                                 dut.rd0, dut.data0, dut.rd1, dut.data1,
                                 dut.dmem_read != 0, dut.dmem_addr,
                                 dut.dmem_wstrb, dut.dmem_wdata,
                                 dut.halted != 0);
    };

    constexpr uint32_t kMaxCycles = 200000;
    for (uint32_t cyc = 0; cyc < kMaxCycles; ++cyc) {
        dut.clk = 0;
        dut.eval();
        dut.imem_data = (uint64_t(fetch_prog(prog, dut.imem_addr + 4, stop_insn)) << 32) |
                        fetch_prog(prog, dut.imem_addr, stop_insn);
        dut.eval();
        dut.dmem_rdata = model.get_mem_word(dut.dmem_addr >> 2);
        dut.eval();

        if (!check_now()) return false;

        if (dut.halted) {
            dut.clk = 1;
            dut.eval();
            if (!check_now()) return false;
            break;
        }

        dut.clk = 1;
        dut.eval();
    }

    if (!model.check_halt_reached()) {
        return false;
    }

    const auto &t = model.trace();
    accum_trace.insert(accum_trace.end(), t.begin(), t.end());
    total_cycles += model.cycles();
    total_retired += model.retired();
    total_pairs += model.pairs();
    return true;
}

} // namespace

int main(int argc, char **argv) {
    if (argc >= 4 && std::strcmp(argv[1], "--compare") == 0) {
        std::vector<ArchEvent> ref_trace;
        if (!Rv32eModel::load_trace(argv[2], ref_trace)) {
            std::fprintf(stderr, "Failed to read trace %s\n", argv[2]);
            return 1;
        }
        for (int i = 3; i < argc; ++i) {
            std::vector<ArchEvent> other;
            if (!Rv32eModel::load_trace(argv[i], other)) {
                std::fprintf(stderr, "Failed to read trace %s\n", argv[i]);
                return 1;
            }
            std::string err;
            if (!Rv32eModel::compare_traces(ref_trace, other, err)) {
                std::fprintf(stderr, "FAIL cross-mode compare (%s vs %s): %s\n",
                             argv[2], argv[i], err.c_str());
                return 1;
            }
        }
        std::printf("PASS cross-mode architectural equivalence (%zu events matched across %d modes)\n",
                    ref_trace.size(), argc - 2);
        return 0;
    }

    std::string cfg = "dual";
    for (int i = 1; i + 1 < argc; ++i) {
        if (std::strcmp(argv[i], "--mode") == 0) cfg = argv[i + 1];
    }

    Vcore dut;
    Rv32eModel model;
    std::vector<ArchEvent> accum_trace;
    uint64_t total_cycles = 0, total_retired = 0, total_pairs = 0;

    struct NamedProg {
        std::string name;
        std::vector<uint32_t> prog;
        uint32_t stop_insn;
        uint32_t seed;
    };

    std::vector<NamedProg> suite;
    suite.push_back({"directed",
                     {enc_imm(1, 0, -2), enc_imm(2, 1, 3), enc_imm(2, 0, 5), enc_imm(0, 2, -1),
                      0xabcde1b7u, 0x12345217u, enc_reg(5, 3, 4, 0), enc_reg(6, 4, 3, 0, true),
                      0x008003efu, enc_store(0, 3, 0, 2), enc_imm(8, 7, 13, 0, 0x67u), 0xffffffffu,
                      enc_store(0, 1, 3, 0), enc_imm(9, 0, 3, 0, 3), enc_store(0, 9, 2, 1),
                      enc_imm(10, 0, 2, 5, 3), enc_imm(11, 10, -1), 0x0ff0000fu,
                      enc_branch(1, 1, 8, 0), 0xffffffffu, enc_imm(12, 0, 7)},
                     Rv32eModel::kDefaultStopInsn, 0});

    suite.push_back({"edges",
                     {enc_imm(1, 0, -2048u), enc_imm(2, 1, -2048u), enc_imm(3, 2, 2047u),
                      enc_imm(3, 3, 2047u), enc_imm(4, 3, 1), enc_imm(4, 2, -1),
                      enc_branch(4, 4, 8, 0), enc_imm(5, 4, 1),
                      enc_reg(6, 4, 5, 0), enc_imm(7, 5, 9), enc_imm(8, 7, 1)},
                     Rv32eModel::kDefaultStopInsn, 0});

    suite.push_back({"addi-chain",
                     {enc_imm(1, 0, 128), enc_imm(2, 0, 1), enc_imm(3, 2, 2), enc_imm(4, 3, -4),
                      enc_imm(5, 4, 6), enc_imm(2, 5, 1), enc_imm(1, 1, -1),
                      enc_branch(1, 0, uint32_t(-20), 1)},
                     Rv32eModel::kDefaultStopInsn, 0});

    suite.push_back({"compute",
                     {enc_imm(1, 0, 128), enc_imm(2, 0, 7), enc_imm(3, 3, 7), enc_imm(4, 4, 11),
                      enc_reg(5, 5, 3, 4), enc_imm(6, 6, 9), enc_reg(7, 7, 4, 0),
                      enc_imm(8, 8, -3), enc_imm(9, 9, 5), enc_imm(10, 10, 17),
                      enc_imm(1, 1, -1), enc_branch(1, 0, uint32_t(-36), 1)},
                     Rv32eModel::kDefaultStopInsn, 0});

    suite.push_back({"memory-branch",
                     {enc_imm(1, 0, 128), enc_imm(2, 0, 0), enc_imm(3, 2, 0, 2, 3),
                      enc_imm(4, 4, 3), enc_branch(3, 0, 8, 4), enc_reg(5, 5, 3, 0),
                      enc_reg(6, 3, 4, 4), enc_store(2, 6, 0, 2), enc_imm(2, 2, 4),
                      enc_imm(1, 1, -1), enc_branch(1, 0, uint32_t(-32), 1)},
                     Rv32eModel::kDefaultStopInsn, 0});

    suite.push_back({"load-pair",
                     {enc_imm(1, 0, 0, 2, 3), enc_imm(2, 0, 7), enc_reg(3, 2, 2, 0),
                      enc_imm(4, 0, 4, 2, 3), enc_imm(5, 0, 3), enc_reg(6, 4, 5, 4),
                      enc_imm(7, 0, 8, 2, 3), enc_imm(7, 0, -1), enc_store(0, 7, 12, 2),
                      enc_imm(8, 0, 12, 2, 3), enc_imm(9, 8, 11), enc_reg(10, 8, 9, 0)},
                     Rv32eModel::kDefaultStopInsn, 0});

    suite.push_back({"odd-redirect",
                     {enc_branch(0, 0, 12, 0), enc_imm(1, 0, 7), enc_store(0, 1, 0, 2),
                      enc_imm(2, 0, 2047), enc_imm(3, 2, 2047), enc_reg(4, 2, 3, 0),
                      0x00c002efu, 0xffffffffu, enc_store(0, 4, 0, 2), enc_imm(6, 5, -8)},
                     Rv32eModel::kDefaultStopInsn, 0});

    suite.push_back({"loop-exit",
                     {enc_imm(1, 0, 4), enc_imm(2, 0, 0), enc_imm(3, 0, 0), enc_imm(2, 2, 1),
                      enc_imm(1, 1, -1), enc_branch(1, 0, uint32_t(-8), 1),
                      enc_imm(4, 0, 11), enc_reg(5, 4, 2, 0)},
                     Rv32eModel::kDefaultStopInsn, 0});

    suite.push_back({"loop-flush",
                     {enc_imm(1, 0, 4), enc_store(0, 1, 0, 2), enc_imm(2, 2, 1),
                      enc_imm(3, 0, 0, 2, 3), enc_branch(2, 3, uint32_t(-8), 1),
                      enc_branch(0, 0, 12, 0), enc_branch(0, 0, uint32_t(-16), 0),
                      enc_store(0, 0, 0, 2), enc_imm(4, 0, 0, 2, 3)},
                     Rv32eModel::kDefaultStopInsn, 0});

    std::vector<uint32_t> boundary(61, enc_imm(0, 0, 0));
    boundary.insert(boundary.end(),
                    {enc_imm(1, 0, 3), enc_imm(2, 2, 1), enc_imm(1, 1, -1),
                     enc_branch(1, 0, uint32_t(-8), 1), enc_imm(3, 0, 9),
                     enc_branch(0, 0, uint32_t(-2), 1)});
    suite.push_back({"loop-boundary", boundary, enc_branch(0, 0, uint32_t(-2), 0), 0});

    std::vector<uint32_t> faults = {
        0xffffffffu, 0x00000073u, enc_imm(16, 0, 0), enc_imm(1, 16, 1),
        enc_reg(3, 0, 16, 0), enc_imm(1, 0, 2, 2, 3), enc_store(0, 1, 1, 1),
        enc_branch(0, 0, 2, 0), 0x002000efu, enc_imm(1, 0, 2, 0, 0x67u)};
    for (size_t i = 0; i < faults.size(); ++i) {
        suite.push_back({"fault-" + std::to_string(i), {enc_imm(1, 0, 1)}, faults[i], uint32_t(i)});
    }

    for (uint32_t seed = 1; seed <= 16; ++seed) {
        suite.push_back({"random-" + std::to_string(seed),
                         Rv32eModel::generate_random_program(seed, 3000),
                         Rv32eModel::kDefaultStopInsn, seed});
    }

    for (const auto &t : suite) {
        if (!run_one(dut, model, cfg, t.name, t.prog, t.seed, 123u + t.seed,
                     t.stop_insn, accum_trace, total_cycles, total_retired, total_pairs)) {
            return 1;
        }
    }

    dut.final();
    std::filesystem::create_directories("build/dv");
    std::string trace_path = "build/dv/trace_" + cfg + ".bin";
    if (!Rv32eModel::save_trace_vec(trace_path, accum_trace)) {
        std::fprintf(stderr, "Failed to open %s\n", trace_path.c_str());
        return 1;
    }

    std::printf("PASS diff [%s]: workloads=%zu retired=%llu pairs=%llu cycles=%llu IPC=%.4f mismatches=0\n",
                cfg.c_str(), suite.size(),
                (unsigned long long)total_retired,
                (unsigned long long)total_pairs,
                (unsigned long long)total_cycles,
                total_cycles ? double(total_retired) / double(total_cycles) : 0.0);
    return 0;
}
