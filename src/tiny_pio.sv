// =============================================================================
// Module: tiny_pio
// Role:   Programmable I/O (PIO) coprocessor driving 4 GPIO pins autonomously
//         (runs independently even after the CPU halts).
//
// MMIO Register Map (word-addressed `addr = dmem_addr[6:2]`):
//   0x00 (CTRL) : Write bit 0 = start (1, resets PC=0 & clears RX) or stop (0)
//                 Read  bit 0 = running, bits [7:4] = PC
//   0x04 (DIV)  : [15:0] clock divider (1 tick every divider + 1 clocks)
//   0x08 (TX)   : 32-bit transmit shift register
//   0x0C (RX)   : 32-bit receive shift register (read-only)
//   0x10 (PINS) : Read {20'b0, gpio_oe[3:0], gpio_out[3:0], synced_in[3:0]}
//   0x40..0x7C  : 16 write-only 16-bit instruction slots (`addr[4] == 1`)
//
// PIO Instruction Opcodes ([15:12]):
//   0=STOP, 1=SET, 2=DIR, 3=OUT, 4=IN, 5=WAIT, 6=JMP, 7=DELAY, 8=COUNT, 9=LOOP
// =============================================================================
module tiny_pio (
    // Clock and reset
    input  logic        clk,
    input  logic        rst,

    // Word-addressed MMIO interface
    input  logic [4:0]  addr,
    input  logic        write,
    input  logic [31:0] wdata,
    output logic [31:0] rdata,

    // GPIO pad interface
    input  logic [3:0]  gpio_in,
    output logic [3:0]  gpio_out,
    output logic [3:0]  gpio_oe
);

    // -------------------------------------------------------------------------
    // 1. Local parameters / constants
    // -------------------------------------------------------------------------
    localparam logic [4:0] CTRL = 5'd0,
                           DIV  = 5'd1,
                           TX   = 5'd2,
                           RX   = 5'd3,
                           PINS = 5'd4;

    localparam logic [3:0] STOP     = 4'd0,
                           SET      = 4'd1,
                           DIR      = 4'd2,
                           OUT_BIT  = 4'd3,
                           IN_BIT   = 4'd4,
                           WAIT_PIN = 4'd5,
                           JMP      = 4'd6,
                           DELAY    = 4'd7,
                           COUNT    = 4'd8,
                           LOOP     = 4'd9;

    // -------------------------------------------------------------------------
    // 2. Internal signals
    // -------------------------------------------------------------------------
    // Two-stage input synchronizer for external GPIO levels
    logic [3:0]  meta;
    logic [3:0]  pins;

    // Program RAM (16 x 16-bit instructions) and engine state
    logic [15:0] code [0:15];
    logic [31:0] tx;
    logic [31:0] rx;
    logic [15:0] divider;
    logic [15:0] phase;
    logic [11:0] delay_left;
    logic [7:0]  count;
    logic [3:0]  pc;
    logic        running;

    // Current instruction decode helpers
    logic [15:0] insn;
    logic [1:0]  pin;
    logic [3:0]  set_mask;

    // -------------------------------------------------------------------------
    // 3. Combinational logic
    // -------------------------------------------------------------------------
    assign insn     = code[pc];
    assign pin      = insn[1:0];
    assign set_mask = (insn[7:4] == 4'd0) ? 4'hF : insn[7:4];

    // MMIO readback multiplexer
    always_comb begin
        case (addr)
            CTRL:    rdata = {24'b0, pc, 3'b0, running};
            DIV:     rdata = {16'b0, divider};
            TX:      rdata = tx;
            RX:      rdata = rx;
            PINS:    rdata = {20'b0, gpio_oe, gpio_out, pins};
            default: rdata = 32'd0;
        endcase
    end

    // -------------------------------------------------------------------------
    // 4. Sequential logic
    // -------------------------------------------------------------------------
    // Synchronize external GPIO inputs
    always_ff @(posedge clk) begin
        if (rst) begin
            meta <= 4'd0;
            pins <= 4'd0;
        end else begin
            meta <= gpio_in;
            pins <= meta;
        end
    end

    // Program slots are writable only while the engine is stopped
    always_ff @(posedge clk) begin
        if (!rst && write && !running && addr[4]) begin
            code[addr[3:0]] <= wdata[15:0];
        end
    end

    // PIO control registers and execution state machine
    always_ff @(posedge clk) begin
        if (rst) begin
            running    <= 1'b0;
            pc         <= 4'd0;
            divider    <= 16'd0;
            phase      <= 16'd0;
            delay_left <= 12'd0;
            count      <= 8'd0;
            tx         <= 32'd0;
            rx         <= 32'd0;
            gpio_out   <= 4'd0;
            gpio_oe    <= 4'd0;
        end else if (write && (addr == CTRL)) begin
            // Control write starts or stops immediately and resets execution PC
            running    <= wdata[0];
            pc         <= 4'd0;
            phase      <= 16'd0;
            delay_left <= 12'd0;
            count      <= 8'd0;
            if (wdata[0]) begin
                rx <= 32'd0;
            end
        end else if (!running) begin
            // Divider and TX are only writable while stopped
            if (write && (addr == DIV)) begin
                divider <= wdata[15:0];
            end
            if (write && (addr == TX)) begin
                tx <= wdata;
            end
        end else if (phase != 16'd0) begin
            // Wait for clock divider countdown
            phase <= phase - 16'd1;
        end else begin
            // One PIO tick every (divider + 1) system clocks
            phase <= divider;
            if (delay_left != 12'd0) begin
                delay_left <= delay_left - 12'd1;
            end else begin
                pc <= pc + 4'd1;
                case (insn[15:12])
                    STOP:     running <= 1'b0;
                    SET:      gpio_out <= (gpio_out & ~set_mask) | (insn[3:0] & set_mask);
                    DIR:      gpio_oe  <= insn[3:0];
                    OUT_BIT: begin
                        gpio_out[pin] <= tx[0];
                        tx            <= tx >> 1;
                    end
                    IN_BIT:   rx <= {rx[30:0], pins[pin]};
                    WAIT_PIN: if (pins[pin] != insn[2]) pc <= pc;
                    JMP:      pc <= insn[3:0];
                    DELAY:    delay_left <= insn[11:0];
                    COUNT:    count <= insn[7:0];
                    LOOP: begin
                        if (count != 8'd0) begin
                            count <= count - 8'd1;
                            pc    <= insn[3:0];
                        end
                    end
                    default:  running <= 1'b0;
                endcase
            end
        end
    end

endmodule
