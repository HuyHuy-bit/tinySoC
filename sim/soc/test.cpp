#include "Vtiny_soc.h"
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <vector>

static Vtiny_soc soc;
static unsigned cycle;

static void check(bool ok, const char *what) {
    if (!ok) {
        std::fprintf(stderr, "FAIL at cycle %u: %s\n", cycle, what);
        std::exit(1);
    }
}

static void half_cycle(bool high) {
    soc.clk = high;
    soc.eval();
#ifdef SKY130_SRAM
    // Advance the timed OpenRAM model at a 20 ns clock period.
    for (int ns = 0; ns < 10; ++ns) {
        Verilated::timeInc(1);
        soc.eval();
    }
#endif
}

static void tick(int n = 1) {
    while (n--) {
        half_cycle(false);
        half_cycle(true);
        ++cycle;
    }
}

static void begin_upload() {
    soc.boot_en = 1;
    tick(6);
    check(!soc.ready && !soc.gpio_oe, "loader holds SoC in reset");
}

static void send(uint32_t word, int bits = 32) {
    for (int i = 31; i >= 32 - bits; --i) {
        soc.boot_data = (word >> i) & 1;
        tick(3);
        soc.boot_sck = 1;
        tick(3);
        soc.boot_sck = 0;
        tick(3);
    }
}

static void finish(bool valid) {
    soc.boot_en = 0;
    tick(4);
    check(soc.ready == valid, "image acceptance");
}

static void upload(const char *path) {
    std::ifstream file(path, std::ios::binary);
    std::vector<uint8_t> image((std::istreambuf_iterator<char>(file)), {});
    check(!image.empty() && image.size() <= 2048 && image.size() % 4 == 0, "image size");
    begin_upload();
    for (size_t i = 0; i < image.size(); i += 4) {
        uint32_t word = 0;
        for (int b = 0; b < 4; ++b) word |= uint32_t(image[i+b]) << (8*b);
        send(word);
    }
    finish(true);
}

int main(int argc, char **argv) {
    check(argc == 5, "provide UART, PWM, SPI and RAM binaries");
    soc.boot_en = soc.boot_sck = soc.boot_data = soc.gpio_in = 0;
    soc.rst = 1;
    tick(4);
    soc.rst = 0;
    tick(4);
    check(!soc.ready && !soc.gpio_oe, "safe reset");
    begin_upload();
    finish(false);
    begin_upload();
    send(0, 31);
    finish(false);
    begin_upload();
    for (int i = 0; i < 513; ++i) send(0x13);
    finish(false);
    begin_upload();
    for (int i = 0; i < 512; ++i) send(0x13);
    finish(true);
    tick(257);
    check(!soc.halted, "last instruction reached too early");
    tick(5);
    check(soc.halted, "falling off full image");
    std::puts("PASS loader and instruction bounds");

    upload(argv[1]);
    tick(200);
    check(!soc.halted && soc.gpio_oe == 1 && soc.gpio_out == 1, "UART idle and WAIT");
    soc.gpio_in = 4;
    for (int i = 0; i < 32 && soc.gpio_out; ++i) tick();
    const unsigned frame = (1u << 9) | (0xa5u << 1);
    for (int bit = 0; bit < 10; ++bit) {
        for (int i = 0; i < 16; ++i) {
            check(soc.gpio_oe == 1 && soc.gpio_out == ((frame >> bit) & 1), "8N1 waveform");
            tick();
        }
    }
    tick(30);
    check(soc.halted && soc.gpio_out == 1, "RX readback and stop");
    std::puts("PASS RAM, MMIO and UART 8N1");

    upload(argv[2]);
    tick(60);
    check(soc.halted && soc.gpio_oe == 8, "PWM runs after CPU halt");
    for (int i = 0; i < 3 && !soc.gpio_out; ++i) tick();
    for (int i = 0; i < 60; ++i) {
        check(soc.gpio_out == (i % 3 == 0 ? 8 : 0), "PWM duty cycle");
        tick();
    }
    soc.rst = 1;
    tick(2);
    check(!soc.gpio_oe && !soc.ready, "reset releases pins");
    std::puts("PASS reload and autonomous PWM");
    soc.rst = 0;
    upload(argv[3]);
    for (int i = 0; i < 200 && soc.gpio_oe != 11; ++i) tick();
    check(soc.gpio_oe == 11 && soc.gpio_out == 8, "SPI idle");
    for (int i = 0; i < 16 && soc.gpio_out == 8; ++i) tick();
    check(soc.gpio_out == 0, "SPI chip select");
    tick(4);
    for (int bit = 7; bit >= 0; --bit) {
        soc.gpio_in = ((0x3d >> bit) & 1) << 2;
        for (int i = 0; i < 24; ++i) {
            int sck = i >= 4 && i < 16 ? 2 : 0;
            check(soc.gpio_out == (sck | ((0x96 >> bit) & 1)), "SPI clock and MOSI");
            tick();
        }
    }
    check(soc.gpio_out == 8, "SPI release");
    tick(30);
    check(soc.halted, "SPI receive byte");
    std::puts("PASS full-duplex SPI mode 0");
    upload(argv[4]);
    unsigned start = cycle;
    while (!soc.halted && cycle - start < 10000) tick();
    check(soc.halted && soc.gpio_oe == 5, "RAM sweep and address bounds");
    std::printf("PASS RAM sweep in %u cycles\n", cycle - start);
    soc.final();
}
