// =============================================================================
// Module: tiny_soc
// Role:   Top-level TinySoC integrating the 5-stage RV32E core, serial boot
//         loader, 2 KiB instruction RAM, 1 KiB data RAM, and 4-pin PIO engine.
//
// Memory Map:
//   0x0000_0000 - 0x0000_07FF : 2 KiB instruction memory (even + odd 256x32 banks)
//   0x1000_0000 - 0x1000_03FF : 1 KiB byte-addressed data RAM (256x32 bank)
//   0x2000_0000 - 0x2000_007F : Programmable I/O (PIO) registers & 16-slot code
//
// Notes:
//   - Core and PIO stay in reset (`core_rst`) until `serial_boot` validates an
//     uploaded program (`ready == 1`).
//   - Instruction fetch reads an aligned 64-bit packet (even + odd word) per
//     cycle; out-of-range fetches return `EBREAK` to halt cleanly.
//   - Under `SKY130_SRAM`, synchronous macro read latency (1 cycle) replaces the
//     core's input capture registers, so bounds and PIO readback are registered.
// =============================================================================
module tiny_soc (
    // Clock and reset
    input  logic       clk,
    input  logic       rst,

    // Serial program loader interface
    input  logic       boot_en,
    input  logic       boot_sck,
    input  logic       boot_data,
    output logic       ready,
    output logic       halted,

    // GPIO pad interface (4 bidirectional pins)
    input  logic [3:0] gpio_in,
    output logic [3:0] gpio_out,
    output logic [3:0] gpio_oe
);

    // -------------------------------------------------------------------------
    // 1. Local parameters / constants
    // -------------------------------------------------------------------------
    localparam logic [31:0] EBREAK   = 32'h0010_0073;
    localparam logic [31:0] RAM_BASE = 32'h1000_0000;
    localparam logic [31:0] PIO_BASE = 32'h2000_0000;

    // -------------------------------------------------------------------------
    // 2. Internal signals
    // -------------------------------------------------------------------------
    logic        core_rst;

    // Serial boot write port
    logic        wr;
    logic [8:0]  index;
    logic [9:0]  words;
    logic [31:0] word_in;

    // Instruction memory interface (64-bit aligned packets)
    logic [31:0] imem_addr;
    logic [63:0] imem_data;
    logic [31:0] even_word;
    logic [31:0] odd_word;
    logic        in_range;
    logic [9:0]  first;

    // Data memory & MMIO bus
    logic [31:0] dmem_addr;
    logic [31:0] dmem_wdata;
    logic [3:0]  dmem_wstrb;
    logic        dmem_read;
    logic [31:0] dmem_rdata;

    logic        ram_sel;
    logic [31:0] ram_data;
    logic        pio_sel;
    logic [31:0] pio_data;

    // Unused core retirement trace outputs (used by standalone CPU testbenches)
    logic        retire0;
    logic        retire1;
    logic [31:0] pc0;
    logic [31:0] data0;
    logic [31:0] data1;
    logic [3:0]  rd0;
    logic [3:0]  rd1;

    // -------------------------------------------------------------------------
    // 3. Combinational logic and submodules
    // -------------------------------------------------------------------------
    assign core_rst = rst || !ready;

    // Serial program uploader
    serial_boot loader (
        .clk       (clk),
        .rst       (rst),
        .boot_en   (boot_en),
        .boot_sck  (boot_sck),
        .boot_data (boot_data),
        .ready     (ready),
        .words     (words),
        .write     (wr),
        .addr      (index),
        .wdata     (word_in)
    );

    // 2 KiB Instruction RAM split into even (PC[2]==0) and odd (PC[2]==1) banks
    word_bank even (
        .clk     (clk),
        .wr_addr (index[8:1]),
        .wr_mask ({4{wr && !index[0]}}),
        .wr_data (word_in),
        .rd_addr (imem_addr[10:3]),
        .rd_data (even_word)
    );

    word_bank odd (
        .clk     (clk),
        .wr_addr (index[8:1]),
        .wr_mask ({4{wr && index[0]}}),
        .wr_data (word_in),
        .rd_addr (imem_addr[10:3]),
        .rd_data (odd_word)
    );

    // Bounds check: fetches past the uploaded image return EBREAK
    assign in_range = (imem_addr[31:11] == 21'd0);
    assign first    = {1'b0, imem_addr[10:3], 1'b0};

`ifdef SKY130_SRAM
    // Delay instruction bounds to match 1-cycle synchronous SRAM read latency
    logic even_valid;
    logic odd_valid;

    always_ff @(posedge clk) begin
        even_valid <= in_range && (first < words);
        odd_valid  <= in_range && ((first + 10'd1) < words);
    end

    assign imem_data[31:0]  = even_valid ? even_word : EBREAK;
    assign imem_data[63:32] = odd_valid  ? odd_word  : EBREAK;
`else
    assign imem_data[31:0]  = (in_range && (first < words))          ? even_word : EBREAK;
    assign imem_data[63:32] = (in_range && ((first + 10'd1) < words)) ? odd_word  : EBREAK;
`endif

    // 5-stage RV32E dual-issue CPU core
    core cpu (
        .clk        (clk),
        .rst        (core_rst),
        .imem_addr  (imem_addr),
        .imem_data  (imem_data),
        .dmem_addr  (dmem_addr),
        .dmem_wdata (dmem_wdata),
        .dmem_wstrb (dmem_wstrb),
        .dmem_read  (dmem_read),
        .dmem_rdata (dmem_rdata),
        .halted     (halted),
        .retire0    (retire0),
        .retire1    (retire1),
        .pc0        (pc0),
        .data0      (data0),
        .data1      (data1),
        .rd0        (rd0),
        .rd1        (rd1)
    );

    // 1 KiB byte-enabled Data RAM at 0x1000_0000
    assign ram_sel = (dmem_addr[31:10] == RAM_BASE[31:10]);

    word_bank ram (
        .clk     (clk),
        .wr_addr (dmem_addr[9:2]),
        .wr_mask (ram_sel ? dmem_wstrb : 4'b0),
        .wr_data (dmem_wdata),
        .rd_addr (dmem_addr[9:2]),
        .rd_data (ram_data)
    );

    // Programmable I/O peripheral at 0x2000_0000
    assign pio_sel = (dmem_addr[31:7] == PIO_BASE[31:7]);

`ifdef SKY130_SRAM
    // Synchronous SRAM captures the read address on clk; match that latency for PIO
    logic        ram_response;
    logic [31:0] io_response;

    always_ff @(posedge clk) begin
        ram_response <= ram_sel;
        io_response  <= pio_sel ? pio_data : 32'd0;
    end

    assign dmem_rdata = ram_response ? ram_data : io_response;
`else
    assign dmem_rdata = ram_sel ? ram_data : (pio_sel ? pio_data : 32'd0);
`endif

    tiny_pio pio (
        .clk      (clk),
        .rst      (core_rst),
        .addr     (dmem_addr[6:2]),
        .write    (pio_sel && (&dmem_wstrb)),
        .wdata    (dmem_wdata),
        .rdata    (pio_data),
        .gpio_in  (gpio_in),
        .gpio_out (gpio_out),
        .gpio_oe  (gpio_oe)
    );

endmodule
