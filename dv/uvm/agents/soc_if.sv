// SoC testbench interface with passive internal observability taps
interface soc_if (input logic clk);
    logic        rst;
    logic        boot_en;
    logic        boot_sck;
    logic        boot_data;
    logic        ready;
    logic        halted;
    logic [3:0]  gpio_in;
    logic [3:0]  gpio_out;
    logic [3:0]  gpio_oe;

    // Passive taps from tiny_soc internals for coverage & protocol checks
    logic        cpu_retire0;
    logic [31:0] cpu_dmem_addr;
    logic [3:0]  cpu_dmem_wstrb;
    logic        cpu_dmem_read;

    logic        pio_running;
    logic        pio_tick;
    logic        wait_match;
    logic [3:0]  pio_pc;
    logic [15:0] pio_insn;
    logic [15:0] pio_divider;
    logic [11:0] pio_delay_left;
    logic [7:0]  pio_count;

    logic [9:0]  boot_words;
    logic        boot_overflow;
endinterface
