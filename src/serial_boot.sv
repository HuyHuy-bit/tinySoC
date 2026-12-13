// =============================================================================
// Module: serial_boot
// Role:   3-wire synchronous serial program loader (`boot_en`, `boot_sck`,
//         `boot_data`) that populates the 512-word (2 KiB) instruction memory.
//
// Notes:
//   - Two-flop CDC synchronizer (`meta` -> `sync`) prevents metastability on
//     asynchronous external boot pins:
//       sync[2] = boot_en, sync[1] = boot_sck, sync[0] = boot_data.
//   - Shifts 32 bits MSB-first on each synchronized rising edge of `boot_sck`.
//   - Prevents wrap-around overwrite if more than 512 words are sent (`overflow`).
//   - Asserts `ready` only on `boot_en` falling edge if 1..512 whole words
//     arrived (`words != 0 && bits == 0 && !overflow`).
// =============================================================================
module serial_boot (
    // Clock and reset
    input  logic        clk,
    input  logic        rst,

    // External serial loader pins
    input  logic        boot_en,
    input  logic        boot_sck,
    input  logic        boot_data,
    output logic        ready,
    output logic [9:0]  words,

    // Instruction memory write port
    output logic        write,
    output logic [8:0]  addr,
    output logic [31:0] wdata
);

    // -------------------------------------------------------------------------
    // 1. Internal signals
    // -------------------------------------------------------------------------
    // Two-stage input synchronizer: {boot_en, boot_sck, boot_data}
    logic [2:0]  meta;
    logic [2:0]  sync;

    // Edge-detection & transfer state
    logic        prev_sck;
    logic        loading;
    logic        overflow;
    logic        sample_bit;
    logic [4:0]  bits;
    logic [30:0] shift;

    // -------------------------------------------------------------------------
    // 2. Combinational logic
    // -------------------------------------------------------------------------
    // Sample MSB-first on synchronized rising edges of boot_sck while boot_en=1
    assign sample_bit = sync[2] && loading && sync[1] && !prev_sck;

    // Write only complete 32-bit words within the 512-word (words[9] == 0) limit
    assign write = sample_bit && (bits == 5'd31) && !words[9];
    assign addr  = words[8:0];
    assign wdata = {shift, sync[0]};

    // -------------------------------------------------------------------------
    // 3. Sequential logic
    // -------------------------------------------------------------------------
    always_ff @(posedge clk) begin
        if (rst) begin
            meta     <= 3'd0;
            sync     <= 3'd0;
            prev_sck <= 1'b0;
            loading  <= 1'b0;
            ready    <= 1'b0;
            bits     <= 5'd0;
            words    <= 10'd0;
            overflow <= 1'b0;
        end else begin
            // Shift external pins through 2-FF synchronizer
            meta     <= {boot_en, boot_sck, boot_data};
            sync     <= meta;
            prev_sck <= sync[1];
            loading  <= sync[2];

            if (sync[2] && !loading) begin
                // Rising edge of boot_en: begin a fresh upload
                ready    <= 1'b0;
                bits     <= 5'd0;
                words    <= 10'd0;
                overflow <= 1'b0;
            end else if (sample_bit) begin
                // Rising edge of boot_sck: shift in 1 data bit
                shift <= {shift[29:0], sync[0]};
                bits  <= bits + 5'd1;
                if (words[9]) begin
                    overflow <= 1'b1;
                end
                if (write) begin
                    words <= words + 10'd1;
                end
            end else if (!sync[2] && loading) begin
                // Falling edge of boot_en: commit image only if valid
                ready <= (words != 10'd0) && (bits == 5'd0) && !overflow;
            end
        end
    end

endmodule
