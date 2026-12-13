// Bind SoC assertions to serial_boot and tiny_pio (compile alongside bind_cpu.sv)
bind serial_boot boot_sva u_boot_sva (
    .clk      (clk),
    .rst      (rst),
    .ready    (ready),
    .words    (words),
    .write    (write),
    .addr     (addr),
    .sync     (sync),
    .prev_sck (prev_sck),
    .loading  (loading),
    .overflow (overflow),
    .bits     (bits)
);

bind tiny_pio pio_sva u_pio_sva (
    .clk        (clk),
    .rst        (rst),
    .addr       (addr),
    .write      (write),
    .wdata      (wdata),
    .gpio_out   (gpio_out),
    .gpio_oe    (gpio_oe),
    .running    (running),
    .pc         (pc),
    .divider    (divider),
    .phase      (phase),
    .delay_left (delay_left),
    .count      (count),
    .tx         (tx),
    .rx         (rx),
    .insn       (insn)
);
