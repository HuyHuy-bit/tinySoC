#include "rv32e_model.hpp"

#include <cstdio>
#include <filesystem>
#include <fstream>
#include <random>

namespace tiny_dv {

namespace {

inline uint32_t sext(uint32_t v, unsigned width) {
    return uint32_t(int32_t(v << (32 - width)) >> (32 - width));
}

inline uint32_t decode_imm_i(uint32_t insn) {
    return sext(insn >> 20, 12);
}

inline uint32_t decode_imm_s(uint32_t insn) {
    return sext(((insn >> 25) << 5) | ((insn >> 7) & 31u), 12);
}

inline uint32_t decode_imm_b(uint32_t insn) {
    return sext(((insn >> 31) << 12) | (((insn >> 7) & 1u) << 11) |
                    (((insn >> 25) & 63u) << 5) | (((insn >> 8) & 15u) << 1),
                13);
}

inline uint32_t decode_imm_j(uint32_t insn) {
    return sext(((insn >> 31) << 20) | (insn & 0xFF000u) |
                    (((insn >> 20) & 1u) << 11) | (((insn >> 21) & 1023u) << 1),
                21);
}

inline bool branch_taken(uint32_t f, uint32_t a, uint32_t b) {
    switch (f) {
    case 0: return a == b;
    case 1: return a != b;
    case 4: return int32_t(a) < int32_t(b);
    case 5: return int32_t(a) >= int32_t(b);
    case 6: return a < b;
    case 7: return a >= b;
    default: return false;
    }
}

inline uint32_t active_mask(uint32_t wstrb) {
    uint32_t m = 0;
    for (int i = 0; i < 4; ++i) {
        if ((wstrb >> i) & 1u) m |= (0xFFu << (8 * i));
    }
    return m;
}

} // namespace

bool ArchEvent::operator==(const ArchEvent &o) const {
    return pc == o.pc && rd == o.rd && data == o.data &&
           mem_read == o.mem_read && mem_addr == o.mem_addr &&
           mem_wstrb == o.mem_wstrb && mem_wdata == o.mem_wdata;
}

void Rv32eModel::reset(const std::vector<uint32_t> &prog, uint32_t stop_insn,
                       uint32_t mem_seed, const std::string &cfg_name,
                       const std::string &test_name, uint32_t prog_seed) {
    prog_ = prog;
    stop_insn_ = stop_insn;
    cfg_name_ = cfg_name;
    test_name_ = test_name;
    prog_seed_ = prog_seed;
    pc_ = 0;
    regs_.fill(0);
    init_mem(mem_seed);
    cycles_ = 0;
    retired_ = 0;
    pairs_ = 0;
    mismatches_ = 0;
    halt_seen_ = false;
    trace_.clear();
}

void Rv32eModel::reset_empty(const std::string &cfg_name,
                             const std::string &test_name,
                             uint32_t prog_seed, uint32_t mem_seed,
                             uint32_t stop_insn) {
    prog_.clear();
    stop_insn_ = stop_insn;
    cfg_name_ = cfg_name;
    test_name_ = test_name;
    prog_seed_ = prog_seed;
    pc_ = 0;
    regs_.fill(0);
    init_mem(mem_seed);
    cycles_ = 0;
    retired_ = 0;
    pairs_ = 0;
    mismatches_ = 0;
    halt_seen_ = false;
    trace_.clear();
}

void Rv32eModel::set_prog_word(uint32_t index, uint32_t word) {
    if (index >= prog_.size()) {
        prog_.resize(index + 1, stop_insn_);
    }
    prog_[index] = word;
}

void Rv32eModel::init_mem(uint32_t mem_seed) {
    mem_seed_ = mem_seed;
    std::mt19937 rng(mem_seed);
    for (auto &w : mem_) {
        w = rng();
    }
}

uint32_t Rv32eModel::get_mem_word(uint32_t word_idx) const {
    return mem_[word_idx % kMemWords];
}

uint32_t Rv32eModel::fetch_word(uint32_t byte_addr) const {
    uint32_t idx = byte_addr >> 2;
    if ((byte_addr & 3u) == 0 && idx < prog_.size()) {
        return prog_[idx];
    }
    return stop_insn_;
}

bool Rv32eModel::decode_fault(uint32_t insn, uint32_t cur_pc) const {
    uint32_t op = insn & 127u;
    uint32_t fun = (insn >> 12) & 7u;
    uint32_t ext = (insn >> 25) & 127u;
    bool high_rd = (insn >> 11) & 1u;
    bool high_rs1 = (insn >> 19) & 1u;
    bool high_rs2 = (insn >> 24) & 1u;
    uint32_t a = regs_[(insn >> 15) & 15u];
    uint32_t b = regs_[(insn >> 20) & 15u];
    uint32_t imm_i = decode_imm_i(insn);
    uint32_t imm_s = decode_imm_s(insn);
    uint32_t imm_b = decode_imm_b(insn);
    uint32_t imm_j = decode_imm_j(insn);

    switch (op) {
    case 0x33:
        return high_rd || high_rs1 || high_rs2 ||
               !(ext == 0 || (ext == 0x20 && (fun == 0 || fun == 5)));
    case 0x13:
        return high_rd || high_rs1 || (fun == 1 && ext != 0) ||
               (fun == 5 && ext != 0 && ext != 0x20);
    case 0x37:
    case 0x17:
        return high_rd;
    case 0x6F:
        return high_rd || (((cur_pc + imm_j) & 2u) != 0);
    case 0x67:
        return high_rd || high_rs1 || fun != 0 || ((((a + imm_i) & ~1u) & 2u) != 0);
    case 0x63: {
        uint32_t target = cur_pc + imm_b;
        return high_rs1 || high_rs2 || (fun >> 1) == 1 ||
               (branch_taken(fun, a, b) && (target & 2u) != 0);
    }
    case 0x03: {
        uint32_t addr = a + imm_i;
        bool unaligned = ((fun & 2u) && (addr & 3u)) || ((fun & 1u) && (addr & 1u));
        return high_rd || high_rs1 || fun == 3 || fun >= 6 || unaligned;
    }
    case 0x23: {
        uint32_t addr = a + imm_s;
        bool unaligned = ((fun & 2u) && (addr & 3u)) || ((fun & 1u) && (addr & 1u));
        return high_rs1 || high_rs2 || fun > 2 || unaligned;
    }
    case 0x0F:
        return fun != 0;
    default:
        return true;
    }
}

void Rv32eModel::record_mismatch(const std::string &what, uint32_t got,
                                 uint32_t expected) {
    ++mismatches_;
    if (mismatches_ > 1) return;

    std::filesystem::create_directories("build/dv");
    std::string fail_path = "build/dv/fail_" + test_name_ + "_" + cfg_name_ + ".txt";
    std::FILE *fp = std::fopen(fail_path.c_str(), "w");
    if (fp) {
        std::fprintf(fp, "test=%s\ncfg=%s\nprog_seed=%u\nmem_seed=%u\n"
                         "cycle=%u\npc=0x%08x\nreason=%s\ngot=0x%08x\nexpected=0x%08x\n",
                     test_name_.c_str(), cfg_name_.c_str(), prog_seed_, mem_seed_,
                     cycles_, pc_, what.c_str(), got, expected);
        std::fprintf(fp, "program_words=%zu\n", prog_.size());
        for (size_t i = 0; i < prog_.size() && i < 64; ++i) {
            std::fprintf(fp, "  [%03zu] 0x%08x\n", i, prog_[i]);
        }
        std::fclose(fp);
    }
    std::fprintf(stderr, "DIFF MISMATCH [%s/%s] cycle %u pc 0x%08x: %s got 0x%08x expected 0x%08x (saved %s)\n",
                 test_name_.c_str(), cfg_name_.c_str(), cycles_, pc_, what.c_str(),
                 got, expected, fail_path.c_str());
}

bool Rv32eModel::step_one(uint32_t obs_rd, uint32_t obs_data, bool &exp_read,
                          uint32_t &exp_addr, uint32_t &exp_wstrb,
                          uint32_t &exp_wdata) {
    uint32_t idx = pc_ >> 2;
    if (idx >= prog_.size()) {
        record_mismatch("retired past program", pc_, uint32_t(prog_.size() * 4));
        return false;
    }

    uint32_t insn = prog_[idx];
    if (decode_fault(insn, pc_)) {
        record_mismatch("retired faulting instruction", insn, pc_);
        return false;
    }

    uint32_t op = insn & 127u;
    uint32_t rd = (insn >> 7) & 31u;
    uint32_t f = (insn >> 12) & 7u;
    uint32_t a = regs_[(insn >> 15) & 15u];
    uint32_t b = regs_[(insn >> 20) & 15u];
    uint32_t n = decode_imm_i(insn);
    uint32_t next = pc_ + 4;
    uint32_t v = 0;
    bool this_read = false;
    uint32_t this_addr = 0;
    uint32_t this_wstrb = 0;
    uint32_t this_wdata = 0;

    switch (op) {
    case 0x37:
        v = insn & ~4095u;
        break;
    case 0x17:
        v = pc_ + (insn & ~4095u);
        break;
    case 0x13:
    case 0x33:
        if (op == 0x13) b = n;
        switch (f) {
        case 0: v = (op == 0x33 && ((insn >> 30) & 1u)) ? (a - b) : (a + b); break;
        case 1: v = a << (b & 31u); break;
        case 2: v = int32_t(a) < int32_t(b); break;
        case 3: v = a < b; break;
        case 4: v = a ^ b; break;
        case 5: v = ((insn >> 30) & 1u) ? uint32_t(int32_t(a) >> (b & 31u)) : (a >> (b & 31u)); break;
        case 6: v = a | b; break;
        case 7: v = a & b; break;
        }
        break;
    case 0x63:
        if (branch_taken(f, a, b)) next = pc_ + decode_imm_b(insn);
        rd = 0;
        break;
    case 0x6F:
        v = next;
        next = pc_ + decode_imm_j(insn);
        break;
    case 0x67:
        v = next;
        next = (a + n) & ~1u;
        break;
    case 0x03:
    case 0x23: {
        if (exp_read || exp_wstrb != 0) {
            record_mismatch("two memory operations in one cycle", op, 0);
            return false;
        }
        uint32_t addr = a + (op == 0x03 ? n : decode_imm_s(insn));
        uint32_t lane = addr & 3u;
        uint32_t shift = lane * 8u;
        uint32_t bytes = 1u << (f & 3u);
        uint32_t mask = (bytes == 4) ? 0xFFFFFFFFu : ((1u << (bytes * 8u)) - 1u);
        exp_addr = addr;
        this_addr = addr;
        uint32_t &word = mem_[(addr >> 2) % kMemWords];
        if (op == 0x03) {
            exp_read = true;
            this_read = true;
            v = (word >> shift) & mask;
            if (f < 4) v = sext(v, bytes * 8u);
        } else {
            rd = 0;
            exp_wstrb = ((1u << bytes) - 1u) << lane;
            exp_wdata = (b & mask) << shift;
            this_wstrb = exp_wstrb;
            this_wdata = exp_wdata;
            word = (word & ~(mask << shift)) | exp_wdata;
        }
        break;
    }
    case 0x0F:
        rd = 0;
        break;
    default:
        record_mismatch("unexpected opcode", op, insn);
        return false;
    }

    if (obs_rd != rd || rd >= 16) {
        record_mismatch("rd", obs_rd, rd);
        return false;
    }
    if (rd != 0) {
        if (obs_data != v) {
            record_mismatch("result", obs_data, v);
            return false;
        }
        regs_[rd] = v;
    }

    ArchEvent ev;
    ev.pc = pc_;
    ev.rd = rd;
    ev.data = rd ? v : 0;
    ev.mem_read = this_read;
    ev.mem_addr = (this_read || this_wstrb != 0) ? this_addr : 0;
    ev.mem_wstrb = this_wstrb;
    ev.mem_wdata = this_wstrb ? this_wdata : 0;
    trace_.push_back(ev);

    pc_ = next;
    ++retired_;
    return true;
}

bool Rv32eModel::check_cycle(bool retire0, bool retire1, uint32_t pc0,
                             uint32_t rd0, uint32_t data0, uint32_t rd1,
                             uint32_t data1, bool dmem_read, uint32_t dmem_addr,
                             uint32_t dmem_wstrb, uint32_t dmem_wdata,
                             bool halted) {
    if (retire1 && !retire0) {
        record_mismatch("retire1 without retire0", 1, 0);
        return false;
    }

    bool exp_read = false;
    uint32_t exp_addr = 0;
    uint32_t exp_wstrb = 0;
    uint32_t exp_wdata = 0;

    if (halt_seen_) {
        if (!halted || retire0 || retire1 || dmem_read || dmem_wstrb != 0) {
            record_mismatch("activity after halt", (retire0 << 1) | dmem_read, 0);
            return false;
        }
        ++cycles_;
        return true;
    }

    if (retire0) {
        if (pc0 != pc_) {
            record_mismatch("PC", pc0, pc_);
            return false;
        }
        if (!step_one(rd0, data0, exp_read, exp_addr, exp_wstrb, exp_wdata)) {
            return false;
        }
        if (retire1) {
            ++pairs_;
            if (!step_one(rd1, data1, exp_read, exp_addr, exp_wstrb, exp_wdata)) {
                return false;
            }
        }
    }

    if (dmem_wstrb != exp_wstrb) {
        record_mismatch("store mask", dmem_wstrb, exp_wstrb);
        return false;
    }
    if (dmem_read != exp_read) {
        record_mismatch("read enable", dmem_read ? 1u : 0u, exp_read ? 1u : 0u);
        return false;
    }
    if (exp_read || exp_wstrb != 0) {
        if (dmem_addr != exp_addr) {
            record_mismatch("dmem address", dmem_addr, exp_addr);
            return false;
        }
    }
    if (exp_wstrb != 0) {
        uint32_t mask = active_mask(exp_wstrb);
        if ((dmem_wdata & mask) != (exp_wdata & mask)) {
            record_mismatch("store active bytes", dmem_wdata & mask, exp_wdata & mask);
            return false;
        }
    }

    if (halted) {
        if (retire0 || dmem_wstrb != 0 || dmem_read) {
            record_mismatch("halt asserted alongside active op", 1, 0);
            return false;
        }
        uint32_t insn = fetch_word(pc_);
        if (!decode_fault(insn, pc_)) {
            record_mismatch("early halt at legal instruction", pc_, insn);
            return false;
        }
        halt_seen_ = true;
    }

    ++cycles_;
    return true;
}

bool Rv32eModel::check_halt_reached() {
    if (!halt_seen_) {
        record_mismatch("did not halt before timeout", cycles_, 0);
        return false;
    }
    return true;
}

bool Rv32eModel::save_trace_vec(const std::string &path,
                                const std::vector<ArchEvent> &events) {
    std::ofstream out(path, std::ios::binary);
    if (!out) return false;
    uint64_t n = events.size();
    out.write(reinterpret_cast<const char *>(&n), sizeof(n));
    if (n > 0) {
        out.write(reinterpret_cast<const char *>(events.data()),
                  std::streamsize(n * sizeof(ArchEvent)));
    }
    return bool(out);
}

bool Rv32eModel::save_trace(const std::string &path) const {
    return save_trace_vec(path, trace_);
}

bool Rv32eModel::load_trace(const std::string &path,
                            std::vector<ArchEvent> &out) {
    std::ifstream in(path, std::ios::binary);
    if (!in) return false;
    uint64_t n = 0;
    in.read(reinterpret_cast<char *>(&n), sizeof(n));
    if (!in) return false;
    out.resize(size_t(n));
    if (n > 0) {
        in.read(reinterpret_cast<char *>(out.data()),
                std::streamsize(n * sizeof(ArchEvent)));
    }
    return bool(in);
}

bool Rv32eModel::compare_traces(const std::vector<ArchEvent> &a,
                                const std::vector<ArchEvent> &b,
                                std::string &err) {
    size_t min_len = std::min(a.size(), b.size());
    for (size_t i = 0; i < min_len; ++i) {
        if (a[i] != b[i]) {
            char buf[256];
            std::snprintf(buf, sizeof(buf),
                          "event %zu mismatch: (pc=0x%08x rd=%u data=0x%08x r=%d w=%x addr=0x%08x wdata=0x%08x) vs "
                          "(pc=0x%08x rd=%u data=0x%08x r=%d w=%x addr=0x%08x wdata=0x%08x)",
                          i, a[i].pc, a[i].rd, a[i].data, a[i].mem_read,
                          a[i].mem_wstrb, a[i].mem_addr, a[i].mem_wdata,
                          b[i].pc, b[i].rd, b[i].data, b[i].mem_read,
                          b[i].mem_wstrb, b[i].mem_addr, b[i].mem_wdata);
            err = buf;
            return false;
        }
    }
    if (a.size() != b.size()) {
        char buf[128];
        std::snprintf(buf, sizeof(buf), "trace length mismatch: %zu vs %zu",
                      a.size(), b.size());
        err = buf;
        return false;
    }
    return true;
}

std::vector<uint32_t> Rv32eModel::generate_random_program(uint32_t seed, int length) {
    std::mt19937 rng(seed);
    std::vector<uint32_t> p;
    p.reserve(size_t(length) + 16);

    for (int k = 0; k < length; ++k) {
        uint32_t rd = rng() % 15; // Keep x15 reserved for bounded loop counters
        uint32_t a = rng() % 16;
        uint32_t b = rng() % 16;
        uint32_t f = rng() % 8;
        uint32_t n = rng() % 4096;
        uint32_t size = rng() % 3;
        uint32_t offset = n & ~((1u << size) - 1u);

        uint32_t kind = rng() % 20;
        if (kind < 2) {
            p.push_back(enc_store(0, b, offset, size));
        } else if (kind < 4) {
            uint32_t funct3 = size + (size < 2 && (n & 8u) ? 4u : 0u);
            p.push_back(enc_imm(rd, 0, offset, funct3, 0x03u));
        } else if (kind < 6) {
            uint32_t bf = (f == 2 || f == 3) ? (f - 2) : f;
            p.push_back(enc_branch(a, b, 8, bf));
        } else if (kind == 6) {
            p.push_back((rng() << 12) | (rd << 7) | ((n & 1u) ? 0x37u : 0x17u));
        } else if (kind == 7) {
            // Bounded small backward loop (executes 3 iterations using x15)
            if (k + 6 < length) {
                p.push_back(enc_imm(15, 0, 3));
                p.push_back(enc_imm(14, 14, 1));
                p.push_back(enc_imm(15, 15, 0xFFFu)); // -1
                p.push_back(enc_branch(0, 15, uint32_t(-8), 4)); // BLT x0, x15, -8
                k += 3;
            } else {
                p.push_back(0x0FF0000Fu); // FENCE
            }
        } else if (kind < 13) {
            p.push_back(enc_reg(rd, a, b, f, (f == 0 || f == 5) && (n & 1u)));
        } else {
            if (f == 1 || f == 5) n &= (f == 1) ? 31u : 0x41Fu;
            p.push_back(enc_imm(rd, a, n, f));
        }
    }
    // Terminate via EBREAK (stop_insn) after program end
    return p;
}

} // namespace tiny_dv
