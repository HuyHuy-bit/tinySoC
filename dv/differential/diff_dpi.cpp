#include "rv32e_model.hpp"

#include <string>
#include <vector>

namespace {
tiny_dv::Rv32eModel g_model;
std::vector<tiny_dv::ArchEvent> g_all_events;
std::vector<uint32_t> g_gen_prog;
} // namespace

extern "C" {

void diff_reset(const char *cfg_name, const char *test_name,
                unsigned int prog_seed, unsigned int mem_seed,
                unsigned int stop_insn) {
    g_model.reset_empty(cfg_name ? cfg_name : "dual",
                        test_name ? test_name : "uvm",
                        prog_seed, mem_seed, stop_insn);
}

void diff_load_word(unsigned int index, unsigned int word) {
    g_model.set_prog_word(index, word);
}

unsigned int diff_get_mem_word(unsigned int word_idx) {
    return g_model.get_mem_word(word_idx);
}

int diff_check_cycle(int retire0, int retire1, unsigned int pc0,
                     unsigned int rd0, unsigned int data0,
                     unsigned int rd1, unsigned int data1,
                     int dmem_read, unsigned int dmem_addr,
                     unsigned int dmem_wstrb, unsigned int dmem_wdata,
                     int halted) {
    bool ok = g_model.check_cycle(retire0 != 0, retire1 != 0, pc0,
                                  rd0, data0, rd1, data1,
                                  dmem_read != 0, dmem_addr,
                                  dmem_wstrb, dmem_wdata, halted != 0);
    return ok ? 1 : 0;
}

int diff_check_halt_reached() {
    return g_model.check_halt_reached() ? 1 : 0;
}

unsigned int diff_get_retired_count() {
    return g_model.retired();
}

unsigned int diff_get_pair_count() {
    return g_model.pairs();
}

void diff_clear_accum_trace() {
    g_all_events.clear();
}

void diff_append_current_trace() {
    const auto &t = g_model.trace();
    g_all_events.insert(g_all_events.end(), t.begin(), t.end());
}

int diff_dump_accum_trace(const char *path) {
    return tiny_dv::Rv32eModel::save_trace_vec(path ? path : "", g_all_events) ? 1 : 0;
}

unsigned int diff_rand_program_gen(unsigned int seed, unsigned int length) {
    g_gen_prog = tiny_dv::Rv32eModel::generate_random_program(seed, int(length));
    return uint32_t(g_gen_prog.size());
}

unsigned int diff_get_prog_word(unsigned int idx) {
    return (idx < g_gen_prog.size()) ? g_gen_prog[idx] : tiny_dv::Rv32eModel::kDefaultStopInsn;
}

} // extern "C"
