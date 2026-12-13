#ifndef TINY_SOC_RV32E_MODEL_HPP
#define TINY_SOC_RV32E_MODEL_HPP

#include <array>
#include <cstdint>
#include <string>
#include <vector>

namespace tiny_dv {

struct ArchEvent {
    uint32_t pc = 0;
    uint32_t rd = 0;
    uint32_t data = 0;
    bool mem_read = false;
    uint32_t mem_addr = 0;
    uint32_t mem_wstrb = 0;
    uint32_t mem_wdata = 0;

    bool operator==(const ArchEvent &o) const;
    bool operator!=(const ArchEvent &o) const { return !(*this == o); }
};

class Rv32eModel {
public:
    static constexpr uint32_t kMemWords = 1024;
    static constexpr uint32_t kDefaultStopInsn = 0x00100073u; // EBREAK

    void reset(const std::vector<uint32_t> &prog, uint32_t stop_insn,
               uint32_t mem_seed, const std::string &cfg_name,
               const std::string &test_name, uint32_t prog_seed);

    void reset_empty(const std::string &cfg_name, const std::string &test_name,
                     uint32_t prog_seed, uint32_t mem_seed,
                     uint32_t stop_insn = kDefaultStopInsn);
    void set_prog_word(uint32_t index, uint32_t word);
    void init_mem(uint32_t mem_seed);
    uint32_t get_mem_word(uint32_t word_idx) const;

    bool check_cycle(bool retire0, bool retire1, uint32_t pc0, uint32_t rd0,
                     uint32_t data0, uint32_t rd1, uint32_t data1,
                     bool dmem_read, uint32_t dmem_addr, uint32_t dmem_wstrb,
                     uint32_t dmem_wdata, bool halted);

    bool check_halt_reached();

    uint32_t mismatches() const { return mismatches_; }
    uint32_t cycles() const { return cycles_; }
    uint32_t retired() const { return retired_; }
    uint32_t pairs() const { return pairs_; }
    uint32_t pc() const { return pc_; }
    bool halt_seen() const { return halt_seen_; }
    const std::vector<ArchEvent> &trace() const { return trace_; }

    bool save_trace(const std::string &path) const;
    static bool save_trace_vec(const std::string &path, const std::vector<ArchEvent> &events);
    static bool load_trace(const std::string &path, std::vector<ArchEvent> &out);
    static bool compare_traces(const std::vector<ArchEvent> &a,
                               const std::vector<ArchEvent> &b,
                               std::string &err);

    static std::vector<uint32_t> generate_random_program(uint32_t seed, int length = 4000);

private:
    uint32_t fetch_word(uint32_t byte_addr) const;
    bool decode_fault(uint32_t insn, uint32_t cur_pc) const;
    bool step_one(uint32_t obs_rd, uint32_t obs_data, bool &exp_read,
                  uint32_t &exp_addr, uint32_t &exp_wstrb, uint32_t &exp_wdata);
    void record_mismatch(const std::string &what, uint32_t got, uint32_t expected);

    std::vector<uint32_t> prog_;
    uint32_t stop_insn_ = kDefaultStopInsn;
    std::string cfg_name_ = "dual";
    std::string test_name_ = "unnamed";
    uint32_t prog_seed_ = 0;
    uint32_t mem_seed_ = 123;

    uint32_t pc_ = 0;
    std::array<uint32_t, 16> regs_{};
    std::array<uint32_t, kMemWords> mem_{};

    uint32_t cycles_ = 0;
    uint32_t retired_ = 0;
    uint32_t pairs_ = 0;
    uint32_t mismatches_ = 0;
    bool halt_seen_ = false;
    std::vector<ArchEvent> trace_;
};

// Encoding helpers shared across testrunners
inline uint32_t enc_imm(uint32_t rd, uint32_t rs1, uint32_t imm12,
                        uint32_t funct3 = 0, uint32_t opcode = 0x13u) {
    return ((imm12 & 0xFFFu) << 20) | ((rs1 & 31u) << 15) |
           ((funct3 & 7u) << 12) | ((rd & 31u) << 7) | (opcode & 127u);
}

inline uint32_t enc_reg(uint32_t rd, uint32_t rs1, uint32_t rs2,
                        uint32_t funct3, bool alt = false) {
    return enc_imm(rd, rs1, (rs2 & 31u) | (alt ? 0x400u : 0u), funct3, 0x33u);
}

inline uint32_t enc_store(uint32_t rs1, uint32_t rs2, uint32_t imm12,
                          uint32_t funct3) {
    uint32_t n = imm12 & 0xFFFu;
    return ((n >> 5) << 25) | ((rs2 & 31u) << 20) | ((rs1 & 31u) << 15) |
           ((funct3 & 7u) << 12) | ((n & 31u) << 7) | 0x23u;
}

inline uint32_t enc_branch(uint32_t rs1, uint32_t rs2, uint32_t imm13,
                           uint32_t funct3) {
    uint32_t n = imm13 & 0x1FFFu;
    return (((n >> 12) & 1u) << 31) | (((n >> 5) & 63u) << 25) |
           ((rs2 & 31u) << 20) | ((rs1 & 31u) << 15) | ((funct3 & 7u) << 12) |
           (((n >> 1) & 15u) << 8) | (((n >> 11) & 1u) << 7) | 0x63u;
}

} // namespace tiny_dv

#endif // TINY_SOC_RV32E_MODEL_HPP
