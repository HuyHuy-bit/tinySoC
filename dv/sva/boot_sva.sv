// Bindable assertion checker for serial_boot (BOOT-01)
`ifdef FORMAL
  `define SVA_ASSERT(cond, msg) assert (cond)
`else
  `define SVA_ASSERT(cond, msg) assert (cond) else $error(msg)
`endif

module boot_sva (
    input  logic        clk,
    input  logic        rst,
    input  logic        ready,
    input  logic [9:0]  words,
    input  logic        write,
    input  logic [8:0]  addr,
    input  logic [2:0]  sync,
    input  logic        prev_sck,
    input  logic        loading,
    input  logic        overflow,
    input  logic [4:0]  bits
);

    wire sample_bit = sync[2] && loading && sync[1] && !prev_sck;
    wire start_xfer = sync[2] && !loading;
    wire end_xfer   = !sync[2] && loading;

    logic past_valid `ifdef FORMAL = 1'b0 `endif;
    logic prev_rst;
    logic prev_start, prev_end;
    logic [9:0] prev_words;
    logic [4:0] prev_bits;
    logic prev_overflow;
    logic prev_loading, prev_sync2;

    always_ff @(posedge clk) begin
        past_valid    <= 1'b1;
        prev_rst      <= rst;
        prev_start    <= start_xfer;
        prev_end      <= end_xfer;
        prev_words    <= words;
        prev_bits     <= bits;
        prev_overflow <= overflow;
        prev_loading  <= loading;
        prev_sync2    <= sync[2];
    end

    always @(posedge clk) begin
        if (!rst) begin
            // BOOT-01: only complete words write IMEM, within 512-word bound
            `SVA_ASSERT(!write || (sample_bit && bits == 5'd31 && !words[9] && addr == words[8:0]),
                        "BOOT-01: invalid or partial instruction memory write");
            `SVA_ASSERT(words <= 10'd512, "BOOT-01: word counter exceeded 512");
            `SVA_ASSERT(!loading || !ready, "BOOT-01: ready asserted while loading");

            if (past_valid && !prev_rst) begin
                // Oversized transfers cannot wrap or overwrite word 0
                if (prev_words[9] && !prev_start) begin
                    `SVA_ASSERT(!write && words == 10'd512,
                                "BOOT-01: oversized transfer wrapped or wrote memory");
                end

                // Overflow remains latched until a new transfer starts
                if (prev_overflow && !prev_start) begin
                    `SVA_ASSERT(overflow, "BOOT-01: overflow flag cleared before new transfer");
                end

                // Starting a new transfer clears ready
                if (prev_start) begin
                    `SVA_ASSERT(!ready, "BOOT-01: ready stayed high at start of new upload");
                end

                // Invalid images (empty, partial word, overflow) cannot assert ready
                if (prev_end && (prev_words == 10'd0 || prev_bits != 5'd0 || prev_overflow)) begin
                    `SVA_ASSERT(!ready, "BOOT-01: invalid image asserted ready");
                end

                if (prev_loading && prev_sync2) begin
                    `SVA_ASSERT(!ready, "BOOT-01: ready asserted mid-transfer");
                end
            end
        end
    end

`ifdef FORMAL
    always @(posedge clk) begin
        if (!rst) begin
            cover (ready);
            cover (write && addr == 9'd0);
            cover (end_xfer && (words == 10'd0 || bits != 5'd0 || overflow));
        end
    end
`endif
endmodule

`undef SVA_ASSERT
