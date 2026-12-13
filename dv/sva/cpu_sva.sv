// Bindable assertion checker for RV32E core (CPU-01, CPU-02, CPU-03)
`ifdef FORMAL
  `define SVA_ASSERT(cond, msg) assert (cond)
`else
  `define SVA_ASSERT(cond, msg) assert (cond) else $error(msg)
`endif

module cpu_sva (
    input  logic        clk,
    input  logic        rst,

    // Pipeline state & retirement
    input  logic        fetch_valid,
    input  logic        fetch_predict,
    input  logic        fetch_pair,
    input  logic        d_valid,
    input  logic        d_predicted,
    input  logic        d_pair,
    input  logic        x_valid,
    input  logic        x_predicted,
    input  logic        x_pair,
    input  logic        redirect,
    input  logic        ex_taken,
    input  logic        ex_fault,
    input  logic        ex_retire0,
    input  logic        ex_retire1,
    input  logic        ex_dmem_read,
    input  logic [3:0]  ex_dmem_wstrb,
    input  logic        halted,
    input  logic        retire0,
    input  logic        retire1,
    input  logic [3:0]  rd0,
    input  logic [3:0]  rd1,
    input  logic [31:0] data0,
    input  logic [31:0] data1,
    input  logic        dmem_read,
    input  logic [3:0]  dmem_wstrb,

    // Register file & forwarding observability
    input  logic [3:0]  rs1,
    input  logic [3:0]  rs2,
    input  logic        bypass0,
    input  logic        bypass1,
    input  logic [3:0]  dest0,
    input  logic [3:0]  dest1,
    input  logic [31:0] result0,
    input  logic [31:0] result1,
    input  logic [31:0] rf_a,
    input  logic [31:0] rf_b
);

    logic past_valid `ifdef FORMAL = 1'b0 `endif;
    logic prev_rst;
    logic prev_redirect;
    logic prev_halted;

    // Reference architectural register file shadow (younger lane 1 wins)
    logic [31:0] shadow_regs [0:15];

    always_ff @(posedge clk) begin
        past_valid    <= 1'b1;
        prev_rst      <= rst;
        prev_redirect <= redirect;
        prev_halted   <= halted;

        if (rst) begin
            for (int i = 0; i < 16; i = i + 1) shadow_regs[i] <= 32'd0;
        end else begin
            shadow_regs[0] <= 32'd0;
            for (int i = 1; i < 16; i = i + 1) begin
                if (retire1 && rd1 == i[3:0]) shadow_regs[i] <= data1;
                else if (retire0 && rd0 == i[3:0]) shadow_regs[i] <= data0;
            end
        end
    end

    function automatic [31:0] expected_read(input logic [3:0] src);
        if (src == 4'd0)
            expected_read = 32'd0;
        else if (bypass1 && dest1 == src)
            expected_read = result1;
        else if (bypass0 && dest0 == src)
            expected_read = result0;
        else if (retire1 && rd1 == src)
            expected_read = data1;
        else if (retire0 && rd0 == src)
            expected_read = data0;
        else
            expected_read = shadow_regs[src];
    endfunction

    always @(posedge clk) begin
        if (!rst) begin
            // CPU-01: pairing, prediction, and redirect rules
            `SVA_ASSERT(!retire1 || retire0, "CPU-01: lane 1 retired without lane 0");
            `SVA_ASSERT(!ex_retire1 || ex_retire0, "CPU-01: execute lane 1 active without lane 0");
            `SVA_ASSERT(!(ex_taken && ex_retire1), "CPU-01: taken transfer did not cancel lane 1 partner");
            `SVA_ASSERT(!(fetch_predict && fetch_pair), "CPU-01: predicted branch paired in fetch");
            `SVA_ASSERT(!(d_valid && d_predicted && d_pair), "CPU-01: predicted branch paired in decode");
            `SVA_ASSERT(!(x_valid && x_predicted && x_pair), "CPU-01: predicted branch paired in execute");
            `SVA_ASSERT(!(x_valid && x_predicted && ex_taken && redirect),
                        "CPU-01: correct branch prediction triggered redirect");

            if (past_valid && prev_redirect) begin
                `SVA_ASSERT(!fetch_valid && !d_valid && !x_valid,
                            "CPU-01: redirect did not flush younger pipeline stages");
            end

            // CPU-02: x0 hardwired zero, simultaneous writeback priority, and forwarding
            `SVA_ASSERT(rs1 != 4'd0 || rf_a == 32'd0, "CPU-02: read of x0 on port A returned nonzero");
            `SVA_ASSERT(rs2 != 4'd0 || rf_b == 32'd0, "CPU-02: read of x0 on port B returned nonzero");
            if (past_valid) begin
                `SVA_ASSERT(rf_a == expected_read(rs1), "CPU-02: forwarding/read mismatch on port A");
                `SVA_ASSERT(rf_b == expected_read(rs2), "CPU-02: forwarding/read mismatch on port B");
            end

            // CPU-03: fault suppression and sticky halt
            if (x_valid && ex_fault) begin
                `SVA_ASSERT(!ex_retire0 && !ex_retire1 && !ex_dmem_read && ex_dmem_wstrb == 4'b0,
                            "CPU-03: faulting instruction caused retirement or memory access");
            end
            if (past_valid && !prev_rst && prev_halted) begin
                `SVA_ASSERT(halted, "CPU-03: halted deasserted without reset");
            end
            if (halted) begin
                `SVA_ASSERT(!retire0 && !retire1 && !dmem_read && dmem_wstrb == 4'b0,
                            "CPU-03: retirement or memory access occurred while halted");
            end
        end
    end

`ifdef FORMAL
    always @(posedge clk) begin
        if (!rst) begin
            cover (retire0 && retire1 && !dmem_read && dmem_wstrb == 4'b0);
            cover (x_valid && x_pair && ex_taken);
            cover (x_valid && x_predicted && ex_taken);
            cover (x_valid && x_predicted && !ex_taken);
            cover (halted);
        end
    end
`endif
endmodule

`undef SVA_ASSERT
