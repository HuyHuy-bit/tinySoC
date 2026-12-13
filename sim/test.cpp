#include "Vcore.h"
#include <array>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <random>
#include <vector>

using U = uint32_t;
using S = int32_t;
using Program = std::vector<U>;

static U imm(U rd, U rs, U n, U f = 0, U opcode = 0x13) {
    return n << 20 | rs << 15 | f << 12 | rd << 7 | opcode;
}

static U reg(U rd, U rs, U rt, U f, bool alt = false) {
    return imm(rd, rs, rt | (alt ? 0x400 : 0), f, 0x33);
}

static U store(U rs, U rt, U n, U f) {
    return (n >> 5) << 25 | rt << 20 | rs << 15 | f << 12 | (n & 31) << 7 | 0x23;
}

static U branch(U rs, U rt, U n, U f) {
    return ((n >> 12) & 1) << 31 | ((n >> 5) & 63) << 25 | rt << 20 |
           rs << 15 | f << 12 | ((n >> 1) & 15) << 8 | ((n >> 11) & 1) << 7 | 0x63;
}

static U sext(U v, U width) {
    return U(S(v << (32 - width)) >> (32 - width));
}

struct Test {
    const char *name;
    U pc = 0, cycles = 0, count = 0, pairs = 0;
    U x[16] = {};
    std::array<U, 1024> mem{};
    bool read = false;
    U strobes = 0;

    void check(bool ok, const char *what, U got = 0, U expected = 0) const {
        if (!ok) {
            std::fprintf(stderr, "%s cycle %u pc %08x: %s got %08x expected %08x\n",
                         name, cycles, pc, what, got, expected);
            std::exit(1);
        }
    }

    void step(const Vcore &dut, const Program &p, U dest, U data) {
        check(pc / 4 < p.size(), "retired past program");
        U i = p[pc / 4], op = i & 127, rd = i >> 7 & 31, f = i >> 12 & 7;
        U a = x[i >> 15 & 15], b = x[i >> 20 & 15], n = sext(i >> 20, 12);
        U next = pc + 4, v = 0;
        switch (op) {
        case 0x37: v = i & ~4095u; break;
        case 0x17: v = pc + (i & ~4095u); break;
        case 0x13:
        case 0x33:
            if (op == 0x13) b = n;
            switch (f) {
            case 0: v = op == 0x33 && (i >> 30 & 1) ? a - b : a + b; break;
            case 1: v = a << (b & 31); break;
            case 2: v = S(a) < S(b); break;
            case 3: v = a < b; break;
            case 4: v = a ^ b; break;
            case 5: v = (i >> 30 & 1) ? U(S(a) >> (b & 31)) : a >> (b & 31); break;
            case 6: v = a | b; break;
            case 7: v = a & b; break;
            }
            break;
        case 0x63: {
            bool cond[] = {a == b, a != b, false, false, S(a) < S(b),
                           S(a) >= S(b), a < b, a >= b};
            if (cond[f]) next = pc + sext((i >> 31) << 12 | (i >> 7 & 1) << 11 |
                                           (i >> 25 & 63) << 5 | (i >> 8 & 15) << 1, 13);
            rd = 0;
            break;
        }
        case 0x6f:
            v = next;
            next = pc + sext((i >> 31) << 20 | (i & 0xff000) |
                             (i >> 20 & 1) << 11 | (i >> 21 & 1023) << 1, 21);
            break;
        case 0x67: v = next; next = (a + n) & ~1u; break;
        case 0x03:
        case 0x23: {
            check(!read && !strobes, "two memory operations");
            U addr = a + (op == 3 ? n : sext((i >> 25) << 5 | rd, 12));
            U lane = addr & 3, shift = lane * 8, bytes = 1u << (f & 3);
            U mask = ~0u >> (32 - bytes * 8);
            check(dut.dmem_addr == addr, "address", dut.dmem_addr, addr);
            U &word = mem[(addr >> 2) % mem.size()];
            if (op == 3) {
                read = true;
                v = word >> shift & mask;
                if (f < 4) v = sext(v, bytes * 8);
            } else {
                rd = 0;
                strobes = ((1u << bytes) - 1) << lane;
                U observed = dut.dmem_wdata >> shift & mask;
                check(observed == (b & mask), "store data", observed, b & mask);
                word = (word & ~(mask << shift)) | ((b & mask) << shift);
            }
            break;
        }
        case 0x0f: rd = 0; break;
        default: check(false, "unexpected opcode", i);
        }
        check(dest == rd && rd < 16, "rd", dest, rd);
        if (rd) {
            check(data == v, "result", data, v);
            x[rd] = v;
        }
        pc = next;
        ++count;
    }

    void run(Vcore &d, const Program &p, U stop = 0x00100073, bool report = true) {
        auto fetch = [&](U addr) { return addr / 4 < p.size() ? p[addr / 4] : stop; };
        std::mt19937 rng(123);
        for (auto &w : mem) w = rng();
        d.rst = 1;
        d.clk = 0;
        d.eval();
        d.clk = 1;
        d.eval();
        d.rst = 0;
        for (;;) {
            d.clk = 0;
            d.eval();
            d.imem_data = uint64_t(fetch(d.imem_addr + 4)) << 32 | fetch(d.imem_addr);
            d.eval();
            d.dmem_rdata = mem[(d.dmem_addr >> 2) % mem.size()];
            d.eval();
            check(cycles < 100000, "timeout");
            check(!d.retire1 || d.retire0, "lane 1 alone");
            read = false;
            strobes = 0;
            if (d.retire0) {
                check(d.pc0 == pc, "PC", d.pc0, pc);
                step(d, p, d.rd0, d.data0);
                if (d.retire1) {
                    ++pairs;
                    step(d, p, d.rd1, d.data1);
                }
            }
            check(d.dmem_wstrb == strobes, "store mask", d.dmem_wstrb, strobes);
            check(d.dmem_read == read, "read enable", d.dmem_read, read);
            if (d.halted) {
                check(!d.retire0 && pc == p.size() * 4, "early halt", pc, p.size() * 4);
                d.clk = 1;
                d.eval();
                check(d.halted && !d.retire0 && !d.dmem_wstrb && !d.dmem_read, "unstable halt");
                break;
            }
            d.clk = 1;
            d.eval();
            ++cycles;
        }
        if (report) std::printf("%-14s cycles=%u retired=%u pairs=%u IPC=%.4f\n",
                                name, cycles, count, pairs, double(count) / cycles);
    }
};

static Program random_program(U seed) {
    std::mt19937 rng(seed);
    Program p;
    for (int k = 0; k < 20000; ++k) {
        U rd = rng() % 16, a = rng() % 16, b = rng() % 16, f = rng() % 8;
        U n = rng() % 4096, size = rng() % 3, offset = n & ~((1u << size) - 1);
        switch (rng() % 10) {
        case 0: p.push_back(store(0, b, offset, size)); break;
        case 1: p.push_back(imm(rd, 0, offset, size + (size < 2 && (n & 8) ? 4 : 0), 3)); break;
        case 2: p.push_back(branch(a, b, 8, f == 2 || f == 3 ? f - 2 : f)); break;
        case 3: p.push_back((rng() << 12) | rd << 7 | (n & 1 ? 0x37 : 0x17)); break;
        case 4: case 5: case 6:
            p.push_back(reg(rd, a, b, f, (f == 0 || f == 5) && (n & 1))); break;
        default:
            if (f == 1 || f == 5) n &= f == 1 ? 31 : 0x41f;
            p.push_back(imm(rd, a, n, f));
        }
    }
    p.push_back(imm(0, 0, 0));
    return p;
}

static void stress(Vcore &d) {
    // Both destinations of a load pair must be visible after a stall.
    Test{"load-pair"}.run(d, {
        imm(1, 0, 0, 2, 3), imm(2, 0, 7), reg(3, 2, 2, 0),
        imm(4, 0, 4, 2, 3), imm(5, 0, 3), reg(6, 4, 5, 4),
        imm(7, 0, 8, 2, 3), imm(7, 0, -1), store(0, 7, 12, 2),
        imm(8, 0, 12, 2, 3), imm(9, 8, 11), reg(10, 8, 9, 0)
    });
    // Redirect into the upper word, fold across packets and skip a store.
    Test{"odd-redirect"}.run(d, {
        branch(0, 0, 12, 0), imm(1, 0, 7), store(0, 1, 0, 2),
        imm(2, 0, 2047), imm(3, 2, 2047), reg(4, 2, 3, 0),
        0x00c002ef, 0xffffffff, store(0, 4, 0, 2), imm(6, 5, -8)
    });
    // Predict an upper-word target, then recover to a pairable ADDI exactly once.
    Test{"loop-exit"}.run(d, {
        imm(1, 0, 4), imm(2, 0, 0), imm(3, 0, 0), imm(2, 2, 1),
        imm(1, 1, -1), branch(1, 0, -8, 1), imm(4, 0, 11), reg(5, 4, 2, 0)
    });
    // A load stalls the branch. An older taken branch squashes a younger prediction.
    Test{"loop-flush"}.run(d, {
        imm(1, 0, 4), store(0, 1, 0, 2), imm(2, 2, 1), imm(3, 0, 0, 2, 3),
        branch(2, 3, -8, 1), branch(0, 0, 12, 0), branch(0, 0, -16, 0),
        store(0, 0, 0, 2), imm(4, 0, 0, 2, 3)
    });
    // PC 256 branches across the block boundary. A misaligned target faults only if taken.
    Program boundary(61, imm(0, 0, 0));
    boundary.insert(boundary.end(), {
        imm(1, 0, 3), imm(2, 2, 1), imm(1, 1, -1), branch(1, 0, -8, 1),
        imm(3, 0, 9), branch(0, 0, -2, 1)
    });
    Test{"loop-boundary"}.run(d, boundary, branch(0, 0, -2, 0));
    for (U seed = 1; seed <= 32; ++seed) {
        char name[32];
        std::snprintf(name, sizeof name, "random-seed-%u", seed);
        Test{name}.run(d, random_program(seed), 0x00100073, false);
    }
    std::puts("PASS 5 pipeline cases + 32 random seeds");
}

int main(int argc, char **argv) {
    Vcore d;
    Test{"directed"}.run(d, {
        imm(1, 0, -2), imm(2, 1, 3), imm(2, 0, 5), imm(0, 2, -1),
        0xabcde1b7, 0x12345217, reg(5, 3, 4, 0), reg(6, 4, 3, 0, true),
        0x008003ef, store(0, 3, 0, 2), imm(8, 7, 13, 0, 0x67), 0xffffffff,
        store(0, 1, 3, 0), imm(9, 0, 3, 0, 3), store(0, 9, 2, 1),
        imm(10, 0, 2, 5, 3), imm(11, 10, -1), 0x0ff0000f,
        branch(1, 1, 8, 0), 0xffffffff, imm(12, 0, 7)
    });

    // Extreme offsets, overlapping writes and an annulled partner.
    Test{"edges"}.run(d, {
        imm(1, 0, -2048), imm(2, 1, -2048), imm(3, 2, 2047), imm(3, 3, 2047),
        imm(4, 3, 1), imm(4, 2, -1), branch(4, 4, 8, 0), imm(5, 4, 1),
        reg(6, 4, 5, 0), imm(7, 5, 9), imm(8, 7, 1)
    });
    Test{"addi-chain"}.run(d, {
        imm(1, 0, 512), imm(2, 0, 1), imm(3, 2, 2), imm(4, 3, -4),
        imm(5, 4, 6), imm(2, 5, 1), imm(1, 1, -1), branch(1, 0, -20, 1)
    });

    Test{"compute"}.run(d, {
        imm(1, 0, 512), imm(2, 0, 7), imm(3, 3, 7), imm(4, 4, 11),
        reg(5, 5, 3, 4), imm(6, 6, 9), reg(7, 7, 4, 0), imm(8, 8, -3),
        imm(9, 9, 5), imm(10, 10, 17), imm(1, 1, -1), branch(1, 0, -36, 1)
    });
    Test{"memory-branch"}.run(d, {
        imm(1, 0, 512), imm(2, 0, 0), imm(3, 2, 0, 2, 3), imm(4, 4, 3),
        branch(3, 0, 8, 4), reg(5, 5, 3, 0), reg(6, 3, 4, 4), store(2, 6, 0, 2),
        imm(2, 2, 4), imm(1, 1, -1), branch(1, 0, -32, 1)
    });

    Program p = random_program(0x531u);
    Test{"random"}.run(d, p);
    Program faults = {0xffffffff, 0x00000073, imm(16, 0, 0), imm(1, 16, 1),
                      reg(3, 0, 16, 0), imm(1, 0, 2, 2, 3), store(0, 1, 1, 1),
                      branch(0, 0, 2, 0), 0x002000ef, imm(1, 0, 2, 0, 0x67)};
    for (U fault : faults) Test{"fault"}.run(d, {imm(1, 0, 1)}, fault, false);
    std::printf("PASS 6 differential workloads + %zu fault cases\n", faults.size());
    if (argc == 2 && std::strcmp(argv[1], "--stress") == 0) stress(d);
    d.final();
}
