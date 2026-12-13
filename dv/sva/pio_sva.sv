// Bindable assertion checker for tiny_pio (PIO-01)
`ifdef FORMAL
  `define SVA_ASSERT(cond, msg) assert (cond)
`else
  `define SVA_ASSERT(cond, msg) assert (cond) else $error(msg)
`endif

module pio_sva (
    input  logic        clk,
    input  logic        rst,
    input  logic [4:0]  addr,
    input  logic        write,
    input  logic [31:0] wdata,
    input  logic [3:0]  gpio_out,
    input  logic [3:0]  gpio_oe,
    input  logic        running,
    input  logic [3:0]  pc,
    input  logic [15:0] divider,
    input  logic [15:0] phase,
    input  logic [11:0] delay_left,
    input  logic [7:0]  count,
    input  logic [31:0] tx,
    input  logic [31:0] rx,
    input  logic [15:0] insn
);

    localparam [4:0] CTRL = 5'd0;
    localparam [3:0] OUT_BIT = 4'd3;

    logic past_valid `ifdef FORMAL = 1'b0 `endif;
    logic prev_rst;
    logic prev_running;
    logic prev_write;
    logic [4:0]  prev_addr;
    logic        prev_wdata0;
    logic [15:0] prev_divider;
    logic [15:0] prev_phase;
    logic [11:0] prev_delay_left;
    logic [31:0] prev_tx;
    logic [3:0]  prev_opcode;

    // Shadow instruction slots (updated only when !rst && write && !running && addr[4])
    logic [15:0] shadow_code [0:15];
    logic [15:0] shadow_valid;

    always_ff @(posedge clk) begin
        past_valid      <= 1'b1;
        prev_rst        <= rst;
        prev_running    <= running;
        prev_write      <= write;
        prev_addr       <= addr;
        prev_wdata0     <= wdata[0];
        prev_divider    <= divider;
        prev_phase      <= phase;
        prev_delay_left <= delay_left;
        prev_tx         <= tx;
        prev_opcode     <= insn[15:12];

        if (rst) begin
            shadow_valid <= 16'd0;
        end else if (write && !running && addr[4]) begin
            shadow_code[addr[3:0]]  <= wdata[15:0];
            shadow_valid[addr[3:0]] <= 1'b1;
        end
    end

    always @(posedge clk) begin
        if (past_valid && prev_rst) begin
            // PIO-01: reset releases GPIO outputs and stops PIO
            `SVA_ASSERT(gpio_oe == 4'b0 && gpio_out == 4'b0 && !running,
                        "PIO-01: reset did not release GPIO outputs or stop engine");
        end

        if (past_valid && !rst && !prev_rst) begin
            // Verify live instruction matches shadow (any write while running cannot alter code[])
            if (shadow_valid[pc]) begin
                `SVA_ASSERT(insn == shadow_code[pc],
                            "PIO-01: instruction slot modified while running");
            end

            // PIO-01: control writes stop or restart immediately
            if (prev_write && prev_addr == CTRL) begin
                `SVA_ASSERT(running == prev_wdata0 && pc == 4'd0 &&
                            phase == 16'd0 && delay_left == 12'd0 && count == 8'd0,
                            "PIO-01: CTRL write did not immediately update running/state");
                if (prev_wdata0) begin
                    `SVA_ASSERT(rx == 32'd0, "PIO-01: CTRL start did not clear RX register");
                end
            end

            // PIO-01: writes to code, divider, and TX are ignored while running
            if (prev_running && prev_write && prev_addr != CTRL) begin
                `SVA_ASSERT(divider == prev_divider, "PIO-01: divider modified while running");
                `SVA_ASSERT(tx == ((prev_phase == 16'd0 && prev_delay_left == 12'd0 &&
                                    prev_opcode == OUT_BIT) ? (prev_tx >> 1) : prev_tx),
                            "PIO-01: TX register modified by write while running");
            end
        end
    end

`ifdef FORMAL
    always @(posedge clk) begin
        if (!rst) begin
            cover (running && write && addr != CTRL);
            cover (running && write && addr == CTRL && !wdata[0]);
            cover (running && pc == 4'd15);
        end
    end
`endif
endmodule

`undef SVA_ASSERT
